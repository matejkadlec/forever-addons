# Forever Free Market [Core]

> The developer reference of ForeverFreeMarket (the folder's `README.md` until 1.130): every feature at length, the data
> format and the analysis outside the game. The player's guide is [README.md](README.md); the release zip leaves this
> file out (`## X-Release-Exclude:` in the `.toc`, FRV-430).

Forever Free Market [Core] (folder `ForeverFreeMarket`, `/ffm`; "Forever Marketplace", folder
`ForeverMarket`, `/fm` until 1.228, FRV-645) is an Auction House
market logger for WoW: Forever. It records the market over time and works out from it what
sells, how fast, at which price and what to craft, buy or flip: the marketplace and its picks, the item
tooltips and the sniper, all in the game.

## Install

**Requires [ForeverArtisan: All Tradeskills](https://www.curseforge.com/wow/addons/foreverartisan)** (1.48, FRV-175,
the maintainer's decision on FRV-164): Craft, Learn, Vendor and the crafting picks read its data (trade/sources/),
so the `.toc` declares its core folder as a required dependency (`## Dependencies: ForeverArtisan_Core`). Without it,
or with it disabled, the game does not load ForeverFreeMarket at all, the sniper and the deep scans included: the AddOn
list shows ForeverFreeMarket greyed out or in red with the reason (a dependency disabled or missing) and names its
dependencies in its tooltip. ForeverArtisan's other folders are `## OptionalDeps:` (Trade Contacts, the professions
ForeverFreeMarket reads: Leatherworking, Cooking, First Aid, Tailoring, Blacksmithing, Alchemy, Engineering, Mining
(1.150: its skill; its smelts come from the client's data), and Skinning for Farm): they load before it when they are installed, and one left out or disabled only empties its part,
as before. Copy the `ForeverFreeMarket` folder into `Interface/AddOns` next to ForeverArtisan's folders (the root
`README.md`, Installation). On CurseForge its file declares ForeverArtisan as a Required Dependency
(`## X-Curse-Required-Dependencies: foreverartisan`, sent with every upload, [`docs/releasing.md`](../../docs/releasing.md)),
so the CurseForge app installs it with ForeverFreeMarket.

**[Pawn](https://www.curseforge.com/wow/addons/pawn) is optional** (1.53, FRV-202): it scores the gear of the
Upgrades tab (1.54, below; without Pawn the tab says it needs it). `## OptionalDeps: Pawn` loads it first when it is installed, `## X-Curse-Optional-Dependencies:
pawn` names it as an Optional Dependency on CurseForge; without it ForeverFreeMarket works as before.

**The Battle.net feed is optional** (1.123, FRV-432): it needs the maintainer's own program and server
(`services/forever-market-feed`), which write the load-on-demand AddOn `ForeverFreeMarket_DataFeed`; a player who installs from
CurseForge has none, ForeverFreeMarket imports nothing then, and its texts name only deep scans and searches
(`FM.FeedInstalled`, `FM.IfFeed`).

**Forever Free Market [Market Data] is optional** (1.245, FRV-817): the load-on-demand AddOn `ForeverFreeMarket_MarketData`
with a week of prices of every auction house (Market Data, below); without it ForeverFreeMarket works as before. It is no
required project of the `.toc` before it has an approved file of the type Release (FRV-1172).

**[Auctionator](https://www.curseforge.com/wow/addons/auctionator) is optional** too: with it, Forever Free Market
writes its prices into Auctionator's price database after every deep scan, feed import and item search (below, In
game). That is on by default (the maintainer's decision on FRV-434): untick "Feed Auctionator from Forever
Free Market" (Settings > General) or type `/ffm auctionator off` to stop it. Without Auctionator that setting is greyed
and its tooltip and `/ffm auctionator` say "Auctionator is not installed." (1.123, FRV-432).

**Client language** (1.119, FRV-433; 1.130, FRV-458): everything works on every client language. A trainer's recipes
are read with the profession named in the client's language; a pattern from a vendor, the AH or a vendor QuestieDB
names, and a crafting station's Blueprint, are matched to their recipe by the recipe the item teaches in the game's
own data (`trade/PatternData.lua`, by item ID), never by their names, so "Muster: ..." on a German client teaches
the same recipe as "Pattern: ..." on an English one. Only a pattern the game's data does not have yet (a later
client patch, before the data is made again) is still found by its English name. From 1.119 to 1.129 a client that
was not English found no pattern from a vendor or the AH, and the Learn tab's empty text and tab tooltip said so
(FRV-426); that note is gone. Not yet verified in game on a client that is not English.

## What it records

| Source | When | What |
|---|---|---|
| Deep scan (own replicate walk) | AH opens and 15 min passed, again every 15 min while it stays open (or "FFM: scan" at the AH, `/ffm scan`); the request waits until the AH is free (1.41, below) | every auction: item, stack, buyout, time left band (Forever hides the seller of other players' auctions and names yours "First Surname"; the rest of yours are recognized from your auctions and posts) |
| Auctionator replicate scan | if Auctionator is set to replicate full scans | same as deep scan |
| Another AddOn's full scan | any other `ReplicateItems` call, or a list nobody here asked for (1.41) | same as deep scan, saved when it could be read completely |
| Auctionator incremental scan | Auctionator's normal full scan | min price + quantity per item |
| Item / commodity searches | every time the AH shows one item (selling, buying) | full price ladder, exact diff by auction ID |
| Your posts | every PostItem / PostCommodity | item, qty, unit price, duration, auction ID |
| Your auctions | when the AH lists them: ForeverFreeMarket asks once per AH visit and after your posts (1.23), Blizzard's Auctions tab asks too | sold, partly sold, cancelled, gone while away (sold or expired, the mail tells) |
| Chat + mailbox | AH system messages, sale invoices, expired mail; the inbox again at every call that takes a mail out (1.39.1) | real sales with buyer, price, AH cut (every mail once, also identical ones, also one taken out at once) |
| Gold | scans, AH/mail close, logout | per character |

**Neutral Auction Houses** (1.222, FRV-896, `core/House.lua`): what is read or posted at a neutral house (Booty Bay,
Gadgetzan, Everlook) goes into a bucket of its own, "<realm>-Neutral" (Data format), and never into your faction's; until
1.221 it was saved as your faction's market. The house is told by the auctioneer's NPC ID, else by the map; what neither
tells counts as your faction's.

* Follow the open house: the scans (deep, Auctionator's, another AddOn's), the searches, your posts, the list of your
  auctions and its events, and what Buying, Selling, Cancelling and the `FFM: scan` tooltip show as listed. Their footer
  starts with "Neutral Auction House"
* Stay your faction's, also while a neutral house is open: every tab of the marketplace, the plan, the usual prices and
  estimates (Selling's Usual, and List at where nothing is listed), the item tooltips. The marketplace's status line says
  "Alliance prices, not the neutral house's". Auctionator's prices, price watches, the flip check and the weekly measured
  deposits take nothing from a neutral house
* Shared: the server's 15 minutes between two full scans, names, what you hold and paid. The sniper searches and buys at
  the house you stand at, at the prices you set
* Your posts and auctions at a neutral house still count in what you hold, the Profit tab and a pick's posted units
  (`FM.Ledgers`). An AH mail does not say which house it is from, so with the same item listed at both a mail can count
  for either
* The neutral houses' own cut and deposit were not read yet: the 5% and the client's deposit calculator stand there too
* Data an older build saved from a neutral house stays in your faction's bucket: nothing marks it, and it ages out with
  the records' own limits

Gear variants (1.53, FRV-200): an item is keyed by its item ID, so "Formidable Shoulder Pads of Power" and "... of the
Monkey" share one key. For weapons and armor only, a deep scan (and Auctionator's replicate scan, from its entries'
links) also keeps which variants of the item are listed in the latest snapshot and the cheapest buyout of each
(`last.gear`, Data format). On Forever a random suffix is a bonus ID of the auction's link, not its suffix ID (the
maintainer's links: `item:15638::::::::44:1485::1:1:12733:1:28:6061`, 12733 = "of Power"): `FM.GearVariant` (core/Codec.lua)
reads the link field by field from itemContext on (context, the count of bonus IDs, the bonus IDs, the count of
modifiers, the modifiers), `FM.GearBonusKey` sorts the bonus IDs (two listings with the same ones are the same item for a
player), `FM.GearLink` builds the item string back. Your own auctions are in no variant (the ones the scan names as yours
and the ones the best fit below marks). Only the latest snapshot has them: the next deep scan replaces them with
`last`, and the item's price history stays per item ID. A Battle.net feed import brings the feed's own (1.55, FRV-201:
the feed reads the same numbers from the API's item auctions; a feed from an older feed program or server brings none,
and `FM.GearSnapshot()` is nil until the next deep scan then). The extra link read costs one `GetReplicateItemLink` per gear
auction (about 108,000 of the maintainer's 282,000 on 2026-11-25), the walk still reads 2,000 auctions per frame: `/ffm
scanlog` shows how long reading the list took, the time spent reading and the gear links read.

**Gear links read again** (1.61, FRV-215). A link whose name is empty (`|h[]|h`: the client has not loaded the item's
data yet) tells nothing, and neither does a link the client does not give: in the maintainer's deep scan of 2026-11-26
18:50, 39,952 of 71,352 gear auctions (56.0%) sat under the empty variant, where the Battle.net feed has 13.0%, so
about 4 in 10 gear auctions were unread, and the Upgrades tab knew no suffix for them until the next feed import. Now
the walk keeps those auctions aside (`FM.VARIANT_LATER`, `snap.unread`) and, before the snapshot is saved, asks the
client for their items' data (`C_Item.RequestLoadItemDataByID`, 200 items per tick, none for an item already loaded:
`C_Item.IsItemDataCachedByID`), waits for the answers (`ITEM_DATA_LOAD_RESULT` / `GET_ITEM_INFO_RECEIVED`), at most 8
seconds, and reads each of those auctions' links once more, 2,000 per frame; the full scan's list stays in the client
until the next one, so its indexes still name the same auctions (Auctionator's own full scan reads late links the
same way). An auction whose link still has no name stays under the empty variant. The walk is complete before this
second reading, so closing the Auction House during it ends only the reading: the links not read again stay under
the empty variant and the snapshot is saved, as a finished walk always was (closing during the walk itself still
ends the scan unsaved). `/ffm scanlog` says what happened:
"39,952 gear links unread at first (39,900 without a name, 52 no link; 31,204 of them with bonus IDs already), 39,700
read again after 2.4 s (31,150 as their first link said), 252 still unread", or "every gear link read". The numbers in
brackets tell whether a link without a name already carries its bonus IDs on Forever and whether they can be trusted
(they are only counted: the variant always comes from a link with its name). Your own auctions are in no variant and
are not read again. `/ffm status` counts the
variants of the latest snapshot ("Gear variants in the latest snapshot: 18,412 of 3,950 items": the listings of others,
one per variant, and the gear items they belong to).

Two deep scans in a row are diffed per item: vanished auctions that could not have expired are sold,
smaller stacks at the same price are partial buys, and the same quantity listed again a bit cheaper
(70-100% of the old unit price) is taken as an undercut repost, because Forever's full scan does not
say who sells. Gaps over 8 hours cannot tell sales from expiries, so the analyzer only uses shorter ones.

For the same reason a deep scan and a Battle.net feed import mark an auction as yours ("@") when it fits one of your
running auctions or recent posts (`FM.BuildOwnPool`) by item, quantity and unit price, decided once all of the
item's auctions are read (`FM.MatchOwnAuctions` in scan/Snapshot.lua, 1.20.3): first an auction of exactly your
quantity at your exact unit price, then the largest auctions that still fit what is left of yours (a partly sold
commodity auction, a post spread over several auctions) at your exact price, and 1c off (rounding) only for an
auction of yours that found nothing at its exact price. Until 1.20.2 the first auction that fit took the mark, so
another seller's smaller auction at (or 1c off) your price could take it and leave your own unmarked (FRV-58). It
stays a guess at your exact unit price: someone else's auction there gets the mark when it has exactly your
quantity, or when it fits what is left of yours (your 200 down to 150 next to their 20: both marked; next to their
180: theirs marked, yours not). A post the latest list of your auctions already holds (same auction ID) counts once.

The deep scan is not blind to your own auctions: Forever's full scan names their seller, as your first name and
surname ("Elfiehu Ntress"), and no seller for anyone else. Since 1.22 (FRV-70) `FM.IsOwnChar` knows the logged-in
character's full name (`FM.PlayerFullName`, `UnitNameUnmodified`), so those auctions are marked "@" at once and
use up their running auctions and posts before the best fit marks anything else. Before, the name was not
recognized (your records are keyed by the first name alone): your auctions counted as another seller's (a hash
of the name in `last.fp`) and the "@" went to someone else's auctions at your price or 1c above it.

Since 1.31 (FRV-72) the diff treats "@" and "?" as one seller class: the mark is a best fit, so between two scans it
can move to another auction of the same quantity and price, or go when your posts leave the pool after 24h, while
the auction stays. An auction whose only change is its mark is the same auction, neither gone nor new; of the
auctions of one quantity and price that did go (or come), as many as the marks of it fell (rose) keep the "@" for
the rules above (a gone auction of yours with a new one of yours is still a repost). Before, a mark that changed
counted the auction as bought (or "sold or expired") and listed again: in the maintainer's records of 11/17 to
11/20, 637 units in 16 scans of items you listed had that trace, 554 of them counted as buyers (about 8% of the
buyers of those items). The feed's Python port does the same (`services/forever-market-feed`; its own snapshots
have no marks, so its records stay as they were).

### When the deep scan asks (1.41, FRV-130: scan/DeepScan.lua, scan/AHTraffic.lua)

On 2026-11-23 the deep scan stopped several times in a row with "no answer from the Auction House": its request
(`C_AuctionHouse.ReplicateItems`) went out in the middle of posts, searches and the query of your auctions, no list
came within 60 s, and because the 15 minutes counted from the request, the next try came only 15 minutes later.

* **A free AH first.** The request is queued until the AH is free (`FM.AHBusyReason`): the message throttle is
  ready (`IsThrottledMessageSystemReady`), no item search (also Blizzard's refresh of one), browse search, query of
  your auctions, bids or a bidder's name, post, purchase or cancel of an auction waits for its answer, no post of several auctions
  runs, the list of your auctions is not still loading (`FM.OwnedListLoading`, scan/OwnedList.lua) and nothing went out
  in the last second. scan/AHTraffic.lua follows every such request of any code (`hooksecurefunc` on the `C_AuctionHouse` functions that send them, which
  changes nothing) until one of its answer events, or for 5 to 10 s when none comes; the cancel of a commodity purchase
  (`CancelCommoditiesPurchase`, kind `cancelBuy`, 1.200, FRV-716) has no answer event, so it is only counted and never keeps
  the AH busy. The automatic scan is queued as
  the AH opens and may go 4 s later (Auctionator may start its own scan then); while it waits past that, and while
  it waits for the server, the query of your auctions and the sniper's searches hold back (`FM.DeepScanWantsAH`),
  so it goes first. A click on "FFM: scan" or `/ffm scan` that has to wait says why in the chat, the button's tooltip
  too. Since 1.165 the sniper uses the same file: it hears of each request as it goes out (`FM.OnAHRequest`) and
  writes the requests and throttle events of a purchase into its timing log (Sniper, below)
* **No answer costs minutes, not 15.** The server's 15 minutes (`lastReplicateT`) start with a request it answered.
  No list within 60 s: the chat says so and when it tries again, the same request goes 90 s later, up to 3 times
  (4 tries), and only after the last one the 15 minutes count from it. A list that still comes within 5 minutes of a
  request without an answer is that request's late answer: saved as the deep scan, the retry dropped. Closing the
  AH ends a queued or waiting request and the retries
* **Another AddOn's full scan.** Its `ReplicateItems` call (hooked) or a list that arrives in several updates
  without any request seen here starts the 15 minutes (`lastReplicateBy` says whose), and ForeverFreeMarket reads the
  list like its own and saves it as a deep snapshot (source `rep`, also into Auctionator's prices) when at least 99%
  of its auctions could be read and it was not cut off while still changing. Inside the 15 minutes no new list can
  come: a call is only noted and an update then is the list read already. Since 1.137.4 (FRV-484) an update with the
  auctions of the list the client holds is that list's also after the 15 minutes: the client keeps firing updates of
  a list read already (the maintainer's scan log of 2026-12-10: twice a "list nobody here asked for" right as the 15
  minutes ended, with exactly the auctions of the list read then, which started the 15 minutes again and saved
  nothing). Such an update is no list nobody asked for and no late answer, and `/ffm scanlog` notes the first one after
  the 15 minutes once ("an update of the list read already"); a request waiting for its list passes such updates
  over while they keep coming (the previous one less than 60 s before), since on a quiet AH the answer can have the
  same count. After a /reload the newest `/ffm scanlog` line that counted a list stands for the list the client holds.
  A list nobody asked for starts the 15 minutes only when it holds auctions. Auctionator's own full scan keeps its
  integration (scan/Auctionator.lua, `aucr`). Seen in the maintainer's AddOns on 2026-11-23: only Auctionator calls
  `ReplicateItems` (its replicate scan switched off), ForeverArtisan_Core only listens to the list
* **What the chat says** (1.115, FRV-416; 1.173, FRV-595): the switch is "Chat lines for automatic scans"
  (Settings > General > Chat, `chatSummary`, on)
  * A scan you start (`/ffm scan`, "FFM: scan") says "Deep scan started, it takes a few seconds." and "Deep scan saved:
    ...", and a stop in red, whatever the switch says; so does a retry of it
  * A scan that starts by itself says one line, once it is saved, and only with the switch on ("started" too until
    1.172); so does another AddOn's full scan, Auctionator's ("Auctionator scan saved: ...") and the feed's import
    ("Battle.net feed: ..."; these two printed always until 1.172). The first automatic one of a realm and faction
    without a saved snapshot adds to it that Forever Free Market reads the whole Auction House when you open it and
    again every 15 minutes while it stays open, and where to change it (`/ffm options`)
  * Closing the AH while a scan of ours waits for its list or reads it: "Deep scan stopped: the Auction House was
    closed. The server allows the next one in 14:40." (its 15 minutes started with the server's first answer; the time
    `FM.DeepScanRefusal` gives), and before the first snapshot also "Nothing was saved yet: the marketplace stays empty
    until the next deep scan."; an automatic one's is not red and under the switch
  * A scan that failed (no answer, no auctions) always says so, in red
* **`/ffm scanlog [n]`** prints the last n attempts (10 without n) and what the deep scan does right now: when, whose
  (automatic, manual, retry, another AddOn's, Auctionator's, a list nobody asked for, a late answer, an update of the
  list read already), the try, the outcome, for another AddOn's list, a list nobody asked for or a late answer the
  auctions of the list before and the seconds since that list's last update, the updates of the list before that a
  waiting request passed over (1.137.4, FRV-484), how long it was queued and why, the throttle at the request, the requests of the 10 s before it, the
  requests, throttle events (`AUCTION_HOUSE_THROTTLED_MESSAGE_SENT` / `QUEUED` / `DROPPED` / `RESPONSE_RECEIVED`,
  `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`) and AH errors (`AUCTION_HOUSE_SHOW_ERROR`) while it waited, how long
  the list took, and for a list it read (1.53, FRV-200) "read in 14.2 s (812 ms reading, 107,776 gear links)": the
  walk's time, the time spent in its reads and the gear links it read; since 1.61 (FRV-215) also the gear links that
  could not be read at first, why, and what reading them again brought (Gear links read again, above). The last 50 are
  kept (`scanLog`, below), so the next failure shows its cause

## In game

* Tooltip (1.16: the own "Market ..." line is gone, the hover only prices now): the AH price is Auctionator's own
  `Auction` line at the top, which ForeverFreeMarket keeps fed from every refresh of its data (below), so it never
  disagrees with ours. Where Auctionator leaves no such line, ForeverFreeMarket adds it itself (`ui/Tooltip.lua`: left
  `Auction`, right the price with coin icons in Blizzard's own format, `GetMoneyString`, since 1.20.3), priced from `FM.FreshUnitPrice` — the same freshest ladder of others the cost section's Sell at least is judged
  against, so the two always agree. Auctionator leaves none when it is not installed, when its auction tooltips are off,
  and when it skips the item: it bails on anything whose item info is not cached yet (its `cannotAuction`
  starts at `0`, which is true in Lua) and on bound items, which we skip too: its `IsBound` set (bind type not
  0, 2 or 3) is exactly `FM.NeverSellable`'s (bind on pickup and quest items, the rule the picks use), and those
  can never go to the AH, so an AH price on them is noise. Auctionator's tooltip post call is registered before ours
  (`## OptionalDeps` loads it first) so its line is already there when we look; for gear its key lookup is
  asynchronous and only finishes late while the item is uncached, so we stay out of that case instead of
  risking a second line, and the next hover is right. Then after a blank line the **cost section** (1.105, FRV-396,
  `FM.CostLines` in ui/Tooltip.lua from `FM.CostInfo` in trade/Cost.lua): what you have and what it cost, the least to
  sell one for, what making one costs now, in that order. Gold labels with their values right-aligned, the origins
  indented under "You have"; every money value names one unit ("each", or a label that names one), totals only with
  Shift, in grey wrapped notes; cached per item and Shift state for 10 seconds. The item's AH price is the `Auction`
  line above and is not repeated. Until 1.104 it was "Material cost (n pcs)" (for any item you can make, crafted by
  you or not) or "Cost (n pcs)" with "today's prices" (three meanings under one label: the materials of a craft, the
  AH ladder walked for n units, a vendor's price) and "you paid", and "Sell at least (n pcs, from what you paid)" with
  an 8h and a 24h row that held one lost deposit; looted units counted at their AH price of the moment they came, and
  units on the AH were not yours to it (FRV-392 found all of it on the maintainer's saved data of 2026-12-07: 13 of 36
  pooled items were looted only, each with a "you paid"; 3 of 5 "Material cost" sections were of items he bought or
  looted)
  * **An item you have** (your sellable units in bags and bank, plus your units on the AH: `FM.PoolPosted`), the
    maintainer's 9 Major Healing Potions bought and 2 looted:
    ```
    You have 11
      9 bought                               33s 55c each
      2 looted or gathered                   no cost
    Sell at least (your cost + AH cut)       35s 32c each
    ```
    * **You have N**: what is yours now, with where the units outside your bags and bank are (1.234.5, FRV-1010): "You have 14
      (13 on the AH)", "You have 5 (1 on the AH, 2 in the mail)" (`FM.UnitsOut`, `trade/Units.lua`; this character's auctions,
      at your faction's houses and the neutral ones)
      * **on the AH**: in an auction that runs now, by the last list of your auctions, your posts since and what the AH said
        since. A sold unit is yours no more from the moment the AH says so, not from the moment you read its mail, so it
        leaves this number, the origins' counts and the costs at once. Of a stack the AH's word tells no amount: its sold
        units leave with the next list of your auctions or with their mail
      * **in the mail**: cancelled or expired, not back in your bags yet
      * **sold or in the mail**: the auction ran out while you were away and nothing tells yet which it was; your next look
        into the mailbox does
    * **One row per origin** of your pool (below), in this order: **N bought** (on the AH), **N crafted
      (materials)** (at what their materials cost you at the craft), **N from a vendor**, **N from earlier** (units
      your pool kept before 1.105 without their origin), **N held before Forever Free Market** ("cost not known":
      units the character held when its pool started with no purchase or craft in the logs, an item a vendor sells
      without limit counted from a vendor instead, 1.113, FRV-423),
      **N looted or gathered** ("no cost"). The value is the
      origin's average, "X each". The counts are whole and add up to N: the pool's parts are shares of units, so 9.107
      bought and 1.895 looted show 9 and 2 (each the floor of its share, the units left to the largest remainders).
      One example per origin: "120 bought 4s 20c each" (Heavy Leather), "3 crafted (materials) 91s 96c each"
      (Turtle Scale Gloves), "16 from a vendor 7s 20c each" (Deep Fried Plantains), "13 from earlier 91s 96c each"
      (gloves back from an unsold auction posted before 1.105), "40 held before Forever Free Market cost not known"
      (a new player's leather on his first hover), "12 looted or gathered no cost" (Rugged Leather)
    * **Sell at least**, one row, per unit: the bare floor (the maintainer's decision of 2026-12-07), what a sale must
      bring so that after the AH's 5% cut you have what the unit cost. **Sell at least (your cost + AH cut)** = the
      average cost of the units that cost gold / 0.95 (looted units and those held before Forever Free Market never
      lower it and never count at an AH price);
      **Sell at least (a vendor pays 5s 0c)** = what a vendor pays for one (`FM.VendorPays`) / 0.95; since 1.256
      (FRV-550) **Sell at least (disenchanting gives about 7s 40c)** in its place when one of your characters is an
      enchanter and that is more (Disenchant below); the higher of the two is shown, rounded up, red when the item's AH price (`FM.FreshUnitPrice`, the `Auction` line) is known and
      under it, else white; no row when neither exists (looted units of an item no vendor buys). It holds **no
      deposit** and is the same for an 8h and a 24h listing: how often a listing does not sell, and so what its
      deposit costs a sale, becomes a measured estimate per item (FRV-399); Picks' Expected and the tabs' Min. price
      keep their deposits. The maintainer's cases: 120 Heavy Leather bought at 4s 20c sell at least at 4s 43c (white
      at an AH price of 4s 44c, red at 4s 42c); 12 Rugged Leather looted, a vendor pays 5s: 5s 27c; 16 Deep Fried
      Plantains from a vendor at 7s 20c: 7s 58c, red against the AH's 2s 88c; 8 crafted at 7s 53c and 2 looted, a
      vendor pays 10s: the vendor's 10s 53c, not the cost floor's 7s 93c
    * **Sold in the last 30 days** "9 of 12 (75%)" (1.234.5, FRV-1010; also on the Selling tab's row): 9 = the units this
      character sold on the AH in that time, 12 = those and the units it still has. Every unit counts once, however often it
      was listed, and a sale counts at once, with its mail unread. Units you used, wear or mailed to another character are in
      neither number. No line for an item neither sold nor posted in that time. It took the place of "Your last 6 listings:
      41 of 60 sold (68%)" (1.124, FRV-442), which counted a unit again each time it was listed; the listings are still kept,
      for Picks (`batches` in Data format)
    * **Crafting one now costs (materials)**: the materials of one craft at today's prices, per unit made, when the units
      you have include crafted ones (with Shift for every item with a recipe); for a Cooking recipe with your Legacy
      perk Master Chef, per unit of its average result, with a grey line under it, "With your Legacy perk Master Chef
      (3/5): 1.3 per craft on average" (1.128, FRV-412: Legacy perks below)
    * **A vendor sells it for** "7s 20c each" when a vendor sells the item without limit, unless your units are from
      a vendor: the price for the logged-in character (1.116, FRV-409, FRV-411: Legacy perks below). Under it, with
      your Legacy perk Bartering, "With your Legacy perk Bartering (2/2): 10% off vendor prices"
    * Until the character's pool has started (the first seconds of its first session) every item is one you do not
      have
  * **An item you do not have** (nothing in bags, bank or on the AH): only the rows that apply, each one line:
    **You last bought it at** "4s 89c each" (the newest purchase of this character in the last 30 days,
    `FM.LastBought`), **Sold in the last 30 days** "20 of 20
    (100%)", **A vendor sells it for** "7s 20c each",
    **Crafting one now costs (materials)**. None of them: no section; an item that can never go to the AH
    (`FM.NeverSellable`) has none either
  * **Hold Shift** (1.259, FRV-1021) for the prices to list what you hold at, one line per length of a listing under "Sell at
    least", each with its Confidence, the real chance that a unit sells in that time (both under The Confidence and The price
    rule below): "2h: 1g 11s 95c (55% Conf.)", "8h: 1g 11s 95c (69% Conf.)", "24h: 1g 11s 95c (76% Conf.)". They are for the
    units in your bags and bank (at least 1); what you have on the AH counts as listed beside them
    * "8h: no price with a fair chance": no price above "Sell at least" reaches 15%. "8h: no price that pays": the market
      stands under "Sell at least", or the lost deposits would eat the profit
    * a grey line that ends with ", not worth its deposit": the longer listing brings less than a shorter one
    * ", little data": its buyers are not known yet
    * one grey line under the three, only while the 8h line is under 50% or has no price: what lowers its Confidence the most
      (`FM.ConfidenceReason`): "few buyers: about 4 a day for your 3 units", "sellers answer faster than buyers come: 13
      answers and 4 buyers a day", "above the usual price (55g 46s)", "2 of your listings at this price did not sell in the
      last 3 days", "9 units of others are cheaper", "a profit of 8g 00s a unit seldom lasts: others go under it", "its buyers
      are not known yet"
    * no lines for an item of which neither a price of others nor a usual price is known
    * until 1.257 Shift added grey notes under the rows instead (totals, what the floor is, the deposits, when you bought it)
  * **Today's prices of the materials** (Crafting one now costs): priced the way the marketplace prices them
      (`FM.MaterialUnit`: the vendor or the AH ladder for that many crafts, at least at the material's 8 hour
      average unless 3 times as many are listed for less (`FM.BatchRef`, see Marketplace, Material prices), whichever is cheaper, or both where the AH has
      too few under the vendor's price (FRV-887), an intermediate you
      can make yourself up to 2 levels deep unless buying it costs at most the allowance of the crafting time it
      saves, FRV-69, see Picks), here on the freshest ladders (below);
      the recipe is the learned one of the ForeverArtisan data, else the one your newest craft of it used. No row
      when a material has no price, and never the item's own price
  * **The AH price** (the `Auction` line, the red of Sell at least): the cheapest unit price of others on the
    freshest ladder. Prices come from your last AH search
      of an item (`item.a`, others' auctions only) when it is newer than the latest snapshot, else from the snapshot.
      One scan is no fact: price levels under 75% of the cheapest price of the scan before (deep / feed record or
      search, 5 min to 2 days older) are left out until a later scan shows them too (8-10c for hours, then 2c once =
      2c skipped); when every level is that cheap, the whole market moved and it counts. Tooltip only: the market table keeps cheap units (real buys)
  * **What your units cost: a moving average per item, by origin** (1.62, FRV-88; origins and looted units at no
    cost since 1.105, FRV-395; trade/Pool.lua), for the units you hold of any item. Until 1.61 "you paid" averaged
    your newest purchases until they covered your units, without knowing which were used, sold or vendored since,
    nor which units were looted: 147 Small Lustrous Pearls bought lately at about 2s 30c read 2s 88c, because dearer
    purchases of pearls long gone filled up the 147.
    * **A unit costs the gold that was spent on it** (the decision of FRV-392): looted, skinned, gathered, quest and
      received units cost nothing, they are never "paid" (units another character of yours mails you keep what they
      cost it since 1.108, below). Until 1.104 they entered at their AH price of the moment
      they came, so their Sell at least sat above the AH price by construction and went stale with it (Rugged
      Leather looted at 15s 38c read "you paid 15s 38c"). Why not their AH price: the floor it gives is always above
      the AH price, the AH price is already the `Auction` line, and the choice "sell the raw material or craft with
      it" is made before the craft by Picks at today's prices
    * **A pool per item and character**: the units in your bags and bank, what they cost together and where they
      came from (bought, crafted, from a vendor, looted, held before the pool started, from earlier). No stack is
      followed, so splitting and merging
      stacks changes nothing.
    * **Units come in**: new average = (held x old average + new units x their cost) / all units.
      * An AH purchase at its price. The price is recorded at the purchase (a won auction's when its mail is read; what
        the mail of a commodity purchase says when the AH took less than the quote, 1.245.13, FRV-914),
        but the units enter the pool when they reach your bags, not at the purchase: units you use or sell before
        you collect the mail were not the bought ones. 20 in the bags at 4s, 20 bought at 2s and left in the mail,
        the bags' 20 used in a craft, the mail collected: 20 at 2s (counting at the purchase would say 3s). They
        come out of the mailbox, and since 1.108 (FRV-397) your mailbox reading tells how many of them can have
        arrived: the units of the purchases made before (or in the second of) the last reading that showed all your
        mail, less the units of the item that reading still holds. A rise of your bags takes waiting purchases only up to that number,
        wherever it is seen (at the mailbox, later away from it, or as the first look after a `/reload`), so 20
        looted while 20 bought ones still wait in the mail are looted units. Units that arrived and left again
        between two looks (taken out of the mail and used in a craft or posted at once) no longer wait: once a
        reading a minute newer than their purchase no longer holds them, or a reading no longer holds them after
        an earlier one of the session held all of them (collected within a minute of buying), they enter at their
        price and leave again, so their purchase ends and the average moves as it would have. Until 1.107 such units waited up to
        a month and priced the next purchase of the item (120 Heavy Leather bought at 4s 20c read "you paid 4s
        16c", 11 of them booked at the price of a purchase the day before). Without a complete reading (more mail
        on the server than the inbox shows, or no reading since 1.108) the rule before stays: only a rise of your
        bags while the mailbox was open (or within 2 seconds of its closing) takes waiting purchases (a bag change
        at the mailbox that moved no unit, an item put into another slot, does not count), and the first look of
        a session takes them wherever they arrived. Purchases stay bought: those of the last week apart, older
        ones (and the oldest of more than 6) merged into one bought part (until 1.104 they became "older")
      * Crafted units at their materials' basis from the craft log (below), which since 1.67 (FRV-225) is the sum
        of the materials' pool averages at the craft.
      * Units back from an auction that did not sell, at what they left with and with their origins (out of the
        mailbox, like purchases): the out book keeps the share of every origin of the posted units, a sale's mail
        takes its share of each, and the ones that come back return as bought, crafted or looted units (until 1.104
        they came back as "older", and a line of the out book saved then still reads as units from earlier).
        Units count as posted when they leave your bags within a minute of the look that found their post (1.66,
        FRV-232): a post is logged at the click on Post, its units leave when the server answers, and a look in
        between (two posts about 2 seconds apart, one post of several auctions made over more than 2 seconds) used
        to use the post up before its units had left, so they left as plain units and came back from an unsold
        auction as looted ones. Units that leave later than that minute without a post (used, vendored, mailed) are
        not taken for posted ones.
      * Units another character of yours mailed you (1.108, FRV-398), at what they cost that character and with
        their origins: crafted stays crafted, bought stays bought, looted stays looted at no cost. When the server
        confirms a mail to another character of yours, the units it carries leave the sender's pool with their
        share of every origin and wait in the receiver's (created when it has none yet); they arrive by the same
        rule as purchases, after them and after the units back from the AH, and a mail taken out in parts arrives
        in parts. So 8 leggings crafted at 1g 23s 30c and mailed to your other character read 1g 23s 30c there,
        also once posted, and no longer the AH price of the moment they arrived. Not covered (they arrive like the
        units of the next line): a trade, cash on delivery mail, the account bank, mail from a character of another
        account, and a mail that comes back to its sender.
      * Units from a vendor at the price you paid, and only those (1.140.2, FRV-492): the purchases the vendor log
        recorded (Vendors below, `R.vendor`: the units that reached your bags after a click on a merchant's offer
        for gold, at its price), written since the pool's last look; a rise takes them right after crafted units.
        The gold that left you is never taken for the price: it also pays repairs and AH purchases. Until 1.140 any
        rise while a merchant window was open (or closed less than 2 seconds before) counted as bought there, at
        what that merchant's list asked for the item (limited stock too), else at any vendor price ForeverFreeMarket
        knew: a Black Lotus out of a weekly quest's package, opened at the quest's NPC (a merchant), read "1 from a
        vendor, 50g each". An item bought for more than gold, or bought back after more than half a minute, has no
        purchase line and counts like the units of the next line.
      * Anything else (looted, skinned, gathered, a quest's reward, a container opened, traded, mailed by someone
        else, also at an open merchant): looted, at no cost. Every unit enters: until 1.104 these units entered at
        the AH price of that moment, and an item without any price stayed out of the pool ("you paid (3 of 5)").
        Until 1.140 an item a vendor sells without limit entered here at the vendor's price (from a vendor); since
        every purchase from a vendor is recorded (1.134), a unit no purchase covers was not bought there: 17 Roasted
        Quail, a common drop, read "from a vendor, 7s 58c each"
    * **Units go out** (used in a craft, sold, vendored, destroyed, mailed, posted): the count falls, the average
      stays, every origin gives its share (a unit used of 9 bought and 2 looted leaves 8.18 bought and 1.82 looted).
      Units mailed to another character of yours take their share to it (above).
    * **The pool is set against what you really hold** 2 seconds after your bags or bank last changed (not in
      combat, not in the first 10 seconds after a login): a rise is explained in the order above, a fall takes units
      out. Units that left and are back within half a minute are the same units and come back at what they left
      with, origins included (an item put into a mail and taken back, sold to a vendor and bought back, a bag read
      too early).
    * **The start**: once per character, from the data of that moment: the units you hold at the craft log's
      estimate (`FM.HeldLots`: your purchases and crafts less what your crafts used of them): purchases enter as
      bought, crafts as crafted, the rest by the rule for units nobody recorded: an item a vendor sells without
      limit from a vendor at the vendor's price (no log tells where units held before the pool came from: this
      guess stays at the start, FRV-492), everything else held before the pool started
      at no cost (1.113, FRV-423: they count as looted units in every number, but a new player's logs are empty, so
      most of his inventory, also what he bought on the AH last week, read "looted or gathered" until then; pools
      that started before keep their start as looted units, nothing is rewritten); the purchases made after your
      last look into the mailbox wait for their units.
    * **Readers**: `FM.PoolOf` (the units, their cost, the units that cost gold and their copper), `FM.PaidBasis`
      (Picks' basis for the units you hold: the units of n that cost gold, their copper and those at no cost, looted
      or held before the pool started; the Sell
      and Auctions tabs' Profit) and the cost section read the same pool, so the item tooltip, Picks and the tabs
      agree.
    * **An AH mail names gear by its variant** (1.225, FRV-929, `FM.MailKey` in core/Store.lua): "Wild Leather Helmet of
      the Owl", while the saved names (`names`) hold one name per item ID, without a suffix. Such a mail is its item's:
      an item's own name comes first (an item really named so is never taken for a variant of another), else the longest
      saved name that the mail's name goes on from after a space, only of a weapon or armor ("Runecloth Bag", not saved
      yet, is no Runecloth). Every reader of the mails goes by it: this pool, the Profit tab (lots, sales, expired
      deposits), the auctions you hold, the item history and the posts' real deposits. Until 1.224 a variant's mail matched
      no item: its sale left the units in the out book for good, its won auction entered as a looted unit at no cost, its
      sale had no cost and the item history did not show it. What entered at no cost then stays so: a pool cannot be
      replayed.
    * **The repair of 1.105** (once per realm bucket, `poolRepair` = 1): every looted part of the saved pools of
      every character costs nothing, the pool's cost falls by it. Nothing else is rewritten: parts from earlier, the
      out book and crafted parts stay (a crafted part made before keeps a material cost that may hold looted
      materials at the AH price of then; a pool cannot be replayed).
    * **The repair of 1.140.2** (once per realm bucket, `poolRepair` = 2, FRV-492): the units "from a vendor" that
      no recorded purchase explains become looted units at no cost, in the pools and the out book of every
      character. A vendor part counts only when its newest unit came after the vendor log's first line (purchases
      are recorded from 1.134 on); its units are covered first by the character's own recorded purchases of the
      item, then, since units mailed between your characters keep their origin, by what your other characters'
      purchases of it leave. Covered units stay from a vendor at the part's price, the rest keep nothing of its
      cost. Parts from before the log, and the start's, stay as they were. In the maintainer's data of 2026-12-11: Elfiehu's 17 Roasted Quail and Shapri's Refreshing
      Spring Water (the Black Lotus had been posted and sold by then).
    * **The repair of 1.225** (once per realm bucket, `poolRepair` = 3, FRV-929): units in the out book that can no longer
      be on the AH go, with their share of every origin: the sold variants above, and units taken from the mail while the
      item was crafted (below, FRV-905). An auction sends its last mail at its end at the latest, a sale's up to 2 hours
      later. So of an item whose auctions had all sent theirs before your last complete look into the mailbox, a line keeps
      only what the mailbox held then. Every other line stays, and so does a character's whole out book without such a look
      (or when its bags were not looked at after it): a sale mail alone does not tell whether its unit was ever in the out
      book. A line that stays goes 30 days after the item's last post. The pools stay as they are. On the maintainer's data
      of 2026-12-22: 28 of 54 lines.
    * Per character, like the purchases; what your other characters hold is not in it.
  * **The purchase log**: every AH purchase, the sniper's too, at what it really cost (per character; `R.buys`
      "t,key,qty,total,char", kept a year, a line before 1.15.5 without a character is read as its writer's, see
      Lines without a character under Profit; kept on
      `COMMODITY_PURCHASE_SUCCEEDED`, each purchase with its own price since 1.36.3, FRV-102: the sniper logs its own
      with the quote it confirmed (`FM.LogPurchase`); any other AH window through `StartCommoditiesPurchase` and
      `ConfirmCommoditiesPurchase` hooked, the quote after a start pricing only a confirm of that item and units, also
      one that comes before the quote). Until 1.36.2 a confirm took the latest quote seen, and the sniper confirms
      inside its own handler of the quote, before the log saw it: its purchases were logged with the quote before (a
      rejected dearer one, another item's) or not at all; `FM.RepairBuys` mends the saved log once (Data format,
      `buys`), and 1.40.6 (FRV-113) removes the purchases that repair left in it twice.
      The AH can take less than the quote: it fills a purchase with the cheapest units it has when the confirm arrives,
      so units listed cheaper in between count. Only the won mail says so. Since 1.245.13 (FRV-914,
      `trade/PurchaseMail.lua`) reading that mail sets the line, and the units still on their way into your pool, to
      what the AH took, and with them your average cost, Sell at least and Bought on Profit. The rule is under Data
      format, `buys`.
  * **Craft log** (`trade/Crafts.lua`, `R.crafts`): every craft you make with any profession, from the profession
    window's Create / Create All (`C_TradeSkillUI.CraftRecipe` hooked, so also crafts another AddOn starts through
    it), and since 1.160 (FRV-544) the use of the Salt Shaker, a batch of one from the start of its cast. The recipe's
    schematic (`C_TradeSkillUI.GetRecipeSchematic`; ForeverArtisan's recipe of that spell when the schematic has no
    item product) gives the product and the materials per craft; their counts (bags and every
    bank) are taken before the first cast. Since 1.143 (FRV-507) what the batch did is counted step by step: units
    made = the sum of the product's rises between two looks (after every bag update), crafts done = your own
    successful casts of the recipe (while none with a readable spell ID came, the fewest of a material's falls / its
    units per craft), and a batch that ends writes at least its crafts x the recipe's least units per craft (a unit
    still on its way when the next craft closed it), so Create All batches, multi-unit recipes and random amounts
    count as they came out, and units posted, mailed or sold or materials bought while it runs are no part of it.
    Nor are units of the product taken out of the mail (1.225, FRV-905): a rise while the mailbox is open, or within 2
    seconds of its closing, counts only as far as the crafts done need it at the recipe's least units per craft, so a
    craft that finishes there has its unit; an extra unit of Master Chef that comes right then is not told from mail.
    Until 1.224 they counted as made: 2 cancelled Gloves of the Greatfather collected while a third was crafted
    (2026-12-20) made a line of 3 units from 1 craft, each at a third of its materials, and the next 2 gloves came in at
    that third too. Such lines stay as written, but the pool takes no more units from one than its crafts can make (the
    schematic's `quantityMax`; not known for Cooking, where Master Chef adds units, and a profession no recipe list tells).
    Until 1.142 units made = the product's count now - before: 7 Turtle Scale Bracers posted while a batch of 3 cast
    (2026-12-07) left that batch without a line (FRV-490). The Profit tab's recipe of an item from the log leaves
    out a short line (fewer units than crafts) when the item has another line. One line per batch, written again as it goes; a
    batch ends once its crafts are done and nothing changed for 3 s, after 30 s without a change (plus the recipe's
    cast time) while no profession cast is running (`UnitCastingInfo("player")`'s `isTradeskill`), or with the next
    craft. A craft casts long on Forever (Dusky Boots 45 s): until 1.38.5 a batch ended after 30 s, before such a
    craft took its reagents, so the higher leatherworking recipes (Comfortable Leather Hat, Turtle Scale Bracers,
    Tough Scorpid Breastplate, Dusky Boots, Shadowskin Gloves) never got a line (FRV-107). **A material's basis at the craft is your pool's average of that moment** (1.67, FRV-225): the moving
    average of the units you hold (FRV-88, above), units x average for the units the pool holds, so what a material
    cost you and what a craft books for the same units are one number, and the product's cost (it enters its own
    pool at the line's copper) is the sum of its materials' averages at the craft: a craft right after buying 20
    leather at 2s on top of 20 held at 4s books its leather at 3s a unit (the lots below said the oldest units, 4s).
    Looted, skinned or gathered materials cost nothing (1.105, FRV-395): the pool holds them at 0, so 5 units used of
    a pool of 6 bought at 1s and 4 looted book 3s, and no material is without a price any more. The pool is set
    against your bags right before the craft, so units collected a moment ago count. Units of a material the pool
    does not hold (they lie where the pool does not look, the reagent or account bank) keep the rule for units nobody
    recorded: the vendor price when a vendor sells it without limit, else no cost (until 1.104 its AH price at the
    craft, and with neither the basis was unknown). The line keeps its format. The Profit tab is not touched: its
    lots (`trade/Basis.lua`, the oldest units first per sale) are a model of their own, which replays which materials
    a craft used, never reads the line's copper and has always counted looted units at nothing. Until 1.66, and still
    while the pool has not started (the first seconds after a login), the lots of the logs:
    the units you hold are taken to be your newest acquisitions (older ones
    already left your bags) and a craft uses the oldest first: your purchases (`R.buys`, at what you paid) and your
    own crafts of it (`R.crafts`, at their recorded basis, so an intermediate like Cured Thick Hide passes its basis
    on), less what your earlier crafts used of them (replayed in time order by the same rule, with the units you held
    before each of them), cover your units newest first; what they leave (skinned, looted, gathered, fished, from the mail or older
    than the logs) counts as the oldest, at the vendor price when a vendor sells it without limit (thread, salt,
    vials), else at no cost (until 1.104 at its AH price at the craft, and a material with no price at all left the
    basis unknown; `/ffm item` still names such a material of an old line, "no price: Salt"). Lines written before the purchase log was mended (2026-11-22, FRV-102) are worked out
    again once from the mended log where its purchases cover every unit the craft used (1.40.6, FRV-112; Data format,
    `crafts`). `/ffm item <item>` adds a line with what you hold of it (bags, bank and how the bank was
    counted, 1.35) and one with your crafts of it (how many, the newest and its
    materials' basis per unit)
  * **Deposit** (the Shift note; `FM.Deposit`, also Picks' Expected and the tabs' deposits), the rule since 1.58 (FRV-216, from the real deposits of the maintainer's
    sale mails): a share of the vendor sell price, 5% for 2h (1.216, FRV-827; a quarter of the 8h one until then), 20% for
    8h and 60% for 24h. A commodity pays for the whole post,
    max(1c, share x price x units) (one Mageweave Cloth, vendor price 2s 50c: 50c for 8h). A post made before
    2026-11-18 06:11 CET paid at least 1s, and its estimate keeps that 1s (1.76.0, FRV-242: the AH stopped taking it
    between a post of 2026-11-17 22:29 CET and one of 11-18 06:11 CET; Medium Leather, vendor price 50c, paid 1s up to
    10 units for 8h then); an item that does not stack goes up one auction per unit, and each pays its share rounded
    down, at least 1c and without the 1s floor (a Light Leather Reagent Bag of 1s: 20c; until 1.57 the estimate was 1s
    per such auction). `C_AuctionHouse.CalculateCommodityDeposit` gives the rate of the stackable items in your bags
    whenever the AH opens (once a week, `R.deposits[key][1|2|3] = { rate, floor }`, 1 = 2h since 1.216: the answer per unit and the answer
    for one unit, which no post of the item pays less than; the calculator never added the 1s, it answers 50c for one
    Mageweave Cloth, and until 1.75 the estimate raised that to 1s). The vendor price and the stack size come
    from the client, which only answers for items it has loaded: both are kept once known (`R.facts[key]` =
    `"sell:stack"`), so a deposit is the same whatever the client has loaded (Profit tab, The numbers stand still)
  * **Also on** (1.93, FRV-11, `FM.OtherCharsStock` / `FM.AlsoOnText` in scan/Characters.lua): one row after the
    cost section, "Also on: Bankalt 40, Miner 12": your other characters of this realm and faction that hold the item,
    the three that hold the most, each name in its class color with its units (bags, bank and mailbox as last read on
    them, plus the mail your characters sent it since its last look into its mailbox), then "+2 more"; a reading of
    7 days or more adds its age in grey ("3w"). The cost section's own numbers stay the logged-in character's, and an
    item only another character holds gets the row alone (a blank line before it). The market table's row tooltips
    have the same row under "You have" (not on Picks, whose steps name the characters). Off with "Count my other
    characters" (Settings > Marketplace > Characters)
  * **Disenchant** (1.256, FRV-550, `trade/Disenchant.lua`): "Disenchant: about 7s 40c (estimate)" on green, blue and epic
    weapons and armor, soulbound ones and quest rewards included (every tooltip of `GameTooltip` and of clicked links:
    bags, the quest log, the quest giver, the loot window, a merchant), after the cost section and "Also on"
    * **When:** while one of your characters is an enchanter (the logged-in one by its own skill, the others of this realm
      and faction by the skill ForeverArtisan last saw, only with "Count my other characters"; any skill, the client's
      table asks for none), or always with "Show disenchant value" (`disenchantTooltip`, Settings > Tooltips, off)
    * **Which gear:** the client's own table `ItemDisenchantLoot`, bands of item level per class and quality: green and
      blue from 5, epic from 40. No line on anything else, nor on a piece the client flags as one that cannot be
      disenchanted (`ItemSparse`: the enchanters' own wands, PvP rank gear and the like)
    * **The value:** the average of the band's materials (chance x average count), each at what it sells for as Farm
      values loot: the lower of its listing and its usual price after the 5% cut, a vendor's price when that is more, the
      usual price alone while none is listed. The chances and counts are Classic's published table: the client does not
      hold them and nobody has measured them on Forever, hence "estimate". A material without any price: "no price for
      Lesser Magic Essence" in place of a number
    * **Green** when it is more than what else the piece brings: what a vendor pays, and for a piece that is not bound
      also its AH price after the cut. A bound piece only its holder can disenchant: on a character who is no enchanter it
      reads "(estimate, this character cannot)" and is never green
    * **Shift held** lists the materials, the likeliest first: "Lesser Magic Essence 1-2 (75%), Strange Dust 1-2 (20%)"
    * **The least an unsold piece is worth:** where a vendor's price counted until 1.255 and you have an enchanter, the
      higher of the two counts and the tooltip names it: Sell at least (above; the note on Picks says "what
      disenchanting gives, an estimate") and what a craft of Level up brings that does not go to the AH ("disenchant"
      in Comes back). Expected is not among them: it counts no vendor's price for a unit that does not sell, only its
      lost deposit. Without an enchanter no number changes, also with the setting on. Nothing is bought to disenchant it
  * **What this seed is worth** (1.147, FRV-528, `FM.SeedLines` / `FM.SeedWorth` in trade/Seeds.lua; the rule's
    insides were decided in FRV-517): on the four herb seeds (Commonplace, Uncommon, Unusual and Scarce Herb Seeds), a
    section after a blank line at the end of the tooltip, each line "label: text" indented, a loss in red:
    * **Sell**: what selling one brings, the higher of others' cheapest on the AH less 1c after the AH's 5% cut (the
      same freshest ladder as the `Auction` line) and what a vendor pays
    * **Plant**: what one plant gives, the herbs at their Sell: until you planted one, a guess, one herb of the
      tier's band (the herbs the guides name for it: Commonplace Peacebloom, Silverleaf, Earthroot; Uncommon Mageroyal
      to Kingsblood; Unusual Liferoot, Fadeleaf, Khadgar's Whisker, Wintersbite; Scarce Goldthorn to Icecap; each herb
      counted equally, the ones without a price left out), "(a guess: no plant of yours yet)"; then your own plants of
      the tier in the seed log (below) weigh in, the guess counting like 5 plants: (5 x guess + the value of your
      plants' herbs) / (5 + your plants), "(your n plants, m gave nothing)", a plant that gave nothing counting as
      nothing. That is in a Greenhouse someone placed; **With your own Greenhouse (price)** less a Greenhouse's
      price on the AH, "gains" or "loses" (red), only while the AH has one
    * **Combine 2** (not on Scarce seeds: the server bars them): one cast of a Seed Hybridizer on two seeds. From 10
      logged casts of the tier the average value of what came out (each seed at its Sell, Ruined Herb Seeds at the
      vendor's 1c) less two seeds' Sell, "your n casts: gains/loses x a cast", "(few results)" under 30 casts; with
      fewer the break-even, which needs no odds: "pays when more than p% of casts give <next seed>" (2 x Sell / the
      next tier's Sell), or "cannot pay at today's prices" when that is 100% or more
    * **Best**: the highest of Sell, Plant in a placed Greenhouse and half of what a measured combine gives (a seed's
      share of one cast), the first of a tie in that order: "sell it", "plant it in a Greenhouse someone placed" or
      "combine two in a Seed Hybridizer", with ", else <the next best>" when the best is not selling. An unmeasured
      combine is never Best. Your results count from the newest 200 of each kind and tier within 90 days. Cached per
      seed for 10 seconds and read again when the data changes. Not yet verified in game
* Auctionator's price database (`scan/Auctionator.lua`, setting "Feed Auctionator from Forever Free Market", "Keep
  Auctionator's prices fed from our data" until 1.75):
  every refresh of our data writes the lowest unit price and the quantity per item ID into it the way
  Auctionator's own full scan does — deep scans, Battle.net feed imports (1.16) and full item searches (1.16;
  a search the AH did not finish may not hold the cheapest unit, so it is skipped rather than guessed).
  Auctionator's own scans are left alone, it already stored them itself. This is what keeps its `Auction` tooltip line, selling tab and price history in
  step with ours instead of showing a price from the last in-game deep scan. On by default; the setting's tooltip says
  so and how to stop it, untick it or `/ffm auctionator off` (1.123, FRV-434), and without Auctionator it is greyed
  (FRV-432)
* 1.32 (FRV-85, FRV-87) removed what only served a price analysis outside the game (a tooltip line and row notes
  written into the AddOn's `data/` folder, the reload offer after the AH closed, `/ffm save`, the bag counts of the
  items with full depth `inv`) and the chat alerts for undercuts and buy prices (`/ffm popup`, `/ffm alerts`); their saved keys go at
  load
* `/ffm` or the key `U` opens the marketplace (`/ffm help` for commands and the help page, below; `/ffm held` prints what the Profit tab's "Held from the AH" is made of; `/ffm scanlog [n]` the last deep scan attempts, below; `/ffm perf` how long computing took, "What a pass computes" below; `/ffm debug layout` the texts outside a window; `/ffm debug market` whether the Market Data is used, below), settings under Options → AddOns → Jim's Forever AddOns → Free Market
* No loading line of its own since 1.50 (FRV-176): the shared `[JFA] Jim's Forever AddOns: ...` line of all of Jim's
  Forever AddOns names it, and right under it, at every login and `/reload`, its key line from your current key
  bindings, in its own chat style: "[FFM] Forever Free Market: press U to open the marketplace, Y to open the sniper
  window" (a binding without a
  key: "type /ffm ...", "/ffm snipe"; while the client has not loaded the bindings yet at the login, the same line
  comes a moment later, still after the `[JFA]` line; at a new player's first login after the default keys were
  given, FRV-908). "Chat line at login with the keys" off (Settings > General >
  Chat, `chatLogin`, 1.173, FRV-595): no such line; a key given or taken from another action still says so
* Key bindings (`Bindings.xml`, Options → Keybindings → Jim's Forever AddOns): "Forever Free Market: toggle
  marketplace window" and "toggle sniper window", and four without a default key for the item under the mouse (1.198,
  FRV-713, see The clicks on an item anywhere). The marketplace gets `U` (1.34, FRV-94) and the sniper window `Y`
  (1.50, FRV-1: `Z` until 1.49, a choice on a QWERTZ keyboard; `Y` on every layout, the client cannot tell the
  layout), both also over another action (1.119, FRV-414; from 1.50 to 1.118 `Y` only while it did nothing else),
  once per binding set (account, or a character with its own bindings). One chat line per key given: a free key "The
  marketplace opens with the key U now.", a taken one "The marketplace key U has overwritten <the action's name>,
  which is now unbound." (or "..., which keeps its key <its other key>." when that action has another one), each
  with "Change it in Options -> Keybindings -> Jim's Forever AddOns."; after that a rebind or a cleared key stays as the player set it
  (`settings.keyGiven`, `settings.snipeKeyGiven`: a set that got `Z` keeps it, a set that had `Y` taken by another
  action from 1.50 to 1.118 keeps that), and a binding that already has a key is left alone
* `/ffm snipe`, the key `Y` or "FFM: snipe" at the AH opens and closes the sniper (below)
* AH title bar buttons, right to left (ui/AHButton.lua): "FFM: snipe", "FFM: scan" (1.30, FRV-84, back where it was
  until 1.7: a click starts the same deep scan as the automatic one, `FM.StartDeepScan(true)`; disabled while a
  scan waits for a free AH (1.41), waits for the server, reads or saves, while Auctionator runs its own full scan,
  until the retry of a request without an answer and until the server's 15 minutes are over, and its tooltip says
  why, from `FM.DeepScanRefusal`, which `/ffm scan` prints too; it also shows the age of the latest snapshot and what
  made it: a deep scan, Auctionator's full scan, another AddOn's full scan or the Battle.net feed), "FFM: table". Since
  1.173 (FRV-596) a part that is off has no button, and "Show the FFM: buttons on the Auction House window" off
  (Settings > General > At the Auction House, `ahButtons`) hides all three; the others move up, no gap stays
  (`FM.AHButtonShown`). On Buying, Selling and Cancelling the window's title is centered between the portrait and the
  leftmost button that shows (1.231, FRV-1145, `FM.AHTitlePlace`; in the window's middle until then, its end behind
  "FFM: table"); on Blizzard's own tabs and Auctionator's it stays where Blizzard has it
* What happens by itself when the AH opens (Settings > General > At the Auction House; 1.173, FRV-596): the deep scan
  (below), the Undercut scan (Auctions, below) and, off by default, "Open the marketplace when the AH opens"
  (`openWithAH`): once per visit, on the tab used last, so closed during the visit it stays closed until the next one;
  an open one stays as it is. Under it "Close it with the AH" (`closeWithAH`, off) closes only a window that setting
  opened: one you opened, or closed and opened again yourself, stays
* Your characters (1.23, scan/Characters.lua): `/ffm chars` lists the characters of this realm and faction (name in
  its class color with the surname, gold as last recorded, last seen, how old their saved bags, bank and mailbox
  are); `/ffm forget <name>` (since 1.171 also "Forget <name>..." in the character dropdowns, and by itself, below) removes a deleted, renamed or moved character: its entry, saved bags, bank, mailbox,
  auction list, inventory reading, last gold, its own settings and scope (FRV-228, FRV-254), its reactions to merchants
  and its Legacy perk ranks (1.116), its reputation standings (1.142), its recipe cooldowns (1.145), its dungeon runs (1.197), when it placed its crafting stations (1.203), its first held reading and held log, its last mailbox visit, its set and frozen
  picks, its saved plan (1.171) and its sniper budget (1.137, FRV-435), so it counts nowhere any more (its posts, invoices, events,
  purchases and Profit readings, the worth, expected and mailed history of the Profit tab, stay; the logged-in
  character is refused). Each character's bags are saved at
  logout and a few minutes after bag changes (`bags[char]`); a read at login (before the bags have loaded, read
  afresh) or at logout (the containers may be gone) that finds no item is not saved and keeps the last reading,
  `/ffm chars` then adds "(bags read empty at logout 2h ago, not saved)" (1.31, FRV-73: an empty `"t|"` was seen
  after a logout; an empty set read during play is saved), the account bank once for the realm bucket while the
  bank is open and Blizzard lets you view it, when it opens and after every item move (`accountBank`;
  `C_Bank.CanViewBank`, not yet verified in game; never read as the bank closes).
  `FM.StockElsewhere(key)` reads what your other characters hold place by place (bags, bank, mailbox, account bank,
  with the age of each reading); `FM.Owned` stays the logged-in character, live. What the tooltips and Picks show
  (1.93, FRV-11) comes from `FM.OtherCharsStock(key)`: the same readings by character, the most first, plus the mail
  sent to a character since its last look into its mailbox (`sent`), never the account bank, with `free` = the units
  that can go to the AH (soulbound ones and an item `FM.NeverSellable` names never); it reads every character's
  readings once into an index by item, made again only when one of them changes, and is empty while "Count my other
  characters" (`stockOtherChars`, default on, under the Settings scope) is off. The Profit tab's "All characters"
  (1.24, FRV-37) reads the same saved records for its readings (scan/Worth.lua)
* A character that is gone (1.171, FRV-631, scan/Characters.lua): a deleted, renamed or moved character stays in the saved
  data until it is forgotten, and until then its recipes, stock and name count in the dropdowns, the picks, "Also on" and
  "take from". Three ways forget it, all through `FM.ForgetCharacter`: at once it is in no dropdown, its recipes and units
  count nowhere, a dropdown that showed it is back on its default and Picks makes a new plan; its logs and its share of
  Profit's "All characters" stay, and it comes back by itself when you log in with it.
  * **By hand:** under the characters of the dropdown of Picks, Craft and Learn and of the Profit tab's, "Forget
    <name>..." for each but the logged-in one (`FM.ForgetMenu`): a submenu says what goes and what stays, and its "Yes,
    forget <name>" does it. `/ffm forget <name>` does the same.
  * **By itself, from the client's own list of your characters** (`C_AutoComplete.GetAutoCompleteResults` with the flag
    `AccountCharacter`, what the mail frame completes a recipient from; `FM.ListedCharacter`): 30 and 90 seconds after the
    login it is asked for each of your other characters. One is forgotten when both looks lack it while the list has
    another of yours, and the list either had it in an earlier session (`charInfo[key].listed`) or has every other one
    (two at least). No list, an empty or a short one forgets nobody, and neither does any age: an alt waits for months.
    The chat says so once: "Forgot Alt Family (no longer one of your characters: deleted, renamed or moved): ...". `/ffm chars`
    adds "(not in the game's list of your characters)" to one the list lacks now. Not yet verified in game: where the
    client lists none of your characters nothing happens by itself.
  * **By itself, from a refused mail:** a mail to the full name of one of your characters (alone, or with this realm's
    name) that the server answers with "Cannot find mail recipient." (`ERR_MAIL_TARGET_NOT_FOUND`) within 15 seconds. A
    first name alone, another realm's name or another error forgets nobody.
* Mail between your characters (1.24, FRV-37, scan/Characters.lua): the items of a mail you send to another
  character of yours are logged (`sent[receiver]`) once the server confirms the mail, and count as on their way
  to it until its mailbox shows all its mail (an inbox with more mail than it shows keeps them counted; a mail
  older than 30 days is gone). The receiver is matched by its key or full name, any case, with or without the
  realm. `SendMail` is hooked with `hooksecurefunc`, the attachments are read with `GetSendMailItem` right after
  the call (not yet verified in game: if the client clears them earlier, nothing is logged and the items count
  again when the receiver sees them in its mailbox). Since 1.108 (FRV-398) what the items cost goes with them into
  the receiver's item cost pool (What your units cost, above), unless the mail is cash on delivery (`GetSendMailCOD`,
  read right after the call like the attachments)
* The character key (1.23, `FM.PlayerName`): your records are keyed by the first name, as before; a second
  character with the same first name on this realm and faction gets its full name ("First Surname") as its key,
  in its records and in new log lines. Each key remembers its character's GUID (`charInfo[key]`), so existing keys
  never move; a key from before 1.23 goes to the first of its characters that logs in. ForeverArtisan's data is
  still found by the first name, and the mail a character logged under its first name before its key began counts
  as seen under its new key (it is not logged twice; `charInfo[key].since`); what the character that keeps the
  first name logs later stays its own
* A character deleted and created again under the same name (1.70.9, FRV-236): it has a new GUID (seen in game).
  Where the deleted character's key was its first name (the usual case), the key rule above finds that first
  name taken by another GUID and gives the new character its full name as a key of its own. Up to 1.70.5 the
  deleted character's key stayed next to it, and the name was listed twice (`/ffm chars`, the Profit tab's
  dropdown), each entry with its own result. A full name belongs to one character of a realm at a time, so at
  login, once the logged-in character's own key is known, of the keys with one full name under different GUIDs
  only the logged-in character's own stays, else the one seen last; the others are forgotten as `/ffm forget`
  does it (their entry, readings and settings; no log line is touched). Each forgotten key says so once in the
  chat (1.71, FRV-241) with the full name it had: "[FFM] Forgot Tester (an earlier
  character named Tester Surname, deleted or renamed since: its saved bags, bank, mailbox, auctions, gold and
  settings; its logs stay)"; the key is gone, so no later login says it again, and a login with nothing to forget
  says nothing. What follows is what follows a
  `/ffm forget`, here without being asked for: in the Profit tab the forgotten key's posts, mails and purchases
  count in "All characters" only. Its auction list goes with it, and a character without a list counts as
  never looked at, so for a while the deleted character's posts read on the cautious side: they count as your
  listings until their time runs out (`FM.OwnListings`, up to 24 hours: "Exclude already listed items", a
  pick's room), the deep scan matches others' auctions against all its posts of the last 48 hours
  (`FM.BuildOwnPool`), and its ended commodity posts of the 72 hour record are open with what is known to have
  sold, not sold out (`trade/Listings.lua`: fewer proven sales for Picks). A key that was forgotten is free
  again, as after `/ffm forget`: the key rule gives it to the next character it fits (for example the deleted
  one's first name to another character of that first name, or to the same name made again once more), and
  that key's old log lines and Profit readings then read as the new character's, its posts of the last days as
  its running auctions until its first look at the AH (FRV-237). Where no such key is given out again, the
  made-again character starts with its own records, settings and Profit history.
  Where the deleted character's key was already its full name (another character of yours holds the first
  name), nothing of this applies: the key rule, unchanged since 1.23, pins that existing key to the new GUID,
  so the name was never listed twice and nothing is forgotten, and the new character goes on under the key with
  everything the deleted one left there (its log lines, settings and Profit readings, and its last bank,
  mailbox, auction list and pool until each is read again; FRV-237).
  A character renamed away from a name that another of yours then takes is forgotten the same way until it
  logs in again, under a new key. Without a surname nothing tells two characters of one name apart: they share
  their key as before

## Legacy perks (1.116, FRV-410, FRV-411: trade/Legacy.lua)

The Legacy system's Professions tree has four perks that change what ForeverFreeMarket computes (Working Overtime since
1.153), and its Progression tree (1189) a fifth, Diplomat (1.142); it reads their ranks by itself, there is no setting:

* **Bartering** (2 ranks, 5% off vendor prices each) is counted in every vendor price (1.116, FRV-411): the price
  another character saw is divided by its discount then and multiplied by yours now, `price = seen / (1 - 0.05 x
  their rank at the visit) x (1 - 0.05 x your rank now)`, so a price seen by a character with Bartering 2/2 is right
  for one without it and the other way round. The visitor is the character the visit names: Trade Contacts' `seenBy`
  (any of your characters), or the reader of ForeverFreeMarket's own merchant line; a visit older than the first rank
  ForeverFreeMarket read for that character counts at that first rank (a character that had the perk before 1.116 keeps
  its saved prices as they are). A visitor whose rank is not known (ForeverFreeMarket's own merchant lines saved before
  1.116, which name no reader, a character that never logged in with 1.116 or was forgotten with `/ffm forget`)
  leaves that factor out on both sides: the price stays what was seen, which is under what you pay when that
  visitor had a discount you lack. A merchant line's time is its minute: a rank learned in the same minute counts as
  learned before the visit. It multiplies with the reputation discount above.
  Where a vendor price shows, one line says so: the item tooltip under "A vendor sells it for", a Vendor flip's
  row tooltip, a craft's materials from a vendor and Learn's recipe from a vendor, "With your Legacy perk Bartering
  (2/2): 10% off vendor prices", once per tooltip; where another character's visit changed the price, a grey line
  names it too, but not on the item tooltip ("seen by Bankalt at Honored: 10% more for you"; on a craft's materials with the material's name
  first, once). Trainer prices and the open merchant's own prices are not converted. A Picks step that buys at a
  vendor at a price your Bartering lowered names the discount (1.135, FRV-477): the grey note of a craft's material in the
  tooltip "3 per craft, vendor, -10% at the vendor" (until 1.251 the craft's buy step too), a vendor resell's step, learning a vendor's pattern "learn at ... (90s, -10%)" and a Blueprint bought at a vendor; nothing at rank 0
* **Master Chef** (5 ranks, a 10% chance per rank of one extra result when you cook) is counted in every Cooking
  recipe (1.128, FRV-412): the recipe makes its count plus 0.1 per rank on average (`craft.yield` beside the sure
  `craft.makes`; 1.3 for one unit at 3/5, 1.5 at 5/5), and every value per unit takes that average: the cost and
  profit per unit, PPD, PPG, the material price of a Cooking intermediate, Crafting one now costs. A plan's Cooking pick
  (1.135, FRV-477, the maintainer's rule) counts its amount at the sure yield: your number, the automatic batch and a
  carried target are what its crafts make for sure, and the crafts, the materials, the buy step and what the sniper,
  "Add plan to sniper", "Add item to Picks..." and "Snipe materials..." buy follow from them (an amount of 200 at 2
  meat a craft: 200 crafts, 400 meat). The units the perk adds on average (whole ones: 200 crafts at 2/5 make about
  40 more) come on top: listed with the others, counted in Expected and in the cost per item, never in the
  materials; the automatic batch sizes the sure units by the room on the AH as before and the extra units go over it,
  which its Confidence counts. The make step names them in percent of the sure units, "Craft 200 Mystery Stew
  (+20%)", with the crafts where a craft makes several, "Craft 30 ... (15 crafts, +10%)"; the Make line adds the units,
  "0 / 200 (+20%, about 40 more on average)". Its progress counts your crafts at the sure yield (the craft log's
  crafts, not its units), so the extra units never cut the crafts or the materials still to do, and the ones you
  hold are listed with it; its Ctrl+click count is the crafts left. A pick frozen before 1.135 keeps the old count
  and its "(about 24 crafts)". Where a count must be sure (room in the bags, a batch's short materials) it keeps
  `craft.makes`. A grey line names it in a Cooking
  row's tooltip (Picks, Craft, Learn) and under the item tooltip's Crafting one now costs: "With your Legacy perk Master
  Chef (3/5): 1.3 per craft on average"; a recipe of another character takes that character's rank ("With
  Bankalt's Legacy perk ..."). What a craft log or a history already holds (the extra units you got) is not raised
  again
* **Bountiful Harvest** (5 ranks) raises only the chance of the nine **Scarce** materials (`FM.SCARCE`: the Scarce
  hides, scales and leathers of the Legacy system, about 2% of the maintainer's skins), not all leather, and the
  Farm tab's skin values are your own skins, which hold what it found already: nothing changes and there is no
  setting. The Farm row tooltip marks a Scarce item "(Scarce)" where it lists the skin's items, and with the perk a
  grey line under them: "Your Legacy perk Bountiful Harvest (5/5) raises only the chance of Scarce materials; what it
  found is in your own skins above" (none on a known-skin guess row; 1.128, FRV-413)
* **Working Overtime** (5 ranks, 4% more chance of a skill point each; tree 1187, node 110290, spell 1225451) is
  counted in a Level up route's chance (1.153, FRV-539: Learn below), added to it while there is one, at most 1; the
  footer and the row tooltip mark it as an estimate, what it adds is not seen in game yet. Another character's route
  takes that character's newest saved rank
* **Diplomat** (5 ranks, 2% more reputation each; tree 1189, node 110314) is counted in every turn-in of a
  reputation route (1.142, FRV-509: Learn below): a turn-in of 100 reputation gives `floor(100 x (100 + 2 x rank) /
  100)`, 110 at 5/5, so the route needs fewer turn-ins; another character's route takes that character's newest
  saved rank

How it reads them: `C_Traits` (`FM.LegacyRank(perk)`: the rank and whether the tree could be read), each perk found by
its spell in the tree (`FM.LEGACY_PERKS`), at login (again 5 and 30 seconds later while nothing could be read) and
half a second after the trait events; a changed rank belongs to Auto-refresh's trigger "Recipes, skills and characters". Every character's ranks
are kept with the time they changed (`legacy` in the data), so a price seen earlier is converted with the rank the
visitor had then (`FM.LegacyRankAt(char, perk, t)`). `/ffm status` prints one line: "Legacy perks: Bartering 2/2,
Master Chef 3/5", "Legacy perks: none of the perks FFM counts" (until 1.152 "none of the four FM counts") or "Legacy perks: not available yet" (the tree could not
be read, before the Legacy system is open for the character). A login's first read can come before the client has the
trees: what is read once they are there is compared with the history's rank, so the same ranks tell no change and the plan
saved at logout stays (1.226, FRV-920; until then with 0, which looked like a learned perk). Not yet verified in game
([docs/forever-api-notes.md](../../docs/forever-api-notes.md#legacy-perks-c_traits))

## Help page (1.121, FRV-449: ui/Help.lua)

One window with everything that can be listed, read from the help source (`core/Guide.lua`, 1.120, FRV-448), so it
never lists a tab, click or command the AddOn does not have:

* **Ways in:** the `?` left of the gear in the marketplace's title bar (tooltip "Help" / "Every tab, click, key and
  command."), a click on the sniper window's `?` (its hover keeps the sniper's seven lines and ends in "LMB: open the
  help page"; it opens on the Sniper section), `/ffm help` (it still prints the command list in the chat; a word `/ffm`
  does not know prints "Failed to find subcommand 'X'. Use /ffm help to see available commands" since 1.123, FRV-427,
  the list until then) and **Open help** on the settings page's About tab. Each of them opens the page or closes it when it is open;
  Open help (1.129.1, FRV-459) opens it above the settings page and closes only a page shown there (under "Above
  anything" every open page is, 1.133, FRV-472): a page the settings cover comes up instead
* **The window:** "Forever Free Market Help", about 620 x 560, movable by dragging (not in combat), an X, Esc closes it,
  its place saved (`helpPos`); it follows "Marketplace window priority" like the marketplace's other windows, except
  when Open help opened it: then it stays above the settings page (and every window) until you close it. It calls
  nothing protected: it opens in combat and with the marketplace or the sniper switched off
* **Left:** one button per section; **right:** the section's lines, scrolling with the mouse wheel or the scroll bar
  that shows when they do not fit. While sniping runs at the Auction House the wheel buys over this page too, as over
  every window (the sniper's rule): Shift + mouse wheel or the scroll bar scrolls it then, and each section starts with
  an orange line that says so (1.129.1, FRV-459):
  * **First steps:** eight numbered steps (open each profession window once, the first scan at the AH, the marketplace's
    key, trainers, vendors, mailbox, bank and your other characters, about two hours of scans for the first Picks plan,
    Flip after about a day, the sniper's wheel, and since 1.127 "/ffm tour shows you around."). Three of them say "done" with a check or "not yet" from your saved
    data: recipes read on this character, a snapshot saved, a plan with a pick (the plan shown now, else the plan log
    of the last 14 days). Step 3 names the key bound now ("Press U") or, with no key, `/ffm`
  * **Tabs:** the groups in their colors (the Auction House window's tabs as a group of their own) with what each is for, one line per tab in their order with what
    it needs ("Needs Pawn."), "(hidden in the settings)" after a tab hidden in Settings > Tabs, Learn's list Level up
    under its tab, then the lists of Items (Watchlist, Favorites, Ignored)
  * **Clicks and keys:** every click, modified click, gesture and key, grouped: anywhere in the game, the marketplace,
    its rows (with the tabs where a click works), the sniper, item tooltips and chat. The two keys as they are bound
    now, "not bound" when you cleared one
  * **Sniper:** the seven lines of the sniper's `?`
  * **Commands:** every `/ffm` word, the ones to start with first, then the rest, what is stored and why last
  * **Words:** the terms that stand in several places (Latest snapshot, Deep scan, C/8h, C/24h, Conf., PPG, PPD,
    PPH (the Picks formula's), Expected, List at, Usual, On AH, Min. price, Max mat buy, Sold per auction, Undercut, Ahead, Held from the AH and
    the four Flip strategies), each with the sentence of the tooltip that defines it; those tooltips read the same
    sentence from the help source
  * **Shared data** (1.235, FRV-819): what is sent to the AddOn's other players, what never and what cannot be hidden

## Market Data (1.245, FRV-817: scan/PackReader.lua, scan/MarketData.lua)

A second, optional AddOn, "Forever Free Market [Market Data]", holds a *pack* per auction house: one text with, for each
item, its newest price, the numbers of the last 72 hours and seven days of averages, lows and units gone. The feed server
builds it from Blizzard's Battle.net API (format and budget:
[`services/forever-market-feed/README.md`](../../services/forever-market-feed/README.md#the-market-data-pack); release:
[`docs/releasing.md`](../../docs/releasing.md#market-data)). It gives a new player prices and a week of history before his
first scan. Tests: `marketdata_test.lua`.

* **Reading** (`FM.ReadPack`): at login the index loads, then the folder of your region (`GetCurrentRegionName()`) alone. A
  pack is checked whole before anything of it is used: the format's version, the source, a head that fits together, not
  from the future, at most 30 days old (Blizzard's terms), every line whole and as many as the head names. One that fails
  is ignored with its reason (`/ffm debug market`, `/ffm status`, Settings > About). An item's line is turned into numbers
  when a rule asks for the item; the packs of the other houses leave the memory at once
* **Which house is yours**: nothing in the client names it (`GetRealmName()` is empty on Forever), which leaves up to four
  per region and faction. It is told by the prices of your first own scan, as `feed.py`'s `discover_house` does it: of the
  prices of 10 silver or more that do not end in 0, 50 or 99 copper, how many stand in a pack to the copper. Measured on
  the maintainer's scans against all 36 packs of 26 December 2026: his house 28% one hour after the scan, 10% after 13
  hours, 5.8% after 28, 2.0% after 59; every other house at most 1.05%. The house is taken with at least 2%, at least 20
  such prices and twice the share of the next house, else none is: it is never guessed. It is saved as `R.packHouse`
  ("eu-110"). A realm found this way can be named in `KNOWN` (scan/MarketData.lua: the server's number in a character's
  GUID and the faction), so its players need no scan. Your first scan of a session, within a day of the pack, checks the
  house again: under 2% of at least 500 prices drops it, and the next login looks for it anew
* **What it fills**, your own data always first (a scan, a search or the Data Feed of the same item and time):
  * A day without a price of yours takes the pack's average (the usual price, Craft's week, the flip rule's 7 days, the
    vendor flips' 3 days, the item history). The pack's own day counts from its sixth hour on
  * The flip rule's 72 hours (usual price, units listed, swing) while your records hold fewer than 24 scans of the item,
    from a pack of at least 24 snapshots of it, at most 48 hours old
  * A material's average of 8 hours (FRV-196) while you have fewer than 3 prices in 24 hours
  * Buyers a day (Picks, Flip, Farm, Level up, Expected result) while your scans of the item cover less than 24 hours and
    show no 3 scans with buys: 30% of what left the house on its full days, an estimate (a feed cannot tell a purchase
    from a cancelled auction). Picks trusts it when units left on 3 days at least. Sold ~12h: half a day's units that left
  * The last price of an item, when its day is later than your last one
* **The newest prices** stand in for a snapshot of yours that is missing or at least 12 hours older (`FM.STAND_IN_AGE`):
  `R.last` is then `{ source = "pack", t = the pack's time, own = your snapshot }`, for the session alone. The status line
  says "Market Data Xh Ym ago", and every age on the screen counts from the pack's time. An item's listings are estimated
  from its cheapest price, the units within 5% of it, the units listed and the usual price. Your own auctions are taken
  out only where the pack can hold them (`OwnAt`, `TakeOwn`): the running rows of your last lists and the posts no list
  tells of, without one that had run out, sold, expired or was cancelled by the pack's time, a stack of which a part had
  sold since the list, one posted later (all units of its post), one without a buyout, and one under the pack's cheapest
  price (it was gone by then). With none of yours at the cheapest price, one unit there stays somebody else's. What sold
  while you were offline no log tells. Never from them: a flip (there is nothing at the price any more to count on;
  Flip's empty text says to open the Auction House), the comparison with your next scan, a price watch, the craft
  history, "seen on the AH" of your own auctions. A pack does not say which "of the ..." variant a price is of, so gear your own snapshot tells variants of
  (also gear not checked for them yet, as after a new player's first scan) keeps that snapshot's listings with its age
  (`FM.GearLast`: Upgrades, the Gear views, Selling and a variant's row on Buying; the line above Upgrades' list names
  both ages), while the pack still has the item. Any other counts as a listing whose variant is not known
* **Saved data**: `R.packHouse` and nothing else. The logout puts your own snapshot back before the game saves
  (`FM.PackLogout`), and one ever left behind is taken out at load. Measured on the maintainer's data (8,021 items): the
  same session with and without the pack differs in that one line
* **What it costs** (lua5.1, the maintainer's data and house of 7,913 items, 0.9 MB of text): 0.04 to 0.06 s to load the
  region's folder and 0.1 s to read the pack at login, 0.17 s more when its prices stand in; 1 to 2 MB of memory. Not yet
  verified in game: that `GetCurrentRegionName()` answers "EU" there, and the login's time

## Shared channel (1.235, FRV-819: share/)

The copies of the AddOn on one realm and faction talk over one hidden chat channel, `ForeverFreeMarket`: those of the players
who said yes (below; always on until 1.236), and only while the marketplace is on. The design and the reasons are in
FRV-804's comments. This version sends only the hello; the records follow with FRV-820, FRV-822 and FRV-824.

* **The answer** (1.237, FRV-1171, `share/Consent.lua`): one for both directions, so nobody only takes. Saved for the
  account as `ForeverMarketDB.shareAnswer` = `{ answer = "yes" | "no", terms }`, nil = not asked (saved data of an
  always-on version too). Only a yes joins the channel; without one no placeholder is joined either, nothing is sent, the
  hello included, and what arrives anyway is dropped. `terms` is the number of the text the yes was given to
  (`FM.SHARE_TERMS`): a version that sends anything beyond the text raises it, and a yes to a lower one counts as not
  asked; a no stays a no
* **The dialog** (`ui/ShareAsk.lua`, the text `FM.GUIDE.shareAsk`): a window of the AddOn's own (not `StaticPopup`, whose
  shared frames AddOns taint), 8 seconds after the first loading screen, "Share and receive" and "No, thanks" in the same
  size. It waits for the end of a fight and of the tour (a new install's welcome and a tour that waits for a window
  included) and while the marketplace is off, and goes away until then when one of them starts while it is up. Esc closes
  it without an answer: it comes again at the next login or `/reload`
* **Changing it:** "Share market data" in Settings > General, with the dialog's text as its tooltip. Off leaves the
  channel (in a fight: after it) and drops what the others sent; on joins it and says hello again. The page's Defaults
  leave it alone. The text never says that a changed copy is noticed: no AddOn can tell (FRV-804)
* **A message** is printable text of at most 255 bytes under the prefix `ForeverFreeMkt` and stands on its own:
  `1h6842A:1.235.0?` = the protocol version (`1`, one character: 0-9, A-Z, a-z), the kind of record (`h`), the auction
  house (the realm number of the sender's GUID and `A` or `H`), `:` and the record. Dropped and counted, never an error:
  another protocol version than `P.LOWEST` to `P.VERSION`, an unknown kind, another auction house, a malformed one, one
  that did not come through the channel (a whisper) and one of a sender over its pace (10 at once, then one in 2 seconds)
* **The hello** (`h`): the AddOn's version, said once after the first join, with `?` = "and yours?". One of the copies that
  hear it answers after 2 to 20 random seconds with its own version, only when no other did and while under half of the
  house's budget is used, each at most once a minute: a login costs two messages, however many copies are online
* **The queue** (`share/Protocol.lua`): at most one message in 2 seconds (`P.OWN_GAP`), and none while 42 messages
  (`P.HOUSE_BUDGET`, 6,000 a day) were heard on the channel in the last 10 minutes, whoever sent them. An answer that is no
  success waits 30 seconds, then twice as long each time up to 10 minutes. In a chat lockdown nothing is sent: the queue
  goes on when the client says that it is over or after the next loading screen. Five refusals in a row that are no
  throttle (an account that may not send, no such channel) hold it until the channel is joined again
* **The channel** (`share/Channel.lua`): a temporary one, joined once the channel list was quiet for a while after a
  loading screen and never in a fight. A join takes the first free number, so while there are free numbers between your
  channels, placeholders (`ForeverFreeMarketHold1`, ...) take them for a few seconds, the channel is joined behind them all
  and the placeholders are left: your channels keep their numbers. In front of one of your channels (you joined one later)
  it is left and joined again the same way. Nothing is sent before a check found it in its place. A join that does not take
  is tried 5 times, a minute apart; with all 20 channels in use it waits until the list changes. A chat filter and the chat
  windows' saved channels keep it out of every chat window
* **With ForeverCampFeatures:** its channel wants the same place, and it counts every other channel as yours. This AddOn
  does not count ForeverCampFeatures' channel and placeholders, so that one moves behind this one once and both stay,
  whichever was there first
* **Where it is told:** this AddOn's `README.md` (Shared market data), the help page's Shared data and the `CHANGELOG.md`,
  which names what a version starts to send. Nothing about the channel is written into the chat by itself (the
  maintainer's decision, FRV-1168; the dialog and the checkbox are the only places on the screen; 1.235 and 1.236 up to 1.236.1 printed one line per account, whose mark
  `ForeverMarketDB.shareTold` is removed at load)
* **`/ffm share`** prints whether sharing is on and where to change it (off: only that and the channel), the channel's state, what was sent and received by kind, the game's last answer, what was dropped
  and why, how many players were heard with their versions (never a name; kept in memory only) and the channel's messages of
  the last 10 minutes. **`/ffm share probe`** sends up to 20 test messages at once until the game refuses one, then after 15
  seconds every byte value but 0 in eight messages, and prints what was taken and what came back. It uses the prefix
  `ForeverFreeMkTst`, which no other copy reads, at most once in 5 minutes

## Guided tour (1.127, FRV-159 to FRV-161; its chapters since 1.129, FRV-162, FRV-163, FRV-167, Buy since 1.156, FRV-495: core/Tour.lua, ui/Tour.lua)

Bubbles that point at the parts of the marketplace and the sniper, one step at a time, with an arrow and a gold
outline around what they point at. Everything they say is also on the help page. After the welcome come five chapters:

* **Auction House:** with nothing saved yet, "First stop: an Auction House" (also: open each profession window once so
  its recipes are read), hidden by its **OK** until you get there. At the Auction House it shows the three buttons,
  then waits for the first scan without clicking anything: a line under its text says why no scan starts yet (a scan
  running with its percent, the server's 15 minutes with the time left) or that one is about to start; with automatic
  scans off in the settings it asks you to click **FFM: scan**. With the buttons hidden (1.173, FRV-596) the step about
  them is left out and the texts name the keys and `/ffm scan`. Once a scan is saved it asks you to open the marketplace
  (**FFM: table**, or the key as you bound it, `/ffm` without one). Its bubbles sit above the Auction House, else right of
  it, else below it, never over its list. While the sniper window is open they keep off it too (1.133, FRV-465): right
  of the Auction House only where that misses the sniper, else below it, and where neither fits (a small screen with
  the sniper at the Auction House's right edge) right next to the button, over the Auction House's list. With a scan
  already saved, `/ffm tour` away from the Auction House goes on at
  "Open the marketplace"
* **Marketplace:** the status line (how old the prices are), the groups of tabs with their lines from the help page
  (a group whose tabs are all hidden in Settings > Tabs is left out), the first row (what a click and a right-click
  do; without a row in the list, as on a new install, an example row stands in its place, marked "Example": a picture
  only, in no list, plan or count, gone with the step; 1.237, FRV-1169. On Profit, which has a graph and no list, the bubble
  sits at the top of the screen)
* **Picks:** the tour selects the Picks tab and waits while it computes: the plan's summary line (or why it is empty
  for now), the budget row (Invest, Profit, Picks as "Let the plan choose the number of picks" has it) and Refresh. With Picks hidden in
  Settings > Tabs the chapter is passed. The tour selects the tab once per step: when you click another tab, its bubble
  waits until Picks is shown again
* **Buy** (1.156, FRV-495): at the Auction House the tour selects the Buy tab and shows its lists (the plan's purchases,
  Flips, Favorites, Watchlist, a search; while the plan has no pick it says to search for an item) and the listings of
  the row you click with the bar under them. Away from the Auction House, a bubble says that it is a tab of
  the Auction House window and waits for you to open it (the marketplace is not needed, FRV-806); its **Skip** passes the chapter. Passed too
  with Buy hidden in Settings > Tabs
* **Sniper:** it asks you to open the sniper (**FFM: snipe** or its key) and never opens it itself; then the mouse
  wheel's light (it buys while the window is open at the Auction House), the add row and the budget, each bubble beside
  the window: the light's and the add row's right of it, else left of it, level with what they point at (1.133,
  FRV-465: never below the window, far from the light); the budget's right of it, else below it, else left of it.
  **Skip** on "The sniper" passes the chapter. During the chapter the sniper is paused (1.237, FRV-1169): it searches
  nothing, the wheel buys nothing and its banner says "Paused during the tour."; it goes on by itself when the chapter
  or the tour ends, a sniper that had stopped by itself stays stopped

The last step, "That's the tour", points at the help page's `?` while the marketplace is open (else it sits at the
top of the screen) and has **Open help** next to **Done**. A step whose text depends on a setting says it the way the
setting is: automatic scans, "Tooltips only while Shift is held", "Enable row tooltips" (off: the sticky click in place of
a hover, 1.156), "Let the plan choose the number of picks", "Every sniped item needs max units" (1.156), the keys you
bound.

* **When it starts:** on a new install, 6 seconds after the first loading screen and never during a fight, the
  welcome asks once per login until you click **Start the tour** or its X. An account that already used the AddOn gets
  one chat line about the tour instead ("New: a guided tour of Forever Free Market. /ffm tour starts it."), once.
  `/ffm tour` and **Start the tour** on the settings page's About tab start it from the beginning at any time
* **Closing it:** the bubble's X, `/ffm tour stop` or **Stop the tour** on the About tab, each with the line "Tour
  closed. /ffm tour starts it again."; **Done** on the last step ends it without a line
* **What it waits for:** a step that needs the Auction House, the marketplace or the sniper window waits silently while
  that is closed; `/ffm tour` then says what it waits for ("open the marketplace (U) to go on"), and typed again within
  10 seconds starts the tour from the beginning. Since 1.133 (FRV-464) it also says which tab to click when you left the
  tab a step needs ("click the Picks tab in the marketplace to go on"), and a step on a tab of the Auction House
  window (Buying, Selling, Cancelling) waits for the Auction House ("open the Auction House for the Buying tab to go on"); a step on a tab
  hidden in Settings > Tabs is passed. After a `/reload`, a logout or on another character of the account it
  goes on at the same step and says once in the chat what it waits for
* **It hides** at once when a fight starts (back a second after it), while the sniper shows an offer or buys, while a
  purchase waits for its confirm, while the Upgrades buy window, the Auction House's buy dialog or a popup is up
* **The window it explains is covered and in front** (1.237, FRV-1169, `ui/TourCover.lua`): while a step explains the
  marketplace, the Buying page or the sniper window, that window is grey but for the part the bubble points at, and stands
  above every other window, whatever the two window priorities say, right under the bubble. Nothing in it can be
  clicked, scrolled, typed into or hovered, the bright part included. The AddOn's other windows, and its parts in
  Blizzard's (the Auction House's pages and buttons, the settings page, the recipe line), stay usable, but none of their
  tooltips shows meanwhile, so none covers the bubble. Of the Auction House window only our page is covered: its X, gold and tabs work. A step that waits
  for your click (the three buttons, the scan, opening a window) covers nothing. The bubble's buttons, Esc and your keys
  work all the time (only the Auction House's action key rests on a covered page). The cover goes with the bubble: at the
  tour's end, in a fight, while the tour waits, when the window closes, and for the rest of the last step once you clicked
  Open help. Between two steps it stays until the next bubble, at most a second. An error in the tour ends the tour
* **It never acts for you:** it never opens the sniper window, scans, searches, buys, posts or cancels; by itself it
  selects a tab of the marketplace and does what the points above say (cover, front, pause). The mouse wheel over a bubble still reaches the sniper, Esc and the
  keys of the marketplace and the sniper work as without it, and the bubble hides with the UI (Alt+Z)
* **For testing:** `/ffm tour reset` (after a `/reload` the account is a new install for the tour), `/ffm tour check`
  (each step with its anchor, its fallback, the window it sits beside and the one it covers, each with whether it is on screen now) and
  `/ffm tour show <step>` (that step's bubble now; its buttons just close it)
* The state is saved for the account in `ForeverMarketDB.tour`; the settings' Defaults and `/ffm wipe confirm` leave it

## Marketplace (`/ffm`, key `U`, "FFM: table" at the AH, settings button)

Made of your scans, nothing to maintain by hand. Refresh computes it, and with **Auto-refresh** on
the triggers you ticked do (see Auto-refresh under Picks: one switch for every tab):

* Rows come from the ForeverArtisan AddOns of the logged in character: every recipe of its professions that
  ForeverFreeMarket reads, Alchemy, Blacksmithing, Cooking, Engineering, First Aid, Leatherworking, Mining (its smelts,
  from the client's own data since 1.150: below) and Tailoring (`PROFESSIONS` in trade/sources/Patterns.lua; of
  Enchanting, Herbalism, Skinning and Fishing the known recipes that make an item, once their window was open:
  `windowCrafts`),
  learned, plus recipes it can learn now from a trainer, a vendor pattern or a pattern on the AH up to the skill cap,
  and every vendor offer in Trade Contacts. A trainer's and a vendor's recipes and prices are known only after the
  trainer or vendor was opened once (Trade Contacts, `R.vendorSeen`): Learn's empty text, Learn's and Craft's tab
  tooltips and the note of a craft whose material has no price (`FM.NoPriceText` in ui/RowTips.lua, 1.117, FRV-424:
  "No price for Coarse Thread: it is not listed on the AH, and no vendor that sells it was opened yet.", "... and a
  vendor sells it: open one once to read its price." where QuestieDB names one, `FM.QuestieSells`; until 1.116 "(not
  listed, no vendor)") say so.
  Recipes that need a higher skill cap (`FM.sources.later`) only go to the Learn tab.
* Specializations (Leatherworking 1.39, FRV-110; Blacksmithing 1.161, FRV-536; trade/sources/Specs.lua): Leatherworking's
  Dragonscale, Elemental and Tribal, Blacksmithing's Armorsmith and Weaponsmith, and a Weaponsmith's Master Swordsmith,
  Master Hammersmith and Master Axesmith. A recipe still to learn that needs one (`craft.spec`) is gone in every tab
  (Craft, Learn, Picks, Favorites' best use) for a character that chose another one of the same choice: Armorsmith
  against Weaponsmith (and its Masters), one Master against the others; with its own it is as any recipe. While the
  choice is open (no specialization, or a Weaponsmith without a Master for the Masters' recipes) it stays in Craft and
  Learn with a grey "Armorsmith" after its name and "Requires Armorsmith specialization" in red under the name in its
  tooltip (`craft.specNeed`), and Picks never plans it: its reason is "needs the Armorsmith specialization" ("needs the
  Tribal Leatherworking specialization"). A learned recipe always stays. Which recipe needs which: what the pattern that
  teaches it asks for in the client's own data (`ItemSparse` `RequiredAbility`, `FM.PATTERN_ABILITY` in
  trade/PatternData.lua, build 1.60.1.71346: 61 patterns for a Leatherworking specialization, 54 for a Blacksmithing
  one), else the four recipes Leatherworking's specialization trainers teach (Dragonscale Gauntlets and Breastplate, Helm
  of Fire, Feathered Breastplate); a pattern the data does not have by its own line, a vendor pattern's that
  ForeverArtisan saved or a pattern's on the AH from its tooltip ("Requires Tribal Leatherworking", in the client's words
  when it has them). ForeverArtisan's recipe data holds no specialization. Engineering's two (Gnomish 20219, Goblin
  20222) are in the data and change nothing yet (FRV-549). The character's specializations are the spells it knows
  (10656 / 10658 / 10660, 9788 / 9787, 17039 / 17040 / 17041, `C_SpellBook.IsSpellKnown`, `FM.CharacterSpecs`; a Master
  counts as a Weaponsmith too), read with every build of the sources and on `SPELLS_CHANGED`: learning one makes a new
  plan and the tabs follow without a `/reload`. Since 1.171 (FRV-633) a changed answer counts only once three looks, 2 s
  apart, agree (`FM.SettledSpecs`): the client sends the spells again at a layer swap or a loading screen and knows none of
  them for a moment, which made a new plan of nothing new until then. ForeverFreeMarket's own item tooltip lists no recipes, so nothing there
  changes
* Mining (1.150, FRV-537, trade/Mining.lua): the eighth profession. ForeverArtisan's Mining module saves veins, a
  skill log and each character's skill, but no recipes, so a miner's recipes come from the client's own data
  (trade/MiningData.lua, made by `tools/build_mining.py`: the 15 smelts and Mining's three camp features, Lodestone,
  Rock Garden and Molten Foundry, each with its product and amount, materials, spell focus and cast time) and are taken
  like any other profession's: a known smelt is a Craft row of "Mining" with cost, price and profit and can be a pick
  (Smelt Bronze makes 2 bars); one to learn is a Learn row; a bar the character can smelt is a crafted material of its
  other crafts by the rule of every crafted material (`MaterialUnit`, `FM.CraftBeatsBuying`: a Bronze Bar for Rough
  Bronze Leggings is smelted when that beats buying it). The skill-up points are the client's (trade/SkillUpData.lua),
  the spell focus is checked by ID (trade/RequirementData.lua): the Forge stands in every city (no tool), Smelt Dark
  Iron names the Black Forge in Blackrock Depths, Smelt Heavy Thorium needs Mining's camp feature Molten Foundry (a
  station, FRV-362). Which smelts a character knows: the logged-in one's from the client (`C_SpellBook.IsSpellKnown`
  of each recipe's spell), what it learned this session (`NEW_RECIPE_LEARNED`) and what its profession window listed
  (`R.windowRecipes`); its skill from `GetProfessionInfo` (skill line 186). Each character saves its skill, cap and
  known smelts at login and logout (`R.charInfo[key].mining`, scan/Characters.lua), read for it while another
  character is logged in (its skill the higher of that and ForeverArtisan's Mining data); another character whose
  Mining only ForeverArtisan knows is listed under "Recipes not read yet" until it logs in once. The way to learn a
  smelt: a Mining trainer that ForeverArtisan's contacts saw, which names a smelt by its bar ("Silver Bar", Mining 75,
  2s), else the skill of the generator's hand-written list (`TRAINER_SKILL`: the client's tables do not hold it) at
  "any Mining trainer", without a price (Learn shows it, no pick learns it); Smelt Dark Iron, which that trainer does
  not teach, Smelt Elementium and the Obsidian-Infused Thorium Bar have no way to learn and are rows only once known;
  the Rock Garden's and Molten Foundry's Blueprints are patterns like any other (`FM.PATTERN_SPELL`; QuestieDB's
  vendors of them are found by the client's data, a Blueprint being a "Book" there). A character without Mining has
  no Mining row and nothing of its other crafts changes. A plan stays one craft level deep
* Reputation a recipe's pattern asks for (1.80, FRV-246, trade/sources/Reputation.lua, `FM.CraftRep`, `FM.RepLine` in
  ui/table/Tooltips.lua): the tooltip of a recipe still to learn (Craft, Learn, Favorites' best use) whose pattern needs a
  standing with a faction says so right under its name, where the specialization line sits, in the game's own words
  with where you stand: "Requires Timbermaw Hold - Exalted (you have Honored)" (the client's `ITEM_REQ_REPUTATION`,
  "Requires %s - %s", and its standing names `FACTION_STANDING_LABEL1` to `8`), the whole line red while you are
  below it, grey once you have it; "(you have no standing yet)" for a faction your list does not have, and "(your
  standing is not known: expand every header of your Reputation window)" when a collapsed header of that window may
  hide it. The requirement comes first from the game's own data of the pattern item (1.130, FRV-458: its
  `MinFactionID` and `MinReputation` in `trade/PatternData.lua`, the faction named by the game in your language,
  `C_Reputation.GetFactionDataByID`; a pattern the data has without one asks for none). Else it is the pattern's own
  line after its "Use: Teaches you how to ..." line (the lines before it are the made item's): a vendor pattern's
  lines ForeverArtisan_Contacts saved, else the game's tooltip of the pattern item (a vendor's, on the AH or one
  QuestieDB names), kept per pattern once read; while the game has not
  loaded the item there is no line (it is asked for, the next hover shows it). At the merchant the game writes
  "Requires Friendly with this faction." without the faction: the pattern's own tooltip names it. A vendor's own
  condition is a sentence, "You must be Honored with the Magram Clan Centaur." (Gorhak's recipes for Carved Centaur
  Totems), read from the saved lines (1.157, FRV-533; both sentences also in German, French, Spanish, Russian and
  Portuguese since 1.245, FRV-909); it is that vendor's alone, so another vendor of
  the same pattern stays open. Your standing comes
  from your faction list (`C_Reputation.GetNumFactions`, `GetFactionDataByIndex`; a faction seen this session whose
  header is collapsed now by `GetFactionDataByID`), read again after every `UPDATE_FACTION`, so a reputation gain
  shows without a `/reload`. The vendor route's ", needs reputation" (Learn it) stays only where no line names the
  faction. Not yet verified in game
* **Over reputation level** (1.90, FRV-325, trade/sources/Reputation.lua `FM.RepLocked`, `FM.RouteRepLocked`, `FM.RepMet`,
  `FM.RepNeedText`): the filters act on that requirement. Each way to learn a recipe asks for the reputation of its own
  lines (a vendor pattern's saved lines), else of its pattern item's tooltip; a pattern on the AH that is the same item
  as such a vendor's asks the same (the requirement is the item's own line: the game lets nobody learn it below that
  standing), a trainer asks for none, and one not known yet (the pattern item not loaded) counts as none. A recipe
  still to learn is **over the reputation level** when every known way asks for a standing you do not have: Might of
  the Timbermaw, Meilosh's pattern, needs Honored with Timbermaw Hold, and a Friendly character is below it. A recipe
  with another way (another vendor, a pattern on the AH whose own tooltip asks for none) is not: it is learned that
  way, and Picks plans it there, Craft's cost and Learn's Where to get take it (a way your standing allows beats one
  it does not). The filter (Filters below): unchecked by default on Picks and Craft (such a recipe is no pick, "needs
  Honored with Timbermaw Hold (you are Friendly)", and not in Craft), checked by default on Learn (listed).
  Wherever such a way shows, its requirement is red: Learn's Where to get ("Meilosh, Felwood, needs Honored with
  Timbermaw Hold (you are Friendly)"), the row tooltip's way to learn it (Learn it), and a pick's "Reputation" line
  when Picks plans it with the option checked; the line under the name above is red by the same rule (met only when
  your list holds the faction at that standing or above). A new standing (the list read again a second after
  `UPDATE_FACTION`, at most once every 10 s; a gain inside the same standing changes nothing) is new data, like a
  skill-up: the next pass (Auto-refresh, Refresh) brings the recipe back at Honored, without a `/reload`. Not yet
  verified in game
* **Crafting stations** (1.99.8, FRV-362, trade/sources/CraftStations.lua `FM.CraftStations`, `FM.StationsPass`): the Forever camp
  objects a recipe needs nearby (Sewing Machine, Tanning Rack, Iron Oven, Loom, Spinning Wheel, ...) are items made
  from a Blueprint you learn, "Requires Leatherworking (300)" to place, and sold on the AH. A tool of a recipe is a
  station when ForeverArtisan lists a recipe of that name whose product is a camp object (told by its item ID, in every
  client language, FRV-895), or the one the
  game's data names for the recipe, under another name (a flask's "Alchemy Lab" is the Alchemy Laboratory) or because
  ForeverArtisan lists the recipe without tools (Cooking's Iron Oven recipes, 1.160, FRV-545): Requirements by ID below.
  Enchanting's rods and the Black Forge are tools, no stations. You **have** a station when you learned its Blueprint (the
  station's recipe is learned), or when you hold one (bags, bank or mail) and your skill in its profession reaches
  what placing it needs. That skill comes from the station item's tooltip line "Requires Leatherworking (300)", else
  from its Blueprint's skill in the game's own item data (`trade/SkillUpData.lua`: Blueprint: Sewing Machine 300,
  Blueprint: Tanning Rack 125; the Blueprint found by the station's recipe it teaches, `trade/PatternData.lua`,
  1.130, FRV-458, else by its English name among the items the AddOn knows); unknown, any skill counts. The filters (Filters below): unchecked by default, Craft
  leaves out a recipe that needs a station you do not have; "Include not learned crafting stations" counts it. Picks
  (1.112, FRV-407; `FM.StationsPass` with its `onAH`): not having learned a station is not the same as not having
  one. A station you do not have that your skill can place and that is on the AH is bought into the plan whatever
  the filter says, an ordinary purchase of the plan like a material, and the recipe is a pick only when it still
  pays off after the station's price: its Expected is what is left (crafts that earn 20g with a 5g station plan
  15g), and the minimum profit of a pick counts after it ("the Sewing Machine (8g) does not pay off with this recipe,
  alone or with other picks"; picks that share one: One station for several picks below). With none on the AH the
  filter decides: unchecked, no pick ("needs a Sewing Machine: none on the AH (Include not learned crafting
  stations)"); checked, information only, no gold planned ("needs a Sewing Machine: none on the AH now"; until 1.112
  it was planned with less confidence). **From its Blueprint** (1.126, FRV-454, only with the filter checked): a
  station you lack can also come from its Blueprint, which the plan buys and learns, and then crafts the station from
  its materials, under the rules of a recipe to learn: the Blueprint must be one you can learn now (your skill reaches
  what it asks for, FRV-362's rules on it) and its price must pay back within 3 days of the pick's sales. With none on
  the AH that is the way, and the recipe stays information only when it does not pay off ("needs a Sewing Machine:
  none on the AH now, and its Blueprint (43g) with one's materials (21s) does not pay off with this recipe"); with one
  on the AH the plan takes the cheaper of the two for the pick, the Blueprint counted as its price over 3 days plus
  one station's materials. The pick pays that out of its profit, its steps start "buy Blueprint: Sewing Machine on
  the AH (3g) and learn it" and craft the station after the purchases, "craft a Sewing Machine (materials 21s) and use it"
  (1.232, FRV-1064; one step at the start until 1.231), its line says "Sewing Machine, learn its
  Blueprint (3g) and craft one (materials 21s)", and a later pick that needs the station rides on it. When the
  Blueprint was taken over one on the AH and does not pay off or your gold is short for it, the pick is judged again
  buying the one on the AH (when neither route crafts and your gold was short for at least one of them, the units of
  the item you hold stay a Stock pick; when neither pays off, no pick); with none on the AH, the units you hold stay a
  Stock pick when its Blueprint does not pay off. A pick out of scope with a number you set and the "Add item to
  Picks..." preview judge the station the same way (1.136, FRV-463: `FM.PicksCampRows` builds the Camping recipes not
  learned for them too; until then they had no Blueprint route, only the red "you have none, and none is on the AH
  now" line). Unchecked, no Blueprint is ever planned, nor learned as a recipe of its own. A station that needs more skill than yours counts only with "Over skill
  level" under it and the gap within its cap (5), on Picks too whether one is on the AH or not, and on Picks such a
  recipe is "Level for" information, no gold planned ("needs Leatherworking 300 for a Sewing Machine (you have
  297)"). Units of it you already hold stay a Stock pick either way: listing them needs no station. A recipe that
  needs several stations: each must pass. The reason of a recipe left out names the station: "needs a Sewing Machine
  (Leatherworking 300, you have 297; Over skill level for crafting stations is off)", Craft's "needs a Sewing Machine
  you do not have (Include not learned crafting stations)". What a pick does about its station stands in its steps and
  its tooltip (Stations in the plan below), and a "Station  -4g 69s  out of Expected" line in its One listing; Craft's
  row tooltip shows a red "Needs a Sewing Machine: you have none (on the AH from 4g 69s)." for each station you lack.
  A tool that is no station and that Picks cannot check stays orange:
  "Needs Radiant Forge (could not check if you have one)." (tools by their items, a Philosopher's Stone, and the
  world's anvils and forges are checked: Requirements by ID and World focuses below). Not yet verified in game
* **Stations in the plan** (1.203, FRV-740; `trade/Stations.lua`, `Tools` and `FM.PicksStationPrice` in trade/picks/):
  placing a station uses it up (the client's tables give each of the 36 camp features one charge) and it then stands 15
  minutes for every recipe that needs it. So a plan needs one for a pick, whatever its number of crafts, its price is
  charged once, and a learned Blueprint alone is no station for a plan (until 1.202 it was taken for a free one). For each
  station its recipe needs a pick has a step right before its make step and a "Station" line under its materials:
  * **Yours** (bags, bank or mail, at the skill it asks for): "Place your Tanning Rack"; "Station: Tanning Rack, in your
    bags" ("in your bank", "in your mailbox"; for another character's pick "you hold one"). Nothing is bought. For another
    character's pick it is that character's, as last read (since 1.225.8, FRV-892; until then yours was taken for it):
    one only you hold counts for it with "Stock of all characters" checked, or once it was bought for that pick. The
    tools that are no station (a Blacksmith Hammer) follow the same rule
  * **One you placed** (your own cast of it, `FM.CAMP_USE`; `stationPlaced` in Data format) counts for its 15 minutes: its
    step is ticked off; "placed, it stands until 14:35". Such a station gets no cooldown note (One camp feature at
    a time below). One that somebody else placed is not seen
  * **None of yours:** the cheaper of one on the AH, "buy a Tanning Rack up to 2g 10s 0c and use it", and, with its
    Blueprint learned, one crafted, "craft a Tanning Rack (materials 1g 20s 0c) and use it" (the line then names the AH's
    price too). Its price comes out of the pick's Expected and goes into its Invest, as before. The one it buys is a
    purchase of the plan: 1 unit at its price for Shift+click, Snipe materials... and the Buy tab's Plan list, and it
    accepts the pick like a material. It is not among the materials its crafts use up (`pick.buys`), so no other pick
    and no frozen number counts it as one. One bought since the plan, on its
    way, held or standing leaves nothing to buy. Once that one is used up (its 15 minutes over) and the pick is not
    completed, it is to buy again, "buy a Tanning Rack up to ..." (a pick of an accepted plan too, whose gold still
    needed and what its station gives other picks follow the same); the sniper buys it only after another click
    * One serves every pick that needs it, so while the sniper still buys one for this character, for whatever pick, a Shift+click or
      Snipe materials... on another pick sends its materials alone: the Shift+click's chat line ends with "Tanning Rack
      not added: the sniper already buys one", the dialog says it on the station's line; with nothing else to send it says "the sniper already buys the crafting station it
      needs, one is enough" (`FM.StationSniped`). A paused entry counts too, as resuming it buys the one, and the texts
      say that it is paused; one that waits for its max units (Every sniped item needs max units) buys none, so the
      click sends the station and so gives it its number
    * **The materials of one it crafts** (1.232, FRV-1064; also one from its Blueprint, FRV-454): what is missing of them is to
      buy like the pick's own, by Shift+click, Add plan to sniper, Snipe materials..., Show on Buying tab and the Buying
      tab's Plan list; until 1.231 they were only in its shopping list. For one station, while the pick has none and is not
      completed. Your units count, not those the pick's own crafts, another pick of the plan or another station crafted
      before this one need; an item both take is one
      entry with the sum. A material the station's recipe crafts itself is bought as the plan counts it: itself, or what it
      is made of. Their prices together are never over the station's own at the AH, whatever the Picks price threshold
      * What a vendor sells is named, never sniped: the chat line ends with "from a vendor: 3 Fine Thread, 2 Simple Wood"
      * The step starts with what is missing: "buy 5 Medium Leather for the Tanning Rack (from a vendor: 3 Fine Thread, 2
        Simple Wood)  >  craft a Tanning Rack and use it". The tooltip lists each material under the Station line with its
        number, price, what you have and what is left
      * One station is enough here too: nothing is added while the sniper buys a finished one or its materials for another
        pick ("Tanning Rack not added: its materials are in the sniper already"), nor a finished one beside them
      * Those Snipe materials... sent count the same, from whatever row it was opened: the sniper keeps them apart from your
        own number of the item, in its row tooltip "Sniped for a Tanning Rack to craft"
      * They leave the sniper once you hold the station, placed one or completed the pick; when it is used up with crafts
        left, the next click adds them again. Those Snipe materials... sent for a pick that shares another pick's station
        leave once both are completed. Those sent for an item that is no pick (a Craft row) have no pick to follow: they
        leave once the station is there
      * A pick of another character counts that character's units, and what was bought for it since. A pick frozen before
        1.232 reads them from the station's recipe
      * The gold an accepted pick still needs goes down with the materials that are there, and a new plan gives them to no
        other pick; its Invest and Expected hold the station's price once, as before
  * **Another pick's** (One station for several picks below): "use the Sewing Machine of pick #1"; "pick #1 gets one", also
    when the two picks are of different characters: once placed it stands for whoever is near. A tool that is no station
    stays in the bags of the character it was bought for, so a pick of another character buys its own (1.225.8, FRV-892)
  * The step and the line follow what you hold, like the buy step: bought, "Place your Sewing Machine"; placed, the
    same step ticked off; over, a pick that bought it buys
    another, one that had its own says "used up, you have none now". One that was to use another pick's names the pick of
    the plan shown that gets one now; when none does (that pick is completed, hidden, out of scope, or only lists units
    you hold), it says "you have none now, and no pick of the plan gets one" (`Provider`). Its "Only do with Pick #1."
    follows the same pick (1.208.4, FRV-779, `FM.PickOnlyWith`): as planned while the pick its plan named gets the
    station, else the one that gets it now alone, or nobody; "its price shared by the 2 picks that need it" is told only
    of the pick its plan named. A station your skill cannot place is red ("you hold
    one. It needs Leatherworking 300 to be placed, you have 297."), also one with none on the AH and no recipe ("you
    have none, and none is on the AH now")
  * Craft, Learn and Level up, where no plan buys one, have the line for a station you hold, placed or can craft ("you
    have none: craft one or buy one on the AH (from 4g 69s 0c)"). A recipe without a station has none of this. A pick
    frozen before 1.203 keeps its old texts. Not yet verified in game
  * **For a material** (1.226.21, FRV-1003): a material the plan crafts itself (leather to cure, say) can need a station too.
    The pick then has it like its own, with the material named: "buy a Tanning Rack up to 2g 10s 0c and use it for Cured
    Rugged Hide", "Station: Tanning Rack, buy one on the AH up to 2g 10s 0c (for Cured Rugged Hide)" ("for its materials"
    for more than one). Its price comes out of Expected and goes into Invest, and it is one of the plan's purchases. A
    station the pick's own recipe needs anyway serves both. Once the pick has crafted all of that material, the step goes
    and the line says "needed no more": a new plan keeps no gold for another one. When the plan crafts a material at a station and when it buys it: One crafting
    station a plan below
* **One station for several picks** (1.112, FRV-407; `Groups` in trade/picks/Plan.lua,
  `FM.PickOnlyWithText`): picks that need the same station you do not have share it, and the plan buys it once. In
  each look the planner also judges, for each such station on the AH, the candidates that need it as if it were
  bought, best rate first, and takes the first of them as one group: as many (2 at least) as give the best rate,
  while the group earns the minimum one pick must (1% of one share of Picks) after the station's price once. Units
  you already hold of a recipe (a Stock pick) need no station and join no group. Each of them pays out of its
  Expected the part of the price that its own profit is of the group's ("Station  -2g 50s  its share, out of
  Expected"), so none of them shows a loss, and the station
  is in the buy list of one of them: the first that pays for it alone, with all its crafts there, else the first of the
  group. The group's rate is that of its
  whole profit, gold and time, in every Picks formula (Optimized profit, Maximize PPG, Maximize PPH). The 15 minutes a
  camp feature stands are shared too (1.226.21, FRV-1004): the group holds as many as its time has room for, the last one
  with the crafts that still fit. When not all fit, a recipe that earns little for its time there makes room for the
  others, also one that would pay for the station alone, and one whose crafts left there do not pay is left out while the
  others go on without it. Of up to 8 picks it is the one without which the rest earn most (1.232, FRV-1049,
  `FM.CampWorst`). The group takes
  its places when that rate beats the best single pick, all of them or none: in the plan only while there are
  places for all of them, and in "Also good, but out of scope" (judged on its own, as a group) only all of them, so
  a group that does not fit the plan goes there whole; the dynamic count (FRV-268) counts its picks too. An amount you
  set can part a group until the next plan: picks make room one by one (Amount, FRV-1146), and when the one that buys
  the station goes, those left in the plan say that none of them gets one. A pick of
  the group that would not pay for the station alone starts its steps line with "Only do with Pick #2." in orange
  ("Only do with Picks #2 and #5.", "Only do with Picks #2, #3 and #5."): the pick that pays for it alone, also one with
  only the crafts it got there (1.232, FRV-1049), else every
  other pick of the group, by the numbers the table shows. A pick that pays for the station alone can also take a
  place on its own as before; a later pick that needs the station then gets it free ("Sewing Machine, pick #1
  gets one (4g 69s)", orange) and starts with "Only do with Pick #1." when it
  would not pay for the station alone. Craft is unchanged. Not yet verified in game
* **Requirements by ID** (1.144, FRV-522; `trade/RequirementData.lua`, made by `tools/build_requirements.py` from the
  game's own tables, build 1.60.1.71346): what a recipe needs besides its materials, by the recipe's spell, so it holds
  in every client language. **A station of another name:** the 14 recipes that need the "Alchemy Lab" (the flasks and
  Alchemist's Stone) have the camp feature Alchemy Laboratory (item 279990) as their crafting station, as the wiki's
  Camping page says ("crafting station for recipes requiring an Alchemy Lab"; the generator lists each such alias with
  its evidence). The flask's tool is then named "Alchemy Laboratory", and the rules of Crafting stations and One station
  for several picks apply: a plan buys one Laboratory and counts it ("buy an Alchemy Laboratory up to 2g 16s 0c and
  use it"). Without the Camping recipe in ForeverArtisan's data the tool
  stays "Alchemy Lab", as before. **A station no tool names** (1.160, FRV-545): the same table holds the station of every
  recipe whose spell focus a camp feature of its own name serves (379 recipes: Iron Oven, Tanning Rack, Spinning Wheel,
  Loom, Sewing Machine, Master Forge, Fermenter, Anarchist's Workbench, Molten Foundry and the Laboratory's). It is
  used where no tool of the recipe is that station: ForeverArtisan lists Cooking's recipes without tools, so the 19
  recipes of the Iron Oven had no station until 1.159. Now a cook who has not learned its Blueprint sees what a
  leatherworker sees of a Sewing Machine: Craft leaves the recipe out by default, Picks buys the Oven into the plan,
  and under Cooking 300 the reason says the skill is short. A recipe whose tools name its station is unchanged.
  **A tool that can never be bought:** the 19 recipes that need a Philosopher's Stone
  (13 transmutes, Refined Scale of Onyxia and five flasks) are checked by its items, the Philosopher's Stone (9149) and
  the Alchemist's Stone (13503), both bound on pickup and so never on the AH: either one in your bags or bank (or
  mail), no line; neither, a red "Needs a Philosopher's Stone: craft it once." in place of the orange "could not check". Five flasks need both: the Laboratory
  is their station and the Stone their tool, each checked once (`FM.CraftRequirements` tells the two apart by the
  Stone's name, else by the client's order, which lists the spell focus first). Since 1.150 every other tool is
  checked by its items too (World focuses and tools by their kind, below). Not yet verified in game
* **World focuses and tools by their kind** (1.150, FRV-532; `FM.CRAFT_FOCUS`, `FM.CRAFT_TOOL` and
  `FM.CRAFT_TOOL_PRICE` in `trade/RequirementData.lua`, `FM.CraftRequirements` in trade/sources/CraftStations.lua, `Tools` in
  trade/picks/Supply.lua). **A focus the world provides:** the Anvil (spell focus 1: 385 Blacksmithing and 141 Engineering
  recipes) and the Forge (3: Mining's smelts and one Engineering recipe) stand in every city, so a recipe that needs
  one needs no station and no tool: no line and no cost, also for a blacksmith with a Camping recipe
  "Anvil" he has not learned (Forever's camp Anvil, item 279988, stays a craft of its own). His anvil recipes stay on
  Craft with the default filters, and a pick of one buys no Anvil. **A focus in one place:** the Black Anvil (22
  Blacksmithing recipes and the Dark Iron Rifle) and the Black Forge (Smelt Dark Iron) stand only in Blackrock
  Depths, the Icebellow Anvil (6 Blacksmithing recipes) only in Naxxramas: the pick has one orange line "Only at the
  Black Anvil (Blackrock Depths)." in place of "could not check" (until 1.257 also x 0.8 on its Conf.) and buys nothing
  for it. Since 1.160 (FRV-545) the Cooking Fire (4: 108 Cooking recipes and one of Tailoring) is free too, since every
  cook lights one; the Moonwell (Mooncloth), which stands in several zones, and the Crusader's Loom (8 Tailoring
  recipes) and Crusader's Tanning Rack (16 Leatherworking recipes), which no source places, have the line without a
  place: "Only at a Moonwell.". Camp-only focuses stay crafting stations (Master Forge, Molten Foundry); the Radiant Forge (8
  Blacksmithing recipes), which no source places, keeps "could not check". The generator lists each world focus with
  its evidence (QuestieDB's Forever data: 193 objects "Anvil" in 36 zones, 70 "Forge" in 33, one "The Black Anvil"
  and one "The Black Forge" in Blackrock Depths). **Tools by their kind:** every tool a recipe needs is checked by
  the items of its tool category: a Blacksmith Hammer is any of the vendor's Blacksmith Hammer, the Mithril and
  Arcanite Blacksmith Hammers and the Gnomish Army Knife (an Arclight Spanner or a Gyromatic Micro-Adjustor the
  same way; Flint and Tinder is its one item); any of them in your bags, bank or mail, no line. One you lack is
  bought into the plan at a vendor's price when a vendor sells one of its items (the price ForeverArtisan's contacts
  saw, else the game's buy price of an item QuestieDB names a vendor for): "Needs a Blacksmith Hammer: you have none,
  one is in the plan (18c at a vendor)."; else at the AH's lowest of its items; with neither, a red "Needs a
  Blacksmith Hammer: you have none, and none is on the AH or at a vendor now." and x 0.8. A recipe with two tools
  (Engineering's hammer and Arclight Spanner) checks both, each by its items' names, else by the client's order. Not
  yet verified in game
* **One crafting station a plan** (1.226.4, FRV-952; `FM.CampWhy` and what follows it, `ChooseStations` in trade/picks/Plan.lua,
  `FM.CampToPlace`, `FM.CampCooldownLeft` in trade/sources/CraftStations.lua): every camp feature (the 36 items of the game's spell
  category 97 "Camping Feature": the stations, Greenhouse, Seed Hybridizer, ...) shares one cooldown of 1 hour and stands
  15 minutes, so in one go a character can craft at one station it has to place. The plan's own picks therefore need at
  most one such station for each character that crafts them (until 1.226.3 a plan could hold picks for a Tanning Rack and
  a Sewing Machine, with a note only). The world's anvils, forges and fires are no camp features, and a station you placed
  that still stands needs no placing
  * **Which one:** when a character's candidates need different stations, the one whose picks together bring the most,
    never the one of the best single pick. Each candidate is judged on its own as if its station was there; for each
    station the plan is then read, as the dynamic count reads it, from that station's candidates and those that need none,
    with what the station costs taken off the budget. What its picks bring there, less that cost once (nothing for one you
    hold, else the AH's lowest, its materials or its Blueprint's charge, the cheapest), decides. A station none of whose
    picks is one once the others have what they need gives way to the next best, in a plan made anew
  * **What is left out** gives its place and its gold to picks that need no station or the same one, and nothing is bought
    for it: no station, no Blueprint, no material. It is listed under "Also good, but out of scope" with when it can be
    made ("Later: needs a Sewing Machine, ...", What it says below). Units of it you hold can still be a Stock pick. Where
    nothing else is left, the summary says "(the crafts left need a station you cannot place now)"
  * **While the cooldown runs** no pick that needs a station not placed yet is in the plan (until 1.248 this held for the
    plan's own picks alone). The tooltips of Craft and Learn say "needs a Sewing Machine: your camp features are on cooldown
    for 37 min" (another character's by its name; the minutes as of the plan). Picks for a station of yours that still
    stands stay in. The cooldown is the client's answer for a camp feature you hold in your bags
    or bank (`C_Container.GetItemCooldown`), else an hour from the last one that character placed with the AddOn loaded
    (`stationPlaced` in Data format; for another character that is all there is). The client says "none" also right after a
    login, so that counts only 45 minutes after the last placing, the shortest cooldown (a Camping perk takes up to a
    quarter off)
  * **Your own picks** (accepted, frozen, added or with your number; 1.249, FRV-1215; until 1.248 they always stayed, so two of
    yours could need two stations at once) decide for the rest of the plan, and also keep to one station a character: those
    that need another one **wait**, still yours, on top of "Also good, but out of scope". Which one stays, in this order:
    * While the character's cooldown runs and what it placed last is known: that one. Everything of yours that needs another
      station waits until the cooldown is over, also when the picks of the placed one are all done
    * In a new plan: the station placed for one of your picks since it was planned, else the one you crafted at already, else
      the one whose picks of yours together bring the most (Expected of what is left to craft, less what the station costs).
      The station of the plan shown gives way only to one that brings 10% more, so the choice does not change from plan to plan
    * In a plan that is held (an edit, a light pass): the one its open picks need, whoever chose them; when none is open any
      more, that of the best group that waits. When a pick of yours waits only for picks of the plan's own, Refresh says so: the
      next plan goes by yours
  * **A pick that waits** (`pick.waits`) keeps its number, its progress, its frozen plan and what was bought for it. No other
    pick gets its units, and no pick of the plan counts on what it still makes (Linked picks). The gold it still needs stays held
    back, and what you sent to the sniper for it is still bought. It
    takes no place of the number of picks and its Expected is not in the summary. Crafts of it at a station somebody else
    placed count as its progress. Accepted or frozen out of scope it does not join the plan, the chat says from when it does:
    "Barbaric Bracers waits for its Tanning Rack: place it at the earliest 1 hour after the Sewing Machine."
    * **Back in the plan** it is by itself, with everything it kept and before the plan's own new picks, once the cooldown is
      over and no pick of the first station is open. No new plan is needed for it
    * A number you set on a pick out of scope, not accepted, leaves it there as before (Amount below)
  * **What it says** (`FM.CampLater`), in orange before its steps and as the first line of its tooltip, followed there by "Or use
    a Tanning Rack someone else placed.":
    * The first station is not placed yet: "Later: needs a Tanning Rack, at the earliest 1 hour after you place the Sewing
      Machine (picks #4 and #5)."
    * It is placed: "Later: needs a Tanning Rack, from 23:31 (in 57 min). You placed the Sewing Machine at 22:31." The time is
      the client's, so a Camping perk that shortens the hour counts; "from about 23:31" when the client does not tell it and
      it is counted from the placing. The minutes run on their own (`FM.CampTimer`)
    * The hour is over, picks of the first one are open: "Later: finish picks #4 and #5 first, or place the Tanning Rack now."
    * A pick of the plan's own that is out for its station says the same (`pick.campLater`), in place of "Not in the plan: needs
      a Tanning Rack, the plan uses a Sewing Machine (1 hour shared cooldown)."
  * One pick whose own recipe and whose material need two different stations cannot be split: yours stays, with the note below
  * A plan that is held (FRV-768) ends in a new one when a pick of its own needs a station that no longer stands while the
    cooldown runs, also for a material it still has to craft (FRV-1003)
  * **Materials crafted at a station** (1.226.21, FRV-1003; `FM.CampMats` in trade/picks/Camp.lua) count the same: a material is
    crafted there only when its station is the one the pick's own recipe uses, the plan's one, or one of yours that still
    stands. Else the plan buys the material, and its line on the pick says why: "bought: needs a Tanning Rack, the plan
    uses a Sewing Machine (1 hour shared cooldown)" (or "this pick uses ...", or the cooldown with its minutes). The pick is
    left out only when nobody sells the material ("Cured Rugged Hide needs a Tanning Rack: your camp features are on
    cooldown for 37 min") or when it earns too little with the material bought
    * A station that costs more than crafting the material saves is not bought: "bought: a Tanning Rack (2g 10s 0c) would
      cost more than it saves". Each pick is judged both ways and the better one stays
    * When the plan chooses its station, a pick that needs one for a material only counts with what crafting the material
      earns more than buying it
    * Your own pick crafts a material nobody sells at a second station all the same: both are in its steps, with the note
      below
  * **The 15 minutes** (1.226.21, FRV-1004; `FM.StationSeconds` in trade/Stations.lua): all crafts of the plan at one station,
    its materials' included, fit into the 15 minutes it stands, less 1 minute for the way there, its window and the next
    recipe. A craft counts with its cast time and the gap after it (13 seconds while the client does not tell the cast time).
    A station of yours that stands already has only the whole minutes left of it, less the same minute; of another
    character's nothing is known, so it counts as a new one
    * The picks take the time in the plan's order. One that would run past the end gets fewer units: "Stops there: the
      Tanning Rack stands 15 minutes: no more crafts fit." ("... stands only 4 more minutes: ..."). One with no time left is out
      of scope: "Not in the plan: the Tanning Rack stands 15 minutes: the plan's other crafts there leave no time for it."
    * A material crafted there takes its time too. When the pick then makes fewer units, it is also judged buying the
      material, and the better one stays
    * **Your own picks** (accepted, frozen, added or with your number) come first and are never made smaller; an accepted one
      counts with the crafts it has left. When they alone take longer, each of them says so: "Your own picks craft 20 min at
      the Tanning Rack: the Tanning Rack stands 15 minutes. Craft the rest at another one an hour later."
  * That the cooldown is each character's own is what the saved data shows
    ([forever-api-notes](../../docs/forever-api-notes.md)). Not yet verified in game
* **One camp feature at a time** (1.144, FRV-523; `FM.CampNotes`, `FM.AddCampNotes` in trade/sources/CraftStations.lua): since 1.249
  only one pick of yours whose recipe and whose material need two different stations can still bring both into a plan
  (FRV-1215). It then gets an orange note "Camp features share a 1 hour cooldown: place a Sewing
  Machine an hour after a Tanning Rack, or use one someone placed." (after the station before it in the plan's order).
  While the cooldown runs, the first station's picks say "Your camp features are on cooldown for 37 min: use a placed
  Tanning Rack, or wait." (the minutes as of the plan; "Bankalt's camp features ..." for another character's). Since 1.252
  (FRV-1213) the cooldown stands in the step it stops, "Place your Tanning Rack (ready in 37 min)", and that note is left out while
  the tooltip shows What to do with it. A note only:
  amounts, order and Confidence stay, since someone else's station nearby is common. A station you
  placed that still stands needs none (1.203, FRV-740). Only the
  plan's picks that craft get it (not a Stock pick, a flip, a resell or a pick out of scope), and since 1.226.21 (FRV-1006)
  a completed one that is still shown counts as no station of the plan. A cooldown that began before the computer was last
  started is told with its real minutes (1.226.21, FRV-1006). Not yet verified in game
* Skill-up colors (1.80, FRV-291, `trade/SkillUp.lua`): a recipe's color at your skill now, as the profession window
  colors it: **Orange** (every craft a skill-up) below its yellow point, **Yellow** (usually) from it, **Green**
  (sometimes) from halfway to gray, **Gray** (never) from its gray point; a recipe still to learn that every known way
  to learn asks more skill for than you have is **Red**. Where a recipe turns yellow and gray comes from the WoW:
  Forever client's own table `SkillLineAbility` (`TrivialSkillLineRankLow` and `TrivialSkillLineRankHigh`, build
  1.60.1.71346 read through wago.tools as product `wowf`; `trade/SkillUpData.lua`, 2,237 spells of the eight
  professions, Mining's since 1.150, made by `tools/build_skillup.py`: run it again after a client patch); green starts
  halfway, as in the game.
* The skill a recipe still to learn asks for (1.99.6, FRV-359, `trade/SkillUp.lua`): a pattern's (or plan's, recipe's,
  formula's, schematic's, manual's) skill is the client's own, `ItemSparse.RequiredSkillRank` of every `Item` of
  class 9 (`FM.PATTERN_SKILL[itemID] = skill line * 1000 + skill`, 1,655 patterns of the same build and tool,
  `FM.PatternSkill(key, profName)`), whether the client has loaded the item or not; else the pattern tooltip's
  "Requires Leatherworking (295)"; only a recipe whose pattern neither knows gets an estimate
  (`FM.EstimateLearnSkill(spell, grayAt, product)`): for gear as far under its yellow point as gray is over it
  (yellow - (gray - yellow)), for a product that cannot be equipped (stones, keys, rods, buckles, stations: no equip
  location in `C_Item.GetItemInfoInstant`) its yellow point (1.153, FRV-534; gear's formula until 1.152, which said 25,
  25 and 10 for Coarse Sharpening Stone, Coarse Weightstone and Coarse Grinding Stone, taught at 40, 40 and 50), a
  product the client does not know as gear; else 40 under gray, never above 300 (`FM.PROFESSION_MAX_SKILL`) nor under
  1; "(estimated)" in the tooltip, a grey "*" in Learn's Skill column, and Picks never plans an estimated one. Checked
  on the 22 recipes of the first Blacksmithing trainer (FRV-531): gear right for 13 of 14 (Copper Chain Pants says
  10, asks 15), the rest at yellow for 4 of 5 (Rough Grinding Stone says 45, asks 25), Forever's three copper boots 5
  too high (40, ask 35); the function's comment lists them. Until 1.99.5 the estimate was
  25 under gray with no cap, and the AH patterns whose item was not loaded showed it: Corehound Boots 310 (its pattern
  asks for 295; yellow 315, gray 335), Blood Tiger and Lava Belt 315. Measured against the client's 1,537 patterns
  whose recipe has bands: 2 x yellow - gray is 5.8 off on average (right for 874), 40 under gray 14.7, 25 under gray
  17.6. The client's profession window knows only where a recipe turns gray (`maxTrivialLevel`, ForeverArtisan's
  `grayAt`) and its color now (`relativeDifficulty`, ForeverArtisan's `color` at its `scanSkill`): a recipe whose gray
  point the window reads elsewhere (a patch moved it) or that the data lacks has no bands, and its color is known
  only when ForeverArtisan read it at the skill you have now; otherwise "not known". Your skill is the one
  ForeverArtisan keeps (`craft.skillNow`, as the Skill column and Picks use it): ForeverArtisan reads it live, and a
  skill-up (`SKILL_LINES_CHANGED`, `CHAT_MSG_SKILL`) that changes it belongs to Auto-refresh's trigger "Recipes, skills and characters"; the
  colors follow your skill with the next pass. The
  row tooltip of a craft or recipe says it under the recipe line, short (1.151, FRV-547): the color and where it
  changes next, "Skill up: Yellow (green at 245)" (orange: the yellow point, red: the skill to learn it, "Skill up: Red
  (learnable at 250)"), and nothing at Gray (until 1.150 also your skill and every later point, "Skill up: Yellow (your
  skill 230; green at 245, gray at 265)", and a Gray line). No profession goes above 300 (`FM.PROFESSION_MAX_SKILL`),
  though the client's data has points above it (1.106, FRV-380): the line names no point above 300, one past it reads
  "never ...: max skill 300" ("Skill up: Orange (never yellow: max skill 300)"), and at 300 every recipe is Gray, so
  the line is left out (until 1.150 "Skill up: Gray (your skill 300 is the max: no more skill-ups)"). The **Skill up** filter of Craft and Picks uses it (Filters below). Not yet verified in game
* Vendor prices of materials (`FM.VendorUnit`): Trade Contacts' offers first (they know the place); where they have
  none, what a merchant was seen selling the item for (1.33, FRV-48, `R.vendorSeen`, trade/sources/Merchant.lua): while a
  merchant window is open (`MERCHANT_SHOW`, a second read 2 s later, `MERCHANT_UPDATE`), every item it sells for gold
  without limit (`C_MerchantFrame.GetItemInfo(index)`: `numAvailable` below 0; not `hasExtendedCost`, no
  `currencyID`; `price` is for `stackCount` units) is kept with the NPC's name (`UnitName("npc")`, kept without it
  when secret); a visit replaces what it saw; the material line names it "a vendor (seen at <npc>)". Until 1.32 the
  fallback was Auctionator's own cache of vendor prices ("a vendor (Auctionator saw it)").
  **Sold out at your visit** (1.203, FRV-714): Trade Contacts save the units left when you opened the vendor
  (`limited`; none or a negative number: no limit). 0 stays a limited offer with nothing in stock (`FM.SoldOut`), until
  1.202 it counted as no limit: it is no vendor price, no Vendor flip and no vendor pick (a set one ends), a vendor
  with stock counts instead even when it asks more, and its vendor is never named as the nearest. For the flip rule
  (`FM.VendorSold`) vendors still sell the item with limited stock. Track leads there only when every other offer is
  sold out too; a pattern sold out there stays a way to learn, its line says ", sold out at your visit".
  Every vendor price is the logged-in character's (1.116, FRV-409): a merchant takes 10% off at Honored and above
  (nothing at Friendly on Forever), and a price was seen by one character at its own reputation. So a visit keeps who
  saw it and their reaction (`UnitReaction("npc", "player")`, 4 Neutral to 8 Exalted; Trade Contacts keep
  `seenBy` and `reaction` themselves), each character's reaction to each merchant it opened is kept
  (`vendorRep`), and the price is converted: the base price is the seen one / 0.9 when the visitor was Honored or
  above, and yours is the base x 0.9 when your own reaction to that merchant is Honored or above. A merchant you
  never opened counts as one you are not Honored with, except a price you saw yourself (your reaction then). A line
  that does not say who saw it (saved before 1.116) or at what reaction is read at its saved price, unchanged and not
  rewritten; a visit writes it again in the new form. Bartering (Legacy perks below) multiplies in the same way.
  Trainer prices are not converted. What a purchase from a vendor cost you is what the vendor log recorded (Vendors
  below), never a converted price
* **Material prices** (1.50, FRV-196; the rule 1.233, FRV-1143, `FM.BatchRef` in trade/calc/Prices.lua): a material bought
  on the AH costs what the latest scan's ladder asks for the batch (the crafts the budget pays for, at most 5: see Craft
  below), or its average when that is higher, **but never more than the unit at 3 times the batch costs in the
  listings now**. Few cheap units with dear ones behind them: the average counts. Plenty of units at the lower price: the
  price has fallen, and that price counts (his Cured Rugged Hide of 2026-12-26: 1 at 4g 21s, 181 more under 4g 98s, the
  average still 6g 03s: 20 hides count at 4g 97s each). Fewer than 3 times the batch listed: the average, as before. On
  his saved scans that prices a batch 8% off what it costs in the next scan, the average alone 10%, and while a price
  falls 6% in place of 12%. The average (`FM.MaterialRef`) is that of its
  cheapest price of others over the last 8 hours of scans, feed snapshots and Auctionator's browse records (the
  settings' "Material price: average of the last [8] hours" (Marketplace tab), 1 to 24, 0 = the latest scan
  alone as until 1.49). Each price counts for the time until the next record, at most 4 hours, so an hour of
  15-minute scans weighs as much as one hourly feed snapshot; a record that cannot tell your auctions from others' is
  left out. With fewer than 3 prices in those hours the window reaches back to the third newest, at most 24 hours;
  still fewer: the ladder alone. **One far dearer snapshot does not lift it** (FRV-885: every cheap unit bought, one
  listing left at 10g): a price in the window counts at most 1.5 times the window's middle price, the one at or under
  which it was for over half of the time, and, where the item has a usual price (below), at most 3 times that; so
  hourly prices of 1s with one of 10g among them give 1s 6c, not 1g 26s. A price that rose for good is the middle one
  after half of the window. A dip needs no such bound: the average only raises what the ladder asks. Why the reference: a few cheap units at the bottom of one scan priced the whole batch, and snipers
  take them within minutes (the maintainer's Light Hide at 78c in a scan, 1s 11c cheapest when he came to buy). A
  price that rose counts at what the AH asks now. One function for all of it: Craft, Learn, the item tooltip's material cost, the buy or craft
  choice and the costs Picks plans with (each pick for all it buys of the material) follow it; the row tooltip says it under the material line: "8h average;
  now 78c", or "60 listed at or under this, so not its 8h average; now 4g 92s" (of the cheapest price; "8h average of the cheapest; now 78c" from 1.94 to 1.150, FRV-547; until 1.93 in the line: "Light Hide 1s 10c AH (8h average of the cheapest; now 78c)"). Picks counts every AH unit under the reference at the reference (at most at
  a vendor's price, and AH units under the vendor's price are still bought from the AH), while its
  materials table still names what the AH asks ("buy 240 up to 1s 25c"; until 1.251 its buy step): cheap units still there are bought,
  the plan only does not count on them. "Craft and wait" crafts now only while its materials, at these prices, cost at
  most 15% over their usual cost (1.97, FRV-346; 10%+ under it until 1.96), so a dip of one material in one scan no
  longer makes them look cheap. "Past 3 days"
  stays the average of each scan's own numbers, and the sniper keeps its prices (a craft row's Shift+click snipes its
  materials at the plan's prices, FRV-1233). Units a pick has to buy again
  (FRV-739) are bought up to the last price, at most 3 times what they count at by this rule (FRV-885), and never under it.
  **A material a vendor sells without limit** costs the vendor's price, or the AH's where that is lower. When the AH
  lists fewer units under the vendor's price than the batch needs, those count at the AH's price and the rest at the
  vendor's (FRV-887; until 1.225.12 the whole batch at the few units' price, with "too few listed"): of 25 with 3 on the AH
  at 10c and a vendor at 1s a unit costs 89c. The row tooltip says "AH and vendor" and "of 25: 3 on the AH, 22 from a
  vendor at 1s"; such a material is never short. Everywhere else it counts as the vendor's: never the main material (Max
  mat buy) nor sniped, and no AH material for the cap on a craft of vendor materials alone
* Tabs at the window's bottom edge (1.72, FRV-25: Blizzard's `PanelTabButtonTemplate` with `PanelTemplates_SetNumTabs` /
  `PanelTemplates_SetTab`, as under the Auction House and the battleground scoreboard), eight tabs in three colored groups (FRV-329)
  with a wider gap between them: **Market** (gold) **Picks**,
  **Craft**, **Flip** (with the Vendor flips, FRV-327, see Flip below) | **Character** (green) **Learn**, **Farm**,
  **Upgrades** (1.54) | **Overview** (purple) **Profit** (1.15, a graph), **Items** (1.84, FRV-77, "Database" until
  1.88; its dropdown also lists your Watchlist, Favorites and Ignored items, FRV-328, see Items below). The group **Auction House** (blue) is in the Auction House window, right of
  Blizzard's tabs: **Buying** (1.148, FRV-97; there since 1.217), **Selling** (1.72, FRV-50) and **Cancelling** (1.86,
  FRV-136; both there since 1.218, FRV-808), see below. A tab's label
  is in its group's color and its art tinted toward it (one font object per group, copied from the template's
  `GameFontNormalSmall`); the tab shown keeps its group's art at the height of the others and is marked by the
  template's hover highlight, lit all the time in its group's color, with the template's white label (1.89.4, FRV-334:
  until 1.89.3 the template's taller selected art, which stuck out of the joined group); no group is orange or red, which the window keeps for warnings. Each tab is as wide as
  its name; the first one's top left sits at the window's bottom left (x 11, 2 px up into its edge). **A group's tabs
  are one piece** (1.89.2, FRV-333: [ Picks | Craft | Flip ]): right against each other, without a tab edge where two
  meet (the template's inner edge pieces at alpha 0, its tiled middle run to the button's edge, `TAB_STRIP.Join`) and a
  thin line in the group's color there; the group's first and last tab shown keep the outer edges; 3 + 14 px between
  two groups (3 px between all tabs until 1.89.1). The client measures every tab: while the row is wider than the window's 938 px,
  first the group gaps narrow (down to 4 px), then every tab's padding (down to -8): a label is never shortened and no
  second row starts. The window's clamp to the screen holds the tabs too (`SetClampRectInsets`, as deep as the tab size makes them). A new tab is one entry
  in `TABS` (`ui/table/Tabs.lua`) with its group (the planned Invest tab, FRV-322, goes into Market).
  * **Settings > Tabs** (1.89, FRV-330; the settings page's Tabs tab): one group per group of tabs (the Auction House window's too), in its color,
    with a checkbox for the whole group and one per tab; every tab is on by default and Defaults turns them all on
    again; saved as `tableTabs` (only what is off: `[id] = false`), which the Settings scope covers. A click shows or
    hides the tab at once: the strip is laid out again (a hidden tab takes no place, a group with none shown takes no
    gap either), and when the tab shown is hidden the window switches to the first tab shown, its Filters dialog
    closing with it. At least one tab outside the Auction House group always stays on: the last one's checkbox (and
    that of the group holding the last ones) is greyed, its tooltip says why; the tooltips of Buying, Selling and Cancelling say they
    are tabs of the Auction House window, so they never count as that tab. Saved data with no such tab on (an older build,
    an edit by hand) reads Picks as on (Craft without Picks). Opening a hidden tab (`/ffm upgrades`, `/ffm watchlist`,
    a click on an item elsewhere and a watch's chat link for Items) prints "<Tab> is hidden: Settings > Tabs" and opens nothing; a saved tab
    that is hidden, or Buy / Sell / Auctions saved by an earlier build, gives way to the first tab shown without changing
    what is saved
  * **Settings > Tabs > Tab buttons** (1.91, FRV-332): **Tab size** and **Font size**, each Tiny, Small, Medium (the
    default, the look until 1.90), Large or Giant, saved as `tableTabSize` / `tableTabFont` under the Settings scope
    and applied at once. A tab size scales the whole tab (its art, height and padding: 75%, 85%, 100%, 115%, 130%), a
    font size is the label's size on the screen (8, 9, 10, 12, 16 px). A font a tab size cannot hold is greyed with
    "Too large for Small tabs": Tiny and Small tabs hold up to Large, the others every font. A smaller tab size steps
    the font down to the largest it holds (Giant on Medium tabs, then Small tabs: Large), a larger one never raises it
    again. The row of tabs has to fit the window: a tab size whose row, with the tabs checked above (Buy, Sell and
    Auctions count, they show at the Auction House, so opening it never changes the size) at their narrowest and with
    the largest font the size holds, is wider than the window is greyed with the reason (Giant with all eleven tabs on);
    turning a tab on that makes the chosen size too wide steps it down. Saved values that break a rule (an edit by
    hand, the other scope) are drawn by the same rules
  * **Before 1.89** there were fourteen tabs in six groups without colors (mine Picks, Favorites, Watchlist, Ignored |
    what pays Craft, Vendor, Flip | selling Sell, Auctions | what next Learn, Farm, Upgrades | result Profit | look up
    Database). A saved tab of those opens its tab now: Vendor opens Flip, Favorites, Watchlist and Ignored open Items
    with that list (`FM.TableTabOf`; the saved `tableTab` is rewritten at load, the Vendor tab's sort dropped). Until
    1.71 the tabs were tinted panel buttons in a row under the title bar (blue / red / green / gold groups, 84 px each
    since 1.54), the tab shown greyed out as a disabled button; that band went to two more rows of the table (22, the
    same window height). Until 1.10 Craft was "Latest", Vendor "Vendor resell", Flip "AH resell", and a "Past 3 days"
    tab (averages of the last 3 days) existed; `r.track` still feeds the 3 day ranges in tooltips and picks. The
    **Materials** tab (sell a material or craft with it) is gone since 1.18: Craft prices every recipe with its
    materials at the AH price, and Picks plans with what you hold. A table saved on it opens on the default tab, its
    saved sort is dropped at load.
* At most 12 columns per tab, 932 px (`MAX_COLUMNS`, `W - 28`): Picks has 12 since 1.164 (FRV-622: Character after
  Type; 11 since 1.57, FRV-188: the status after Expected; 10 since 1.47, FRV-154: Amount; 9 since 1.35, FRV-67), the other tabs up to 8.
* **Buttons, tabs and boxes show their tooltips only while Shift is held** (1.224, FRV-937; the option "Tooltips only while
  Shift is held", on by default; a saved choice stays. 1.47, FRV-155: every tooltip behind Shift; 1.48, FRV-186: only the
  boxes'; 1.164 to 1.223, FRV-604: off by default). With the option on the tooltips of the marketplace, of its dialogs and
  of Buying, Selling and Cancelling in the Auction House are of two
  kinds. **On hover**: the rows (the row's item tooltip with them), the column headers, a pick's status icon, a text that
  is cut (its whole text) and the texts with numbers: the Profit tab's header (where its
  Held from the AH and Gold come from), the summary line, the age of the data, the picks you hid. **Only while Shift is held** with the mouse over them (FRV-155's rule): the buttons (Filters, Refresh,
  the gear and the `?`, Post, Max, Buy, Bid, Check all, Undercut scan, Cancel undercut, the ban icon of an auction, those of
  the dialogs), the tabs, the inputs
  (the search box, the budget row's Picks / Invest / Profit boxes and their money boxes, a pick's Amount while you
  type in it, the dialog's boxes), the dropdowns (Rarities, the profession, the character) and the checkboxes (the budget row's,
  "Auto-refresh", the dialog's), so a tooltip no longer covers what you click next or the box you type in; Shift pressed
  over such an element shows its tooltip at once (`MODIFIER_STATE_CHANGED`), Shift released hides it, and moving onto
  it with Shift already held shows it too, while Shift over a row or a header changes nothing. A row's Amount input is
  an input inside the row: over it neither the row's tooltip nor its own shows without Shift, the rest of the row
  shows the row's on hover. While an input of the table or of its dialog has the keyboard focus nothing shows at all,
  hover or Shift (Shift types capitals there), so a row tooltip never opens over the box you are typing in; an input of
  another window (the chat, the sniper's item box) does not hold the tooltips back. The clicks are unchanged: Shift+click on a row still snipes or
  links the item (a pick: adds its plan to the sniper, 1.167), Shift+click on a header adds a sort level, Ctrl+Alt+click makes a row's tooltip sticky, and a sticky
  tooltip stays until it is closed. Not under the rule: the readout of the Profit graph's dots (the character dropdown
  above it is a dropdown like the others: while Shift is held), the item tooltips in your bags,
  the sniper window and the settings panel. The footer of every tab with a table ends with "· hold Shift over a button,
  box or dropdown for its tip" (the same on each since 1.224; the Profit tab's keeps "hover a dot"). Since 1.98 (FRV-27) the footer says only
  the state (`FooterText(total, tab)`; until 1.97 a line too long for the window took a shorter
  form); since 1.209.4 (FRV-793) one too long for the window is cut at its edge (below). The settings' "Tooltips
  only while Shift is held" (Tooltips tab since 1.151, FRV-546; "Input tooltips only while Shift is held" until 1.223)
  (`tableShiftTips`, on by default) switches
  this on (off: everything on hover, and the footer has no hint). One helper holds the
  rule, `FM.TableTip(frame, show, kind)` (`FM.TableTipHook` for a frame whose template has scripts of its own) in
  `ui/Filters.lua`, the kind `"hover"`, `"both"` (on hover, drawn again as Shift changes: a listing's, see The item tooltips at the AH) or `"shift"` named by every call (none is an error, so a new element has to
  choose): apart from the graph's dots no tooltip of the window has an `OnEnter` script of its own. Not yet verified
  in game
* Texts stay inside their window (1.209.4, FRV-793, core/FitText.lua): a footer, title, summary, status or note longer
  than its room ends with "...", in the marketplace, its dialogs, the item history and the sniper window; hovering over
  it shows the whole of it, wrapped (until 1.223 while Shift is held with the option of the buttons' tooltips on). Where the
  line has a tooltip of its own, the whole text stands under it; a row's cut cells and steps come under its tooltip
  while Shift is held, also with the row tooltips off. Until 1.209.3 the Profit tab's footer ran 875 px and more past
  the window. `/ffm debug layout` prints every text past an open window's edge, "no text past ..." without one. Not yet
  verified in game
* The message under the list of Selling, Buying and Cancelling (1.253.4, FRV-1257; on Cancelling the footer, the only text
  there) is one point larger than the other small texts (`FM.LargerText`); one that fits its place only at the old size
  keeps that size, one too long for both is cut and has its tooltip. Its color on Selling and Buying says what kind it is:
  yellow (the column headings') why the button is off when you can do something about it ("A vendor pays more: ...", "Type
  a price.", "Not enough gold for the deposit"), white what lasts a moment ("Checking the price at the AH...", "The AH is
  busy (its throttle): a moment."), orange a warning ("Under half the cheapest listing", the AH's own question), grey plain
  information ("Price checked 3m ago."); what a post or purchase did keeps the colors it had. Not yet verified in game
* The list (1.98, FRV-27, ui/table/List.lua): the rows are Blizzard's scroll list (a `WowScrollBoxList` with a
  `MinimalScrollBar` right of it, a linear view, `ScrollUtil.InitScrollBoxListWithScrollBar`, `CreateDataProvider`) in
  place of 22 fixed row buttons. One element per line, each with its own height: a row and a section heading of Picks
  one row, a pick and its steps line under it one element two rows high, so the two never part. The wheel moves 3 rows
  a step (4 lines on Picks: two picks), as before; the bar shows only when the rows do not all fit, can be dragged and
  steps a row per arrow click. The footer's range counts the rows more than half in view ("21-42 of 214"; Picks counts
  its picks). Each tab keeps its place (`view.scroll[tab id]`: the first row in view by its id, how far into it, the
  height): a new pass, a feed import, another tab and back keep the rows where they were, scrolled to that row while it
  is listed, else at the same height; a list at its top stays at its top, whichever row comes first (1.99.6, FRV-360).
  A search typed, a sort (a header click, `FM.TableSortClick`) and a filter change (the Filters dialog, the filter row,
  Rarities, the profession and character dropdowns, the settings page's Minimum profit and outliers option) start
  the tab at its first row with the bar at its top (1.99.6, FRV-360: `FM.TableFromTop(tab ids)` forgets the place; a
  sort kept the first row in view until then, so "1-22 of 266" became "129-150 of 266"); an item opened from outside scrolls Items
  to it. Rows are filled for the element they show again on every Render, so frames are
  reused (`BuildRow` once, `FillRow` each time; the cells placed by `LayoutRow` in ui/table/Layout.lua). New rows let
  every frame go (a new data provider never reuses them): a pick's Amount you are typing in keeps its text and cursor
  in the frame that shows the pick afterwards (`ListUpdate`), and an input scrolled out of view ends without applying
  its number (`ReleaseRow`, the view's element resetter), as when its row showed another pick until 1.97. Not yet
  verified in game
* Why a tab is empty (1.98, FRV-27, `EmptyText` in ui/table/Render.lua, `FM.TableEmptyText`): one place for every
  tab. Before the first snapshot (1.115, FRV-415: `FM.trade.empty`) every tab but Upgrades, Auctions, Sell (what you
  hold needs none), Buy (its own words) and an Items tab with prices from another source says what to do ("Forever Free Market needs one
  deep scan of the Auction House first."): away from the AH "It starts by itself when you open the Auction House and
  again every 15 minutes while it stays open." ("At the Auction House, click "FFM: scan" or type /ffm scan." with "Deep
  scan when the AH opens" off, only /ffm scan with the "FFM:" buttons hidden, FRV-596; "The server allows the next one in 14:20, ..." after a scan stopped by closing the AH),
  that it takes a few seconds with the AH open, and which of Buy, Sell and Auctions show only at the AH; at the AH the
  scan's state or its wait in `FM.DeepScanRefusal`'s words ("A deep scan is already running: reading the list, 42%.
  Keep the Auction House open until it is saved."), drawn again each second (`FirstScanText` in ui/table/Layout.lua).
  The tab's own text that needs no snapshot follows: how to add an empty list's first item, Craft's and Learn's "No
  recipes", Farm without Questie. The footer says it in short ("No deep scan yet: it starts by itself when you open
  the Auction House."; never "click" while the automatic scan is on). Until 1.114 every list was blank then and the
  footer said "No deep scan yet: open the Auction House and click "FFM: scan"." After it, in this order: Picks with
  every kind excluded; Upgrades' own reasons (Pawn, its scale, gear data, scoring);
  "Computing..." while a pass runs (from 0.2 s on the loader says it instead, below); "Not computed yet: click Refresh." when you
  cancelled a first computing (1.252, FRV-1208, below); the own words of a Gear view, Buy, Sell, Auctions and Items' list of every item; an empty
  Watchlist, Favorites or Ignored list (how to add its first item); a search that matched nothing ("No match for
  "leather"."); filters that hid every row, named ("Everything here is hidden by your filters: Minimum profit, Is
  profitable.", the filters `BuildRows` saw drop a row, `view.dropped`); on Craft and Learn no recipe known
  (`FM.RecipesMissing` in trade/sources/Build.lua, its texts `FM.RECIPES_MISSING_TEXT`, 1.117, FRV-420), one of three
  reasons: "artisan" while none of ForeverArtisan's profession modules of the eight is loaded ("No recipes: none of
  ForeverArtisan's profession modules is loaded. Install or enable the ForeverArtisan_<Profession> AddOn of each
  profession you have ..."; until 1.116 it said ForeverArtisan itself had no data, though it is a required
  dependency), "none" while ForeverArtisan's entries of this character and its account record name no skill in any of
  the eight ("this character has none of the professions Forever Free Market reads (...). Open the window of each
  other profession it has once: what it can craft there counts too."; a miner always has recipes, 1.150; neither this nor
  "window" once such a window gave crafts, `windowCrafts`, FRV-638), "window" while a profession of the eight has a skill and no recipe read (ForeverArtisan makes the
  entry at login with an empty recipe list: until 1.116 that case said "Nothing here right now.") or no entry of this
  character exists yet ("No recipes known on this character yet. Forever Free Market reads Alchemy, Blacksmithing,
  Cooking, Engineering, First Aid, Leatherworking, Mining and Tailoring: open the window of each one you have once,
  ..."); on Learn while no trainer was seen (1.117, FRV-424, `FM.VisitsKnown` in trade/sources/Build.lua: a Trade Contacts
  trainer with a skill that needs one of the eight professions; Trade Contacts keep class trainers as "trainer" too): "Nothing to learn yet: a trainer's recipes show here after you opened that trainer once, a vendor's
  patterns after you opened that vendor (ForeverArtisan remembers both), and patterns on the AH after a scan." (with
  "ForeverArtisan_Contacts remembers both: install or enable it" while that module is not loaded; also under the first
  scan's text); on Flip what a flip waits for while the data is short (1.117, FRV-419, `FlipEmptyText` in
  ui/table/Render.lua, the numbers from `FM.FLIP` and `FM.LIMITS.detailHours`): the scans of the last 72 hours with
  the time they cover (`FM.ScanCover`) and the days of the 7 before today with a scan (`FM.ScanDays` in
  trade/calc/) against what an AH flip needs (24 records of the item within 72 hours, its buyers from 2 hours of
  scans) and a Vendor flip (prices on 3 of the 7 days before today, `FLIP.USUAL_MIN_DAYS` / `FLIP.USUAL_DAYS`, the
  days `UsualPrice` and `FlipSignals`' 7 days' price read, and a vendor you opened once): "Flips wait for more scans.
  So far: 1 scan in the last 72 hours; no scan on the 7 days before today." with the needs under it ("No AH flip
  right now, and Vendor flips wait for more days of scans." when only the days are short); with enough data and no
  vendor seen (`FM.VisitsKnown`: Trade Contacts or `R.vendorSeen`) "No flip right now. Vendor flips need vendors you
  opened once: ..."; else "Nothing here right now."; Farm without Questie and without an area in the level range (1.192, FRV-701, Farm below); on Picks why its plan has no pick (1.114, FRV-417,
  FRV-402, `FM.PICKS_COUNT_UI.Empty` in ui/table/PicksRow.lua), the first reason that applies: no recipe read on this
  character (what Craft says, `FM.RECIPES_MISSING_TEXT`; since 1.124, FRV-447, only while no character's recipes are
  read and Exclude crafting is off: Picks plans every character's crafts and flips, so an alt without professions
  gets the reasons below), too few scans for sales rates ("Too few scans yet: 2 scans
  over 40 minutes; sales rates need scans over about 2 hours, each at most 8 hours after the one before. Picks fill in as
  more scans come in.", `FM.ScanCover` in
  trade/calc/CraftRows.lua: the deep scans and feed imports of the last 3 days and their intervals up to 8 hours, as an item's
  sales rate counts them), the budget ("The budget is too small for any pick. Budget: 90% of your gold = 45c; your
  gold: 50c. Raise Invest in the row above, or come back with more gold."), Crafting diversity ("No pick fits these
  parameters now: Crafting diversity is full (hover the line above for why)."), only crafts whose station you cannot place
  now (1.226.4, FRV-952: "the crafts left need a station you cannot place now"), every good candidate no pick after
  all ("No pick fits these parameters now: hover the line above for why."), else "No pick fits these parameters now."
  (pointing at the line above only when its tooltip names picks that left the plan or the empty places' gold). The
  summary line names the same reason in brackets ("no pick fits these parameters now (too few scans yet)") and its
  tooltip explains it; until 1.113 the list always said "No pick fits these parameters now: hover the line above for
  why." and the tooltip had no reason for a plan without picks. Else "Nothing here right now."
* **The loader over a table** (1.112, FRV-406, ui/table/Busy.lua `ShowBusy`, `FM.TableShowBusy`; FRV-293's Upgrades
  overlay made one component for every tab): while the numbers of the tab shown are computed, its list (the header
  and the rows; not the filter row, the tab bar or the window's top controls) is dimmed and takes no clicks, wheel or
  hover, and a progress bar sits on it: centered, a third of the list's height from its top (two thirds from the
  bottom), 40% of its width, a blue fill in a dark rounded border with its text above it. It shows only once the
  computing has run 0.2 s (`BUSY_DELAY`: a quick one shows nothing; 0.5 s for a plan alone, made on the rows shown, so it
  does not flash up for one, 1.169, FRV-565, `FM.TradeBusyDelay`) and goes as soon as the table is ready; a pass behind
  it in the same frame keeps it up. What brings it up: Refresh, a ticked trigger of
  Auto-refresh (not one that only reads the plan shown again, 1.210, FRV-768) and, on every tab but Picks, the first view of a session; on Picks only a plan being made (1.184, FRV-721,
  `FM.PlanPending`). What it follows: Picks, Craft, Flip, Learn and Items'
  Watchlist, Favorites and Ignored lists the pass of trade/calc/Pass.lua ("Computing... 43%", `FM.TradeProgress`: its steps and the share of the one it is in, `FM.TradeBusySince`); Upgrades and the Gear views
  Pawn's scoring ("Scoring gear with Pawn... 611 / 3,338", "Waiting for the game's item data... 611 / 3,338" while only
  that is missing, 1.176); Farm its pass ("Computing farm spots... 43%",
  `FM.FarmProgress`); Learn's Level up list its route's search after the pass ("Working out the route... 43%",
  `FM.LevelBusy`, 1.166, FRV-629). A computing that cannot tell how far it is runs a block across the bar. Under the bar a
  small grey line says what started it, "Started by: a purchase" (1.226, FRV-950): the cause in the words of `/ffm perf`
  (`FM.CauseText`), of the pass (`FM.TradeCause`), of Farm's (`FM.FarmCause`), of Pawn's scoring (`FM.UpgradesCause`) or of
  the route's search ("the tab opened", the new pass's cause, or "a changed filter" for another mode). Sell, Auctions and
  Profit are drawn at once from data no pass computes, so nothing covers them; nor Items' list of every item (1.138,
  FRV-485: its prices pass runs in the background, its rows show at once and the rows on screen are worked out when
  drawn; until 1.137 the loader said "Working out prices... 2,000 / 7,674" over it). The chat's "the marketplace is computing,
  try again in a moment" stays for an edit that still gets through (an Amount typed in before the loader came up).
  Not yet verified in game
* **Cancel on the loader** (1.252, FRV-1208, trade/calc/Cancel.lua, the button in ui/table/Busy.lua; tests `cancelpass_test.lua`,
  `busyoverlay_test.lua`, and `farm_test.lua`, `upgradestab_test.lua`, `leveling_test.lua` for their own): a button under
  "Started by: ..." (right under the bar without that line). A click stops what the tab shown waits for, at once:
  * The pass (`FM.CancelTrade`: Picks, Craft, Flip, Learn, Watchlist, Favorites, Ignored): its result is dropped and
    the table is what it was, the same rows, plan, amounts, progress, frozen and set picks (a completed pick its plan step had
    let go is back, `TC.KeptPicks`). A pass queued behind it is dropped with it, and what waits for its end is told. In the one
    frame between the plan being made and the table being drawn a click does nothing: that computing is done
  * **It does not start again by itself** (`TC.stopped`, `TC.CancelGate`): not by the table's tick, the window opened or another
    tab. What it was owed for waits for Refresh as a cause does whose trigger was unticked (`FM.DataHold`, `FM.HoldInputs`).
    Refresh glows and its tooltip says "You cancelled the computing: newer AH data waits.", without newer data "You
    cancelled the computing.", or with what else waits ("Waiting for Refresh: settings changed.")
  * Refresh computes everything. A new deep scan or feed import and an input you change compute as ever while their
    trigger is ticked
  * **Buying goes on**: a purchase, a craft, a post, mail and your bags have the plan shown read again by a light pass, from the
    snapshot it was made with, also with a newer one there. It never ends in a new plan then: with room for another pick or something
    new to sell the plan stays, and where a pick can't keep its number or the gold doesn't fit, the change waits for Refresh.
    It waits too when the plan cannot be read again at all (a changed setting waits, no plan is shown)
  * The deep scan stays saved. Its line of the craft numbers' history is stored once: by the cancelled pass when it had come that
    far, else by the next one
  * The first computing of a session has nothing from before: Picks shows the plan saved at logout, else every tab says "Not
    computed yet: click Refresh."
  * Upgrades and the Gear views (`FM.CancelUpgrades`): the rows scored so far stay, the footer says "scoring stopped at 611 of
    28,111", an empty list "The scoring was stopped at 611 of 28,111: click Refresh.". Changed gear and a level-up wait for Refresh
    too; a newer snapshot or a changed filter scores again
  * Farm (`FM.CancelFarm`) keeps its spots, Level up (`FM.CancelLevelRoute`) its route, each until Refresh, a changed choice or
    new numbers. Each tab's computing holds for itself: a pass you cancelled does not keep Farm from its first look
  * Its timing record has the flag `z`: `/ffm perf` lists it as cancelled and leaves it out of the counted passes
  * Not yet verified in game
* Tab tooltips (1.98, FRV-27, `TabTip` in ui/table/Tabs.lua, on hover): every tab button says what the tab is and how
  its numbers are worked out, the sentences the footer had until 1.97 (Picks' "# = a day's profit, Expected = one
  listing of all of it", Craft's materials and PPD, Flip's three strategies and the Vendor flips' rules, Farm's pace;
  since 1.117 Craft's vendor materials priced from the vendors you opened and Learn's recipes after a visit, FRV-424,
  and Flip's data a flip needs first from `FM.FLIP`, FRV-419);
  Items' (`FM.DatabaseTabTip`) adds the list shown, Auctions' is its own (`FM.AuctionsTabTip`). The footer says only
  the state: the rows shown, what the filters hide, Farm's level and paces, and the Shift hint. A row's tooltip opens
  beside the mouse pointer (`ANCHOR_CURSOR_RIGHT`, 16 px right; the Upgrades rows too), next to where you look and never over the row
  (it sat right of the row, past the window's edge, until 1.97)
* **The item tooltips at the AH** (1.224, FRV-938; `ui/ah/ItemTip.lua`): a row of Buying, Selling and Cancelling and a line
  of the listings right of them show the item's own tooltip, the "of the ..." variant's for such gear, at the right edge of
  the Auction House window at the row's height, as Blizzard's tabs do; our lines come below it, without repeating its name.
  Until 1.223 it was our text alone, beside the pointer
  * An item the client had not loaded is drawn again when its data arrives, with the client's own lines alone; ours are
    added again after it, and since 1.226.5 Pawn's too (FRV-961, `FM.ItemTooltip` in `ui/Tooltip.lua`: a `hooksecurefunc`
    on `GameTooltip:RefreshData`, for the Upgrades rows, both Gear views and the buy window as well). The client is not
    asked for the item again, so an item whose data never arrives is not drawn over and over
  * **Shift** adds what the clicks do and, right of the tooltip, the item you wear (always there with the game's own "always compare" on)
  * **One item twice:** while you wield a two-hander the game compares a hovered one-hander also with one from your bags,
    which looks like the same item a second time. At the AH that second tooltip is hidden, on Blizzard's tabs too
    (`FM.AHHidePaired`); anywhere else in the game it stays
  * Not yet verified in game
* Search box (1.36, FRV-26): Blizzard's `SearchBoxTemplate` (a magnifier, "Search" until you type, a clear button),
  140 px; until 1.35 a plain box with "Filter by name" above it (the filter row and everything under it moved up by
  that label's 14 px: `FILTER_Y` -74, `TOP` -134). Each tab keeps its own search text for the session (`view.search`
  in ui/table/Base.lua): a search typed on Craft no longer filters Farm (by area, mob and zone) too; switching tabs shows the
  tab's own text. Sticky row tooltips still look their row up without it.
* Filter row: on Picks, Craft, Flip (1.74, FRV-259) and Learn, right of the search box, **Filters** (1.29, FRV-89; until
  1.78 also **Global filters** and **Use global filters [ ]**, FRV-277); on Picks, Craft, Flip and Learn (1.80, FRV-290)
  **Rarities** right of Filters, on Vendor right of the search box (1.78, FRV-278, below); the buttons on the right line up from the refresh icon (Blizzard's
  `RefreshButtonTemplate`) to the left, only the shown ones (`LayoutFilters`): the character and the profession dropdown
  (Blizzard's `WowStyle1DropdownTemplate`; Craft, Picks, Learn; the character since 1.164, FRV-622, below) and, on Picks only, the **Picks formula** dropdown left of it (1.103,
  FRV-369, below), on Learn's Level up list the route's **mode** (1.166, FRV-629, Level up below). On Picks "Invest [X] % across [Y] picks" sat left of the
  dropdown from 1.20 to 1.34 ("% to invest" before); since 1.35 (FRV-95) the budget has a row of its own (Picks
  below). Until 1.28 the options sat in the row as checkboxes: "Above current skill" +
  "Max. above current skill" (Craft, Learn), "Not learned" (Craft, Picks; until 1.13 "To learn"), "Ignore vendor" and
  "Ignore stock" (Picks). From 1.20 to 1.29 an "Ignored (n)" button in the tab row right of Favorites switched every tab to its ignored rows ("Show all" back); since 1.30 (FRV-83) **Ignored (n)** is a tab of its own there, see Favorites and Ignored below. Since 1.13 "Profitable" is gone, and "No outliers" and "Min profit" moved to the settings panel
  (Options -> AddOns -> Jim's Forever AddOns -> Free Market).
* Sorting: click a header = sort by that column alone (again = flip it), Shift-click = add it as the next sort level
  (again = flip that level); with 2+ levels each sorted header shows its number. Saved per tab in
  `settings.tableSort[tab] = { list = { { col, desc }, ... }, sig = column titles }` (1.10's `{ col, desc }` is
  converted; a saved sort whose column titles no longer match goes back to the tab's default).
* Column names (1.14): **PPG** = profit per 1g invested, **PPD** = profit per day (1.231, FRV-1144, Craft below;
  PPH, profit per hour of crafting, until 1.230), **Min. price** (was
  "Min item sell"), **On AH** (was "On AH now"); every short header explains itself on hover. The price you list
  at is **List at** in every header and tooltip (1.18; before also "Sell now" on Favorites and "Sell at" in row
  tooltips).
* **Craft** columns: Item, **Character** (1.99, FRV-12, below; right of Item since 1.164, the last one until then),
  **PPD** (1.231, FRV-1144; PPH since 1.12), PPG, Max mat buy, Min. price, On AH, C/8h, C/24h. A recipe still to learn
  shows its name grey, a blue "learn" and what learning it costs next to it (1.18; 1.13 to 1.17 a "Recipe cost"
  column, empty for every learned recipe); sorting by that cost is on the Learn tab.
  Recipes still to learn follow the tab's filters (Filters below): "Include not learned recipes", "Over skill level",
  "Over character level", "Over reputation level" (unchecked by default: a recipe whose every way needs a standing you
  do not have is not listed, FRV-325). "Include not learned crafting stations" (unchecked by default, FRV-362) acts on
  every recipe, learned ones too: one that needs a crafting station you do not have is not listed (Crafting stations
  above). **Profitable** (1.80, FRV-291, "Is profitable" until 1.173; first in its filters, checked by default): only the
  crafts that earn, at least the settings page's minimum profit per item (until 1.80 that minimum alone made Craft list
  only what earns); unchecked, every craft, losing ones and those without a known profit too, their negative PPD and
  PPG in red (the minus and the numbers; the coin letters keep their colors), so sorted by PPD or PPG the smallest loss
  comes right after the crafts that earn, and the footer says "losing crafts too". **Skill up** (last in its filters):
  only the recipes of at least that skill-up color (Skill-up colors above), the footer says "skill up Yellow and up".
  **PPD** (`FM.ProfitPerDay`, trade/calc/Learn.lua) = the profit of what you sell of the item in a day / (1 + the hours of
  crafting that takes). What you sell in a day = its buyers a day (`row.buyersDay`, `FM.Buyers`) x `FM.PAYBACK_PACE`
  (0.375) x your own pace (`row.ownPace`, Learn below; 1 while it is not known), the pieces of Learn's "Adds per day". So
  a quick craft is worth what its buyers pay, an hour of crafting halves it, and a craft of many hours falls towards its
  profit per hour: at a pace of 23%, 5g a piece with 50 buyers a day is 21g 47s at 3.5 s a craft and 12g 55s at 10 minutes.
  A losing craft shows its loss a day without the time (a slow loss is no better than a quick one), nobody buying 0, and
  a price, buyers or craft time not known a grey "?", sorted last both ways. The row tooltip says what it is made of
  ("4 a day, 43 min of crafting") or why it is not known. PPH, until 1.230 the profit of an hour full of crafts, put
  items on top that nobody buys that often (506,678g for boots that sell once in five days); a sort saved by it sorts by
  PPD (the column's `was`, `SortState`). The only PPH left is the Picks formula Maximize PPH. Seconds = the recipe
  spell's cast time
  (`C_Spell.GetSpellInfo(recipeID).castTime`, the recipe ID is its spell ID, `craft.spell` from ForeverArtisan's
  `r.id`) + 0.5 s between crafts; "?" when the spell isn't known (sorted last). Since 1.33 (FRV-69,
  `FM.CraftRowSeconds`) the seconds also count crafting the materials the row crafts (their cast time per unit, as
  far as it is known), none for a bought one. Default sort: PPD. The craft tooltip shows the craft time (with the
  materials' part) and the time per 1g of materials.
* **Your other characters' professions** (1.99, FRV-12, `FM.CraftCharacters` in scan/Characters.lua,
  `FM.BuildSources` in trade/sources/Build.lua): while "Count my other characters" is on (Settings > Marketplace >
  Characters, default on), Craft, Learn and Picks also list the recipes of your other characters of this realm and
  faction, as ForeverArtisan read them when each opened its profession window (another realm or faction, and a
  character removed with `/ffm forget`, are never read). The professions ForeverArtisan knows a character has but whose
  recipes it never read stand under the profession dropdown ("Recipes not read yet: open the window once on",
  "Tailoring: Bankalt"). Which of them count and who is named: the character dropdown, next. Another character's recipe uses its own skill (skill colors, "learnable now", Over skill level) and level
  (as its last login saved it, else ForeverArtisan's), and its specializations as its last login saved
  them; its standing is not read, so a recipe that needs a reputation counts as not allowed ("Bankalt's standing is not
  known"). Picks takes their recipes as candidates; such a pick's steps start
  "On Bankalt: buy ...  >  make ...  >  list ..." and name the materials from Bankalt's side: its own are "your bags",
  with "Stock of all characters" yours and your other characters' a mail ("mail 20 Wool Cloth from Elfiehu to Bankalt"; the
  tooltip's material lines stay your view). Such a pick uses Bankalt's own materials first, then theirs, and a later
  pick uses what it left: with 50 Wool Cloth on each of you, Bankalt's pick for 30 uses its own and your next pick
  your own (1.99.5, FRV-354). A level not known yet is no limit. Ctrl+click on another character's recipe says to log in on it. The
  materials it uses and crafts are the ones FRV-11 counts; a material it crafts is one of its own recipes. A vendor's
  pattern that the character who opened the vendor already knew ("Already known" in the lines ForeverArtisan saved)
  stays a way to learn for your other characters (1.99.5, FRV-354; until then it was none for anyone). Off, only your
  logged-in character's count
* **The character dropdown** (1.164, FRV-622, `trade/Crafters.lua`): right of the profession dropdown on Picks, Craft and
  Learn: **All characters**, then every character of this realm and faction that counts (above), by name in its class
  color. The default is the character you are logged in with; the choice is the character's own, like every filter
  (`tableChar`). The profession dropdown left of it lists each profession any of your characters has, once (until 1.163
  another character's was an entry of its own, "Tailoring (Bankalt)"; such a saved choice reads as the profession).
  * **One character chosen:** only its recipes and professions count, at its own skill, level, specializations and
    standing. Craft lists what it knows (and what it could learn), Learn what it can still learn, also when another
    character knows it already, Picks plans only its crafts; the gold and the purchases stay the logged-in
    character's. Units it holds of a product only another character makes stay a Stock pick. Vendor
    resells and flips need no character and stay
  * **All characters:** a craft or recipe counts when any character passes the tab's filters at its own numbers
    (`FM.CrafterOut`: Over skill level, Over character level, Over reputation level, Include not learned crafting
    stations, Skill up); a level not known is no limit, a standing not known counts as not met, as before. One that
    knows the recipe comes before one that would learn it; Learn leaves out what any of them knows
  * **Character column:** right of the name on Craft and Learn, right of Type on Picks, always shown, in class colors:
    "Shapri", "Shapri, Elfiehu", "Shapri and 2 more"; "-" where nobody crafts or learns (flips, vendor resells). The
    order (`FM.SortCrafters`): the character you play; the better placed one, by the map it was last on (saved as
    `charInfo[key].map` on a zone change): for a craft, and a recipe whose pattern is on the AH, one in a capital city,
    for a trainer's or vendor's recipe one in its zone, then on its continent; the higher profession skill; the name.
    The first one is the one the row and the pick are worked out for (its skill color, cooldowns, stock, "On Bankalt:")
  * **Row tooltip:** "Can be crafted by" / "Can be learned by" and a line per character, "Elfiehu · level 60 Hunter ·
    Cooking 300", one character alone on one line; for another character "Recipes read 3d ago" under it
  * Not yet verified in game
* Materials in Craft's row tooltip (1.33, FRV-69; laid out as in 1.94, FRV-68, see "One layout for a craft's row
  tooltip"): a material you can craft shows its AH price in the price column and `(craft price 14s 77c)` in the source
  column, the cheaper of the two green, and under its line why the dearer route is taken: `crafted: buying 17% dearer`
  (or `too few on the AH for a batch`), `bought: buying 2% dearer, saves 3s per unit`. Until 1.93 the line said it:
  `craft it, buying costs 17s 25c (buying 17% dearer)`, `AH (craft price 14s 77c: buying 2% dearer, saves 3s per
  unit)`.
* **Learn** = every recipe still to learn, losing ones too (1.18 layout): **Recipe** first (icon, quality color, no
  "learn": every row is one), **Skill** (until 1.17 "Min": the lowest skill of its routes; white when you have it,
  red when not; a grey "*" after it when the skill is estimated, 1.99.6, FRV-359, below), **Cost** (the cheapest route, `row.learnCost`; grey = the last seen price of a pattern that is not
  on the AH now; with a reputation route the route plus the recipe, below; a vendor paid in items their price on the
  AH, or "30 Merchant's Favor" when they have none, 1.157, FRV-533, below), **Pays back** (crafts until the recipe has
  paid for itself at the profit per craft of its weighted week, below, and after it in grey the days that takes, "(4 d)",
  `row.paybackDays`, below; "never" without a profit, grey when from a last seen price), **PPD** (1.231, FRV-1144; PPH since
  1.99.6, FRV-361: Craft's column, of the week's profit a craft; grey "?" without a profit, buyers known or a craft
  time), PPG of the week (PPG 7d, the PPG over the last 7 days `row.p1g7`, until 1.99.5, still computed
  for the row tooltip), Where to get (a way with a price now beats one without, then a trainer or vendor beats a pattern on the AH, then the
  cheapest; a pattern shows "Pattern on the AH", its price is Cost; a pattern that only drops what drops it, 1.157,
  FRV-535, below), then **Profession**, only while the dropdown says "All professions", and
  **Character** last (1.99, FRV-12, below); Where to get takes the width of the hidden ones. A green arrow marks the recipes the picks would take once you have the
  skill (`FM.trade.pickLevels`, up to 3, the "Level for" rows of Picks until 1.17); its tooltip says why. Default
  sort: PPD, the most first, then the lowest skill (1.231, FRV-1144; PPH since 1.99.6, FRV-361, whose `sortVersion = 1`
  drops a sort saved before it once; PPG now until 1.99.5); a row without PPD sorts last both ways.
  Its filters (Filters below): **Profitable** first (1.80, FRV-290; unchecked by default, the list until then;
  checked, only the recipes whose craft earns, `FM.LearnPays`: a PPG of at least 1c by the numbers shown and, with a
  week, a profit on 80% of its weighted days; unchecked, the footer says
  "losing ones too", 1.98, FRV-27; then the recipes of trainers not opened yet, below, 1.153, FRV-534), then "Over skill level" and "Over character level" with their caps
  and "Over reputation level" (checked by default: recipes whose every way needs a standing you do not have are listed,
  their requirement red in Where to get; FRV-325), at the top level (the tab holds only recipes still to learn). **Rarities** right of Filters (1.80, FRV-290), as on
  Craft: by the quality of the item the recipe makes. Hover = the craft tooltip with every route (its skill, and the character level
  it needs, red above yours) and the 7 days; right-click = the menu below (Track leads to the teacher).
  **Last 7 days** (1.204, FRV-746, measured in FRV-724: `trade/Week.lua`, `FM.RecipeWeek`), the tooltip's block: what a
  piece sold for, its materials, the profit after the AH cut, the PPG, and "In profit on 6 of 7 days (weighted 90%)".
  It is one **weighted week**, the averages of the 7 days before today in which the last 3 count double:
  * Each day is worked out with that day's own prices. The product's and a material's price of a day is the average of
    the cheapest price over that day's scans (until 1.210.2 the day three days ago, whose older scans are already in its
    daily rollup, counted only those: one odd night scan could be its price, FRV-786). A material counts at the cheapest
    of a vendor that always has it, the AH that day and crafting it with a recipe one of your characters has learned (from bought materials, one level, never
    an item with a cooldown such as the Salt Shaker). All per piece, at what one craft makes on average
  * One odd listing does not make a good day: a day's price of the product counts between 50% and 125% of its usual price
    (FRV-776: an item first listed at 40g whose buyers pay 5g). A material's AH price of a day counts at most twice its
    usual price (FRV-885, `FM.WEEK.COST_CLIP`: one scan with a single listing at 100g among 24 made its average 41 times
    the price), with no lower bound: a day it was cheap is a day you could buy it
  * A day on which the product or one material has no price does not count. With fewer than 3 days that count the block
    says "Not enough price history yet (3 days of the product and every AH material)."
  * The percentage is the share of the weighted days that made a profit: a loss yesterday costs 20%, one a week ago 10%
  * Until 1.203 a material a vendor sells always counted at the vendor's price, and one you can craft at its AH price:
    Black Dragonscale Helm read 591g of materials for the 91g it cost (Pristine Scale: 50g at the vendor, under 1g on
    the AH)
  * Learn's own numbers come from it since 1.205 (FRV-749, below); Picks, Craft and Level up use this hour's prices

  **Blueprints** (1.126, FRV-454): the Camping recipes you have not learned (a crafting station's Blueprint, such as
  Blueprint: Sewing Machine) are listed like any recipe to learn: the product is the station item at its AH price,
  its materials priced as for every recipe, Pays back the Blueprint's price over the profit per craft ("never" when
  crafting one costs more than one sells for). The search finds such a row by the station's name ("sewing") and by
  the Blueprint's ("blueprint"). Its tooltip names the route "Blueprint on the AH" and says what the station is for:
  "Lets you craft your own Sewing Machine instead of buying one (4g 33s). Needed by 3 of your recipes (best:
  Devilsaur Leggings, +12g per craft)." (your learned recipes of that character that need it), and in orange "Buying
  one is cheaper now (its materials cost 5g)." when its materials cost more than one on the AH.
  **Reputation routes** (1.142, FRV-509, FRV-510: `trade/RepRouteData.lua`, `FM.RepRoute` in `trade/sources/Reputation.lua`,
  `FM.LearnRoute` in `trade/calc/Learn.lua`, `FM.TipRepRoute` in `ui/RowTips.lua`): a recipe whose every way to learn it
  needs a standing you do not have (listed while "Over reputation level" is checked) and whose faction takes turn-ins
  of an item the AH sells (Timbermaw Hold: Blackmaw Pouch, 5 for 100 at Ekkal in Azshara from Friendly 1,900 to
  Honored; Cenarion Circle: Encrypted Twilight Text, 10 for 100 at Bor Wildmane in Silithus; Thorium Brotherhood:
  Dark Iron Residue from Friendly to Honored at Master Smith Burninate, Dark Iron Ore and Blood of the Mountain at
  Lokhtos Darkbargainer) counts the route that buys the standing:
  * The standing as numbers: `C_Reputation.GetFactionDataByID` (`currentStanding` between the standing's thresholds,
    which must be `FM.REP_START`'s, else no route), the logged-in character's read live and saved per character
    (`standings` in the data), another character's from that save; the reputation missing is the standing's start
    less the value now ("Friendly 1,900 / 6,000, 4,100 to Honored")
  * The turn-ins: each turn-in's reputation with the character's Legacy perk Diplomat (above), rounded down; from the
    value now, at each point the row of the table that counts there and costs least per reputation point at its
    cheapest listing, up to its end or the standing; a stretch where no row is known to count takes the cheapest
    anyway and marks the route not confirmed; a faction's one-time first turn-in that the logged-in character has not
    done (`C_QuestLog.IsQuestFlaggedCompleted`, Timbermaw's 150) is the first one
  * The cost: the units less what the character holds (bags, bank and mail; another character's as last read), bought
    up the others' listings of the newest snapshot, the units beyond what is listed at the dearest listing seen
  * On the row: Cost is the route plus the recipe at the standing reached (a vendor's 10% off from Honored, whichever
    character's visit saw the price; `FM.RoutePriceAt`), Pays back the crafts until both are back, and Where to get
    the requirement in orange with what is still to buy, "needs Honored with Timbermaw Hold: 205 x Blackmaw Pouch".
    `row.learnCost` stays the recipe's own price, so Picks plans and Craft's columns are as before (Craft's row tooltip
    of the same recipe, listed while its "Over reputation level" is checked, is the same row and shows Learn it with the
    same route, but counts the payback at the price now and has no "Adds per day", where Learn's counts the week,
    FRV-749); a recipe whose standing has no numbers, or whose turn-in
    item is not on the AH, stays as before (red, today's Cost)
  * The tooltip's **Reputation route**, under Learn it: the steps ("Buy 205 x Blackmaw Pouch up to 44s 30c (90g 82s) >
    turn in 5 at a time at Ekkal, Ruins of Eldarath, Azshara (41 turn-ins) > Timbermaw Hold Honored > buy Pattern: ...
    at Meilosh, Felwood (1g 98s) > paid back after 4 crafts (about 8 days)"), the standing, the turn-ins, the route's
    cost against its cost at the cheapest listing and the units listed, the recipe, **Also unlocks** (the other
    recipes of the same character the same faction locks at that standing or a lower one that earn something, and
    the days the route and all their recipes take to come back together), in orange "Only 666 listed now, the rest
    counted at 64s 99c", in red "The turn-in needs level 55" under the quest's level, and in grey "Turn-in numbers
    from before Forever, not confirmed here yet" while a row is not confirmed on Forever (each but Timbermaw's now)
  * The days (`FM.PaybackDays`, every Learn row with a payback): the crafts x the units a craft makes / (0.375 x the
    made item's buyers a day, `FM.Buyers`): three listings a day of half the 8h buyers, 75% of each sold
    (`FM.PAYBACK_PACE`, FRV-494, measured on the maintainer's sales); none without buyers. In the tooltip's Cheapest
    line too, "pays back after 4 crafts (about 8 days)". Times your own pace where it is known (below)
  **The week, not the hour** (FRV-749): learning a recipe pays over days, so a row with a weighted week
  (`row.week`, `FM.RecipeWeek`) takes Pays back, PPD, PPG, "Adds per day" and Profitable from the week's profit a piece
  (`FM.LearnProfit`, x `FM.CraftYield` per craft), and the sorts follow; one without a week (under 3 days of prices)
  from the price now. Craft (its tooltip of the same recipe too), Picks and Level up keep the price now: `row.profit`,
  `row.p1g` and `row.payback` stay it.
  * The tooltip's Result per craft has both: "Profit: 10g 07s (last 7 days) · now -5g 05s", so does PPD, and PPG
    with Extended Result tooltip
  * The price now 5% or more under the week's sale price (`FM.LEARN_PRICE`), in green: "Price now is 19% under its week:
    make now, list later"; more than 30% under, in orange: "...: it may have fallen for good" (FRV-724: such a price came
    back within 5 days in 34% of the cases, one at 70 to 95% in 72 to 79%)
  * In profit on under 80% of the weighted days (`FM.WEEK.SHARE`), in orange: "In profit on 3 of 7 days (weighted 43%):
    under 80%, not counted as profitable"
  **Your own pace** (FRV-752): `FM.PAYBACK_PACE` is the pace of a seller who is always listed. `FM.OwnPace` measures which
  part of it you reach: over the last 14 days, of the items a character of yours has a recipe for and posted 3 times or
  more (single auctions; a stacking product's buyers would drown the gear's), the units you sold over those the rule
  counts from each item's first post in the window to now; nothing with fewer than 5 such items or 50 units sold, 10% to
  100% (`FM.OWN_PACE`). The pass measures it once per step of the rows' time (`FM.OwnPaceNow`, `FM.RowsStep`, What a pass
  computes; once an hour until 1.209; `FM.trade.ownPace`, `row.ownPace`,
  both kept with the rows by a pass that makes only the plan).
  The days of Pays back (and of a reputation route) are the rule's over that factor; the crafts do not change, nor does
  Picks' own 3 days. The tooltip's Learn it says both: "Adds per day: 3g 10s at your pace (38% of always listed: 8g
  15s)", "8g 15s if always listed" while it is not known. Measured on the maintainer's data: 38% since 15 Nov (FRV-724),
  32% of 27 items on 2026-12-20
  Recipes only a vendor's pattern tells of (1.52, FRV-199, `trade/QuestieVendors.lua`, `trade/sources/`):
  * ForeverArtisan lists the recipes its profession window showed, and on Forever that window leaves some out while
    they are unlearned (Turtle Scale Gloves: sold by Pratt McGrubben and Jangdor Swiftstrider, in no list, learned or
    not). Such a recipe is built from its pattern (a vendor's you opened, else one QuestieDB names): since 1.130
    (FRV-458) from the game's own data of the recipe the pattern teaches (`trade/PatternData.lua`: the made item, how
    many one craft makes and the materials, by item ID), named by the game in your language. A pattern the data does
    not have: the lines ForeverArtisan_Contacts saved at the vendor, else the game's tooltip of the pattern item; the
    line "Use: Teaches you how to craft X." names the made item, the line after it the materials ("Thick Leather (6),
    Turtle Scale (8), Heavy Silken Thread"), each found by its name among the items the market saw and
    ForeverArtisan's materials; an unknown name = no recipe, one made item per craft (the lines do not say more). Its
    tooltip and rows are those of any recipe to learn
  * Once you know it (1.55, FRV-208) it is a learned recipe made from the same lines: Craft lists it, Picks can plan
    it as "Craft and sell" or "Craft and wait", Learn no longer lists it (until ForeverArtisan lists it itself at its
    next look at the profession window). You know it when:
    * your profession window lists it (1.55.1). Forever's window shows only the recipes you know, so every time one
      opens, the learned recipes in it that ForeverArtisan does not list are kept for the character, by name with
      their recipe ID (for Ctrl+click), and stay known after a `/reload`. The name counts, whichever pattern taught
      it: the game has two recipes named Turtle Scale Gloves (10509 from pattern 8385, the one vendors sell, and
      439118 from 217271), and with the tooltip check below alone 1.55.0 kept the maintainer's a Learn pick while his
      window listed it. Someone else's window (a linked profession, a guild's, an NPC crafting for you) is never read
    * you learned it this session (`NEW_RECIPE_LEARNED`: its recipe ID comes with it)
    * Since 1.170 (FRV-638) the window's word also counts for a recipe ForeverArtisan lists as not learned yet, and a
      learned recipe in no list at all (Skinning's Camp Chair, Fishing's Fish Bowl, Herbalism's Incense Candle,
      Enchanting's rods, wands and oils, a recipe newer than the lists) is a craft made from what the window says of
      it (`windowCrafts`, below): open the profession's window once. It has no skill-up colors, and Learn never had it. Unlearn the profession and its crafts
      leave at the next pass
    * the live tooltip of one of its pattern items says "Already known". A pattern item whose data the game has not
      loaded yet tells neither (until 1.55 that read as "not known"): it is asked for, and the marketplace computes
      again when it arrives

    Learning a recipe, a profession window after which ForeverArtisan lists more learned recipes or that lists one it
    does not, and such an item arriving each compute the tabs again a second later; a held Picks plan stays, and
    Refresh's tooltip names "a recipe you learned" among what changed since the plan
  * A recipe nothing teaches (no trainer, no vendor you opened, no pattern on the AH) gets the vendors QuestieDB names
    for its pattern that are friendly to your faction: Where to get "Pratt McGrubben, Feralas, not visited yet", Cost
    "?" and the tooltip "price not known yet ... not visited yet (QuestieDB)" (QuestieDB has no prices), the skill and
    level from the pattern (the client's data, else its tooltip; else estimated, below), and Track to the vendor
    (QuestieDB's spot, Questie's zone table for the map). Picks never plans such a recipe: it needs a known price.
    Once you open the vendor, ForeverArtisan_Contacts' route with its price is the one used
  * A trainer's recipe of a trainer you have not opened yet (1.153, FRV-534, `Consider` in `FM.BuildSources`): a recipe
    ForeverArtisan lists as not learned (it lists a profession's unlearned recipes with their materials) that has no
    way to learn it (no trainer or vendor you opened, no pattern on the AH, no vendor QuestieDB names), that no
    pattern item teaches (no item of `FM.PATTERN_SPELL` has its spell) and whose spell is one of vanilla's (under
    `FM.TRAINER_SPELL_BELOW`, 100,000) gets a way of the kind trainer marked `unvisited`: no price, the skill estimated
    (`est`, above). Where to get "a Blacksmithing trainer, not opened yet", Cost "?", the tooltip "price not known
    yet ... skill 45 (estimated), not opened yet", no Track (no place); Picks never plans it. Forever's own trainer
    recipes (spells from 1,200,000) and the other spells from 100,000 get none: the client's data cannot tell them
    from leftovers of another game version, they show once their trainer was opened. Learn's footer names them once
    per profession: "72 Blacksmithing recipes are taught by trainers you have not opened yet". Until 1.152 such a
    recipe had no row: the maintainer's contacts held one Blacksmithing trainer (22 recipes up to skill 50), so 72 of
    vanilla's 94 Blacksmithing trainer recipes were missing
  * A vendor's pattern paid in items or in a currency (1.157, FRV-533; ForeverArtisan_Contacts' `cost`, a list of
    `{ item, amount }`, until then no way to learn at all: Guard's Chain Belt said "not visited yet" next to a vendor
    already opened) is a way to learn like any other, its costs next to its gold price (`route.costs`, `route.gold`).
    An item the AH sells counts at the price of buying that many now (15 Carved Centaur Totem at Gorhak, who asks for a
    standing with the Magram Clan Centaur too): Cost, Pays back and the picks use it, the tooltip says "2g 98s (15 Carved
    Centaur Totem)", the pick's step "learn at Gorhak (15 Carved Centaur Totem, 2g 98s)", and a row click searches the
    totems too. A cost without a price (Merchant's Favor; totems of which fewer are on the AH now than asked for, also
    when an earlier scan had a price) is not turned into gold: Cost reads "30 Merchant's Favor", Pays back "?", and Picks
    leaves the recipe out ("its plan costs 30 Merchant's Favor at Stondry Darkhammer"). A way with a price, also the
    pattern on the AH, goes before it. Goods paid that way are still no vendor offer for materials
  * A pattern that only drops (1.157, FRV-535): a recipe whose pattern item the client's data knows
    (`FM.PATTERN_SPELL`) and that nothing else teaches (no trainer, no vendor, opened or not, no pattern seen on the AH)
    gets one way of the kind `drop` from QuestieDB's `npcDrops`, `objectDrops` and `questRewards`: no price (Cost "?"),
    the pattern's own skill. Where to get "drops from Gilnid (The Deadmines)", "drops from A and B", "drops from A, B and
    15 more", for a quest "quest: Costly Menace (Hillsbrad Foothills)"; the tooltip lists up to five with their zones;
    Track leads to the first one's spot ("Drops the recipe of <item>."), none in a dungeon (no spot there); Picks leaves
    it out ("its plan only drops: Gilnid (The Deadmines)"). The zone is the area with the most of its spawns. Left out: a
    mob or chest without a spawn in QuestieDB, a quest only the other faction can do, and recipe spells from 100,000 to
    1,200,000, leftovers of another game version (of the 38 patterns there that only drop, none was ever seen on the
    AH; 308 of 366 below and 192 of 291 above were, measured 2026-12-13). Of two recipes for one product, the one with
    another way is the row (Essence of Earth)
  * A dropped pattern's chance (1.214, FRV-799): with other players' counts (Farm, below: Forever Drop Tables Data
    installed and its setting on) the mobs they saw drop the pattern come first, the best chance on top, also a mob
    QuestieDB does not name (named from its spawns, else by the counts and the map they killed it on), then QuestieDB's in
    their order; still five and "and N more". Where to get: "drops from Gilnid (The Deadmines, 1 in 25 kills)", "drops
    from A (1 in 10 kills), B (1 in 20 kills) and 3 more".
    * **Chance per kill** (`FM.FarmPlayersItem`) = the share of the kills that left a lootable corpse x the share of the
      looted corpses that held the pattern, all group sizes together, as the AddOn's own `GetChance` counts it. A number
      only from 20 looted corpses and 3 drops; a mob with fewer is named without one, after those with a chance
    * **Tooltip**, under each such mob: "1 in 25 kills, by 100 looted corpses of other players; about 25 minutes at Farm's
      default pace (60 kills an hour)". The pace (`FM.FarmMobPace`) is yours of everything you killed in the farm log's
      cells that hold a kill of the mob ("your pace there") once they hold 30 minutes, else Farm's default (60 kills an
      hour, an elite 25); never over what its spawn points give ("at 24 kills an hour, all its spawn points give"). "a
      dungeon mob" and "a rare or a boss" have no time: Farm has no pace for them. The counts' credit is the last line
    * Track leads to the first of these mobs when its spot is known, else as before
    * The row tooltips of Items read the same chances (1.215, Items tab below), nothing else: the way itself (`route.sources`, `route.where`), Picks and its reasons, Learn's order and
      every plan are as without the counts. A change of the setting counts at once. A recipe QuestieDB knows no source of
      gets no row from the counts
  * QuestieDB (`GetLibQuestieDB`, in an older one `LibQuestieDB`: the database Questie installs, contract 3) is read once per session in slices, the
    first time the marketplace computes; its rows are let go after the read. Without QuestieDB only the patterns of
    vendors you opened are read. Not yet verified in game
* **Level up** (1.153, FRV-539, `trade/Leveling.lua`, `ui/LevelUp.lua`; the rule measured in FRV-531): Learn's second
  list, chosen in the dropdown right of its search box (Recipes or Level up, account-wide like Items' list). It shows
  a route from the skill of the profession chosen, as the character chosen has it (with All characters the one
  you play, else the highest skill; 1.164), to **Target skill**
  (a box right of the dropdown, 1 to 300, the profession's cap by default), one row per stretch of one recipe, picked by
  the **mode** in the dropdown left of the profession's (1.166, FRV-629; the cheapest route only until 1.165):
  * **Modes** (`levelUpMode`, `FM.LEVEL_MODES`; each character's own, Cheapest by default).
    The total of a route is materials - comes back + recipes:
    * **Profitable:** only stretches whose result is in plus after the recipe's price, and of those the best total
      result. The skills none of them covers are rows of their own, "No profitable recipe from 136 to 175", and the
      line above the list counts their points. A recipe that earns may be missing there because other stretches use up
      its buyers on the AH
    * **Cheapest:** the smallest total; equal totals take less crafting time
    * **Balanced:** between Fastest and Cheapest, with about the same share of both differences given up: x = how much
      of the time between the two it takes more than Fastest, y = how much of the gold between them it makes less than
      Cheapest; the smallest of the larger one of x and y wins. Worked out in up to six further runs of the search on
      total + a price per second, each between the two nearest routes found so far, and last the routes that change
      over once from one of those two to the other. Measured on 300 random cases: x 0.30 and y 0.30 on average, half of
      them less than 0.015 apart. Fastest and Cheapest the same route: that one
    * **Fastest:** the least crafting time; equal times take the better total
    * A recipe whose cast time is not known counts with the median of the profession's others and is not dropped; its
      time and the route's have a "~"
  * **Candidates:** every recipe of that profession the character knows (nothing to learn) or can learn through a way
    to learn it: a trainer or vendor at its price, a pattern on the AH at its latest price, a trainer not opened yet
    (FRV-534) at no price (its row says so, the footer counts them), each from the skill its way asks. Not a vendor
    QuestieDB names without a price, one paid in items, a pattern that only drops, a way behind a standing the character lacks, a recipe of a specialization it has
    none of, one whose crafting station it lacks, one bound to a place (the Black Anvil), one with a cooldown
    (`FM.RECIPE_COOLDOWN`: the transmutes, Mooncloth; 1.225.6, FRV-922: a stretch needs many crafts in a row, and 50
    Arcanite transmutes, 97 days, counted as 21 minutes), nor one whose materials have no price. The cheapest usable way counts, the lower skill on a tie
  * **Chance** of a point at skill s: 1 below the recipe's yellow point, (gray - s) / (gray - yellow) from yellow, 0
    from gray (the client's bands, `FM.SKILL_UP_BANDS`). The Legacy perk Working Overtime adds 4 points per rank (tree
    1187, node 110290) while there is a chance, at most 1; the footer says "chance with Working Overtime 3/5
    (estimate)": what it adds is not seen in game yet
  * **Crafts** of a stretch from a to b: the sum of 1 / chance over the skills a to b - 1, on average
  * **Cost per craft:** the materials as the recipe's Craft or Learn row prices them (the cheapest of the AH, a vendor
    and crafting them), the row of the character chosen (FRV-923; until 1.225.3 another character's where both can
    make the product). A recipe for a higher skill whose product the character makes with another recipe (Smelt Gold next
    to Transmute: Iron to Gold) has no row of its own: another character's of the same recipe, else the product's row
  * **Comes back:** a product that really sells on the AH counts at its Craft or Learn row's price (one odd listing far
    above the usual price is not it) after the 5% cut, when that beats the vendor, for at most half a day's buyers
    (`FM.LEVEL_AH_SHARE`) per recipe on the route (one recipe's run is one stretch; a recipe that comes back later sells
    only what is left of its share). It really sells: a product that stacks from 30 units bought a day
    (`FM.LEVEL_SELL_MIN`), gear from 8 (`FM.LEVEL_GEAR_MIN`, 1.166, FRV-629, whole pieces only; gear always went to the
    vendor until 1.165). The 8: of the maintainer's own gear listings of at most half a day's buyers, 59 to 77% of the
    units sold within one 8h listing from 8 bought a day on, 40% at 4 to 8, 4 to 18% under 4; and the next day's
    buyers took 88 to 91% of such a lot. The units above the share and every other product go at the vendor's price, or since 1.256 (FRV-550) at what disenchanting
    gives when that is more and one of your characters can (Disenchant, In game tooltip; not with "Vendor only");
    gear the AH would pay more for but too few buy says so in the row tooltip. **Vendor only** (a checkbox right of
    Target skill): everything at the vendor, in every mode
  * **The recipe's price** counts once, on the first stretch that crafts it
  * **Search:** dynamic programming over the skill points (`FM.LEVEL_KEEP`, four ways kept per skill with different
    last recipes, each with what its recipes sold on the AH and which it bought), one point of one recipe at a time: of
    the stretches of one recipe only those that can still become its best one grow on. A profit lowers the total, so a
    dearer recipe whose products pay for it can win; equal in both total and time, fewer stretches; two neighbouring
    stretches never craft one recipe. A skill where no recipe gives a point is a row of its own in every mode, "no
    recipe gives a point here" (a trainer or pattern not seen yet, a quest, only recipes with a cooldown)
  * It is worked out in slices (`FM.LEVEL_BUDGET` steps a frame, about 4 ms; Balanced from 1 to 300 up to 140 frames),
    the loader over the list meanwhile, "Working out the route... 43%", and every mode's route is kept until the
    marketplace computes again. Another profession, character, Target skill or Vendor only, or a mode not looked at
    yet, is saved and waits for that or for Refresh, which glows (1.175, FRV-673, `FM.LevelWaits`); the route shown
    stays, with the choices it was made for. A mode looked at before shows at once
  * **Columns:** Skill (from - to; the default sort, the route's order), Recipe (icon, name, then grey where it is
    learned and its price: "known", "Trainer, Zone 1s", "a Blacksmithing trainer, not opened yet, price not known",
    "Pattern on the AH 2g"), Crafts, Materials, Comes back (its money and "AH", "vendor" or "disenchant", or "AH" with one of these), Result (comes back -
    materials - the recipe, green or red), Time (the crafts' cast time plus half a second each). Above the header one
    line sums the route: "Blacksmithing 1 - 300 (Cheapest): materials ... · comes back ... · recipes ... · result ... ·
    casting time 3.2 h", on Profitable also "· 129 points without a profitable recipe"; too long for the window, it
    leaves out the materials, comes back and recipes. Footer "1-12 of 12 stretches"
  * **Row tooltip:** the skill, how it is learned, the chance at the stretch's start and end with the yellow and gray
    points, the crafts, one craft's materials with their source (AH, vendor, crafted, last seen), where the products go
    (units on the AH after the cut with the buyers a day, units at the vendor), and the stretch's materials, comes back,
    recipe, result and time. A row's click, Shift+click, Ctrl+click and right-click act on its recipe as on Learn; the
    menu's **Add item to Picks...** opens with the stretch's crafts (times what one makes) as its Amount. A row without
    a recipe has only Ctrl+Alt+click
  * With no profession chosen (All professions), or one the character chosen does not have, the list says so; at Target
    skill already it says so too
* **Filters** (1.29, FRV-89; `ui/Filters.lua`, the values in `core/TabFilters.lua`): Picks, Craft, Flip (1.74, FRV-259),
  Learn and Farm (1.86, FRV-298) each have their own set (`settings.tableFilters.picks` / `.latest` / `.flips` /
  `.learn` / `.farm`); Picks, Craft, Learn and Farm have a **Filters** button (Flip none since 1.89). Changing one tab's set never changes another's (until 1.28 "Not learned" was shared by Craft and
  Picks, "Above current skill" by Craft and Learn).
  * **The filter row** (1.89, FRV-326, `FM.FILTER_ROW` and `FM.FilterRowCreate` in `ui/Filters.lua`): the filters a tab
    is used with most sit in the table's filter row, right of Rarities, in this order, and no longer in its dialog:
    Craft **Profitable** and **Skill up**, Learn **Profitable**, Flip **Exclude dip flips**, **Exclude vendor
    flips** and **Exclude AH flips**, Farm **Zone**, **By zone** (1.192, FRV-701) and **Only what I measured** (1.195,
    FRV-702). The same keys and sets as the
    dialog's options, the same tooltips, each label whole (the row measures them); a change
    applies at once, without a pass (they hide and show rows that are there). Flip has nothing else to filter, so it has no Filters button or dialog since. Picks keeps all of
    them in its dialog
  * **Restore defaults** (1.136, FRV-385, the maintainer's request): a red button on the dialog's title line, left of
    its X, as wide as its text in the small font (the dialog is at least as wide as the title, the button and the X
    side by side). A click sets every filter of the tab's set that the dialog holds or the tab's filter row shows
    (Craft's Profitable and Skill up too) back to its default from `FM.FILTER_DEFAULTS`
    (`FM.FiltersRestoreDefaults(tabId)` in `ui/Filters.lua`), as one change: `FM.TableFiltersChanged`
    once (Picks and Farm wait for their next pass), none when every value was its default already. The four
    boxes of the thresholds of "Exclude already listed items" go back to their defaults too (1.173, FRV-587), as does
    "Keep edits" (1.174, FRV-621; alone it waits for nothing), and the other tabs' sets, the other settings and the Settings scope stay. No confirmation (it is
    this dialog's alone; the settings page's Defaults asks since 1.178, FRV-601); its tooltip shows on hover like the table's other buttons: "Every filter in this window and in the tab's
    filter row back to its default. Rarities, the profession and the character stay."
    A box still being typed in gives up its text first, as a click elsewhere does. Tests `filters_test.lua`
  * **No global filters since 1.78** (FRV-277, the maintainer: almost every option of the global set was "(Picks
    only)", and two sets with a greyed-out button per tab confused more than they helped): until 1.77 one global set
    (`.global`) applied to every tab whose **Use global filters** was checked (`settings.tableUseGlobal[tab]`), with
    its own **Global filters** button and dialog ("Used by: Picks, Craft", the options a tab lacked marked "(Picks
    only)"). At the first load of 1.78, once (`ForeverMarketDB.globalFiltersGone = 1`, `FM.DropGlobalFilters`), a
    tab that used the global set took its values for the options it has into its own set, a tab on its own set kept
    it, and the global set and `tableUseGlobal` went, in the shared values and in every character's own values
    (`realms[...].settings[char]`); a character's own values without a Use global filters of their own followed the
    shared one, as they read it. So every tab shows the filters it had
  * **Rarities** (1.78, FRV-278, the maintainer: "Common flip picks annoy me, they are mostly not worth it"): Picks,
    Craft, Flip (and Vendor until 1.88) and since 1.80 Learn (FRV-290) have the Upgrades tab's dropdown (one helper, `FM.RaritiesDropdown` in `ui/Upgrades.lua`):
    a checkbox per quality, Poor to Legendary, each in its quality's color, selection text "Rarities"; **every quality
    checked by default**, each tab its own selection (`settings.tableRarities[tab][quality] = false` for an unchecked
    one, `FM.TableRarityOn` / `FM.SetTableRarity` in `core/TabFilters.lua`), each character's own like the tabs' other
    filters. It filters the item a row is about, never its materials: the crafted item (Craft, the recipe's product on
    Learn; on Picks Craft and sell, Craft and wait, the recipes to learn and Level for), the item bought to resell (Flip's
    Vendor flips and AH flips, the vendor and AH flip picks and the Dip units you hold), the item listed (Stock picks); an item whose quality the client has not
    given yet stays listed. On Picks it is an input of the plan like the Filters dialog's options: the next plan has a
    change; an item of an unchecked quality is no candidate (its reason "Common
    items are hidden (Rarities)"), the plan fills from the others; a pick whose amount you set (Keep edits) stays.
    While a quality is unchecked the tab's footer says so before the Shift hint, "· Common hidden" or "· 2 rarities
    hidden" (`FM.TableRaritiesNote`). Its tooltip: "Which item qualities this tab lists: the crafted,
    resold or listed item, not its materials. This character's own, whatever the Settings scope."
  * **Each character its own filters** (1.175, FRV-674, the maintainer: skill-ups only in an alt's Picks, not in those
    of a main whose professions are at 300): what the tabs list or plan belongs to the logged-in character, whatever
    the Settings scope; until 1.174 the scope decided, so on All characters a filter set on one was set on all. They are
    the keys of `FM.CHAR_FILTERS` (`core/CharSettings.lua`):
    * every set of a Filters dialog and of the filter rows (`tableFilters`: Picks, Craft, Flip, Learn, Farm), the
      boxes of the thresholds of "Exclude already listed items" and Keep edits
    * the profession and the character dropdown, the Rarities of Picks, Craft, Flip, Learn and Items, Level up's
      Target skill, Vendor only and mode
    * the Upgrades tab's Rarities, Slots, Upgrade, BIS, BCS and Set (its Level and scale were the character's already)
    * the Profit tab's character dropdown and "Ignore non-profit purchases"
    * **A character's first load** with 1.175 copies the values it used until then (`SettleFilters`: those of its own
      scope), one met later the account's; from then on a change on one touches no other, and neither does a switch of
      the scope. `realms[...].charFilters[char]` holds them (Data format). `/ffm forget <name>` removes them, `/ffm wipe
      confirm` keeps them
    * A grey line at the bottom of each Filters dialog says "These filters are this character's own"
      (`FM.FILTERS_OWN`), the tooltips of the dropdowns "This character's own, whatever the Settings scope."
      (`FM.FILTER_OWN`). Tests `charsettings_test.lua`
  * **Settings scope** (1.75, FRV-254; per character since 1.68, FRV-228, the report: an AH character at level 1
    without professions next to a hunter with Leatherworking, where "Exclude crafting" set for the one turned crafting
    off in the other's Picks): the settings that decide what a character's marketplace and plan show follow the
    dropdown **Settings scope** at the top right of the settings page, which each character picks for itself:
    **All characters** (the default) uses one set of values shared by every character on it, **This character** its
    own. Its tooltip names what it covers and that the other scope's values are kept. It covers (until 1.174 also the
    filters above):
    * the Picks row: Picks, Invest and Profit with their % and amounts and their four checkboxes and the Picks formula,
      and Auto-refresh with its triggers (1.184)
    * the tabs shown (Settings > Tabs, 1.89, FRV-330): a switch of the scope shows the other scope's tabs at once, and
      their size and font (Tab buttons, 1.91, FRV-332)
    * the Profit tab's Realized / Expected
    * the settings panel's options that feed the plan and the tabs' rows: hide outliers, the minimum profit per item,
      "Allow a budget over your gold", the two logics (Invest, Profit), the shares of C/24h, the crafting time rate
      and the material prices' hours (until 1.75 two grey lines right of the page's title said "Marketplace, Picks and
      material options are saved per character")
    * One value for the account, whatever the scope: the windows' places and priorities, the tooltip settings, the
      open tab and the list Items shows, every sort order, the views of Favorites and Ignored, Favorites and Ignored themselves, the sniper with
      its items, the scans, the chat line and Enable marketplace / Enable sniper.
    * **Switching:** the first switch to This character starts its own values as a copy of the shared ones as they
      are then; a switch back to All characters keeps them (the page and the table show the shared values at once), and
      the next switch to This character brings them back unchanged.
    * **After the update to 1.75:** from 1.68 to 1.74 every character had its own values. A character whose own values
      differ from the shared ones (the account's values saved before 1.68, which those versions only read) starts on
      This character, so nothing it shows changes; one whose values equal them starts on All characters (its copy of
      them goes, nothing is lost). A character met later starts on All characters with the shared values.
    * `ForeverMarketDB.realms[...].settings[char]` holds a character's own values and `settingsScope[char]` its scope
      (`{ s = "all" | "char", m = 1 }`: `m` when the update chose it), by the character's key (`FM.PlayerName`); the
      shared values are in `ForeverMarketDB.settings`. `FM.GetSettings()` (`core/CharSettings.lua`) returns a view that reads
      and writes a key of `FM.CHAR_SETTINGS` where the character's scope says and every other key in
      `ForeverMarketDB.settings`, so no other file knows where a setting is saved. Until the character's key is known
      (its GUID and the realm, at login) the shared values are read, and what is set in that time is kept for the
      session and goes where the scope says once the key is known. Two characters nobody can tell apart (the same first
      name without a surname) share one key and so one scope and one set of values, like their other records.
      `/ffm forget <name>` removes that character's settings and scope; `/ffm wipe confirm` deletes market data and keeps
      them.
  * The dialog: one window that shows the current tab's set, its title says which ("Picks filters"), only the options
    that tab has. Opaque, an X, movable anywhere; it opens where it was last closed
    (`settings.tableFiltersPos`, the screen position of its top left corner; the first time right of the table, or
    left of it when the screen ends there). A change starts no pass (1.175, FRV-673): Craft and Learn show it at
    once, Picks and Farm with their next pass, for which Refresh glows (Farm's Zone, By zone and Only what I measured at once). Switching tabs shows the new tab's set (a tab without filters hides it until you
    are back), closing the table closes it and opening the table again opens only the table, Esc closes it (with the
    table and every other ForeverFreeMarket window, as Esc always does: they are all in `UISpecialFrames`). The
    button opens it, a click again closes it. A child option is greyed out and disabled while its parent is
    unchecked. More than 12 rows (Picks' set) stand in two columns (1.126, FRV-456), so the dialog grows wider instead
    of taller and stays on the screen: read down the left column, then the right one, an option never apart from the
    rows under it, at the split that keeps the taller column shortest. Picks by default: "Include not learned
    recipes" and "Include not learned crafting stations" and "Exclude crafting" with theirs on the left,
    the three flip options, "Exclude already listed items" with its thresholds, "Stock of all characters" and "Gold of
    all characters" on the right. "Keep edits" is the left column's last row, on the same row as "Gold of all
    characters" (1.174, FRV-621): the right column's last two move down to it, with free rows above them. 12 rows or fewer stay one column.
  * Options (Picks has all but Profitable; the default in brackets):
    * **Profitable** ("Is profitable" until 1.173, FRV-621; 1.80; Craft [x], FRV-291, and Learn [ ], FRV-290, the same words; in their filter row since
      1.89, first in their dialogs before):
      only what earns, on Craft at least the minimum profit per item too; unchecked, losing ones too (Craft and Learn
      above). Two keys, `profitable` (Craft) and `learnProfitable` (Learn), as their defaults differ
    * **Include not learned recipes** [x] (Picks, Craft; was "Not learned")
      * **Over character level** [ ] (Picks, Craft, Learn, FRV-91): recipes that need a higher character level than
        yours, up to **Over character level cap** [5] levels above it; unchecked, a recipe above your level is hidden
      * **Over skill level** [x] (Picks, Craft, Learn; was "Above current skill"): recipes above your skill, up to
        **Over skill level cap** [10] points above it (was "Max. above current skill")
      * **Over reputation level** (1.90, FRV-325; Picks [ ], Craft [ ], Learn [x], the same words): recipes whose every
        way to learn them needs a reputation standing you do not have (Over reputation level above); unchecked, Picks
        does not plan them (the reason names the standing) and Craft and Learn do not list them. Two keys,
        `overRep` (Picks, Craft) and `learnOverRep` (Learn), as their defaults differ; a set saved before gets them
        at their defaults
    * **Include not learned crafting stations** [ ] (Picks, Craft, 1.99.8, FRV-362; `stations`): also recipes that
      need a crafting station you do not have (Crafting stations above); unchecked, Craft does not list them, and
      Picks does not plan them when none is on the AH (the reason names the station and the filter; checked they are
      information only, or planned with the station crafted from its Blueprint when that pays off, 1.126, FRV-454).
      One on the AH Picks buys into the plan either way (1.112, FRV-407), or its Blueprint when that is cheaper
      * **Over skill level** [ ] (`stationOverSkill`): also a station that needs more skill than yours to place, up to
        **Over skill level cap** [5] points more (`stationOverSkillCap`); on Picks such a recipe is "Level for"
        information only. A set saved before gets the three at their defaults
    * **Exclude crafting** [ ] (Picks, 1.56, FRV-209): the plan crafts nothing: no Craft and sell, no Craft and wait,
      no recipe to learn (nor a "Level for" row); the units of a crafted item you hold stay a Stock pick (listing them
      crafts nothing), except with all three exclusions checked; "Also good, but out of scope" follows and the reason names it ("crafting is off (Exclude
      crafting)"). In Picks' own dialog the options
      that only matter for crafting (Include not learned recipes with its children, Include not learned crafting
      stations with its children, Skill up, Exclude stock for crafting) are greyed out while it is checked, their tooltip says why
      * **Skill up** [Gray] (Picks and Craft, 1.80, FRV-291; on Picks indented under Exclude crafting, on Craft in its
        filter row since 1.89, last in its dialog before): a dropdown (`WowStyle1DropdownTemplate`, a radio per color in its color: Gray, Green, Yellow,
        Orange; `skillUp` 0 to 3): only recipes that give at least that skill-up chance at your skill now (Skill-up
        colors above); Gray, the default, every recipe as before; a red recipe (not learnable yet) and one whose color
        is not known pass only Gray. Tooltip: "Show only recipes that give at least this skill-up chance at your skill
        now. Gray: every recipe. ...". On Picks it limits the crafting picks (Craft and sell, Craft and wait, Learn,
        Level for), the reason names it ("green at your skill 250 (Skill up: Yellow and up)", "not learnable at your
        skill 105 yet (...)", "its skill-up color is not known (...)", "no more skill-ups at your skill 300, the max
        (...)"); units you hold of such a recipe stay a Stock pick
        as with Exclude crafting; vendor and AH flips stay. The footer of Picks and Craft
        says "skill up Yellow and up"
      * **Crafting diversity** [12] (Picks, 1.107, FRV-364; 12 since 1.126, FRV-453, 8 before, a value you saved stays;
        `craftDiversity`, 0 to 99, 0 or empty = no limit; under
        Exclude crafting, above Skill up, greyed while it is checked): the plan keeps your different crafted items on the
        AH at most this many, its own new craft items included. Counted are the items you list (all characters, as the
        room counts them) that you crafted: by the origins of the units out on the AH (`FM.PostedCrafted` in
        trade/Pool.lua: half a crafted unit or more counts; units only bought, from a vendor or looted do not), and where
        those cannot tell (no out line, or units from earlier, saved before 1.105) by the craft log, any character's
        craft of the item in its year (`FM.CraftedKeys` in trade/Crafts.lua). A Craft and sell, Craft and wait or recipe
        to learn of an item not counted takes a place; crafting more of an item you list takes none; Stock picks
        (listing crafted units you hold), vendor resells and flips are never limited. Nor is a craft whose materials you
        hold (1.126, FRV-453): a Craft and sell or Craft and wait that buys nothing (no material, no tool, no station),
        your bags, bank and mail covering its materials after the picks ranked above it took theirs, joins the plan
        whatever the limit says when it passes the other filters and your minimum profit; it crafts only what your
        materials cover (1 craft of 10 when they cover one), still takes a place, and its tooltip says "Crafting
        diversity does not limit it". A recipe to learn never does, and nothing does with Exclude stock for crafting
        checked. A good craft with no place free stays under "Also good, but out of scope", its note "Not in the plan:
        you list 5 crafted items and the plan crafts 3 new ones (Crafting diversity 8).", and the summary says "(Crafting diversity is full)". The dynamic count counts
        at most the free places for such crafts. Your set picks win: a new craft you set keeps its place first, also
        beyond the limit
      * **Exclude stock for crafting** [ ] (Picks, FRV-90; under Exclude crafting since 1.80, FRV-291): checked, the
        plan buys every material as if your bags, bank and mail were empty (tools you own still count); unchecked, your
        materials are used first, also those waiting in your mail (Picks below, FRV-309)
    * **Exclude vendor flips** [ ] (Picks; was "Ignore vendor"; Flip since 1.89, FRV-327): the plan buys nothing from
      vendors to resell; on Flip no Vendor flip row (the footer "vendor flips hidden")
    * **Exclude AH flips** [ ] (Picks, 1.56, FRV-209; Flip since 1.89, FRV-327): the plan buys nothing on the AH to list
      again; "Also good, but out of scope" follows, the reason says "AH flips are off (Exclude AH flips)"; on Flip no
      AH flip row (the footer "AH flips hidden")
    * **Exclude dip flips** [x] (Picks and Flip, 1.74, FRV-259; **checked by default**, also in sets saved before it),
      right below Exclude AH flips: no Dip flip (FRV-135: the flips that wait for the price, they buy now and list only
      once the price is back, "wait until the price is ..."; its tooltip says that). A Buy-out (1.79, FRV-279) lists
      now and stays. In Picks no Dip pick, the reason "dip flips are off
      (Exclude dip flips)" (an item whose listings left for a pick now make a Dip too; your set amount keeps it, and
      units of a Dip you hold still wait as a Stock, wait at its target: they buy nothing); on
      the Flip tab no Dip row, the footer says "dip flips hidden" (1.98, FRV-27). An option of its own,
      not indented and always clickable (1.74.3, FRV-261; 1.74.0 to 1.74.2 indented it under Exclude AH flips and
      greyed it out while that was checked): with Exclude AH flips checked it does not matter for Picks (every AH flip
      is excluded already). On Flip its own set decides; it sits first in Flip's filter row since 1.89 (FRV-326), the
      Flip tab's only dialog option from 1.74 to 1.88
    * With all three of them checked in Picks' set, Picks shows no rows and no sections, only "You've excluded
      all kinds of profits. Include them again in filter settings to see picks." where the rows would be, also while a
      pass runs (no "Computing...") (`FM.PicksAllExcluded` in core/TabFilters.lua)
    * **Exclude already listed items** [ ] (Picks): an item is no pick once your listings of it (all characters, as
      the room on the AH counts them) reach **every ticked threshold** (1.107, FRV-389; until 1.106 both the count and
      the value). Under it the line "once your auctions of it reach every ticked threshold:" and four thresholds, each
      row with a checkbox of its own (1.173, FRV-587; from 1.107 to 1.172 the
      settings page's Picks > Thresholds chose them and the dialog showed only the rows in use). Unticked, a threshold's
      value is greyed and kept:
      * [x] **at least** [1] **units** (`listedCount`; ticked by default, `tableListedCountOn`)
      * [ ] **worth at least** [0g 0s 1c] at your listing prices (`listedValue`; not ticked by default,
        `tableListedValueOn`; `FM.OwnListings`'s `value`: a post at its unit price, an auction list entry at its
        buyout, per unit for an item, as the unit price for a commodity, a bid only one at its posted bid); 1c holds
        for every listing, also one whose price is not known
      * [x] **at least** [15] **% of its C/8h** (`listedShare8`, 1 to 100; ticked by default, `tableListedShare8On`):
        your units are at least this share of the item's C/8h (sold12 x 8 / 12, the C/8h column): reached when units
        x 100 >= X x C/8h. At 15% an item with a C/8h of 40 is left out from 6 units, not with 5
      * [ ] **at least** [5] **% of its C/24h** (`listedShare24`, 1 to 100; not ticked by default,
        `tableListedShare24On`): the same against C/24h (sold12 x 2); C/24h is three times C/8h, so 5% equals 15% of
        C/8h. At or above "A pick sells at most" (25%) it changes nothing: the room cuts there anyway
      * 0 or empty becomes 1, 0g 0s 0c becomes 1c. A count of 1 and a value of 1c are reached by any listing. A share in
        use is never reached while the item's circulation is not known (no sold12): the room then says "circulation not
        known yet (C/24h)"; a C/8h of 0 is reached by any listing. With no threshold ticked any listing excludes the item
      * The reason names the item's numbers and the thresholds that are not trivially reached: "you list 3 already,
        50% of its C/8h (Exclude already listed items: from 15% of C/8h)", "you list 3 already (Exclude already listed
        items)" with only the count of 1, "its C/8h is 0" for an item that sells nothing
      * The settings of a character saved before 1.107 are set once (`db.listedThresholds` = 1, `FM.MigrateListedThresholds`
        in core/SavedData.lua): the count stays in use, the value only where its stored threshold is above 1c, the share of C/8h
        only where "Exclude already listed items" was unchecked (a checked filter keeps excluding what it excluded before),
        the share of C/24h never
    * **Stock of all characters** [ ] (Picks, 1.164, FRV-622, `allStock`): checked, a craft may use what any of your
      characters holds (Your other characters are stock too, below); unchecked, only what the character that crafts the
      pick holds, its tools and crafting stations too (1.225.8, FRV-892). Greyed while "Exclude stock for crafting" is checked: the plan buys every material then
    * **Gold of all characters** [ ] (Picks, 1.35, FRV-36): your gold for the budget is that of all your characters
      of this realm and faction, the logged-in one's now and the others' as last recorded (`R.goldLast` through
      `FM.Characters`, the list `/ffm chars` shows; `/ffm forget` drops one); the % of the budget row applies to that
      sum, the cap at your gold too (`FM.PicksGold` in trade/picks/Kept.lua; the cap was 90% of it until 1.75). Their gold has to be mailed to this character
      before you can spend it: the summary line says how many characters (`Gold: 412g (3 characters)`) and its tooltip
      lists each with its gold and the age of the reading. The sniper always spends the logged-in character's gold
  * In Learn the level and skill options are at the top level. Number boxes are as wide as their digits.
  * A recipe's character level (FRV-91): the level needed to learn it, per way to learn it (`route.level` in
    trade/sources/): a trainer's from ForeverArtisan_Contacts' `levelReq` (`GetTrainerServiceLevelReq`), a
    pattern's (a vendor's or on the AH) its own required level: its `levelReq` saved at the merchant, else its item
    info (`itemMinLevel`), else its own tooltip lines after "Use: Teaches you how to ...". Never the level of the item
    the recipe makes, which its tooltip shows too (Pattern: Green Whelp Bracers shows the bracers' "Requires Level 33";
    [forever-api-notes](../../docs/forever-api-notes.md)). A recipe
    passes a tab's filters when one way to learn it fits both the skill limit and the level limit (`FM.RecipeFits`);
    an unknown level counts as none; learned recipes are never affected. Your level: `UnitLevel("player")`.
  * Saved values (1.29): "Not learned", "Ignore vendor", "Above current skill" and "Max. above current skill" carried
    over into each tab's own set where they applied; "Ignore stock" has no successor with its meaning, the new options
    (and the global set, until 1.78) start at their defaults; the old keys (`tableLearn`, `tableIgnoreStock`, `tableIgnoreVendor`,
    `tableLearnHigher`, `tableLearnMaxAbove`) are dropped at load (`FM.MigrateFilters`). Broken values get their
    default, numbers their range (`FM.FilterClamp`).
  * Every checkbox of the table and its dialogs has its text first, the box after it ("Keep edits [x]"),
    like the number boxes ("Picks [3]"); a click on the text toggles it too (`FM.TextCheck`). The budget row's two
    checkboxes sit after their boxes ("Invest [90] % [x]", "| [g] [s] [c] [ ]", 1.35).
* Title bar, right: "Latest snapshot Xh Ym ago" (deep scan or Battle.net snapshot, whichever is newer; "Market Data Xh Ym
  ago" while the Market Data's prices stand in for them, 1.245, FRV-817; 1.98, FRV-27:
  the age white, yellow from 2 hours, red from 8, `FM.SNAPSHOT_OLD` / `FM.SNAPSHOT_STALE` in ui/table/Layout.lua, and
  a tooltip on hover over the line that says what that age means for the prices; on the Watchlist its own status
  line), right next to the first control there: Auto-refresh, or the `?` on a tab without it (1.209.4, FRV-794; until
  1.209.3 always where Auto-refresh stands, with a gap on the others), then a gear
  left of the close X (1.75, FRV-249): a gold gear on Blizzard's grey square button, the X's size and height, over the
  window's edge like it; a click opens the Free Market settings (`/ffm options`; in combat a chat line says they cannot
  open then; with the window priority Above all windows the window closes first, since it would cover them), its tooltip
  "Settings" on hover.
* Right-click a row (plain actions since 1.14; in groups since 1.104, FRV-383): the item's name as the title, then
  groups with a divider between them (`root:QueueDivider(true)`, Blizzard's MenuUtil: a divider shows only before an
  entry that follows it, so a group with no entry leaves none behind):
  * The row's context first: **Buy this listing** (an Upgrades row at the AH, FRV-204), **Show this pick again** (on
    Items' Ignored list the row of a pick you hid, 1.57, FRV-218, see Favorites and Ignored). A set bundle of
    Upgrades has its own menu (Buy <piece>, Try them on).
  * Outside Picks, on Craft, Learn and Flip rows and on an Items row whose best use is a craft or a flip:
    **Add item to Picks...** in green (1.104, FRV-381, see Add item to Picks; greyed out with the tooltip "ignored:
    Items > Ignored" for an item you ignore), then **Snipe materials...** (**Snipe this item...** on a Flip row; 1.104,
    FRV-382, see Snipe materials; greyed out on a Vendor flip, bought from its vendor, and on a flip sold per auction).
    Not on Farm, Upgrades, Sell, Auctions or Profit, nor on Picks, which has its own menu (below). **Add item to
    Picks...** of an item whose plan is frozen on Picks is greyed out ("Its plan is frozen on Picks"). Then **Snipe at
    2s 50c** for an item whose price watch has a Drops to (1.82, FRV-149: that price as the
    sniper's buyout, see Price watch; not for an item sold per auction) and **Watch item price...** / **Edit price
    watch...** for an item with a watch (1.81, FRV-145, on every tab's rows, Sell and Upgrades too: the item's price
    watch dialog, see Price watch).
  * **Add to Favorites** / Remove from Favorites (`settings.favorites`; "Favorize this item" / "Unfavorize this item"
    until 1.122, FRV-427), **Ignore this item** / Stop ignoring this item (hidden
    from the other tabs and the picks, `settings.excluded`; listed in Items' Ignored list, the only one that offers
    Stop ignoring; `/ffm exclude|include|excluded`).
  * **Track <NPC>**, the NPC's name in light blue and no "(learn)" since 1.104, its tooltip "Teaches the recipe of
    <item>." or "Sells <item>." (TomTom arrow to the vendor the steps name, for an item a vendor you opened sells: the nearest one, 1.177,
    FRV-650, see Which vendor a step names; a Vendor flip's or a vendor pick's with limited stock, or without a place
    of yours known, its own vendor, else the cheapest with a known place; for a recipe still to
    learn, to the cheapest trainer or recipe vendor with a known place that teaches it, or to the first mob or chest
    that drops its pattern, "Drops the recipe of <item>.", 1.157, FRV-535; `FM.TrackTarget`, places from
    ForeverArtisan_Contacts' `mapID`/`m`, `x`, `y`). Track is only offered where there is such an NPC, and is disabled
    with "Install TomTom to enable NPC tracking" without TomTom. Where there is none and the recipe is only sold as a
    pattern on the AH, its place holds **Recipe on AH** instead (1.16): light blue and unclickable, it only says where
    the recipe comes from (`FM.RecipeOnAH`, a `kind = "ah"` learn route). Then **Show price history** (1.26, FRV-76,
    "Show price graph" until 1.36, "Show history" until 1.103) on every row of an item (all tabs but Farm and Profit):
    see Item history. Last, **Link item to chat** (1.167, FRV-627): into the chat input you have open, else into a newly
    opened one (`ChatFrameUtil`; a gear row links its own variant); Shift+click links where it did before.
  * **A pick's menu** on Picks (1.167, FRV-627; `ShowPickMenu` in ui/table/Actions.lua; also from its steps line and out
    of scope), in this order with two dividers:
    * **Mark as completed** (white; green while the pick is completed, see Picks, Accepted picks): the pick leaves the
      plan shown. A completed one took nothing of it, so the others stay; the gold of one that is not goes to the next
      pick. A later new plan may choose its item again. **Hide plan from Picks** (see Picks, Hidden picks). **Show on
      Buy tab** (left out while Settings > Tabs hides the Buy tab; greyed out away from the AH).
    * **Freeze this plan** / **Unfreeze this plan** (1.111, FRV-404, "Freeze plan" until 1.166; see Picks, Freeze this
      plan); **Add plan to queue** (1.178, FRV-651: the same as Ctrl+click on a craft pick, see A craft pick's clicks;
      only with Forever Craft Queue loaded, greyed out with the reason when it can queue nothing: a flip or a Stock
      pick, another character's pick, a recipe not learned or made with an item, a completed pick, Forever Craft Queue
      off); **Add plan to sniper** (1.25, FRV-44, "Snipe its 3 AH purchases" until 1.103: every AH purchase of its
      plan, as Shift+click, at the AH and away from it; see Sniper): always exactly this label in white (1.111,
      FRV-405), greyed out with a tooltip that says why whenever the click would add nothing: "The sniper is disabled"
      (Enable sniper off), "Nothing left to buy" (its plan's AH purchases were all bought since the plan, FRV-185),
      "Sold per auction" ("Only stackable items (commodities) can be sniped. This one is sold per auction.", 1.51,
      FRV-192), "Nothing to buy at the AH" (its plan buys only from a vendor or your bags) or "Already added to the
      sniper" (the sniper has all this pick still has to buy at its prices, FRV-608; at other prices the click sets the
      plan's, so it stays clickable). **Change amount** (the number in its row opens as an input, see Picks, Amount) and
      **Reset amount** (1.49, FRV-194: the plan's number back, as emptying the input and
      pressing Enter does, `FM.SetPickAmount(key, nil)`; greyed out while the number is the plan's, until 1.177 not on a
      frozen pick); while the row shows its progress ("8/15") they read **Change total amount** and **Reset total
      amount** (1.178, FRV-652): they change the 15, the 8 done stay; both greyed out on a pick without an amount of its own (Stock, Learn). Then what only some picks have: **Edit
      pick...** (a pick you added with Add item to Picks: its dialog with your number and max prices) and **Remove from
      Picks** (a pick whose amount you set, 1.57, FRV-188), both greyed out on a frozen pick ("Unfreeze the plan
      first"), **Track <NPC>** or **Recipe on AH** and **Snipe at 2s 50c** as above. **Watch item price...**.
    * **Add to Favorites**, **Ignore this item**, **Show price history**, **Link item to chat**.
  The row tooltip's last hint says "Right-click for more options". Favorite items get a star everywhere, watched
  items an eye (1.81, FRV-145, Blizzard's atlas `socialqueuing-icon-eye`).
* **Add item to Picks...** (1.104, FRV-381; `ui/AddPick.lua` the dialog, `trade/AddPick.lua` its numbers,
  `FM.PickPreview` / `FM.AddSetPick` in trade/calc/Light.lua, `FM.PreviewPick` in trade/picks/Remake.lua): a dialog "Add to Picks:
  <item>" right of the marketplace (Esc or Cancel closes it).
  * The plan's steps for it above ("Steps: buy 14 ... > craft 3 ..."); **Amount**: what Picks would plan for the item
    as a pick now ("items to make (the plan's own number: 3)" beside it), at least 1.
  * One line per material under "Materials", in the recipe's order: an AH material "<material> max. price: [g] [s]
    [c]" with what it buys ("buys 14, 3 yours"), prefilled with the price Picks would buy it up to for that amount (its
    ladder for that many units, the "up to" of the plan's steps; no profit minimum caps it) and filled again when the
    Amount changes; a price you type stays (empty it for the plan's price again). A material you hold reads "you have
    20, uses 3", a vendor material "vendor 45c, buys 6", both read only; a material crafted on the way (Cured Rugged
    Hide) "crafted: 3, its materials below" with its own materials indented under it, as the plan makes it. A Flip
    row's one line under "Buy" is the item itself. A Learn row's pick learns the recipe first ("learn at ..." in its
    steps).
  * A live line: "Gold needed 42g · profit 3g 10s per item (12%)", red at 0 or less; "only 2 of 5: ..." in orange
    when a flip finds fewer units listed at or under your price.
  * **Confirm** adds it as a set pick (see Picks, Amount): its number in light blue, red while your own picks
    alone need more than the budget (the Amount column's tooltip says so); its steps carry your max prices ("buy 14 up to 60s 00c"), a unit not
    listed at or under its max price now counts at it; it takes the first place and stays in whatever a filter (Profit
    %, skill, circulation) would say; the plan's last picks make room for it (Picks, Amount), the others stay until the
    next plan is made around it. With no plan
    shown yet it needs "Keep edits" on (a new plan would drop it). The set pick keeps `added = true` and `prices` (copper by
    material key) in `r.setPicks`; on Picks its row menu offers **Edit pick...**, the same dialog with its values.
    Of several added picks the one confirmed last comes first, also when its Confirm was an Edit pick... of an older
    one (1.110, FRV-386: `addedAt`, set on every Confirm; a flip's purchases still count from when it was first
    added). A number typed in its Amount column moves it nowhere.
* **Snipe materials...** (1.104, FRV-382; **Snipe this item...** on a Flip row; the same dialog, `FM.SnipeNeeds` /
  `FM.SnipeCheck` in trade/AddPick.lua, `FM.SnipeBudgetLeft` in scan/sniper/Budget.lua): **Amount** = how many items to make
  (or buy); per AH material, read only, the units still missing (the plan's need less what you hold in bags, bank and
  mail; units on your other characters count as missing; a flip all the units it buys) and the max price (the same
  prefill as Add item to Picks); last the crafting station the plan buys (1.203, FRV-740; in Add item to Picks a line
  without price boxes: the plan's price), or the materials of the one it crafts (1.232, FRV-1064; one the item's crafts
  take too stays one line, "5 more for the Tanning Rack"; what of them a vendor sells follows in a chat line of its own,
  "... also needs from a vendor: 3 Fine Thread, 2 Simple Wood."); a material sold per auction reads "sold per auction: not sniped". A line "Needs 42g ·
  sniper budget left today 120g" (the budget's remaining, or before today's budget started what it would start with).
  **Confirm** sends each material to the sniper with its price and "buy at most N units" added to what it holds of it
  (`FM.SnipeFromPlan`, mode "add"); sniping starts at once where the sniper runs, else the items wait. Confirm is
  greyed out, its tooltip saying why, when the need is over the budget left today or nothing is left to buy.
  Shift+click on the row (1.248, FRV-1233) asks for the same number in the small Amount dialog and sends the same list, each
  price raised by the price threshold of its tab. Both chat lines say what it is for: "Sniping 3 materials for 5 Warbear
  Harness: ...".
* **Items' lists** (1.89, FRV-328): Favorites, Watchlist and Ignored were tabs of their own until 1.88; they are
  lists of the Items tab now, chosen in the dropdown right of its search box ("All items", "Watchlist (5)" or
  "Watchlist (5, 2 met)", "Favorites (12)", "Ignored (3)"; `FM.ItemsListLabel`, `settings.tableItemsList`, account-wide
  like the tab shown). Each keeps everything it had as a tab: its columns, default sort, row tooltips, right-click
  actions, its own search text and sort, Favorites' and Ignored's Gear view and the flip picks you hid, the
  Watchlist's status line and footer. The old tab tooltips are the entries' tooltips (with Shift, as a dropdown's),
  and since 1.98 (FRV-27) the Items tab's own tooltip names the list shown in a grey line (`FM.DatabaseTabTip`).
  Whatever opened one of them opens Items with that list: `/ffm watchlist`, the chat line's "Watchlist" link, a saved
  tab of before 1.89. The sections below describe each list.
* **Favorites** = one row per favorite: its best use among Craft / Flip (its Vendor flips too) / Learn (highest PPG),
  list at, on AH, circulating, and the tabs it is in; tooltip and clicks act on the row of its best use (the tooltip without a "Best use" note since 1.152, FRV-551:
  the Best use column shows it; the Watchlist, which has no such column, keeps it; a flip keeps Buy, Gold needed,
  Sells, Expected profit and Worst case, which the Flip tab's columns show and the lists' do not). Items in no tab show the latest record; their tooltip says only "In no tab right now
  (no profitable craft or flip)" (its price and what is listed are the columns', two Market lines until 1.151). An item you also ignored shows only in Ignored, with its star. "Search all at the AH" (1.33,
  FRV-47, right of the search box where the other tabs have their filters) opens the Buy tab on its Favorites list
  (since 1.181, FRV-503) with its Check all started: each one is checked live once. Away from the AH it says to open it.
* **Watchlist** (1.81, FRV-146; `ui/Watch.lua`; a tab between Favorites and Ignored until 1.88) = one row per price watch of this
  realm and faction (see Price watch), an item you ignored too: Item, Watch (its label: "drops to 2s 50c",
  "(20+)" for min. units 20, every condition named), Cheapest now (the price that counted at its last check, the
  units at or under a Drops to price in brackets, "none listed"), Usual, On AH and State ("met 14:05", "quiet until
  15:05", "17% above" / "5% below" / "+4% so far" for the condition nearest to being met, "none listed", "not checked
  yet", "sniped" and "done: the sniper bought 144" (1.82, FRV-149: its Drops to held by the sniper), "paused"). Met
  watches are first and green whatever the columns sort by (the headers sort the rest as on the other tabs; State:
  met, quiet, by how near, none listed, new, sniped or done, paused). Its entry in Items' dropdown counts the watches
  and the met ones ("Watchlist (5, 2 met)", "Watchlist (5)" with none met; until 1.88 the tab's label counted only the
  met ones) and its tooltip says what it is. A row is Favorites' row of the item
  (`KeptRows`): its tooltip (a "Price watch" section first: when and from where it was checked, what Changes by counts
  from, Flip's usual, No dip, Low of N days; the watch, its state and the price that counts now are the columns'
  since 1.152, FRV-551, and a watch with none of those lines shows no heading), the clicks and the menu act on its best use, the menu
  with **Edit price watch...**. The status line in the title bar: "checked 4 min ago (deep scan)", "(search)", or
  "checked 50 min ago (feed)" (until 1.174 with "/reload reads the feed again", where Auto-refresh stands now); the footer "5 watched  ·  2 met" (the range first
  when the list is longer than the window; "right-click any row on any tab > Watch item price..." after it until 1.97,
  that sentence is the Items tab's tooltip now, FRV-27); an empty list says how to add the first. A watch saved, paused, removed or checked shows at once. `/ffm watchlist` and the chat
  line's "Watchlist" link open Items with it.
* **Ignored** (1.30, FRV-83; `settings.excluded`; a tab until 1.88) = the same table as Favorites for every item you ignored
  (`KeptRows` in ui/table/Rows.lua makes both), a grey "(ignored)" after each name; its entry in Items' dropdown counts them
  (`FM.IgnoredTabCount`), its tooltip says what it is. Ignored items show in no other tab and never become picks;
  its right-click menu offers "Stop ignoring this item", the other tabs "Ignore this item". Since 1.57 (FRV-218) the
  picks you hid (Hide plan from Picks, below) are listed there too until their time is over (`FM.HiddenPicks`), with
  a grey "(hidden)" in place of "(ignored)" (`row.hiddenPick`); the label counts them, and right-click > **Show this
  pick again** (the menu's first entry) drops that item's entry and plans Picks again (`FM.UnhidePick`), with a
  chat line. An item both ignored and hidden shows once, as ignored. The Gear view is unchanged.
* **Marketplace / Gear** (1.56, FRV-207): a dropdown left of Refresh on Favorites and Ignored only switches the list
  between **Marketplace** (the default: the table above, every item, gear included) and **Gear**; each tab keeps its
  own choice over a `/reload` (`settings.favoritesView`, `settings.ignoredView`), its tooltip (with Shift): "Marketplace:
  your items with the market columns. Gear: your gear with the Upgrades tab's columns." **Gear** lists the favorite (or
  ignored) items that are gear with the Upgrades tab's columns (Item, Slot, Lvl, Price, Upgrade, Cost-Benefit), whatever
  that tab's Level, Rarities, Slots, Upgrade, BIS and BCS say (you picked these items): one row per variant listed in the
  latest snapshot, an item not listed one row with grey "not listed" as its price; a trinket, shirt or tabard (Pawn
  scores none) one row per listed variant with its price and Upgrade "-". Upgrade is Pawn's % for the Spec
  chosen on Upgrades (without the set bonuses of its Set, 1.100), "-" when it is no upgrade (the row stays); Cost-Benefit
  the number the Upgrades tab shows for that row now, "-" where it lists none (its Level, Rarities, Slots, BIS or BCS, a
  set bonus it breaks, no upgrade, or ignored: on Ignored
  every row). Row
  tooltip, clicks and menu as on Upgrades; the menu keeps "Remove from Favorites" / "Stop ignoring this item", and an
  item not listed has nothing to buy (Shift+click links it). Favorites and Ignore stay per item ID: all variants go
  together. The search box is the tab's own in both views; the footer says "1-4 of 4  ·  3 gear items  ·  scored with
  Pawn's scale ..."; without Pawn or gear data the Upgrades tab's texts, without gear among the items "None of your
  favorites is gear. Marketplace (the dropdown left of Refresh) lists them all." (ui/Upgrades.lua `FM.GearViewRows`,
  trade/Upgrades.lua scores the items of `filter.keys` whatever the filter)
* **Picks** (trade/picks/) = what to do now, one listing per pick, for 2h or 8h (Its length, below), ranked by the Picks formula (1.103, FRV-368:
  expected profit against the gold and the time a pick needs; by expected profit per gold put in from 1.40, FRV-103, by
  a day's expected profit before), with the reasons in the tooltip. The formula is on the
  Confluence page [ForeverFreeMarket Picks: the formula](https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24182786)
  (what each signal is, the constants and why, worked examples, the backtest). Above the header the budget row (1.35, FRV-95, below) and under it a summary line (1.17): your gold,
  the budget, the minimum profit per item (1.42, FRV-126), the number of plan picks, the gold they need together and
  the sum of their Expected, "Gold: 16g 53s  ·  Budget: 75% of your gold = 12g 40s  ·  Profit: 10%:   3 picks  ·  needs
  11g 90s  ·  expected +1g 64s" (`FM.trade.pickGold`, `pickFunds`, `pickProfit`, `pickPlan`, `pickNeed`,
  `pickExpected`; "Plan for your 10g 22s: ..." until 1.34). A plan with fewer picks than "Picks [Y]" says why (1.42,
  FRV-133, `pickShort`): "3 of 5 picks (nothing else earns enough after these)", "(the budget ends here)", "(no other
  candidate)", "(the crafts left need a station you cannot place now)" (1.226.4, FRV-952); a pick that took the gold of the empty places (FRV-243, below) adds "; 1 with the empty places' gold"
  and the tooltip names it (and up to 3 candidates that are no pick even with that gold); picks that took the gold left
  once a chosen count's places were filled (FRV-751, below) add "; 1 more with the gold left". With "Let the plan choose
  the number of picks" (1.76, FRV-268, below; "Dynamic picks count" until 1.163) the line reads "N picks (why)" and never "n of Y": "(every good candidate is in)", "(they use
  the budget)" ("it uses" for one pick), "(one more would add under 5%)", "(spread, not all into one pick)", "(the most
  a plan has)", or FRV-133's reasons when the plan itself found fewer than the count it chose (`pickCountWhy`); its
  tooltip says "N picks, chosen dynamically: ..." and why; hovering it shows the budget, whose gold, the minimum profit, the gold the plan needs and its Expected (the line can run past the window's width with both boxes of a pair checked) and that reason in full. The header and the list sit two rows lower on this tab (one until 1.34). Two sections (1.17, they replace the orange "beyond your gold now" and
  the footer sentence): **Plan, fitting parameters** ("Plan, over your budget" since 1.188, FRV-739, while the plan needs
  more than its budget, as the summary's "over budget" says: since 1.241 only when your own picks alone do, FRV-1146), then **Also good, but out of scope** (1.20; "Plan: fits your gold" and
  "Also good, beyond your gold" before, which read as if the second could not be afforded. Each of its picks is
  judged on its own with one pick's share of the plan's gold, as if the plan did not exist, and needs the least that any
  plan asks for (1.241, FRV-1141, A pick needs at least below), so it can take the place
  of a plan pick, not be added to it; up to 20 picks together; `pick.extra`; the heading's tooltip says so since 1.151,
  `FM.PICK_OUT_TIP`, FRV-547: until 1.150 each of its picks' tooltips did, "Out of scope: judged on its own ..."). The plan is greedy: each next pick is
  judged after the picks before it took their materials (your stock left, the AH units they buy) and it ends when no
  candidate is a pick any more, slots and gold left or not. So an out of scope pick's tooltip starts with why it is
  not in the plan (1.42, FRV-133, `OutsideNote` in trade/picks/Kept.lua), from the step it dropped out at, in one sentence
  with the cause and the plan pick it was judged again after (1.151, FRV-547): "Not in the plan: after pick #2 your
  gold left (48s 32c) does not pay for it." (until 1.150 also what that pick took and the deposit: "Not in the plan:
  pick #2 (Turtle Scale Bracers) uses 72 Turtle Scale from your bags and 72 on the AH up to 6s 28c; after that it
  would buy Turtle Scale up to 7s 10c. Judged again then: under your minimum profit per item, 10% = 25s 12c.");
  one that stayed a pick to the end "Not in the plan: its 5 picks earn more per gold put in." (1.103, FRV-368: in the
  words of the plan's Picks formula, "more for the gold and the time put in" with Optimized profit, "more per hour"
  with Maximize PPH; a pick that left the plan "out of scope now: other picks earn ..." the same way); one that is no pick
  of the plan by the plan's own minimum alone "Not in the plan: the plan earns more per time without it." (1.241,
  FRV-1141); one that made room for a pick of yours "Not in the plan: made room for your 10 Turtle Scale Helm." (1.241,
  FRV-1146, Amount below); a step marks
  your units the plan's picks take ("Use 72 Turtle Scale from your bags (used by pick #2)"). The maintainer's case
  (Turtle Scale Helm after Turtle Scale Bracers, 2026-11-24) was this, no bug: his plan log of that morning has the
  helm out of scope next to bracers that bought Turtle Scale on the AH and in the plan next to bracers made from his
  stock alone); sorting works inside each section, the default is the
  rank. Recipes worth leveling for left Picks in 1.17: they are nothing to do now (`FM.trade.pickLevels`, up to 3;
  their rows on Learn carry a green arrow and say so in the tooltip; a recipe you cannot learn yet because of your
  skill or your character level is one of them, within the Picks filters' caps). Your stock (1.29, FRV-89, FRV-90;
  until 1.28 "Ignore stock", on by default, treated bags and bank as empty): the materials you hold are used first
  and only the rest is bought ("Exclude stock for crafting" checked buys everything; tools you own count either way);
  units of a pick's own item that you hold always count as the pick's: it makes or buys that many fewer and lists
  them with the new ones ("list 18 at 1g for 8h (1 you hold)"), so making one unit of a pick lowers how many it
  plans; when they cover the pick, it stays as a **Stock** pick (Invest 0, "list your 18 at 1g for 8h", profit
  against what one more unit would cost now). What an earlier pick of the plan uses as material is no longer yours
  to list, and a later pick's material line names it (1.35, FRV-98), so its number does not read as all you hold:
  "your 30 (bank; of your 150, pick #1 uses 120)", "none of your 100 (pick #1 uses 100)". No other "list your
  stock" rows (1.9). Your stock = bags and bank slot by slot (`FM.Owned`): what you wear isn't counted, soulbound
  units are used for crafting but never listed (bank: the slots seen while it was open, else the bind type).
  * Your mail is stock too (1.90, FRV-309, `FM.InMail` in `trade/sources/Owned.lua`): what waits in the logged-in
    character's mail counts as bags and bank do, the units in its mailbox as last seen (read at every look into it;
    a cash on delivery mail not until it is paid) plus its AH purchases after that look (the purchase log: they wait
    in the mail; without any look, the purchases since login) plus what your other characters mailed to it that no
    look has shown yet (1.225, FRV-907, `sent`, at most 30 days old; until 1.224 those units were in nobody's stock from
    the mailing until the mailbox was opened, and a plan made before bought them again; after a look that did not show
    all mail, only what was sent after it, since the look may hold the rest). Until 1.89 a purchase was nobody's until you took it
    out of the mailbox while its gold was already gone, so a plan made again in between (Auto-refresh, Refresh, a deep
    scan) saw less gold and no material, and shrank or dropped the pick you were buying for (the maintainer's Warbear
    Woolies, 2026-12-03). Now that plan holds the units and keeps the pick: its Gold is what is left, the bought units
    are taken from the mailbox. A unit counts once: a purchase made before a look is in its reading, one made after it
    is on its way until the next look, and a mail taken out leaves the reading while its units enter your bags. Since
    1.188 (FRV-739) a purchase is on its way until a list of your mail has shown its mail, also one made before the look:
    a mailbox opened again soon still shows the list of the visit before, so a new plan bought those units again. The
    plan uses your bags first, then the bank, then the mail; what waits in the mail is a step, "Take 90 Warbear Leather
    from the mailbox" (What to do, below), never bought again; a later pick's units come
    after those the picks before it use (1.96, FRV-337: with 50 Heavy Leather in your bags and 90 in your mail, pick
    #1 uses the 50 and pick #2 takes its 90 from the mailbox); the grey note of the tooltip's material
    line names the mailbox on its own ("your 126, from the mailbox 90"), and "You hold" says where the pick's
    own units are ("5 in your mailbox"). A change of your mail (a look that finds other mail, a purchase on its way) is
    a change of what you hold (`FM.stockVersion`, below), seen at the next look at your bags or mailbox; your pools
    (what your units cost, FRV-88) still follow your bags and bank only. The sniper's trace (FRV-143) and the buy step's
    progress (FRV-104: "buy 31 more", from the purchases since the plan) are unchanged: a plan made again starts its
    purchases since after the ones it holds, so nothing counts twice. What does not count the mail: the Craft tab
    (it counts no stock), the Sell tab (only what is in your bags can be posted), the row tooltips' "You have" (bags
    and bank) and the item tooltip's cost section (its "You have" counts your units on the AH too).
  * Your other characters are stock too (1.93, FRV-11, `FM.OtherCharsStock`, see Characters): while "Count my other
    characters" is on (Settings > Marketplace > Characters, default on, under the Settings scope), and, since 1.164
    (FRV-622), "Stock of all characters" is checked in Picks' filters (off by default; until then always), what they hold
    (bags, bank and mailbox as last read on them, mail sent to them since) counts too: a material after your
    bags, bank and mail and before anything is bought, the character with the most first, and units of a pick's own
    item that can go to the AH (their soulbound units never) with yours. Theirs is a step of its own
    that says who mails it to whom, "mail 25 Heavy Leather from Bankalt and Miner to Shapri" after "use 9 Heavy Leather
    from your bags" (until 1.163 "take 20 Light Leather from Bankalt"), the material line's plan column says "from
    Bankalt 20", and a pick's own units on them are mailed before they are listed. Unchecked, each pick uses only the
    stock of the character that crafts it: another character's pick its own, yours yours; the same material on two
    characters is then two stocks, and what you buy for another one's craft counts for it once you mailed it. "Exclude
    stock for crafting" leaves them out like your own. Their
    readings change only while they are logged in, so an old reading still counts
  * The bank (1.35, FRV-98, trade/sources/Owned.lua): while it is open, its slots as read on every item move; closed, the
    client's count (`C_Item.GetItemCount` with - without the bank) when it counts the bank then (some item of the last
    reading shows in it: whether it does on Forever is not verified in game, so it is asked, never assumed), else the
    last reading (this session's, or `R.bank` as saved when the bank last closed: after a relog); with no reading at
    all, or one without any item (a read before the bank's containers loaded), the client's count. Until 1.34 the closed bank was always the client's count. `/ffm item <item>` says what you
    hold and how the bank was counted.
  * Your bags and bank are an input of the plan (1.35, FRV-98): 2 s after the last bag event (`BAG_UPDATE_DELAYED`,
    a bank slot change) their units are compared with the last look, and a change (moving items between bags and bank,
    crafting, looting, buying, mail taken out; not sorting) counts once (`FM.stockVersion`); in combat (arrows,
    reagents, potions used) the look waits for the end of the fight, which counts as one change. The mail is looked at
    the same way (1.90, FRV-309: `MAIL_INBOX_UPDATE`). A change of units the marketplace reads (an item of a recipe, a
    material, a pick or a flip, `ReadUnitsMoved`; not arrows or food) is the trigger "Bags and bank" of Auto-refresh (at the mailbox
    the mail's; 1.184, FRV-721); without it the plan stays and Refresh's tooltip says your bags, bank or mail changed.
    Why the maintainer's pick read "48 from your
    bank, AH 136" with 200+ Heavy Leather in the bank (2026-11-22): the plan was held and had been made with the stock of its
    moment (until 1.34 nothing planned again for a change of your bags or bank, held or not), and the number fits an
    earlier pick that used the rest (another Heavy Leather craft of the saved craft log takes 5 each: with 203 held, 31
    of its crafts leave 48), which the line did not say; the counts in the saved data agree with the bank (the craft
    log's 240 held before a craft of 75 at 16:47, the bank's reading of 165 after it). The plan itself is not saved, so
    this is the likely cause, not a proven one.
  * Buyers per day: units that left the AH while nothing cheaper stayed (soldLow), relist bursts capped;
    older records: early-gone x0.3. Trusted after 3+ intervals with buys and 5+ auctions seen. They size a first
    batch and the stock check (days of stock listed by others); your own record sizes the rest (below). Until 1.39
    the plan sold half of them a day, or your own pace (1.22, FRV-66; a commodity only your pace, 1.31, FRV-71).
  * Your own record (1.40, FRV-103, trade/Listings.lua `FM.ListingsRecord`): every post of the last 72h with its
    outcome, by the rules of the analysis behind the formula. An item post (n single auctions at one buyout) sold
    the larger of its sale mails (one unit at its unit price, sent within 15 minutes of its life, each mail once)
    and its distinct auctions with an `osold` at that buyout; a sale's moment is its mail's, else the middle between
    the two list reads; an `ogone` is a sale only through its mail. A piece you cancelled is off the listing from its
    `ocancel` on and the others run on to the post's end; the post ends early only when no piece is left (1.241.4,
    FRV-1170: until 1.241.1 it ended at the last cancel, so the pieces still up counted as not sold at once, and as
    sold only by later mails or lists). A commodity post (one auction) sold n less what
    came back: an `ocancel`, else the expiry mail of its end (its count, sent within 25 minutes of the end; since
    1.245.18, FRV-915, only a mail of the post's character whose count its own lines leave unsold, the post whose
    `ogone` has the same count first: until then the earliest post of the item took it, also a sold out one), else an
    `ogone`; none of them and the post is over (its character's auction list was read after its end: before that it
    still counts as running): sold out; still running, the larger of what its lists saw sell (its `opart` units and,
    since 1.215.3, FRV-826, its sold rows, each once) and its purchase entries, sold out once that is all of it (a
    purchase entry: an `osold` without `s` of one unit, or whose buyout is a purchase's total; an `osold` of more units at the
    unit price is the list's mark of a running auction, no sale). As the Profit tab: an `osold` without `s` (an
    auction merely gone from a list) of an auction that is in its character's newest list after all, with more units
    than were posted, is no sale (FRV-109: a list that came back incomplete). Any other such line the AH said nothing of
    is an auction that sold, or that you cancelled while Forever Free Market was off, and its sale mail decides
    (1.236.3, FRV-1157): each sale takes a mail of its character, item and price, sent up to 130 minutes after it. With
    one it sold. Without one after a complete look into that character's mailbox 130 minutes later or more, it came back:
    a cancel in the middle between the two list reads. Until then it counts as sold. Until 1.236.2 it always did.
    **Proven** = the most of your units of the item
    sold within 8h of a post of yours of the last 72h (all your listings of it count); **your units ran out** when
    nothing of yours was listed at the end of that time or nothing for 15+ minutes inside it. The tooltip's "Your
    sales" is what sold in the 72h.
    * The AH's word counts at once (1.170, FRV-638): an `nsold` notice is its auction's sale from that minute on, for
      an auction of one unit that the newest list still shows running, or the first auction of an item posted since
      that list; `FM.OwnListings` leaves that unit out too. Until 1.169 such a sale was known only with the next look
      at your auctions or its mail, so a craft that sold within minutes stood as listed and unsold for hours. An
      auction with more units tells no amount: the list or the mail has to.
    * **Your own pace** (1.170, FRV-638, `pace`): the units sold in the 72h per day of the minutes you had the item
      listed, at least 2 hours of them (`PACE_COVER`, as for a market's rate).
  * The batch (1.40, FRV-103): what one 8h listing of the pick has (one for 2h takes the same), what you hold included. Proven x 1.25 when your
    units ran out, x 0.75 when units were left ("Proven: 25 sold within 8h (11/21 15:29), your units ran out: one
    listing 31 (x 1.25)"); an item (no commodity) that ran out while it is still far under its buyers grows faster
    (1.228, FRV-956): twice what sold, at most half the buyers of 8h, when that is more than x 1.25 ("one listing 20
    (x 2: still under half of the 182 buyers of 8h)", "one listing 15 (half of the 30 buyers of 8h)"), so 10 -> 20 -> 40
    -> 80 -> 100 at 182 buyers of 8h; without a record of yours a first batch: an item its buyers of 8h, at most
    10 units and at least 1 (1.228, FRV-956; "No sales of your own yet: at most 10 for a first batch (182 buyers of
    8h); more once it ran out", "a first batch is 6 (the buyers of 8h)"). FRV-951 measured his first batches: up to 1 unit
    per buyer of 8h they earned 7.1% of their gold, above that they lost 4 to 5%. Until 1.227 half the buyers of
    8h, at least 10 but never above the buyers of a day (FRV-443). The units of a flip you hold (a Dip's that wait) are no
    such test: without sales of yours they list by the flip rule's one listing, half the buyers of 8h, when that is over 10. A commodity 6% of them and at
    most the settings panel's first batch share of C/24h (FRV-71). Half when the margin (the price after the cut,
    less the cost of one unit) is under the deposit of one unit for the length the batch goes up for (since 1.220, FRV-830; the 8h
    deposit until then: a margin between the two halves nothing when the length rule gives the whole batch 2h) ("Margin 1s 28c under the deposit 2s 05c: half,
    15"), twice for a commodity whose margin is 4 deposits of 8h or more ("Margin 3s 38c is 169 deposits (2c): twice,
    176"). At most the room on the AH (below) and 100 units of an item, 200 of a commodity; what you list on all
    your characters comes off. A batch under one craft or one unit is no pick, and the reason says why ("you list 70
    already (last seen 1h ago): one listing sells 55 (1.25 x the 44 you sold within 8h)", "a first batch is 3 (6% of
    the 50 buyers of 8h), one craft makes 5").
  * Its price and its length (1.259, FRV-1022; `FM.PickLength`, `FM.PickListing` in trade/picks/PassState.lua): every pick lists
    at the price of **The price rule** (below) for its units, what they cost (what you hold at what it cost you) and what you
    list already, 8h or 2h, whichever brings more; never 24h. A wait lists at its target once the price is back, so nobody's
    auctions of now count against it; a flip stands among the listings that stay after its buy. Your own number is a pick at
    any chance: where the rule has no price it lists at the row's List at. Until 1.257 a pick listed at the row's List at (one
    copper under the cheapest of others) and its length came from the rule Listing length (1.220, FRV-830). A batch that is
    whole only because it goes up for 2h keeps 2h with less gold than it asks for, unless no more than half of it is left
    or its units earn the 8h deposit together (what you hold cost you less than one more now). Then it lists for 8h, and
    since 1.245.17 (FRV-873) makes or buys new units only up to half the batch, because one more unit still earns less than
    that deposit; everything you hold is listed all the same ("Margin 15s of a new one under the 8h deposit 20s: new ones
    only up to half, 9"). When so few are no pick (they earn less than your Profit), the whole batch stays; an amount you set
    is made as you set it.
    A flip (Underpriced, Buy-out, Dip, a Dip's units that wait) and the Flip tab stay at 8h. The action, the Deposit line and
    the Confidence line name it ("list 4 at 2g 10s for 2h", "75% at 2g 10s for 2h"), and a 2h pick says why: "For 2h an unsold
    unit loses 10c in place of 40c; 8h would be 79%". A plan that is held keeps each pick's length; an amount you set gets its length with that
    amount and keeps it with "Keep edits"; every other pick gets it again with each new plan. Selling starts the item
    with it.
  * **The Confidence of a pick** (1.259, FRV-1022; `pick.conf`): the one number for how likely it sells, **The Confidence**
    (below) at the price it lists at, for its units and its length. For one that waits (Craft and wait, Stock, wait, a Dip) it is
    the chance that the price comes back times the Confidence of its listing at the target then (`pick.listConf`). The
    tooltip's **Confidence** section names it with what it stands for, "75% at 1g 10s 95c for 8h", a wait's "70%: 84% that the
    price comes back, then 83% at 17s 52c for 8h", and while its listing is under 50% what lowers it the most, the item
    tooltip's reason line ("Few buyers: about 4 a day for your 3 units")
    * **Under 15% nothing is a pick** ("no fair chance to sell: 5% at 49g 89s 97c", rounded down); an amount you set still is one
    * It took the place of two numbers. **Sells**, the share of one 8h listing that sells (1.124 to 1.257, FRV-441, FRV-444:
      `FM.SellShare` with your last ten listings of the item), which the Flip tab, the Sell tab's length and Min. price and the
      Profit tab's Expected still count by. And the old **Conf.** (1.40 to 1.257), how far a pick's numbers could be trusted:
      100% times 0.9 for an item not sold by you yet, 0.6 for estimated buyers or a price maybe cornered, 0.7 for little price
      history, 0.8 for estimated prices, for a station or a tool that could not be had or checked, 0.85 for over 4 days of
      others' stock, for a week not in profit or a flip no search had confirmed, 0.9 for few materials at their price, 35% to
      90% at most in a risen market. None of them is left; what a player can act on still has its own line (a missing station, a
      flip not confirmed yet)
    * A pick frozen or accepted before 1.259 keeps the numbers and the texts it was saved with
  * Expected (1.40, FRV-103; by the Confidence since 1.259) = units x (Confidence x (95% of the price - cost) - (1 - Confidence) x
    deposit): each unit that sells earns its margin, each other one loses the deposit of the pick's length (trade/Cost.lua, else
    the share of the price your sale mails show; for 2h a quarter of the 8h one). A Dip's Expected goes by its backtest (A Dip's
    Expected, below). A pick whose Expected is not above 0 is no pick ("the deposits of what does not sell eat the profit: its
    Confidence is 40%"). The minimum profit per item (the Profit of the budget row since 1.42, FRV-126; 10c and 3% of its cost
    before), the minimum gold of a pick and the worst case at the usual low price stay. Units of the pick's item you hold count
    at what they cost you (1.42, FRV-134: `FM.PaidBasis`, your pool of the item as the item tooltip shows it: the units
    that cost gold at what they cost, the rest at what one more costs now, looted units too since 1.105, FRV-395: they
    cost no gold, and today's price is what they could bring; in a pick of another character's recipe each unit by the pool
    of the character that holds it since 1.225.8, FRV-892, with "Stock of all characters" that one's units first, then
    yours): Expected adds, for the share that sells, what they earn more or less per unit than new ones, the tooltip
    a line "Your 2 held: +32s 37c per item against 2g 40s 17c: you paid", a Stock pick measures its margin and the
    Profit against it ("under your minimum profit per item, 10% = 24s 2c (your 2 cost 2g 40s 17c each: you paid)"), and
    a pick that lists them under the item tooltip's Sell at least says why in orange ("List at 1g is under 1g 3s
    16c, the Sell at least of your 5 on the item tooltip (what they cost you, after the cut): ..."; "what the 2 of
    them that cost gold cost you", "what a vendor pays", "what disenchanting gives, an estimate"; the bare floor since 1.105, FRV-396, no lost deposit in it). A pick that their cost alone
    makes none says so ("your 10 held cost 1g each (you paid): listed with the new ones they lose more than the new
    ones earn"), not that the deposits eat it. Until 1.39: what buyers take of one 8h or 24h listing at the rate above, the better of the two.
  * **Craft and wait** and **Stock, wait** (1.40, FRV-103, `WaitInfo`): when the cheapest price of others is at most
    85% of the usual price (median daily low, last week, with a price on each of its 7 days since 1.207, FRV-781: an
    item first listed this week has no usual price to come back to), a scan of the last 24h saw it at 95% of usual or
    more (the dip is new) and the wait table of the analysis says it comes back (the chance within 2 days and the hours it
    takes, by how much of what is listed sits at the low price and whether more is listed than usual; it waits when
    that earns at least 5% more than listing now, after the risk), a learned craft is made now only when its
    materials cost at most 15% over their usual cost (at the usual price, or the vendor's when that is lower; 1.97,
    FRV-346: until 1.96 only 10% or more under it) and the upside outweighs the downside three times; then it lists
    later at 95% of the usual price: "make 12 > wait until the price is 17s 52c (estimated 10h, 84% within 2 days;
    waits until 06:52 tomorrow at the latest) > list at 17s 52c for 8h". With dearer materials it is no pick ("wait,
    craft later: the price is 24% under usual and comes back in about 10h (about 84% within 2 days, measured on the
    author's realm); the materials cost more than 15% over their usual cost now"); units of it you hold wait as **Stock,
    wait** ("wait until ... > list your 20 at 17s 52c for 8h"), also those of a vendor resell or a flip, which never
    wait themselves. The gold is tied up longer: the score counts 8 / (8 + the hours). The tooltip's **Why wait**
    shows the price now against the usual one ("Price now: 13s 99c, usual 18s 45c (24% under)"), the units at the low
    price, the chance ("Back at 17s 52c: estimated 10h, about 84% within 2 days"; the wait table and `FLIP.WAIT` were
    measured on the maintainer's realm, an estimate on any other, which a grey "measured on the author's realm" said
    from 1.131 to 1.150, FRV-428, FRV-547), the materials now against their usual cost, what listing now would earn and
    until when it waits ("Waits until 04:37 tomorrow at the latest, then it is judged again."; a Dip's "A Dip: judged
    again by each plan until the price is back."): a day after the scan that last saw 95% of usual; then the pick is judged again at that moment's price, as Craft and sell or a held stock, and stays no pick
    while that price is under what its units cost. Until 1.207 a recipe still to learn never waited; now it can, as a
    wait alone (below). `tools/fm_analyze.py waits`
    measures the wait table and the materials threshold again on your saved variables (1.96.3, FRV-127). Its run on
    20 days (15.11. to 05.12., 39,293 dips) set both in 1.97 (FRV-346): crafting at the dip and waiting earned more
    than waiting to craft once the price was back also with materials at their usual cost (+5% of the usual price)
    and up to 15% over it (+6%), and only past that did the gain fall into the noise; every cell of the wait table
    came out 1 to 5 points likelier to be back than before (an item's under 5% at the dip price in a flood waits 8h,
    not 3h). The wait table, back at 95% of usual within 2 days and the median hours, by the share of the listed
    units at the dip price and a flood: an item under 5% 90%, 4h (a flood 89%, 8h), 5 to 25% 84%, 10h (81%, 15h),
    25%+ 80%, 16h (73%, 23h); a commodity under 5% 96%, 2h (94%, 3h), 5 to 25% 92%, 5h (89%, 9h), 25%+ 83%, 13h
    (78%, 19h).
  * **A pick only as a wait** (1.208, FRV-748, measured in FRV-724): a learned craft, and now also a **recipe to learn**,
    that earns too little at the price now waits already from 95% of the usual price down, and is judged on the wait
    alone, by its weighted week (`FM.RecipeWeek`, "Last 7 days" of Learn):
    * the price now is at least 70% of the week's price, else it is no dip: "the price fell to 65% of its week: no dip, a
      new level"
    * the week is in profit on 80% of its weighted days or more, and its price after the cut earns your minimum profit at
      what the materials cost now
    * the materials cost at most 15% over their usual cost, as above
    * both outcomes together earn your minimum profit: chance x (the target after the cut - the cost) + (1 - chance) x
      (the price now after the cut - the cost). What does not come back sells at the price now; the upside need not
      outweigh the downside three times
    * a refused one names its rule after the usual reason ("...; no wait: in profit on only 60% of the last week"). A
      learned craft without a week keeps the 85% and the rules above; a recipe to learn without one never waits
    * these rules say whether to make more of it: units you hold already stay **Stock, wait** by the rules above
    * a recipe to learn stays a **Learn** pick (its goal is the recipe): "learn ... > buy ... > make ... > wait until ... >
      list at ...", with "Why wait" in its tooltip; its price counts over 3 days of sales, the hours it waits in what is
      left. One only to level for never waits
    * a craft or a recipe to learn that earns your minimum now still waits only at 85% or less
  * The chance of any wait by the price class (1.208, FRV-748), in place of the wait table's: back at 95% of usual within
    2 days and the median hours:

    | Price now against usual | Usual price 10g or more | Cheaper |
    | --- | --- | --- |
    | 90 to 95% | 69%, 3h | 89%, 3h |
    | 85 to 90% | 63%, 9h | 83%, 4h |
    | 85% or less | 62%, 12h | the wait table |
  * The order (1.40, FRV-103; the Picks formula since 1.103, FRV-368): `pick.rate` = score / (gold^(1 - θ) x
    seconds^θ), where score = Expected x Confidence, a wait's x 8 / (8 + its hours) (since 1.259, FRV-1022: the chance to sell counts
    twice and the profit once, so of two picks of the same Expected the surer one stands first), gold is Invest and a pick needing less than a quarter of one pick's share counts as needing that
    quarter, seconds the pick's time (below) and θ the formula's: **Maximize PPG** θ = 0, the best expected profit per
    gold (the order of 1.40 to 1.102, exactly: score / Invest); **Optimized profit** (the default) θ = 0.5, score /
    sqrt(gold x seconds); **Maximize PPH** θ = 1, the best expected profit per second. "Also good" sorts the same way,
    and every pass of a plan (FRV-240, FRV-243, a plan made again after an edit) uses the plan's formula.
  * **The Picks formula** (1.103, FRV-368, FRV-369; designed and measured in FRV-366 on 126 of the maintainer's plans,
    written up on the formula page): a dropdown on the Picks tab only, left of the profession dropdown
    (`WowStyle1DropdownTemplate` with radio entries, `FM.PICKS_FORMULA_UI` in ui/table/FilterRow.lua): **Optimized
    profit** (`optimized`, the default), **Maximize PPG** (`ppg`), **Maximize PPH** (`pph`), saved in
    `tablePicksFormula` (per character through the Settings scope; any other value reads as Optimized profit,
    `FM.PicksFormula` in trade/calc/Triggers.lua). A choice is saved for the next plan (1.175, FRV-673; until then it made one
    at once); the entry already chosen does nothing. Its tooltip (while Shift is held, like the other dropdowns'): "How the plan weighs your
    gold against your time. Select 'Maximize PPG' if you have spare time for crafting, 'Maximize PPH' if you want to
    save time at the cost of profit efficiency, or 'Optimized profit' to balance between PPG and PPH." and a line per
    entry. In words: a further pick is worth its place when it raises the plan's profit by more than θ times what it
    adds to the plan's time (both in percent): half of it with Optimized profit, all of it with Maximize PPH, nothing
    with Maximize PPG. No value of your time is set anywhere: the plan's own profit per hour is the price of its time.
    What to expect on his plans: Maximize PPG 3.8 picks and 25 minutes a plan; Optimized profit 3.1 picks, 6% less
    Expected in 20 minutes (18% more per hour); Maximize PPH 2.0 picks, 19% less Expected in 13 minutes (55% more per
    hour). A plan keeps the formula it was made with (`pickFormula` in `PICK_FIELDS`; a plan of before 1.103 is one of
    Maximize PPG).
  * **A pick's time** (1.103, FRV-368, `FM.PickSeconds(pick, c)` in trade/picks/Pass.lua, the constants in `COUNT.TIME`):
    fixed seconds and seconds that grow with its size, set in `Evaluate` (`pick.secsFixed`, `pick.secsGrow`,
    `pick.secs` = both, at least 1). Measured in FRV-366 from 284 of his sessions unless marked as assumed: 80 s per
    item bought on the AH (a flip's item, each AH material in `pick.buys`; vendor materials none; a vendor resell's 80 s
    assumed), 95 s per craft pick besides its casts, each craft's cast as `FM.CraftRowSeconds` counts it (the recipe's
    cast + 0.5 s and the materials it crafts itself; 12.5 s + 0.5 s when the client does not tell the cast), 25 s for
    the listing, 6 s per mail of it (one per unit of an item, 3 for a commodity: assumed), 60 s for a recipe to learn
    (assumed), and 240 s per plan in the count (the way to the AH and the mailbox, the windows, the scan: assumed
    middle of the fits' 87 to 290 s). Stock and Stock, wait: the listing fixed, the mails grow; a flip and a vendor
    resell: the buy and the listing fixed, the mails grow; Craft and sell, Craft and wait: the AH materials, 95 s and the
    listing fixed, the casts and the mails grow; Learn: as its craft, + 60 s.
  * **A week not in profit** (1.208, FRV-750): a recipe to learn that was in profit on under 80% of its weighted week is no pick
    ("in profit on only 57% of the last week: no recipe to buy"), unless you set it yourself: then its status says so. Measured in
    FRV-724 on 16,584 recipe-days: of those Picks' rule took, 3% sold under cost when the week was in profit too (1,534
    days, +2.52g median), 18% when it was not (324 days, +0.41g); crafts that cost 10g or more: 5% against 34%. A learned craft
    of such a week was cut x 0.85 from 1.208 to 1.257; its Craft row still tells its week. Stock listed by others for over 7 days of
    buyers is no pick
  * The plan log (1.40, FRV-103): every plan's picks go to `plans` (Data format), so the order and the plan can be
    measured later against what sold (FRV-125, the `listings` report of tools/fm_analyze.py); since 1.103 each line
    names the plan's Picks formula (FRV-368), so the formulas can be measured on what sold (FRV-372), and since 1.259
    (FRV-1022) the price the pick was planned to list at and the Confidence there.
  * **Recipe cooldowns** (1.145, FRV-520, FRV-521; `trade/Cooldowns.lua`, `trade/CooldownData.lua`, `FM.PicksCooldownWhy`
    and `FM.PicksCooldownChoice` in trade/picks/Supply.lua): a recipe with a cooldown can be crafted once until its cooldown
    ends (Transmute: Arcanite 47 h, Mooncloth 95 h), and the transmutes of Alchemy share one: after any transmute none
    is ready until the cooldown of the one cast ends (10 min after Transmute: Elemental Fire). The cooldowns come from
    the client's own tables (`tools/build_cooldowns.py`). When each one ends is saved per character: your own cast of
    such a recipe sets it at once (now + its cooldown, for every recipe that shares it), and every read of your open
    profession window's recipes replaces it with what the window says (`C_TradeSkillUI.GetRecipeCooldown`, a secret
    value changes nothing); an end in the past, or none saved, is ready. Another character's cooldown is known from
    its own casts and its own window reads, else it reads as ready.
    * **One craft a cooldown.** A pick of such a recipe makes the units of **one** craft while it is ready, wherever
      the market would take more (the batch, the room on the AH); none while its cooldown runs: then it is no pick
      (what you hold of it is still a Stock pick) and its reason says when it is ready, "On cooldown: ready in 13 h"
      (hours rounded up, minutes under an hour). An amount you set (below) and the rest of a pick an automatic plan
      kept are cut the same way: your number shows red with "(one craft per cooldown)" and the input's tooltip "Only
      1 can be made now: its recipe is crafted once per cooldown (cooldown: 47 h, shared with the other transmutes)";
      a kept pick's target becomes that one craft. A cooldown is cast by one pick of a plan: once a pick has it, a
      later pick of a recipe that shares it is no pick ("its cooldown is used by the plan's pick of Arcanite Bar
      (Transmute: Arcanite)"); your set picks and frozen picks keep theirs ("kept for your pick of ..."). A material
      the plan crafts with a cooldown (Arcanite Bars for Arcanite Reaper) is crafted once and the rest bought, its
      material line saying "bought: its cooldown is used by Transmute: Arcanite in this pick" (or "On cooldown:
      ready in ..." while it runs).
    * **A craft made by using an item** (1.160, FRV-544; `FM.USE_CRAFTS` in `trade/CooldownData.lua`, `UseRecipe` in
      trade/sources/Patterns.lua): the Salt Shaker turns a Deeprock Salt into a Refined Deeprock Salt once in 71 hours, and no
      profession window lists it. The generator finds such items in the client's tables: the item asks for one of the
      professions, its use makes an item from reagents and is no recipe, the item stays, and what it makes is not
      bound and worth something to a vendor; today that is the Salt Shaker alone. A leatherworker of 250 or more has
      it as a craft of Leatherworking, "Refined Deeprock Salt (Salt Shaker)": a Craft row with its profit and a
      candidate of Picks, under the rules above (one a cooldown, "On cooldown: ready in 71 h"). Its tool is the Salt
      Shaker by its ID: one in your bags, bank or mail, no line; none, the plan buys one at the AH's price (Tools by
      their kind). When the cooldown ends is set by your own use at once, and read from the Salt Shaker you hold in
      your bags or bank (`C_Container.GetItemCooldown`) 5 s after login, 2 s after the use and whenever the client says
      item cooldowns changed (`BAG_UPDATE_COOLDOWN`) or a plan or tooltip needs it: a running cooldown replaces the saved end, and since 1.171 (FRV-640)
      nothing else does: "none" says nothing, as the client answers it too while it does not know the item's cooldown yet
      after a login (until then that cleared the end, and the salt was planned as ready). The saved end runs out by
      itself. It gives no skill-up, Ctrl+click says it is in no profession window, and the craft log has
      each use as a craft. A Refined Deeprock Salt another recipe needs (Cured Rugged Hide) is always priced at the AH:
      one in 71 hours supplies no batch; a pick of the plan that makes one gives it to the pick that needs it (1.187,
      Linked picks). Not yet verified in game
    * **Which recipe gets a shared cooldown** (FRV-521). Of the ready recipes of one cooldown (the same character's)
      that would be picks of the plan's own, only the one that earns the most per hour of its **effective
      cooldown** is offered: its Craft row's profit per craft at the prices now divided by the longer of the
      recipe's own cooldown and your **usual gap** between uses of that cooldown, the median gap between the
      character's last 10 uses of it in the craft log (any recipe that shares it), 24 hours while fewer than 3 are
      logged (a tie: the first). So with no use logged Transmute: Arcanite (16g 83s a cast over 47 h) wins over
      Undeath to Water (2g 24s over 24 h), though Undeath to Water earns more per gold; someone who transmutes
      every ten minutes gets Elemental Fire (78s every 10 minutes). The others give no pick and say why, "Transmute:
      Arcanite earns more with the shared cooldown (35s an hour of it, against 9s)". A recipe still to learn, your
      set pick, a recipe Crafting diversity keeps out (it leaves the cooldown to the best of the others) and a
      cooldown of its own (Mooncloth) take no part; the plan made with the gold of the empty places and Dynamic
      picks count choose the same way.
    * **Tooltips:** a Craft row's and a pick's tooltip name the recipe's cooldown under the recipe line, "Cooldown:
      47 h, shared with the other transmutes" ("Cooldown: 95 h" for one of its own), then for a learned recipe its
      state, **Ready** in green or "Ready in 13 h" in red, and for a recipe that loses its cooldown to another of the
      character's learned, ready recipes the line in orange that names the one that earns more. A recipe on
      cooldown stays in the Craft tab with its numbers.
  * **Amount** (1.47, FRV-154), a column between Type and Invest and an input: what a craft makes (the "make N" of
    its steps line) and what a vendor resell or a flip buys. Click the number, type yours and press Enter (a click
    elsewhere applies too, Escape puts the old number back; whole numbers from 1, anything else changes nothing): the
    pick becomes a **set pick** (1.57, FRV-188). Its row alone is made again (`FM.SetPickAmount` and `FM.ReplanPicks` in
    `trade/calc/Light.lua`, `FM.RemakePick` in `trade/picks/Remake.lua`); the plan's other picks keep their numbers until the next plan, which is
    made around it (1.175, FRV-673; until 1.174 at once with Auto-refresh on), and the last ones make room when it needs
    more than the budget (1.241, FRV-1146, below). The maintainer's example for that plan:
    budget 70g, Picks 3, the plan 2x X (20g), 2x Y (20g), 3x Z (30g); X set to 5 gives 5x X (50g), 1x Y, 1x Z, within
    the 70g, X still first.
    * The set pick takes your number by the plan's own rules (the materials up the AH ladder, buy or craft, what you
      hold, the price to list at), so its steps line, Invest, Expected, Conf., its tooltip, Ctrl+click's count and what
      Shift+click snipes follow. The batch, the room on the AH, its share of the gold, the stock listed by others and
      your minimum profit no longer cut it (your choice; FRV-154 cut at your minimum profit with an orange note, gone):
      under your minimum profit or at a loss its status icon says so (below). The AH's materials, a vendor's limited
      stock and the flip rule still stop it: it then makes or buys what they allow (Invest, Expected, the steps,
      Ctrl+click's count and the sniper go by that), the input shows **your** number in **red** (1.48, FRV-187,
      `FM.AmountShown`) and the steps line ends the step it is about with a short red note (`pick.amountNote`): "(no
      more available for flipping)", "(the vendor has no more)", "(Heavy Hide for 7 only)" and "(no Heavy
      Hide)" (1.253, FRV-1211, the material the AH has too few of: The amount follows what can be made, below), "(one craft per cooldown)" (1.145, FRV-520: a recipe with a cooldown, above);
      the input's tooltip has the full reason (`pick.amountWhy`, "Set by you: 2. Only 1 can be bought now: ..."). When
      nothing at all can be made or bought for it, at the edit or at a later plan (its cheap listings gone, no craft of
      it in the numbers now), your number ends, the plan picks the item by its own numbers and a chat line says why
      ("Failed to set the amount of ...", "...: the amount you set is no longer kept, ..."): shown nowhere, it could
      neither be emptied nor removed.
    * It **keeps its place** (changing an amount never changes the order), and the next plan chooses its other picks
      with "Picks N" (the set picks count in it) and what is left of the budget: the gold your set picks need
      is kept for them first, so raising a number takes budget from every other pick and lowering it gives budget back.
      A pick placed before one of yours may take the cheap units of a material both buy: before each pick the plan
      counts what your numbers cost after it, and one that would leave them short gets less gold or no place
      (1.225.8, FRV-889; until then such a plan could need more than the budget).
      Picks are placed in rank order: a pick ranked before a set pick takes its materials first, as in the plan (it may
      already have crafted with them), your number takes what it leaves, the picks after it get the rest. Picks that no
      longer fit go to "Also good, but out of scope"; set picks together over the budget are allowed, and the summary
      line says "over budget" in orange right after the budget (and in its tooltip).
    * **The plan shown keeps to its budget** (1.241, FRV-1146, "the plan keeps to its budget" in `trade/calc/Light.lua`; until
      1.239 the number got red and the whole plan was over the budget until the next one). After an amount you set, a pick
      you added or pulled in or a new target of a frozen one, the plan's last own pick that needs gold goes to the head of
      "Also good, but out of scope", then the one before it, until the rest fits. Yours stay: frozen, accepted and completed picks
      and those with your number. The maintainer's case: budget 98g 41s, three frozen picks, the Turtle Scale Helm set to
      10; the Cured Rugged Hide (#9, 40g 26s) had to go.
      * A pick that made room keeps its amount, steps and Expected; it takes none of the plan's gold (needs, Expected and the
        number of picks follow at once, the summary says "(2 made room for yours)") and the sniper buys nothing for it,
        unless you send it yourself. What it was planned with (your units, the cheap listings) stays its own until the next plan
      * Lower or reset the amount, remove, hide or complete a pick, and those that fit come back to their places as they were, the
        upper one first. The gold still free then waits for the next plan ("the gold of a pick that made room is free")
      * A number of yours is **red for the budget** only while your own picks alone need more than it, counted from the first
        one, the frozen ones before the others. It is read from the plan shown (`FM.AmountShown`), never saved with the
        pick, so it is light blue again once they fit
      * What an AH search changes by itself (a flip that buys more units now, below) moves no pick: the plan waits with "a
        flip buys more units now", and the next one evens it out
      * Tests `planroom_test.lua`, and `random_plans_test.lua` after every random step
    * The pick is made again **as of the plan's own moment** (review round 3 of PR 69): with the latest scan's prices, but
      with your bags and bank as the plan read them (`pickOwned`), its budget and gold (`pickFunds`), what it carried
      over (`pickCarry`) and its time (`pickNow`: every pick's `planAt` and a new craft's `since`, `pickAt` stays). So
      what you bought and crafted since the plan stays progress ("buy 4 more", "4 / 8"), shared out over the picks in
      the plan's order: with both picks' 11 Heavy Leather bought, the first set to 15 and the second to 12, the two
      together ask for the 5 that are missing. A craft's number counts from its plan (crafts before it that an
      automatic plan carried do not count against it); a material the plan never looked at is read as of the plan too
      (your units now less what was bought of it since), and your listings are the plan's too (a pick whose crafts you
      posted since keeps its batch). A craft pick with progress since the plan (crafted, or materials bought for it)
      keeps its target whatever its share of the gold says now, so what was bought and crafted for it stays its own; a
      set pick done since the plan stays at its number ("made 5") until the next new plan, and the sniper buys nothing
      more for it. Units that reached your bags outside the plan are not seen (a new plan has them).
    * A number set on a pick **out of scope** keeps it there with your number: that pick alone is made again (on its
      own, as the plan judged it), the plan is not, so it takes none of the plan's gold and does not change the plan,
      also when the scan moved since (its tooltip's first line says so); one that made room (above) then stays out with it. Emptied, it is out of scope by its own numbers
      again; Remove from Picks takes it out of the list.
    * Set picks are saved per character (`setPicks` in Data format): an alt's plan neither keeps nor changes them.
      **Keep edits** (since 1.174, FRV-621, the last row of the left column of Picks' Filters dialog; from 1.59, FRV-221,
      to 1.173 a checkbox right of "Auto-refresh" at the right end of the budget row; "Lock
      manual plan changes" at the end of the summary line in 1.57 and 1.58, where it covered the line's end;
      `tablePicksLockManual`, on by default, each character's own): a new plan (Refresh, or one Auto-refresh makes)
      keeps every set pick with its number and in its place, in the plan or out of
      scope, even when the scan says it is no longer pick #1, and the tab's filters (the profession, the place, a
      maximum, Exclude crafting) do not drop it, nor do the Vendor and Flip tabs' own cuts (a vendor resell that earns
      under 10c now, a flip whose market has too few buyers or too much stock now: it keeps your number with its status icon; a flip with nothing left
      to buy on the AH ends), nor an item that circulates too little now or has no sales known (the formula's room and
      batch: your number is the listing then); a craft's crafts since you set it count toward your number ("Make 3 /
      5", listed with it), a flip's AH purchases since you set it, a vendor resell's units you hold more than then.
      Off, a new plan starts from its own numbers and your amounts are dropped.
    * A set pick ends when you empty its input and press Enter, or the row menu's Reset amount (1.49, FRV-194): the
      plan's own pick of it back; when it is done (everything made, or for a flip or a vendor
      resell bought): it behaves as any pick once its target is reached ("made 5", then listing what you hold) and the
      next new plan no longer keeps it; by the row menu's **Remove from Picks** (only on a set pick; its first entry until 1.103,
      in the last group since 1.104, FRV-383): the pick leaves the plan at once (its gold waits for the next one), a later new plan may
      choose the item again by itself; by Mark as completed; and by Ignore (out for good). Hidden from Picks for a
      time, it waits with your number.
    * **Accepted picks** (1.167, FRV-626; `trade/PickState.lua`): a pick you act on is accepted: Add plan to sniper (the
      menu or Shift+click), Snipe materials... of its item, a click on its row that opens it on the Buy tab, Show on Buy
      tab, a purchase of one of its materials (the sniper's or yours; the plan's sharing of purchases says whose it is,
      `FM.PickMark` before the log line and `FM.PickBought` after it), a craft of its product, its recipe learned, a flip's
      item bought at the AH or a vendor flip's from a vendor, a Stock pick's units posted. Accepted = frozen (below) with
      `pick.accepted`: its target stays while the rest of the plan keeps updating, also over a `/reload` (a flip takes more units
      of the same bargain, see A search shows more units than a flip buys); one out of scope
      joins the plan. Unfreeze this plan gives it back to the plan with its progress. While a pass runs the plan takes it in
      at its end (`FM.PicksSettle`).
      * **Its Amount** reads "3/10": the done part counts the step that is the pick's goal (`FM.PickGoal`): Craft and
        sell, Craft and wait: crafts of its product since its plan (FRV-104's count); an AH flip: its units bought at the
        AH; a Vendor flip: its units bought from the vendor (the vendor log); Learn: its recipe learned ("0/1", "1/1"; the
        crafts it planned come as a craft pick in the next plan); Level for: the same, or for a recipe you know that waits
        for its station a craft of it; Stock and Stock, wait: the units of it posted since its plan. A pick you did
        nothing for shows its target alone, "10" (a recipe "1"); one that already has progress without being accepted
        (carried over by a new plan, or unfrozen) shows it too. The Amount tooltip names what it counts ("3 of 10
        crafted").
      * **Completed** ("10/10", `FM.PickDone`): the row and its steps line get a dark green ground, the steps line
        starts with "Completed (Shift+LMB hides it):". It takes no gold, no units and no place in the plan any more
        (`p.done`), and what you buy later of its materials is the other picks' (`doneAt`). It leaves at the next new plan
        (Refresh, or an automatic one; no deep scan needed) with **Hide completed plans automatically** on (Settings >
        Picks, `tablePicksHideDone`, on by default), and at once by Mark as completed or a Shift+click on it; there is no
        timer. Off, only those two hide it, and until then the plan has no other pick of its item.
      * Change total amount (or a click on the number) sets its new target, the progress stays: "8/15" becomes "8/20". A
        number under what is done counts as what is done, which completes it, and the chat says so. Reset total amount
        gives back the plan's own total, the one before your first change (`planAmount`, kept with your number over new plans): "8/15" again, with what
        you did meanwhile (1.178, FRV-652; until 1.177 the number the plan had for it then, on top of what is done, which
        a pick the plan never had a number for, one you added, still gets). When that many can no longer be made or
        bought, the chat says what the total is instead. `FM.SetFrozenAmount`: the pick is made again for what is left
        (`FM.RemakeFrozen`). An unfrozen pick that shows its progress keeps it the same way. A
        pick you added with your max prices keeps them for your new number, also with Keep edits off.
      * **What was bought for it stays its own**: the purchases of a material several picks buy go to the accepted one
        first (Freeze this plan, below), the one accepted first before the others, and when it is completed and leaves, is
        hidden, unfrozen or gets a new target, none of them falls to another pick: the next one still buys all of its own
        (`FM.KeepShares`, `FM.SpendShare`). A pick you unfreeze keeps its own units and gets none of another's until
        the next plan. A hidden one takes nothing until it is back, also when another character of the realm hid it or showed it
        again (`FM.SyncPauses`). What you buy while a new plan is being made counts once, too.
    * **Freeze this plan** (1.111, FRV-404; "Freeze plan" until 1.166): that one pick stays exactly as it is shown, its amount, Invest, Expected, steps and tooltip, while the other
      picks follow each new plan (Auto-refresh, Refresh). Nothing is planned again when you freeze it. It is saved per
      character (`frozenPicks` in Data format), so it stays through every new plan and a `/reload`, with "Keep edits"
      on or off. Its steps line starts with "Frozen:" in light blue, its tooltip says under its name "Frozen 12 Dec,
      14:05 (right-click: Unfreeze this plan)" (one line since 1.151, FRV-547) and what the AH can no longer give
      it. Of a craft only the amount follows the AH then (1.253, FRV-1211, The amount follows what can be made, below). In every new plan it keeps its place, its item is
      no choice of the plan's (one pick per item), and it counts against the budget like a set pick: it takes the gold
      it still needs (its Invest less what was bought for it at its prices, its crafting station or that one's materials too, and less what the crafts you already made
      no longer need), the AH units it still buys and your units its crafts left to make use first, and the plan's
      other picks are chosen for what is left; it counts in "Picks N". Its progress counts as before ("make 31 more",
      "buy 1 more ..."): what its plan had given it of your purchases when you froze it stays its own (freezing
      changes no steps line, also not of the picks before it), and what you buy of a material after you froze it is
      its own first, before the plan's other picks get any (vendor purchases too, since 1.171, FRV-634); a frozen flip counts what you bought of it since the scan
      it came from. A flip an AH search shows gone is cut to the units it has and those still listed for it, and ends
      when nothing is left of either (1.167, FRV-625, see A search shows a flip gone; until then it stayed, with
      "Unfreeze its plan to plan without it"); a confirmation does not change its confidence or Expected.
      * **On a pick out of scope** (1.167, FRV-627; greyed out until then) it pulls the pick into the plan, as its last
        (since 1.249 one that needs another crafting station than the plan waits for it instead, FRV-1215, One crafting
        station a plan above): when the gold does not pay for all, the plan's last own picks make room for it (1.241, FRV-1146, Amount above;
        until 1.239 all stayed until the next plan). Where your frozen picks
        and those with your number alone need more than the budget it joins all the same, the plan waits with "the picks
        need more than the budget", and the plan's section ends with a line about it (below). The units of yours it uses
        are held back from the other picks of the next plans like those of a pick of the plan (1.225.8, FRV-888; also when
        an action accepted it there).
      * **The line at the end of a plan over its budget**, above "Also good, but out of scope" (`FM.PlanEndLine`; since 1.252.5, FRV-1245, whenever the summary says "over budget", so also for picks with your number;
        until then only for frozen and accepted ones, and always the red one):
        * "Over the budget's scope: Using 88% of your gold (80% planned)" in orange while the gold is enough: what the plan
          needs of the gold it was made with (the summary's "Gold", `pickNeed` / `pickGold`), rounded up, and the budget that
          counts, a % or the amount set by hand ("(100g planned)")
        * "You don't have enough gold for this plan!" in red when it needs more than all of that gold (`FM.PlanOverGold`)
      * Its Amount can be changed and reset (1.167, FRV-626: a new target, its progress kept) and it can be hidden for a
        time; Edit pick... and Remove from Picks wait until you unfreeze it (greyed out with "Unfreeze the plan first"; a
        number you had set on it applies again after Unfreeze); Add item to Picks... of its item is greyed out too.
      * **The AH lists too few units at its "up to" price** for what it still buys (its listings are gone): a craft's price or
        amount follows (1.253, FRV-1211, The amount follows what can be made, below). A flip and a station it buys stay as
        planned, with a red note behind the step ("(only 12 of 40 listed at its price)") and in the tooltip ("The AH has only 12 of
        the 40 Heavy Leather it still buys at a price that still pays."; until 1.251 crafts too). Its status icon reads a newer
        scan's price, as a held plan's does. Since 1.247.1 (FRV-1210, `FM.FrozenShortNow`) both numbers are as of now: the units
        the pick still buys, Buying's number, against those the newest AH search of the item since the plan lists at its price, else
        the plan's snapshot, less what you bought since for whichever pick and what the frozen picks before it still buy (80 to buy,
        68 listed, 40 bought since: "only 28 of 40"). Nothing left to buy, or enough listed again: no note, without a new plan.
      * **Unfreeze this plan** gives it back to the plan: it stays as shown until the next one (1.175, FRV-673; until
        1.174 Auto-refresh on made one at once), which chooses it as any other (one Auto-refresh makes keeps a craft's
        target and what you crafted of it). A completed pick you unfreeze counts among the plan's picks again at once, its
        gold and Expected with the next plan (1.226.11, FRV-1018). Ignore ends it too. The sniper follows a frozen pick in
        a new plan with what it still has to buy, never its plan's units again. The plan log marks it "e" (set by you) and
        the picks around it "r".
    * **Linked picks** (1.187, FRV-722; `trade/PickLinks.lua`): when one pick of the plan makes an item another pick buys
      at the AH as a material (Refined Deeprock Salt, pick #1, for Devilsaur Leggings, pick #2), the two stay two picks,
      but the second takes the first one's units before it buys any. Until 1.186 the salt went on the AH while the
      leggings bought the same salt there: a plan looked only at your own stock and at what an earlier pick crafted too
      many of as a material, never at what a pick makes to list.
      * **The steps**: the pick that needs it reads "Make 1 Refined Deeprock Salt with pick #1 first" until it is made, and buys
        the rest; the maker reads "Craft 3 ... > Keep 2 for pick #2 (Devilsaur Leggings) > List 1 at ...", without a listing when it
        keeps all. In the materials table the line says "pick #1 makes 1", its grey note "1 you make (pick #1)" ("you made" once
        it is crafted, "you have" for units a Stock pick would list). Amount stays as planned.
      * **Who takes**: a craft pick or a recipe to learn, for what its plan buys at the AH and was not bought yet; your
        frozen and accepted picks first, then by their number. One that crafts the material itself takes none, the others
        still do.
      * **Who gives**: a craft pick, a recipe to learn or a Stock pick of the item, of the same character. First the units
        there (in your bags, bank or mail), then those still to make; a recipe with a cooldown gives the one craft it can
        make, none while its cooldown runs, and the rest is bought. A completed pick's unit counts while you hold it,
        also after the pick has left the plan (not while another pick crafts the item for itself: it may be that one's);
        posted or sold, it is bought at the AH as before. A hidden pick and one out of scope give nothing more. One of yours
        that waits for its crafting station (FRV-1215) gives the units it has made; those still to make only to a pick that
        waits for the same station, any other pick buys them. A pick
        that waits for a better price (Craft and wait; Stock, wait) keeps its units when that price less the AH cut is
        more than the other pick would pay for them. With "Exclude stock for crafting" only what a pick of the plan makes
        is taken, not what you held.
      * **What the crafts used** is not bought again. Which units a craft took is read from the craft log (Data format:
        each batch names its materials), also through a material the pick crafts itself: the salt is used once the
        leggings' own hides are cured. Hides that are gone are cured again: as many as the picks still need beyond what
        is there, what they still cure and what they still buy, so a hide a craft leaves over, one another pick's crafts
        took and that pick makes or buys again, or one of a pick that makes hides to sell is not missing. Whom a batch was
        for: One unit, one pick, below. What was neither bought nor set aside for the pick came from what
        was there at that craft: the maker's units stay charged to it, whatever else of the item you hold; any other was
        yours ("2 of yours" in the tooltip). A purchase that waits for the server's answer counts as there. When the craft took units another pick had set aside, bought or crafted for
        itself, as many are made or bought again, until the pick that took them is completed. A half made or completed
        maker does not list the units a new plan's pick uses from your bags, nor those a completed pick used in place of
        crafting its own.
      * **The money**: the Invest of the pick that takes them is less by what those units would have cost, the maker's
        Expected counts them at that price instead of their sale, and its deposit is only of what it lists. So the
        summary's Invest, the budget and Expected count each unit once, and a new plan spends the gold saved on further
        picks. What a frozen or accepted pick buys again (its crafts took units another pick needs) comes off the budget and
        the cheap listings before the plan's own picks take theirs (1.226.6, FRV-958), also where the plan chooses its number
        of picks beside your set picks (1.226.11, FRV-1019). Their place in the plan does not change: each pick is still
        judged as if it bought and listed everything.
      * **A frozen pick** stays as you froze it (its plan, its prices, its saved copy); only where the units come from
        changes, so it never costs more than when it was frozen. When the maker is hidden or its unit posted, it buys them
        as before.
      * **Sniper and craft queue**: "Add plan to sniper" sends only what is still to buy ("Nothing to snipe ...: your other
        picks make what it needs"); when a link ends later, a Shift+click on the pick adds the units again. "Add plan to
        queue" puts the maker's recipe before the pick's.
    * **One unit, one pick** (1.188, FRV-736, FRV-737, FRV-739; `trade/PickLinks.lua`): a unit you hold counts for one
      pick, and only while it is there. Until 1.187 a pick counted the units its plan had set aside from your stock until
      it was completed, whatever became of them: "use 2 Rugged Hide from your bags" with 1 in the bags, the sniper done
      at 1 of 1.
      * **What is there**: your bags, bank and mail, with your purchases on their way. A unit bought for a pick is "bought",
        never also one of "your" units. The materials table counts what is there, the steps name what waits in the mailbox
        ("Take 2 Rugged Hide from the mailbox").
      * **What is gone** (sold, used in a craft that was not the pick's): the pick buys it again, also in its Invest, the
        Buy tab and the sniper ("Buy 2 Rugged Hide", under the material: "2 of yours are gone (used, sold or another pick has
        them): bought again"). Where several picks set aside the same item, your frozen and accepted picks keep theirs and
        the last pick misses it. Units back in your bags come off again.
      * **Nothing is bought again while something is not read**: right after a login before the bags are loaded, while the
        mailbox holds more mail than it shows, and with purchases of before the login until you opened the mailbox once.
      * **Whom you crafted for**: hides cured while Devilsaur Leggings cure their own are the leggings', not progress of
        the Cured Rugged Hide pick, and do not accept it when it is out of scope (until 1.187 they did both, which also
        pulled its gold into a plan that had spent the budget). A pick that crafts an item as its material comes before the
        item's own pick when that one is out of scope, or when it is frozen or accepted and the item's own is not; else the
        item's own pick comes first, up to its target. Decided when the batch is logged (`craftsFor` in Data format);
        batches of before 1.188 count as they did.
      * **A new plan** leaves the units a frozen pick set aside, bought or crafted for itself and still needs out of what
        the other picks use or list. Until 1.226.6 too few of them once its crafts had used units that were not its own:
        another pick used those and bought them again (FRV-1017). It keeps the units bought for another frozen pick beyond
        that one's need, too. The other picks buy after its listings, but only those it buys: the listings of the units it
        buys no more and the ones dearer than its "up to" price are theirs (FRV-1030, until 1.226.21 they were priced past
        the dearer ones).
      * **An amount you change later**, up or down, is made as of the plan, whatever you bought, crafted or sold since
        (FRV-1028, FRV-1033): every frozen pick, wherever it stands and also once it is completed or unfrozen or was hidden
        for a while, has the units and the listings the plan gave it, and the pick you change keeps the units of yours it
        was planned with that no frozen pick needs. A pick you added has them before the plan's own picks after it, also
        before a Stock pick that lists them. Of the units the plan left over it gets no more than are there now for no pick:
        what a craft or a frozen pick's new target used, or what you sold, it buys. What you bought for a frozen pick
        before its new target counts with them when that pick needs it no more (not with "Exclude stock for crafting" on,
        and not when the new target is no more than what is done already: that completes the pick, and what is left of its
        units waits for the next plan). What you bought for the pick itself stays its own purchase, at its price, however
        few it buys then (FRV-1085, until 1.245.9 some of it counted as units of yours beside a frozen pick with a new
        target, and its Invest was too low). That never makes it do more or make less: where it would have to buy or craft
        units again (nobody sells the item any more, crafting it is cheaper by now, you bought it from a vendor and the pick
        buys at the AH), they count as units of yours.
        A spare unit that a pick's own crafts leave over (a recipe that makes two) counts once: until it is crafted for the
        picks after that one, then as one of those in your bags. Until 1.226.21 a lowered amount used the units of a frozen
        pick further down the plan, and materials used since the plan could count as yours until the next one. Not yet
        verified in game
      * **A purchase two picks share** (FRV-736) goes to what each still has to buy after the units it takes from other
        picks. What was bought for a pick beyond what its crafts still need (they took a unit that was another's) is there
        for the next pick that buys the item. Not yet verified in game
    * Stock picks show the units they list and Learn picks their 1 recipe ("-" until 1.166), neither can be set. A saved sort of the Picks tab
      follows its columns past the Amount and status columns.
    * The sniper follows an edit within the plan (`FM.SnipeFollowPlan(picks, at, true)`): every traced pick gets
      what it still has to buy (its units less what was bought for it since the plan, `FM.PickBuysLeft`), never more
      than it was sent with: a number you raise waits for your Shift+click on the pick, which adds the rest (1.158,
      FRV-608), also on an accepted one. A pick lowered under what was already bought for it, or to a number your own stock covers, stops the
      sniper for it, and it stays traced with nothing left ("all bought" in the tooltips): its number put back gives
      the rest back. An item nothing was bought of yet, which no other pick and no number of your own needs, leaves the
      list ("no pick needs ... any more, removed"); a Shift+click on the pick sends it again. A flip's or a vendor
      resell's number counts from the edit: such a pick has no progress in its steps line. What you bought of a flip
      since its plan (or your edit) still comes off what the sniper is given for it (1.158, FRV-608).
    * The plan log gets the next plan whole: the set pick's line marked `e` (`xe` out of scope), the picks planned
      around it `r` (`xr`), which `tools/fm_analyze.py listings` leaves out (Data format). Not yet verified in game
  * **The status** (1.57, FRV-188): a column right after Expected without a header label, empty by default; Expected's
    numbers stay where they are and the icon sits to their right (18 px, from On AH, C/8h and C/24h). A warning sign
    (the dialogs' alert, `Interface\DialogFrame\UI-Dialog-Icon-AlertNew`): the pick earns less than your
    minimum profit (the Profit of the budget row); hover: "Below your min. profit setting." (the % on a unit, the amount
    on the whole pick, FRV-635), or a recipe to learn you set is in profit on less than 80% of its last week (1.208,
    FRV-750): "In profit on only 57% of the last week." A red cross (the ready
    check's `UI-LFG-DeclineMark` atlas, the loot roll's Pass where the client has none): the pick loses money now, its
    Expected under 0 ("-26s 09c 8h", the minus in red; for a held plan's pick the Expected at the price now shows
    then); hover: "Is not profitable as of now." A set pick can get either;
    so can a frozen pick once a newer scan moved its item's price, and any pick of a plan kept over a `/reload`
    (`FM.PickStatus`: a craft, a vendor resell or a Stock pick read at the price its item lists at in the pass shown; a
    flip has its own AH check, a wait lists later). The icon's tooltip shows on hover (an icon, no input: FRV-186);
    its clicks are the row's. Not yet verified in game
  * Columns (1.17): **#** (the rank), **Pick** (icon, name in its quality color), **Type** (Craft and sell / Craft
    and wait / Learn / Vendor / Flip / Stock / Stock, wait; 104 px since 1.47, 110 since 1.40, "Craft" until 1.39),
    **Amount** (1.47, above), **Invest** (the
    gold it needs now), **Expected**, the status (1.57, above), since 1.35 (FRV-67) **On AH** (yours grey in
    brackets), **C/8h** and **C/24h**, and last **Conf.** (`pick.conf`, the Confidence, above; last since
    1.36, FRV-100, before it sat after Expected: a sort saved on it follows it, `SortState` maps a saved sort whose
    columns only moved by their titles). On AH, C/8h and C/24h have the same cells, header
    tips and sorting as on Craft, the numbers of the pick's item (the product of a craft or a recipe to learn, the item
    of a vendor resell or a flip) in the latest pass, as its row on Craft, Vendor or Flip shows them, also while a held
    plan keeps its picks (`MarketRow` in ui/table/Columns.lua); an item no tab holds now keeps the numbers the pick was made with
    (`pick.qty`, `own`, `sold12`, `soldWide`). The brackets are the latest
    snapshot's own units; the tooltip's "you list" (Room on the AH) also counts your posts since, so the two can differ
    (the On AH header tip says so). The Pick column gave up width for them (420 to 278 px, 248 since 1.40 for Type).
    Expected = one listing of the pick's units (above), its length ("8h", "2h") grey behind it
    (`pick.expected`, `pick.listHours`); until 1.39 the better of an 8h and a 24h listing, the tooltip's "One listing
    of all of it" showing both. The rank follows the Picks formula (above; the profit per gold until 1.102). Until 1.16: Pick (rank and type before
    the name), Expected 8h, Expected 24h, PPG and a cut off Plan column.
  * The second line of a pick: its steps in order, ">" between them (`pick.steps`): learn (where, price) > use (your
    own materials, the most first: "use 9 Heavy Leather from your bags (+1 more)", bags, bank or both; 1.29, FRV-90;
    the tooltip's material lines say "9 from your bags" each; the mail too since 1.90, FRV-309: "from your bags, bank
    and mailbox") > take (FRV-309: the materials that wait only in your mail, "take 90 Warbear Leather from the
    mailbox (+1 more)") > buy (the main purchase: how many, what, up to which
    AH price or at which vendor; the other purchases and tools counted as "(+n more)", the tooltip lists them; only
    what is bought, as Invest and the shopping list) > make (following your crafts since 1.45: "make 31 more", "made 51",
    below) > wait (Craft and wait, Stock, wait: the target price,
    the estimate and until when) > list (price, for 8h or 2h; with units you hold, how many in all and how many of them
    yours). Evidence
    (buyers, listed, the 3 day range, notes) is only in the tooltip's Sell and Confidence sections.
  * The budget row (1.35, FRV-95; "Invest [X] % across [Y] picks" in the filter row from 1.20 to 1.34): **Picks
    [Y] Invest [X] % [x] | [g] [s] [c] [ ] Profit [P] % [x] | [g] [s] [c] [ ]** (Profit since 1.42, FRV-126; until 1.174 with "Auto-refresh"
    at its right end, until 1.173 with "Keep edits" right of that; first "Picks: [Y] | [X] % [x] |
    Invest: [g s c] [ ]"). Y (`tableInvestPicks`, default 3, 1 to 12) is how many picks the plan has at most; fewer
    when fewer good picks exist (the summary says why). With "Let the plan choose the number of picks" (1.76, FRV-268, the settings panel,
    `tablePicksDynamic`, per character, **on by default**) the plan chooses Y itself (How many picks, below): the
    input is greyed and disabled (alpha 0.45, focus cleared) and shows the number of picks of the plan shown (empty
    without a plan); its tooltip shows on hover without Shift, also with the Shift rule on: "The plan chooses
    the number of picks. / To set it yourself, turn off / "Let the plan choose the number of picks" in Settings > Picks." (a cover
    frame over the greyed box carries it: a disabled edit box may get no `OnEnter`; `FM.TableTip`'s kind is a
    function there, "hover" while dynamic, else "shift"). `tableInvestPicks` is never written while dynamic: off,
    the input is yours again with the last number you set. The two checkboxes of Invest and of Profit (1.42, FRV-126; one
    choice of the two until 1.41): one or both checked, a click on the last checked one of a pair is refused (it stays
    checked, `FM.PicksToggle` in core/Defaults.lua), an unchecked one's boxes greyed out and disabled
    (`tableInvestPctOn` / `tableInvestManual`, `tableProfitPctOn` / `tableProfitManual`; a saved choice of 1.41 stays,
    the % or the amount alone). Invest: **%** (default) = the budget is X % of your gold (`tableInvestPct`, default 90,
    1 to 100 since 1.75, FRV-250, 1 to 90 before; 999 with "Allow a budget over your gold"; a number typed above
    the most snaps to it and shows in orange until the next change, and the tooltip, with Shift, adds "At most 100% of
    your gold: tick 'Allow a budget over your gold' on the settings' Picks tab (/ffm options) for more."), the money boxes = the amount typed in
    (`tableInvestAmount`, copper, up to 9999g 99s 99c; the sniper's money boxes, `MoneyInputFrameTemplate`, narrowed
    to 46 / 31 / 31 px, just wide enough for 4 and 2 digits with their coin icons, since 1.59, FRV-221; 60 / 34 / 34 px
    and 6 digits of gold until 1.58, and a larger saved amount is clamped to 9999g 99s 99c at load), capped at your gold
    (at 90% of it until 1.75): an amount typed above your gold is saved as your gold, in orange with the same tooltip
    line, and a saved amount above your gold now shows in orange while it counts, which the row's tooltip says. The
    plan pays the deposits of its listings from your gold too (1.75, FRV-250; until then 10% of your gold stayed free
    for them): without "Allow a budget over your gold" what a pick buys and the deposit of its length fit in the gold the
    picks before it left, less what the picks whose amount you set still need after it with their deposits, else it is
    judged again with that much less, and a pick whose deposit you cannot pay (units
    you hold) is none, "your gold left (2c) does not pay for it with the deposit of its listing (3c)". A pick's tooltip
    names its "Deposit", the summary's tooltip the plan's "Deposits"; Invest and the budget stay what the picks buy. Both checked,
    the settings' Invest logic decides (Picks tab, `tableInvestLogic`): "The smaller budget" (default) = within
    both budgets, "The larger budget" = within one of them ("12g 40s (75% and 20g, the
    smaller)" in the summary). **Profit** is the minimum profit of a pick, after the AH cut
    (`FM.PicksProfit`, `FM.PickEarns` in trade/picks/Base.lua): P % of what one unit costs you, on each unit (`tableProfitPct`,
    default 10, checked, 0 to 999), and / or an **amount of the whole pick**, all its units together
    (`tableProfitAmount`, default 1g, unchecked, up to 999g 99s 99c; gold box 3 digits; 1.172, FRV-635: until 1.171 the
    amount was per unit and 10c by default, so 1g left out a pick of 20 units that earns 8g; a saved amount keeps its
    value). The pick's units are what it lists (what it makes or buys and what you hold of it, at what those cost you)
    and, for one with progress, what its plan made already; a recipe's price is not in it (its payback has its own
    check). Both checked, the settings' Profit logic (Picks tab, `tableProfitLogic`): "One is enough"
    (default) = a pick meeting one of them passes, the lower minimum, "Both are needed" = the higher. It replaces the
    built-in 10c and 3% and the settings panel's table minimum for picks; it holds for every kind (crafts run by run for
    the %, Stock picks against what you paid, vendor resells, flips), and the reason names it: "under your minimum profit
    per item, 10% = 8c", "it earns 45c on its 10 units, under 1g per pick" (both checked: "... and under 10% = 8c per
    item"). The amount is checked where each kind of pick is judged, once it has its size, so a pick that the gold, the
    buyers or the materials left trim under it is none, and one stopped by its share of the gold says "(one pick's share,
    2g, buys no more)" and is judged again with the gold of empty places like any pick refused for its share. A candidate
    without a size yet drops out by the amount only when it earns nothing. With an amount a craft pick goes on while a
    craft earns more than its deposit (the % alone stops it at the %); with one enough, crafts under the % join only while
    the pick can still reach the amount, and a pick that does not is planned again by the % alone. A flip pick is checked on its **expected** profit per item
    (1.79, FRV-280: Expected over the units bought and held, by the pick's Confidence and the deposits since 1.259, until then by
    the flip rule's shares; a Dip's by the chance that the price is back and,
    from 1.95, what its listing brings once it is, FRV-341, see Flip), not
    on its margin at the list price, which a Dip that may not come back passes: "expected 8s 95c per item (7.7%) is
    under your minimum profit per item, 15% = 17s 53c"; an amount you set is not stopped and its status warns. "Allow a budget
    over your gold" (settings, Picks tab, `tablePicksOverGold`, off) lets X go to 999 and the amount above your gold:
    the plan is sized as if you had it (turning it off brings X back to 90 at most). `FM.PicksBudget` in
    trade/picks/Kept.lua; with "Gold of all characters" (Filters) your gold is that of all your characters. Every box
    applies on Enter or a lost focus, Esc shows the saved value again; the next plan uses a change, Refresh glows until
    then (1.175, FRV-673). Every part's tooltip shows the budget in use. Each pick gets a fair share of what is left, the budget left divided by the picks still
    open (`P.perPick` in `Step`), so what one does not use (the C/24h cap, the margin) goes to the later ones; 1 puts
    everything into the best pick. When the plan finds fewer picks than Picks with gold left, the shares of the
    empty places go to the picks it found (1.71, FRV-240): it is planned again, a frame later, with the places it
    filled (budget 10g, Picks 5, 3 found: up to 3g 33s each, not 2g). A pick that could not use more than it got (its
    batch, the room on the AH, the units listed, what you hold, its Profit %: judged again with all the gold
    left, `CanUseMore`) keeps its size and the others share the rest wherever it ranks (one held at 1g, two more:
    4g 50s each); this repeats while places stay empty or another pick reaches what it can use, at most 4 passes,
    and the table says "computing" until the last. A plan that fills its places is the plan of before. Your set
    amounts keep their numbers and places; the order keeps its floor of a quarter of one share of Picks, and a pick
    still needs 1% of one share of Picks; the summary keeps "3 of 5 picks" with the first pass's reason; the picks
    out of scope are judged with the share of the last pass (`pickShare`, also when one is made again on its own), but need
    no more than 1% of the smallest share any plan has (1.241, FRV-1141, A pick needs at least below).
    A pass that finds no pick at all stays as it is. A candidate that wants more than one share (1.76, FRV-243): when no
    candidate is a pick with one share while places are empty and gold is left, one refused for its share (one craft
    or the whole price levels a flip must buy cost more, "one pick's share (...) does not pay for it", "N cheaper
    listings would stay under ...") is judged again with the gold of all the empty places and takes the next place,
    in the order of the Picks formula, when it ranks higher by it than every pick of the plan that could still use that
    gold (else FRV-240 gives the gold to those); `out.pickWide` keeps it for the summary (its
    tooltip said "One pick's share (...) did not pay for it: it took the gold of the plan's empty places." until 1.150,
    FRV-547; Picks 5, budget 27g 31s, the Truesilver Champion flip of
    19g 1s 78c alone: a pick; two crafts held at 1g and the flip: the crafts first, the flip the third place). A plan
    whose places all fill is the plan of before.
    **What really stops one refused for its share** (1.204.1, FRV-747): "one pick's share (...) does not pay for it: a
    bigger budget in the Picks row" is the reason of an item left out only where a bigger budget helps. Once the plan is
    made, also with every place filled, each item refused for its share is judged again with all the gold left: one
    Crafting diversity keeps out says so ("you list 11 crafted items and the plan crafts 1 new one (Crafting diversity
    12)", also while the gold left does not pay for it either), one another rule refuses names that rule and the gold
    ("with all 669g 28s left: the recipe would not pay back within 3 days of sales"). When the plan had empty
    places, their gold counts as left, also when a later pick or the plan made again took it (1.204.3). So does the share
    of a later place, larger than the first one's when the picks before it took less than theirs (1.210.3, FRV-786). The
    share stays the reason of one that would be a pick with that gold, or that costs more than that. The plan itself does not change.
    **Gold left once the places are full** (1.206, FRV-751, `MorePicks` in trade/picks/Plan.lua): while the plan chooses its own
    count, after its last pass, each candidate refused for its share is judged with the gold left, at most half of the
    budget (`COUNT.MORE_SHARE`: dear crafts that did not sell were the costly mistakes), by every rule a pick has
    (Crafting diversity, the minimum profit, payback); the best by the Picks formula takes one more place after the others,
    again while gold is left and one passes, up to 12 picks in all. The count is not chosen again: the picks before it
    keep their places, their order and their gold. One whose single piece (its craft with its pattern and station, or
    one unit) costs more than half of the budget stays out: "one piece costs 214g: more than half your budget". A plan
    planned again by FRV-240's pass remembers the candidates whose single piece was dearer than the first pass's share. The summary's
    tooltip names each with the gold it got (`out.pickWide.more`). With a count set by hand nothing is added: that number is
    yours.
    **How many picks** (1.76, FRV-268, `FM.PicksCount` in trade/picks/Count.lua; the rule, its constants and why are on the
    formula page, section 6): with "Let the plan choose the number of picks" on, a new plan first reads every candidate of its own (not
    removed, not an item with an amount you set, not a recipe to level for) on its own with the whole budget your set
    picks leave: what it would invest, its score and the least gold it is a pick with (all of it for an Underpriced
    flip or a Buy-out and a recipe to learn, one craft or unit else, nothing for Stock); one reading per item, its best. Then the
    plan is estimated for 1 to 12 places and the count is the fewest places that keep 95% of the best total score,
    raised up to 3 places while the plan keeps 75% of it and its largest pick takes a tenth of the budget less; at most
    12 less your set picks in the plan, each of which is one place more. With Optimized profit and Maximize PPH (1.103,
    FRV-368, `FM.PicksCount`'s θ) each reading also has its seconds (fixed, and growing with the share of its gold it
    takes) and the estimate orders by the formula's rate; the count is the one with the highest total score / (240 s +
    the plan's seconds)^θ, the fewest places on a tie, then raised by the same spread rule; Maximize PPG's count is the
    count above, unchanged. Why (`pickCountWhy`): all (one more place would stay empty), gold (under 1% of the budget
    left), small (one more adds under 5%), spread, most, empty (no candidate), time (1.103: one more place would have
    been filled, but it adds more to the plan's time than the formula lets it: "one more would cost more time than it
    earns"). With that option off the count is the number you set and the formula still decides the order. Only a count whose plan fills all its places counts; when none does (1.79, FRV-282: a few small picks,
    each place's minimum score, 1% of the budget over the places, more than they earn at few places), the count is the
    most places any count fills ("all") and the minimum score is that of the fewest places that fill them
    (`FM.PicksCount`'s third value, `pickMinSlots`, kept by the plan's later passes and edits). The maintainer's plan
    with Auto-refresh was empty after five of its flips were bought: the two small flips left (15s and 9s of score on
    41g 20s) filled no count's places, the count fell back to 1 place, and its minimum score of 41s refused both, until
    1.239 also out of scope. The plan is
    then made with that count; the readings come a frame before the first look. While the count is dynamic gold also
    flows back when every place is filled: a plan whose own picks include one that could not use more and one that
    could is planned again with FRV-240's pass (3 places, 30g, two crafts held at 1g and one that can use 30g: the big
    one gets 28g wherever it ranks, not 10g); with the count set by hand that stays as before. An edit (an amount, Remove
    from Picks) keeps the plan's count (`ReplanContext` passes `slots`, `dynamic`, `countWhy`), so does the plan while a
    pass computes the other tabs (`pickDynamic`, `pickCountWhy` in `PICK_FIELDS`); only a new plan chooses it anew. "one pick's share (...) does not pay for it" names no "fewer picks" while the count is dynamic.
    From 1.14 to 1.19 the one box "% to invest" was the most of your gold one pick
    may use and the number of picks fell out by itself: a saved value under 90 now limits the whole plan.
    The Picks filters ("Exclude vendor flips" and the others, Filters above) are inputs of the plan too.
  * Room on the AH (1.19): a pick plans at most a share of what circulates of the item in 24h, the measure the
    table shows as C/24h (`row.sold12` x 2): cap = share x C/24h, rounded, since 1.40 the upper limit of the batch
    (above); the share is the settings panel's
    "share of an item's C/24h one pick may plan" (1 to 100%, default 25, `tableCircPct`; a dropdown of 10 / 15 / 20 /
    25 / 33 / 50 / 100% until 1.31). C/24h counts
    everything that leaves the AH, bought or taken down, and other sellers undercut you during the day, so a
    quarter of it is what one more seller can expect to sell in a 24h listing; before 1.19 the only limits were half
    of the buyers (18 of 43 Barbaric Bracers a day) and 100 units. What you already list uses up the cap first:
    room = cap - your listings, on all your characters (what you hold of the item is the pick's own and takes its
    room with the new units). A room under one craft (the recipe's "makes") or one unit is no pick, and the row says why ("you list 10
    already (last seen 1h ago): the cap is 7 (25% of C/24h 28)", "too little circulation: ...", "circulation not known yet"). An item
    whose C/24h no scan tells yet (a new one: under 2 hours of scan intervals) that you sold yourself has your own pace
    in its place (1.170, FRV-638: "C/24h 72 (your own sales: the AH's are not known yet)"; its buyers of a listing too);
    until 1.169 a newly learned craft was no pick until several scans had seen buyers, however fast yours sold.
    Without a sale of yours it still waits for them. It holds
    for crafts, recipes to learn and vendor resells, in the plan and in "Also good, but out of scope" (a flip's size is
    the flip rule's since 1.79, FRV-280: the room no longer cuts or refuses it, see Picks' flip paragraph), and it
    is an input of the plan: the gold a smaller pick leaves goes to the next ones. The pick tooltip's "Room on the AH"
    section has the batch lines (above), then "C/24h 43, cap 11 (25%), you list 0 -> make 11" and where "you list"
    comes from. A commodity's first batch (1.31, FRV-71) is at most the settings' "First pick of an item you never sold"
    share of C/24h (Picks tab) (1 to 10%, default 2, `tableFirstPct`; a dropdown of 1 / 2 / 3 / 5 / 10% in
    1.31): "C/24h 1,000, cap 250 (25%), a first batch at most 2% of C/24h (20), you list 0 -> make 20"; until 1.39
    also what one 8h listing at half the buyers sells.
  * Your listings (1.19, `FM.OwnListings` in scan/Ledger.lua): per character its last auction list (`owned`: active
    auctions whose time has not run out; one the client gave no time left for counts for 24h) plus what it posted
    after that list and can still be running (2h / 8h / 24h). The client hands the auction list out only when
    Blizzard's Auctions tab (or another AddOn) asks for it, so until 1.23 a list was as old as the last look at that
    tab. Since 1.23 (FRV-57) ForeverFreeMarket asks for it itself (`C_AuctionHouse.QueryOwnedAuctions`, the sorts of
    Blizzard's Auctions tab): 1.5 s after the AH opens and 3 s after the last of a row of posts (while Selling shows
    only once you left it or did not click there for 30 s, 1.244, FRV-1041), never while its
    deep scan waits for a free AH (1.41, FRV-130: the automatic one is queued as the AH opens, so it goes first) or
    for the server, an Auctionator scan runs, the AH's message throttle is busy (then every 3 s
    until the AH closes) or Blizzard's Auctions tab is shown (it asks itself). An auction missing from the second
    list of one visit counts as cancelled only when it could not have run out between the two lists (else `ogone`,
    the mail tells). A list still loading lacks running auctions (1.38.5, FRV-109): while
    `C_AuctionHouse.HasFullOwnedAuctionResults()` says no, it is read again every half second for 5 s, then every
    5 s for a minute (what the client said is kept as `owned[char].full`). **An incomplete list books nothing** (1.242,
    FRV-1040; until 1.241 it was taken as it was, and the auctions it lacked were logged as sold or gone): the last complete
    list stays, marked (`part`), Cancelling keeps its rows and its footer says "the AH has not sent all of the newer list",
    and the next complete one tells against it what ended. Only where there is no complete one yet the incomplete list
    counts; a later incomplete one takes its place only when it is the same list loaded further (every auction and sale of
    the first, nothing sold, cancelled or posted in between), else the first stays until a complete one comes. A list that
    stays still learns the "of the ..." of its auctions, and a cancel whose auction the newer list still shows is told as not
    gone through; when the client has never said yes at all, later lists are taken at once until it does (1.38.6, 1.38.7), so a
    short AH visit still gets its list. Every sold row the list before did not have is one
    `osold` line, by auction, units and price (a stack sold in parts has a sold row per part next to its running
    rest; until 1.38.5 one row per auction was compared, so a part was missed or a sold-out rest logged as gone),
    and the running rest's fall beyond those rows is an `opart`. Until
    1.19 Picks took the lists or your auctions in the latest snapshot, whichever was more: what you posted after
    both was not counted. Units last seen more than 10 minutes before the latest deep scan (2 hours before a feed
    snapshot: it carries the newer time of the API's item and commodity lists, one of which can be an hour older)
    count only as far as they can still be in it: the units it holds at exactly your unit prices, marked as yours or
    not, up to what you listed at each. The marks themselves are not asked: deep scans and feed imports can only
    guess which auctions are yours (by item, quantity and unit price, see What it records), and before 1.20.3 the
    mark landed on the seller you undercut as easily as on you (FRV-58). An auction without a buyout is in no scan and always counts. The rest sold or ended. Units
    listed inside those last minutes or hours count in full. A post, a cancel and a sale are the trigger "Your auctions" of Auto-refresh (below); a newly read auction list that
    tells nothing of them is none. What sold after the snapshot is not known and still counts until its time runs out. The tooltip
    says how the number is known ("6 in your auction lists, 4 posted since; last seen 3h ago", "4 of the 10 you
    listed can still be in the latest snapshot"), and in orange when no list was ever read or the latest one is
    older than 24h (then only posts count). Why Picks planned 17 Comfortable Leather Hats next to 10 listed and
    100 Cured Thick Hides next to 200 on 2026-11-19 (FRV-56, from the saved variables): the hats were posted after
    the plan, which 1.18 did not make again after a post (fixed by 1.19 and 1.20.3); the hides had a buyer rate
    (half of 1,051 a day) far above the 184 listed and your 150 a day, which the 1.22 rule above stops. The same
    data puts the 25% share right for items sold per auction (you sold a median 20% of C/24h per day listed) and far
    too high for commodities (at most 4%, FRV-71). `tools/fm_analyze.py room` shows these numbers per item.
  * **Auto-refresh** (1.184, FRV-721, the maintainer: off, only the Refresh button makes a plan; on, only the triggers he
    ticks; until 1.183 checked meant every change of the data, FRV-673; Picks' own from 1.22, FRV-63, "Lock plan after
    refresh" until 1.58, at the right end of the budget row until 1.174): one switch for the whole marketplace, in the
    title bar above Refresh, shown with it on every tab that computes (`FM.TableComputes`: Picks, Craft, Flip, Learn
    with its Level up list, Farm, Upgrades, Items with its lists), and above its triggers in Settings > General
    (on Picks until 1.198, FRV-765).
    **Checked by default** since 1.236 (FRV-1080, the maintainer's choice; unchecked before); the saved setting is still
    `tablePicksLock` (true or not set: off, `FM.AutoRefresh`), so a choice of an earlier version stays. Saved data of an
    earlier version in which it is not set gets true, off as before (`FM.MigrateAutoTriggers`): only a new install and the
    Defaults button switch it on.
    * **Unchecked, only Refresh makes a plan.** No deep or normal scan, feed import, AH search, AH or mailbox visit,
      mail, purchase, craft, auction, bag change, recipe, skill, setting, Picks input, login, `/reload`, change of zone,
      view of a tab or timer does. What came since waits (below). Picks shown without a plan makes none either (until
      1.183 its first view in a session did, with Auto-refresh off too): it says "No plan yet. Press Refresh to make
      one.", after an update of the AddOn also why
    * **Checked, the ticked triggers make one too** (Settings > General > "Auto-refresh triggers", one set for all tabs,
      greyed while it is off; `FM.AUTO_TRIGGERS` in core/Enable.lua, of which `FM.ShownAutoTriggers` lists, names and
      counts the data feed's only while the feed's AddOn is installed (1.234.2, FRV-901), each a setting of its own that follows the Settings
      scope; those in bold are ticked by default since 1.236, FRV-1080, the set the maintainer plays with. From 1.213 all but
      the login and your auctions were (FRV-771; the last two came in 1.226, FRV-950, until then what they stand for ran
      with Auto-refresh on in any case), from 1.199 four (the scan, the feed, the filters, the recipes; FRV-765), until
      1.198 the deep scan alone. An install whose triggers were still the defaults of its version gets the new ones, the
      account's and each character's own, once, `db.autoTriggers` = 3 (2 = it had those of 1.213, 1 = the four, none = the
      deep scan alone), `FM.MigrateAutoTriggers`; changed ones stay, and one of 1.226's two that is missing beside them reads as ticked. With
      these defaults a purchase, a craft, mail or a change of your bags shows in the plan's steps only with Refresh or the
      next new plan; Refresh's tooltip says what came since the plan):

      | Trigger | Setting | What it is |
      | --- | --- | --- |
      | **Deep scan** | `tableAutoScan` | a deep scan is saved; at once |
      | **Data feed import** | `tableAutoFeed` | newer AH data came from the data feed; at once |
      | Mailbox opened or mail collected (holds the plan) | `tableAutoMail` | the mailbox shows new AH mail, or items or gold were taken out of it |
      | Game reload or login | `tableAutoLogin` | 5 s after login or `/reload`, in the background (What a pass computes); the plan saved at logout stays while nothing it reads changed |
      | **Filters changed** ("Picks inputs changed" until 1.198) | `tableAutoInputs` | what you set on a tab, 1.5 s after the last change: for Picks Invest, Profit, the count, the formula, profession, character, Rarities, its filters, an ignored item or a setting the plan is made with, on the rows shown (`FM.FollowInputs`); for the tab shown its own (`FM.FollowTabInputs`, below); what changed before it was ticked or before this session waits |
      | Purchases (holds the plan) | `tableAutoBuy` | bought at the AH, by hand or with the sniper (what a vendor sold you counts as Bags and bank) |
      | Crafts (holds the plan) | `tableAutoCraft` | a craft |
      | Your auctions | `tableAutoAuctions` | a post, a cancel, a sale or an ended auction; the AH's opening reads your auction list and can find one |
      | Bags and bank (holds the plan) | `tableAutoStock` | units of an item the numbers read came or left, or your gold changed alone (1.211, FRV-769: a vendor sale, a repair, a quest reward, loot, a trade; not at the AH or the mailbox, those have their own). The gold a purchase, a bid, a post or a cancel takes is none of it, also when it leaves you after the AH window closed (1.226, FRV-950, `WaitForGold` in scan/Ledger.lua: each such request explains one fall of your gold within 30 s) |
      | **Recipes, skills and characters** | `tableAutoRecipes` | a recipe, skill, reputation, specialization or Legacy perk, or a character forgotten; a layer change can make the game send your recipes again, which counts when they changed |
      | Level, gear and farming (1.226, FRV-950) | `tableAutoCharacter` | Farm and Upgrades alone, no plan, while you look at them: Upgrades after a level-up, another piece of gear worn or gear that came or left; Farm after a level-up, a gather, a dungeon run, and your kills once its rows are 10 minutes old |
      | **Data loaded late** (1.226, FRV-950) | `tableAutoLate` | the client loaded an item's data after the numbers were made (mostly in the first minutes of a session): the rows once more, no plan; Farm's second pass for it (FRV-757) or once Questie has read its mobs and drops (FRV-701), and Upgrades' items given up without an answer. With Auto-refresh off Farm's and Upgrades' still come: they end what you asked for |
    * **Closing the Auction House or the mailbox computes nothing** (FRV-950). What computes just after a visit is a change
      made in it: a purchase, a craft, a post, mail and your bags wait 10 s for the next change, at most two minutes, and a
      change of any kind starts those seconds again, also one whose trigger is not ticked. So the pass of a purchase or a
      craft often starts when you have just left. In the maintainer's records of 2026-12-22 the two passes that looked like it
      had the causes `buy` (10 s after the last of eight purchases) and `craft` (held back by posts); each trigger's tooltip
      and the one of Auto-refresh say so now, and the loader names the cause
    * **What only changes what you hold keeps the plan** (1.210, FRV-767, FRV-768, the maintainer: "hold the plan, just
      update the text from e.g. 'buy X' to 'use X from your bags'"; until 1.209 each made a whole new plan). After mail, a
      change of your bags or bank, a purchase or a craft the plan shown is read again, a **light pass** (`FM.LightPass`,
      What a pass computes):
      * Its picks, their order, their numbers and the plan's time stay. Read again from what you have now: where each
        pick's units come from (from your bags, in the mail, at another character, bought, crafted), its steps, Invest,
        Expected and price to list at, the summary's gold, budget and needs, and the picks out of scope. No pick shows as
        edited, no loader comes up, nothing is refused meanwhile. A frozen or accepted pick, and one with your number, is
        as in every plan; a completed one stays until the next new plan
      * A **new plan** follows by itself, for the same trigger, by one of four rules (1.211, FRV-769; `/ffm perf` says which):
        1. **A pick can't keep its number**: it has fewer units than the plan gave it (a Stock pick whose units left,
           materials the AH no longer has), or none without being completed
        2. **The gold doesn't fit**: the plan needs more than the budget
        3. **Room for another pick**: the budget the plan leaves unused grew by at least one pick's share since the plan was
           made (its budget over its number of picks, `ROOM`): gold collected, a pick sold, materials that arrived for
           free. What you bought since counts as still in your gold and still needed, so a purchase for a pick never does it
        4. **Something new to sell or make**: units of an item came or left since the last pass, and a row outside the plan
           that is of this item, or needs it as a material, is a pick now. Each is judged once, after the plan's picks took
           theirs, with the gold they leave, by all the rules a pick of the plan passes. It is worth a new plan when the plan
           has a free place, or when it beats (`BEATS`), by the Picks formula, the plan's weakest pick that is not frozen,
           accepted or with your number
      * A new plan at once where no plan can be held: none is shown or it has no pick, something else waits for one (a
        changed setting, a pick that left), the rows are others than the plan was made on (after a `/reload`, a pass
        without a plan), the market's data is newer, or another ticked trigger came with it (a skill-up or a recipe with
        "Recipes, skills and characters"). It is made on the rows shown while they stand, else with everything
      * What would only make other rows ends no held plan: a vendor or trainer you visited, reputation and its turn-ins, a
        skill-up whose trigger is not ticked, item data that came late, the hour. The next new plan computes them anew
      * The two sizes are a first guess: by an estimate on random sessions with the maintainer's data (FRV-766) 99 of 118
        events keep the plan. A pick out of scope that would fit now, by none of the four, says so in its tooltip
    * **One gate**: `FM.RequestPass(cause)` (trade/calc/Triggers.lua) is the only way a pass starts. It knows the causes of
      `FM.TIMING_WHY`: "refresh" (every tab and a new plan), "open" and "late" (the rows of the other tabs, never a plan)
      and the triggers' (nothing unless ticked). What the game tells comes by `FM.DataMoved(why)`: its pass waits 10 s for
      the next change, at most two minutes from the first change whose trigger is ticked, so a burst (ten posts, a batch of crafts) makes one; with the marketplace
      closed it runs when it opens. A cause counts when its trigger was ticked as it came and stayed so until its pass:
      ticking one later, or switching Auto-refresh on, computes nothing. One unticked meanwhile (or with Auto-refresh off)
      waits for Refresh, which glows and names it ("a purchase of yours"), also when it is ticked again (1.226, FRV-921,
      `FM.DropUnticked`, `FM.DataWaits`; until then switching it on again computed what had come before). `triggers_test.lua` reads every file for another way to a pass and for a cause
      without a trigger
    * **"Filters changed" on every tab** (1.199, FRV-765): the tab shown is computed when one of its inputs changed
      (`FM.TabInputs`: its filters and rarities, the Levels, Set, Level up's choices, Pawn's scales) and something waits
      on it (`FM.TabWaits`), each by what it needs (`FM.TableFollow`): Farm its own pass, Upgrades the gear its Level,
      Rarities or Set takes in or the new scales, Level up its route, none of which makes a plan; Craft, Flip, Learn and
      Items filter the rows they have at once (Craft's "Profitable"), so they compute only when their numbers lack newer
      data, with the pass they share (a plan too) or Items' own. A change put back starts nothing; left before it ran,
      it runs when the tab shows again. With no plan shown yet (after an update) a changed input of Picks makes the first
      one. Tests `tabcontrols_test.lua`, `upgradestab_test.lua`, `leveling_test.lua`. Not yet verified in game
    * Any other trigger's pass computes every tab with the plan, which keeps what you crafted of its picks (below). **Craft, Flip,
      Learn and Items' lists compute with it or with Refresh**, and in a session that has no rows yet when the marketplace
      opens: that pass makes no plan and never covers Picks, which shows the plan saved at logout at once
      (`FM.ShowSavedPlan`; an edit in those seconds is refused: "the prices of this session are still being read"). Item
      data the client loads late brings a pass for the rows alone while its trigger is ticked (`FM.DataMoved(why, late)`).
      Farm and Upgrades have their own passes, which make no plan: checked, both follow the prices (the trigger of what
      brought them, `FM.DataCause`: "Deep scan" or "Data feed import"), Farm your level, gathers, dungeon runs and kills
      (`FM.EnsureFarm`), Upgrades your gear and level ("Level, gear and farming"; until 1.225 they followed all of it
      without a trigger); what has its trigger unticked waits for Refresh on that tab. An AH search is no new data: it changes only the flip pick it is about (below)
    * **What started a pass**: `/ffm perf` lists the last eight, each with its time, cause, whether it made a new plan and
      whether Auto-refresh was on, and counts all it keeps by kind and trigger (1.213, FRV-772; What a pass computes)
    * **What you change yourself starts nothing** unless "Filters changed" is ticked (until 1.198 that trigger was Picks' alone): a filter or dropdown, the Picks row and formula, Ignore,
      Favorites, Hide plan from Picks, an amount, a setting. A filter of rows that are there applies at once, without a
      pass: the search, the sort, every filter of Craft, Flip and Learn with their Rarities, profession and character,
      "Hide outliers", the two Min. profits, the lists and Level of Items, on Upgrades Slots, Spec, Upgrade, BIS and BCS
      (Level, Rarities and Set when the gear they take in is scored already) and on Level up a mode looked at before.
      Everything else is saved and waits: Picks' filters, Rarities, profession and character, its row and formula (they
      decide what is planned), Farm's filters (which mobs and nodes are worked out; Zone, By zone and Only what I measured show at once), the settings the rows are made with
      (`FM.ROW_SETTINGS`), Level up's choices and gear not scored yet
    * **While something waits Refresh glows** (`f.refresh.waitGlow`; since 1.199, FRV-763, the button itself, its face and
      arrow brighter and back in 1.3 s by three additive textures and one Alpha animation, no `OnUpdate`; until 1.198 a
      pulsing border around it) and its tooltip names it ("Waiting: settings
      changed."); on Picks the summary line starts with it in grey. What waits is read, not counted, for each tab its
      own (`FM.TabWaits`, `FM.PlanWaits` in trade/PickState.lua): the settings a plan made now would read against
      those of the plan shown (`trade.pickSettings`), so a setting put back waits for nothing. Other reasons of Picks
      (`trade.pickWait`): "an item you ignored left", "the gold of a pick that left is free", "a hidden pick is back",
      "the gold of a pick that made room is free", "the picks need more than the budget" (your own alone) and "a flip buys
      more units now" (1.241, FRV-1146; each goes by itself once it no longer holds); of Upgrades "filters changed", "your gear changed", "your level changed",
      "Pawn's scales changed"; without the trigger also "newer AH data", "your recipes changed" (Picks, Craft, Learn:
      they would show nothing of a recipe you learned else), "your specialization changed", "a character is gone"; "no
      plan yet"; on Farm "settings changed" (Use Forever Drop Tables Data, 1.195), without their trigger "your level changed", "new gathers logged", "new kills logged", "item data that came late" (on Upgrades too) and
      "Questie has read its data"; of Picks also
      what waits since its trigger was unticked ("a craft of yours", FRV-921). Farm and Upgrades compare their numbers with
      what is there now, so what changed for them while a trigger was unticked is computed once it is ticked (`FM.UpgradesCatchUp`);
      an item of Upgrades whose data came meanwhile waits for Refresh
    * A plan without any pick is kept like any other (until 1.174 it counted as none, FRV-418)
    * **What you do to one pick changes its row alone** (1.172, FRV-646, with Auto-refresh off; since 1.175 always;
      `FM.RemakePick`, `FM.PlaceFrozen`): a lower amount frees gold for nobody, a higher one is judged with the gold,
      materials and stations all the others leave (more than that is your choice, the status icon says so), a hidden,
      completed, removed or ignored one leaves and the rest is numbered again, a frozen one from out of scope joins at
      the plan's end (or waits for its crafting station, FRV-1215), "Add item to Picks..." puts its row first; when the plan then needs more than its budget, its last own
      picks make room (1.241, FRV-1146, Amount above), never for what an AH search changed. What you did while a pass ran
      is done at its end. The pick (also an accepted one's new target and the "Add item to Picks..." dialog) is judged
      with the settings its plan was made with (`trade.pickInputs`, `FM.WithPlanInputs`), never with a change that
      waits, and "Reset amount" gives it the gold the plan gave it (`pick.planInvest`), also more than one pick's share
    * A hidden pick that is back waits for the next plan, except one that is frozen, accepted or has your number: it has
      its own plan and returns by itself
    * The summary line keeps the gold and budget the plan was made with and its time, "Gold: 17g 73s  ·  Budget: 90% of
      your gold = 15g 95s: ..." (`pickGold`, `pickFunds`, `pickAt`; the time is in the line's tooltip, "Planned at 14:05:
      ..."); Refresh's tooltip says what came since ("A newer snapshot, 2 posts and a change in your bags, bank or mail
      since the plan", `pickT`, `pickListings`, `pickStock`; a recipe you learned, `pickRecipes`)
    * **The plan stays over a `/reload`, a logout and a restart** (1.171, FRV-633): the logout saves it (`savedPlans`,
      `FM.RestorePlan` in trade/PickState.lua) and the next opening shows it again at once, its picks, places, progress
      and time as they were, whatever changed meanwhile. With "Game reload or login" ticked it is kept only while the
      data are the same (the snapshot, the saved bags, bank, mail, auctions, gold and logs of all your characters,
      `FM.SavedPlanStands`), else the login makes a new one. Another AddOn version, or a frozen pick whose own copy is
      gone, ends it: Picks says so and waits for Refresh or a trigger
    * A new plan that dropped picks of the one shown before says so (1.79, FRV-282, `pickLeft`): the summary line ends in
      an orange "  ·  2 left the plan" (also after "no pick fits these parameters now") and its tooltip says why in one
      line, "1 pick left the plan: Scroll: Sthenic Lunate, its cheap listings are gone: the AH search at 10:19 shows none
      that earn the margin", "3 picks left the plan: <their reason>" or "each for its own reason" with a line per pick
      (the reason of "Not in the picks", or "out of scope now", or "no candidate of the plan now"), so a plan never
      empties silently
    * Until 1.171 a changed Picks input made a new plan at once, until 1.174 with Auto-refresh on; from 1.126 (FRV-455)
      it followed only new AH data by itself; in 1.172 to 1.174 a deep scan made a new plan with it off too. Tests
      `triggers_test.lua`, `heldplan_test.lua`, `lightplan_test.lua`, `lightsession_test.lua`, `holdingsplan_test.lua`,
      `view_test.lua`, `tabcontrols_test.lua`
  * **Which vendor a step names** (1.177, FRV-649, FRV-650; `trade/Places.lua` `FM.VendorsNear`, `FM.VendorFor`,
    `FM.AtVendor`): the one nearest to the character that buys, "buy 15 Heavy Silken Thread at Edna Mullby (Trade
    District, 18s each)", until 1.176 the one whose price the plan counted, wherever it stood. Nearest: first a vendor
    in your zone or city, then your continent's by the distance in the world (`C_Map.GetWorldPosFromMapPos`), then the
    others. In the brackets its subzone when it stands in your zone and you opened it, else its zone, and its own price
    when you opened it, else the plan's. Where you are is read once per plan pass, so a step changes with a Refresh (a
    frozen pick's too), not while you walk; another character's steps (a recipe or stock of its own) start from the
    zone it was last in. Who sells it: the vendors you opened (ForeverArtisan's Trade Contacts; one that did not show
    the item does not sell it, unless only a part of its goods is saved: an innkeeper's crafting goods alone, a window
    closed too early) and those QuestieDB names. Left out: the other faction's and any in its cities, one whose
    faction you stand under Neutral with (unless it sold to you), one with limited stock, one in a dungeon or a
    battleground, the vendors of Winter Veil, the Lunar Festival and the Darkmoon Faire. **At vendor**, "at vendor (18s
    each)", when several sell it and none has a known place (no Questie, none of them opened) or yours is not known; an
    item a single vendor sells keeps that vendor's name either way. A vendor resell's step goes to no vendor known to
    ask more than the plan counts, and stays at its own vendor when that one's stock is limited. The tooltip's Materials
    names the nearest behind a material that is still to buy at a vendor, and with Extended Materials tooltip on the three
    nearest under it ("nearest vendors: ..."). A recipe's vendor (Learn, a learn step, a Blueprint) is the one of its way to
    learn, as before
  * **Picks that share a vendor's material** (1.247.1, FRV-1212; `FM.VendorShared`, `FM.VendorSharedNotes`,
    `trade/picks/Progress.lua`): what you buy goes to the pick frozen or accepted first, then in the plan's order, so 9 Salt
    bought for pick #6 can all be pick #3's. Now the picks say it. A pick that shares the item names the total in its step,
    "Buy 9 Salt (18 with pick #3) at ...", and the pick under its material, "buy 18 in all with pick #3 (Comfortable Leather
    Hat)". Once some went to another pick: "Buy 9 Salt (9 went to pick #3) at ...", under the material "9 Salt went to
    pick #3 (Comfortable Leather Hat), buy 9 more", and on pick #3 "9 Salt went to this pick, buy 9 for pick #6 (Barbaric
    Bracers)". A pick that left the plan is named by its item. The total is of one character's picks; who got what names
    another character's too, as your purchases are shared over all. Units a pick has to buy again (One unit, one pick below)
    count in the total.
    Units there (bags, bank, mail) that no pick has a claim on are used before a pick buys at the vendor, whatever the
    vendor log says, each for one pick: "9 of yours, buy 9 more". None while your bags, bank or mail are not read, with
    "Exclude stock for crafting", or for an item a pick buys at the AH, crafts or lists too (One unit, one pick below)
  * **Materials: what a craft pick has and needs** (1.253, FRV-1211; `FM.PickMaterials` in trade/PickMaterials.lua, drawn by
    `FM.TipPickMaterials` in ui/PickTips.lua). The tooltip's first line is the answer: "You can make 8 of 10 now. Missing: 9 Salt (Edna
    Mullby, Trade District)" (up to three materials, each with where it comes from), "... Still to craft: 3 Cured Heavy Hide" when only
    crafting is left, in green "You have everything for 10." ("for the 6 left" after some crafts). Then *Materials for 10 crafts*, a line
    per material:
    * **have / need** for the crafts left: "17/20". Need falls with every craft; of a crafted material's own materials it is
      what its crafts still to make take. Have is the units of this pick, bought for it or of yours its plan set aside, in your
      bags, bank and mail: the need less what is still to buy, to craft, to come from another pick or another character, and
      less what is gone (One unit, one pick, below). So no unit counts for two picks, and none that is sold
    * Green: all there. Orange: something is missing, and what to do about it: "craft 3", "buy 9 at Edna Mullby", "buy 30 up to
      3s 59c", "pick #1 makes 2", "20 on Bankalt", then "enough for 8" when what is there is for fewer crafts than the plan makes. Red:
      the AH lists too few at a price that still pays. A half made material is not there yet: its units count once crafted
    * The price is what a unit counts at in the plan. How many a craft takes, the source and where the units come from ("8 per
      craft, AH; your 14 (bags and bank), bought 66") are the grey notes of "Extended Materials tooltip"
    * *Sniped for this pick* is one line, "all bought", once that is true of every material
    * A pick you have not started shows the same table with what you hold; one whose crafts are made has none
  * **The amount follows what can be made** (1.253, FRV-1211; trade/PickCut.lua). The AH can list fewer units of a material than a craft
    pick still buys at its "up to" price. Until 1.251 the pick then said that it could no longer be carried out as planned and left
    the rest to you. Now, a second after a scan, an AH search, a purchase, a craft, a look at your mail or a new plan, the pick is planned
    again on the listings of now by the **Profit setting of the Picks row for the pick as a whole**, not by the price of one material:
    * **It still pays at the prices of now**: the amount stays and the "up to" price of the material rises. 3 Heavy Hide for 10s 59c
      in place of 10s are 1s 77c of a pick that earns 6g 77s
    * **Else the largest number that pays**: "0/10" becomes "0/7". Invest, Expected, the deposit, the steps, Need on Buying, the
      sniper and Ctrl+click go by 7. Never under what is made plus what can be made of what the pick holds: "4/6" with 4 made
      and materials for 2 more. It rises again, up to the number planned, when enough is listed again
    * **None**: the amount stays with the warning. A pick that cannot make one more keeps its number so you see what it waits for
    * **A number you typed** stays in Amount, in red, with the warning; what the pick does goes by what can be made of it, as
      for one that was too high when you typed it. With max prices of yours (Add item to Picks...) nothing goes over them
    * **The warning** is one line, only about the material that limits the pick: "The AH has Heavy Hide for only 7 crafts at a
      price that still pays. Changed from 10 to 7." (orange), "The AH has no Heavy Hide at a price that still pays.", with your own
      number "... for only 7 of your 10 crafts ..." (red). While Shift is held also what it goes by, "(needs 3 more, 0 listed up to 10s
      00c)". The row has it behind the next step while something is still to buy: "(Heavy Hide for 7 only)", "(no Heavy Hide)"
    * **What is too much then** (24 Heavy Leather for 3 crafts) is one grey line, "Left over: 24 Heavy Leather, free for your other
      picks.", and the next plan's other picks can use it
    * The picks before it take their listings first. Nothing changes while a purchase waits for the server's answer. The sniper
      gets the units a risen amount needs; the price you sniped a material at stays yours (FRV-143): when the pick pays more by
      now, Shift+click sends it again at the new price. The number of a pick that is not frozen is the next plan's to choose; a
      frozen or accepted one keeps it over a new plan and a `/reload` (`cut` in Data format, `frozenPicks`). After a Cancel
      (Cancel on the loader) a newer scan waits for Refresh here too, an AH search counts
  * **What to do** (1.253, FRV-1213; `FM.PickSteps` in trade/PickSteps.lua): every step of a pick with its state, one list for the tooltip's
    section, right above *One listing*, and for the row. Done ones are grey with a tick, the next one is bright with an arrow, later ones are
    white; at most 8 lines, the done ones joined first ("3 steps done"). A step is done by what you did, at once and without a new plan:
    bought (the purchase log), out of the mail (your bags and mailbox), crafted (the craft log), the station placed, listed (your
    posts). A craft's steps in their order:
    * Learn its recipe ("learn it from ...")
    * "Buy 80 Heavy Leather and 3 more on the AH (Shift+LMB sends them to the sniper)", or "(the sniper buys them)" while it has
      them at the price the plan pays, "(Shift+LMB sets the new price in the sniper)" once the plan pays more than that, "(paused in
      the sniper)"; then one step per vendor, "Buy 9 Salt at Edna Mullby (Trade District)"; "Buy the materials", ticked, when nothing is left to buy
    * A tool the plan buys, before these, ticked once you have one that will do
    * What another pick makes for it, "Make 2 Refined Deeprock Salt with pick #1 first"; what is on another character
    * "Take the materials from the mailbox", or "Take 80 Heavy Leather and 2 more from the mailbox" when not all of it waits there. Only
      while materials of this pick are in the mail; while the mailbox was not opened this session it says "Look in the mailbox for ..."
    * A step per material the plan crafts, one that another needs before it: "Craft 3 Cured Heavy Hide", "Craft 2 more Cured Heavy
      Hide", with a station of its own "Craft 2 Cured Rugged Hide at your Tanning Rack"
    * Its station, "Place your Tanning Rack", or what gets it one; "(ready in 37 min)" while the camp features' cooldown runs
    * "Craft 10 Barbaric Bracers", "Craft 6 more Barbaric Bracers"; "List 10 at 1g 48s for 8h", "List 4 more at ..."

    A flip has buy, take from the mailbox and list, a vendor flip buy and list, a Stock pick its listing. The **row** says what is next
    and what follows: "Next: take the materials from the mailbox > craft 3 Cured Heavy Hide > +3 steps" ("Next on Bankalt: ..." for another
    character's pick), with "Frozen:" or "Completed" in front. Nothing of it is saved, so a pick frozen by an earlier version has its steps too
  * What you crafted counts toward a pick (1.45, FRV-104; `FM.PickProgress`, `FM.CraftedSince` in trade/Crafts.lua):
    a craft pick's Make is its plan's target, and the units of its item its character (another one for a pick of that
    one's recipe, "On Bankalt: ...", since 1.225.8, FRV-892) crafted since the plan was
    made (the craft log, `R.crafts`: batches started since, written again on every bag update) count toward it. The
    tooltip reads "Make: 20 / 51" (crafted / target, "0 / 51" before the first craft, "(9 crafts left)" for a recipe
    that makes several, "55 / 51, done" past it), the make step "Craft 31 more ...", and once the target is made it
    and the steps before it are ticked: the listing is next. Ctrl+click's count box takes the crafts left. Until
    the next plan only these lines follow your crafts (the table redraws after a change
    of your bags), and the buy step follows your AH purchases since the plan (review round 1, `FM.PickPurchases`,
    `FM.BoughtSince` in trade/Cost.lua: the purchase log of this character; picks buying one material share those
    purchases out in their order, pick #1 first, review round 2): "Buy 31 Heavy Leather on the AH",
    ticked "Buy the materials" once nothing is left to buy; since 1.171 (FRV-634) the units a pick buys at a **vendor** follow
    your vendor purchases since the plan the same way, shared among the picks by the same rule under a key of their own
    (`FM.VendorKey`), also of an accepted or frozen pick and whatever the planned price was (the plan used your stock first, so the purchases are what
    the target needs beyond it). Any vendor's sale counts, not only the one's the step
    names (FRV-648), and since 1.177 the tooltip's material lines follow your purchases too, at the AH and at a vendor
    (`FM.PickPurchases`, the one count of both). A purchase waits in
    your mail until you take it out, and a plan made again counts it only then. A plan Auto-refresh makes carries each craft pick that is in it again over
    (`FM.PickCarry`: its target, the time of its plan and what you held then): it makes only the rest, its materials to
    buy follow the rest, the crafted units you still hold go to the AH with it ("list 51 at ... (20 you hold)", the
    tooltip's "You hold: 20 in your bags, listed with them (20 crafted for this pick)") and are no units you hold that
    add to the plan; the room, the gold share and the batch size were about the target, so the batch does not grow or
    shrink by them (the gold share still caps what the rest buys). Since 1.226 (FRV-890) the target is never more than
    what you crafted and what this plan makes: where the gold or the units listed pay for a part of the rest only, the
    row says "buy 2 ... > make 2", and the plan's own number (`targetWhole`) goes along to the next automatic plan, which
    makes the rest again once they are there. Until then the row kept the old number ("buy 2 ... > make 7") and so did
    the craft queue. One that can make none before its first craft is a plain Stock pick, which the next plan sizes anew.
    Once the target is made the pick lists what you hold
    of it (a Stock pick); with nothing left to list it is gone ("the 51 of its plan are
    made, none left in your bags, bank or mail to list"). A plan you ask for (Refresh) starts new
    targets: what you crafted is then units you hold. Not counted: crafts of
    another item, of a character the pick is not of, and of a batch started before the plan. What you craft accepts no pick
    of another character either. The purchases a pick counts are always this character's. Until 1.44 a plan made again after
    crafting counted the crafted units as yours and made the full number again (Hillman's Cloak: "make 51 > list 71 ...
    (20 you hold)" after 20 crafted).
  * Every filter of the tab is an input of the plan, never a filter of the finished plan (1.17; before, they hid
    picks whose gold stayed reserved): the Picks filters (its own set, and its Rarities since 1.78; "Include not learned recipes"
    off plans without recipes to learn, "Exclude already listed items" leaves out what you list (by its thresholds in
    use), "Crafting diversity" limits the new crafted items, "Over skill level"
    and "Over character level" set which recipes to learn are "Level for" information, "Over reputation level"
    whether a recipe your standing does not allow is planned, "Include not learned crafting stations" whether a recipe
    that needs a station you do not have, with none on the AH, is information or left out (one on the AH is bought
    into the plan either way, FRV-407)), the profession dropdown
    limits crafts and recipes only (vendor resells and flips stay), the budget row's Profit leaves out picks that earn
    less per item (the settings panel's minimum profit per item until 1.41), the settings panel's share of C/24h sets
    the room of every pick (1.19). Each change makes a new plan (also while it is held, 1.22), so the ranks run 1..n without
    gaps. The name search only finds rows of the finished plan.
  * One plan for the budget (X % of your gold, the amount set, or both combined), up to Y picks, each with its share of what is left, chosen greedily: each pick buys from what the
    earlier ones left on the AH, craft by craft up the ladder, using your own materials first (valued at what
    they would sell for), never buying what you list. Crafting stops when a craft earns under the Profit of the budget
    row (max(10c, 3%) until 1.41).
  * **Materials you hold for a craft the AH's prices rule out** (1.206.1, FRV-782): a craft you know that earns under your
    minimum with its materials at AH prices is looked at once more when you hold all the materials of at least one craft
    of it (bags, bank and mail, those at a vendor too). They count at what they bring sold back on the AH after the cut
    (the cheapest listing of others less 1c, less 5%, never more than buying them costs); what you paid for them decides
    nothing. Until 1.206.0 such a pick left the plan without a word while the bought materials stayed in your bags
    * It earns your minimum that way: a pick of at most the crafts your materials cover, after the picks before it took
      theirs, that buys nothing; its tooltip opens with "Crafted from the materials you hold, counted at what they bring
      sold back: ...". A pick in progress goes on from them: its target becomes what is made plus what they cover. In a
      risen market it is judged for the crafts they cover, then for 3 units, then for 1 (1.209, FRV-784)
    * It does not: no pick, and its Craft row's tooltip says so with both numbers: "Not in the picks: You hold materials
      for 9: sold back they bring 5g 07s a craft, crafted 4g 96s after the cut". Where crafting brings more but less than
      your minimum, the minimum it misses follows
    * Example, the Gloves of 2026-12-20: 5g 34s 47c a craft on the AH, yours for 9 bring 5g 07s 62c a craft sold back. At a
      price of 5g 22s 52c (4g 96s 39c after the cut) no pick: selling the materials brings more. At 6g (5g 70s) a pick of 9
    * All crafted (1.212, FRV-792): while you hold finished units of such a pick they stay in the plan as a Stock pick, at
      what their materials brought sold back ("Profit per item: 62s 39c against 5g 7s 61c: what the materials you held
      brought sold back"), so by the same numbers as the pick that made them. Until 1.211 the next plan dropped them with
      "under your minimum profit per item". The plan keeps that cost and the pick's units in `pickSoldBack`
      (`FM.PicksSoldBack`), passes it to the next plan, and forgets it once you neither hold nor list a unit
    * Neither materials for a craft nor finished units held: judged as before, a pick in progress too. Never with "Exclude stock for
      crafting" or "Exclude crafting", for a recipe to learn, nor where a tool or a station would have to be bought. The
      same in a plan you ask for and one that is made by itself. `HeldLook` in `Candidates` and `EvaluateKind`
      (`trade/picks/Pass.lua`), tests `picks_test.lua`
  * A material you can craft yourself (Cured Heavy Hide from Heavy Hide + Salt) is bought or crafted craft run by
    craft run (1.27, FRV-78): one run crafted, its materials from what is
    left of their ladders, against buying the units still needed next on the AH or at the vendor, per unit (a
    recipe that makes 3 for a product that needs 1: the spare units go to the next crafts, each craft counts the
    units it uses at their share of the run's cost), by the table's rule (`FM.CraftBeatsBuying`, trade/calc/Prices.lua).
    Since 1.33 (FRV-69) buying saves the crafting time, so it may cost a little more: buy when (buying - crafting) /
    crafting <= allowance, allowance = seconds per unit (the recipe's cast time + 0.5 s, `FM.CraftSeconds`, divided
    by the units one craft makes) x the settings panel's rate (`tableTimePct`, % per second, default 2: a 3 s craft
    allows 6%); rate 0 or a cast time not known yet (the recipe not read in the profession window) = the cheaper
    route. So the plan buys up the AH ladder while the premium stays within the allowance and crafts the rest. 1.27
    to 1.32 crafting had to beat buying by a fixed 3%. Before 1.27 the plan kept the route
    the table chose for its batch of 5 crafts, so a bigger pick bought the cheap units and then the dear ones up the
    ladder (Barbaric Bracers: 30 Cured Heavy Hide up to 17s 66c next to a craft price of 14s 77c), or crafted every
    unit while its materials got dearer. The table keeps the craft of a material it prices as bought
    (`craftAlt`, with its seconds per craft `secs`) or why there is none (`noCraft`). The pick's material line shows
    the split ("buy 10 up to 13s 00c, craft 20", with the reasons as grey lines under it: "bought: crafting costs 14s 77c each",
    "crafted: buying 20% dearer") and, for a
    craftable material it buys, why: what crafting those units would cost (and when buying is dearer, by how much
    and the time it saves: ", buying 4% dearer, saves 3s per unit"), "no Heavy Hide left to craft it", "recipe not
    learned", "no price for ..."; for the units it crafts how much dearer buying them would be (the newest crafted
    run, `craftWhy`); the materials of a crafted one are listed under it.
  * No loss: profit at the average price of the item's last 7 days (its history, Usual price below; since 1.207,
    FRV-780; without one its usual price, the only one read until 1.206) when that is under the sell price, minus
    deposits lost on relists (share from your invoices, else 12%), must stay positive. A pick needs at least max(2s, 1% of one pick's share of the plan's gold) expected (1.20; 1% of the plan's gold before, which a
    share of a third or a tenth of it could hardly earn). A row of "Also good, but out of scope" needs max(2s, 1% of the budget / 12),
    the least any plan asks for (12 is the most picks a plan chooses), however few picks the plan has (1.241, FRV-1141,
    `FM.PicksAlone` in trade/picks/Kept.lua, tests `outofscope_test.lua`): with one big pick (Might of the Timbermaw,
    +8g 93s) the plan's minimum was 1g 62s, and 14 of 17 rows were missing. The plan's own picks need what they needed.
  * Every row of Craft / Vendor / Flip says in its tooltip why it is or isn't a pick
    * One whose listing earns too little (1.233, FRV-1143): "Not in the picks: one 8h listing would bring about 1g 03s (1
      craft, 60% Confidence), a pick needs 1g 62s": the Expected of the listing as it would be planned. What else the rule takes
      off follows: "less 50s, a third of the recipe's price" for one to learn, "counted as 40s for the wait of about 6h"; a wait's
      number is at its target price ("once it sells at 2g again") and can be above today's profit. From 1.233 to 1.257 it was at
      most the row's Profit times the crafts and named "60% sells, 90% confidence"
    * One that hardly sells or whose deposits eat its profit: Under 15% and Expected, both above
    (`FM.trade.pickRank`, `FM.trade.pickWhy`, `FM.trade.pickExtra`). Vendor picks also take buyers estimated
    from older records.
  * Learn picks need a known price and an exact skill requirement (trainer, vendor, pattern tooltip), the
    price is in the plan and must pay back within 3 days of sales. Missing tools (Tanning Rack) are bought into
    the plan; a crafting station when one is on the AH, whatever "Include not learned crafting stations" says, its
    price out of the pick's profit and shared by the picks that need it (1.112, FRV-407; 1.99.8 to 1.111 only with
    the filter checked, FRV-362; Crafting stations above), or crafted by its learned recipe when that is cheaper (1.203,
    FRV-740; Stations in the plan above); with the filter checked also the station's Blueprint and
    one station's materials, when cheaper or the only way (1.126, FRV-454). Underpriced flips skip falling prices and floods (listed over 2x the 3 day average; a Dip has its own
    rule for both, and a Buy-out passed the Dip's), an item vendors sell is never a Flip pick (1.63, FRV-233, see Flip
    below), and a flip row whose prices are old (1.73, FRV-135: 15 minutes for Underpriced and a Buy-out, an hour for
    a Dip, `FM.FlipStale`) is no pick: "its
    prices are from 18:52: too old for an Underpriced flip (a new scan or an AH search of it helps)". "Price falling today" is judged on what stays after the
    flip's buy, never on the cheap listings it buys (1.71, FRV-239, `FM.FlipFalling`): a scan's record keeps only its
    cheapest price, and while those listings are on the AH they are the cheapest of every scan, so until 1.70 the
    median of today's cheapest prices under 80% of the usual refused every dip that lasted a few scans (Truesilver
    Champion: 2 at 5g 0s 90c, the usual price 10g 89s, the Flip tab at +7g 08s, Picks "price falling today"). Now a
    flip is refused when the cheapest listing of others above the dearest unit it buys (the Flip tab's rule on the
    listings left, `FM.FlipRule`) is under 80% of the usual price ("price falling today: what stays after its buy
    starts at 7g 50s, 69% of the usual price"), or when today's scans whose cheapest price was above that unit had a
    median cheapest price under it ("today's scans above its buy were at ..."). The tooltip's "Today" line is still
    the median of today's cheapest prices, the flip's own listings included (since 1.73 the list price no longer
    follows it, see Flip below). Since 1.73 the rule buys every level under a real wall that earns the margin up to its
    cap, so what stays after it starts that low mostly where a vendor's price stops the buy.
    A flip pick follows the Flip tab's rule (1.73, FRV-135: `FM.FlipRule` on the listings left, with the row's
    signals; Expected, Worst case and the chance are the rule's, a Dip's steps are "buy 18 up to 65s > wait until the
    price is 95s (estimated 6h, 85% within a day; 25 of others under it) > list at 95s for 8h" (1.79, FRV-279; its
    hours by those 25 units since 1.215.3, FRV-831, below; until 1.78 "(estimated 5h, 90% within a day)") and its score
    counts 8 / (8 + 6) of its Expected, as a Stock, wait; the units it bought are a Stock, wait pick while the market is still in the dip, at
    the rule's target, its chance and hours by every unit of others under the target (nothing more is bought; until 1.245
    less what the rule would buy now), "A Dip (the Flip tab's rule): ..." in its tooltip (1.79, FRV-279: when the
    market is now a Buy-out the pick's gold pays for, they go with that buy and are listed now; units you hold of a
    Buy-out the gold cannot pay for wait at the Dip's target the same way, the cell of `FLIP.WAIT` by the units of others
    under the target, none over 24 hours of buyers); once the market is out of
    the dip the item is no Flip row; since 1.76 (FRV-248) they still wait as a Stock, wait at the Dip's target with the
    rule's chance once the item is off the Flip tab, while you hold them, the price is under the target and 48 hours
    since the plan that had the Dip pick have not passed ("Bought for a Dip pick of the plan at 14:05: ... until 14:05
    on Sunday (31h left)"; `R.dipWaits`, bought after that plan only); then, or once the price is back at the target,
    they are ordinary stock, the Sell tab). **Such a Stock, wait of a Dip's units** (bought for a Dip pick, held of a
    Dip, or held of a Buy-out the gold cannot pay for) has the Dip's own Expected (1.97, FRV-344): what you paid for
    the units against what a Dip's listing brought once the price was back (`FLIP.BACK`, "A Dip's Expected" below),
    or 85% of the price now when it does not come back; its line **Once back** says so ("Once back: as a Dip's
    listing in the backtest: 98% of 95s after the cut, less 0.4 deposits per unit" for a commodity's Dip; since 1.110
    a shallow Dip's units say 100% and 0.3, an item's 94% and 0.9, FRV-375; since 1.246, FRV-853, a commodity's units over
    one batch count at 96% of that: "; the units over one batch (4) at 96% of that"). Until 1.96 it counted the share of
    a listing made now (40% of a commodity's, 75% of an item's), so a commodity Dip's 4 units fell from 53s 09c
    as a Dip pick to 12s 66c once bought, and an item's rose; now buying them changes their Expected only by what they
    cost. Units waiting at what one more costs now, when the logs do not tell what you paid, can be no pick by that
    count: "no expected profit: what a Dip's listing at 95s brings does not pay for the 13 (80s each)". A flip pick
    buys within its gold (1.46, FRV-172, `EvaluateFlip`): when
    it buys fewer units than the flip row, it takes fewer whole price levels and lists under the level above those
    (its Invest and steps line follow that buy), and when no such buy earns
    the margin it is no pick: "3 cheaper listings would stay under 1g 04s 99c: this pick can buy 1 of the 4". A
    **Buy-out** (1.79, FRV-279) is a flip listed now: "buy 4 up to 11s > list at 27s 74c for 8h", no wait; within its
    gold a pick buys the Buy-out of the most Expected it can pay for (fewer whole levels, listed under the next one), and
    when none fits it is no pick with the same reason ("2 cheaper listings would stay under 27s 74c: this pick can buy 2
    of the 4"; no Dip in its place), which the empty places' gold (FRV-243) can still make one; "Exclude dip flips"
    does not touch it. A Dip pick's wait step names its depth (its line **Price back** the chances, "within 8h about 62%, a day 88%"): "wait until the price is 95s (estimated 6h, 85%
    within a day; 25 of others under it)". **Its size is the flip rule's** (1.79, FRV-280): Picks' batch, first batch
    and room (the share of C/24h) no longer cut or refuse a flip, only its gold may (and your amount sets it); "too
    little circulation" and "a first batch is <1" are no reasons for a flip, "circulation not known yet" and "too few
    scans with sales of it yet" still are (its buyers are not known). Units you hold go with the buy and no longer cut
    it (Underpriced, Buy-out: whole price levels); a Dip's one listing is filled with what you hold first, so a Dip you hold already waits as a Stock,
    wait (a commodity's up to two batches, 1.246, FRV-853: both wait, also when a slide or more listings since would let it
    buy only one now). The tooltip's section **Room on the AH** ("Size" until 1.150, FRV-547) has the rule's numbers only, in place of a
    craft's room lines: "One listing sells
    about 2 (half of the 5 buyers of 8h)" (a commodity "6% of"), then "The buy is every unit under 27s 74c: 4
    (two listings' worth at most: 4)" (Buy-out: the price the flip rule lists at; the pick lists by the price rule among what stays),
    "The buy
    is every cheap unit under the listing that stays: 6" (Underpriced) or "The buy is 18, one batch: half of the buyers of 8h
    (108 a day). Under your price stay 25 of others: about 6h of buyers" (Dip; a commodity's "one batch: 6% of the buyers of
    8h (2,350 a day)" or "two batches: a short wait and no slide before it", "at most" before it when your gold pays for
    fewer; 1.246, FRV-853; "The buy is one listing's worth: 18" until then), then your listings; its Market section added "Expected per
    item", what the Profit minimum is checked on, until 1.150. Since 1.151 (FRV-547) a flip pick's tooltip is One
    listing (Strategy, Buy, You hold, List at, a Dip's Price back, Worst case, Profit per item), Market (Usual price, Today, Buyers),
    Room on the AH and Confidence. Until
    1.45 it bought what it could and kept the row's list price (Green Dragonscale Leggings: gold for one of the two
    at 5g 88s, listed at 8g 02s over the other one and the two at 5g 98s). Units of a flip's item you hold, when
    nothing is bought, are a Stock pick listed under the cheapest listing of others, not at the flip's price.
  * Live check of flip picks (1.56, FRV-214): a deep scan is a look at the AH minutes before you buy, and cheap
    listings go first (measured on the saved data: 13% of the flip picks searched about 2 minutes after their scan had
    lost their cheap units, 73% by the next scan; [forever-api-notes](../../docs/forever-api-notes.md)). So a flip
    pick is judged on the listings of a full AH search of its item that is newer than its snapshot when there is one
    (any search: your click, Auctionator's, ForeverFreeMarket's own; `FM.live`, kept for the session): confirmed, its buy
    step reads "Buy 2 up to 3g 00s (confirmed 18:52)" and its tooltip "Confirmed by the AH search at 18:52"; when
    that search shows none of its cheap units that earn the margin it is no pick ("its cheap listings are gone: the
    AH search at 18:52 shows none that earn the margin"). Without such a search it is judged on the snapshot and is
    **not confirmed yet** (until 1.257 also x 0.85 on its Conf.): its buy step says "(not
    confirmed yet)" and its tooltip "Seen in the deep scan of 18:51, not confirmed yet". While the marketplace shows at
    the AH (1.188, FRV-729; until then while the AH was open) and Settings > General > "Check the plan's flips at the AH"
    is on, ForeverFreeMarket searches the first 6 flip picks of the plan shown itself, plan first, one at a time and each again
    after 2 minutes (`FM.FlipCheckTick` in `scan/FlipCheck.lua`; since 1.186, FRV-728, as background work of the search
    queue, see Buy tab, so a row you look at always goes first; until 1.185 its own searches, one every 3 seconds);
    its answers update the live listings every time but go into the item's search log at most
    once per 10 minutes, so they do not push out older records), never while the sniper searches, a deep scan or a pass runs, the AH waits for an answer,
    Blizzard shows a Buy or Sell page, its buy dialog or its Auctions tab, or in combat.
    Units of the item you bought yourself since the snapshot count as the flip's own (a commodity from the purchase log,
    an item sold per auction from your buyouts this session): your purchase is no "gone" (the reason says "you bought 2
    since the scan: list them once they are in your bags"). A confirmation counts for 5 minutes: after that the buy
    step says "(not confirmed since 18:52)" (at the AH each flip pick is
    searched again every 2 minutes). Each new answer reaches the plan
    shown: the pick shows it in place, confirmed, or it goes:
  * **A search counts a Dip's depth again** (1.215.3, FRV-831; `FM.FlipRecount`, `FM.SetPickDepth`): every AH search that
    still shows a Dip pick's units counts the units of others under its list price anew, less those it still buys. Its
    wait step, its List at and Price back lines, the hours and chances, its Confidence and the score follow at once, up or
    down; its Expected falls to what the chance now leaves of the planned profit, with an orange line "The AH search at
    17:26 shows 841 of others under your price, 541 when it was planned: the price comes back later." (a smaller depth
    shows its hours, chances and Confidence, its profit only counts in the next plan; a Dip frozen before 1.259 keeps its
    Confidence at most as planned). A commodity's stay in the column they were planned in, after
    a slide or not (`pick.dip.slid`, `.usual`; 1.246, FRV-852; a Dip frozen before it counts as after a slide), and its
    amount stays the bought one. Behind more than 24 hours of buyers the rule makes no
    Dip: the pick stays until the next plan, its step says "no longer a Dip: 30h of buyers under it" in orange, its
    tooltip "No longer a Dip: 30h of buyers under the target (2,941 units of others, the AH search at 17:26). A Dip waits
    behind 24h at most: behind more, it lost.", its Confidence is 0%. A frozen or accepted pick keeps its buy and its
    price and shows the new numbers too, also after a `/reload`; one frozen before 1.215.3 keeps the old ones. Until
    1.215.0 a confirmed Dip kept the depth of the scan it was planned on: the maintainer's Yellow Power Crystal said "541
    of others under it (about 6h of buyers)", "estimated 4h" and 100% while the AH showed 841, about 9 hours
  * **A search shows a flip gone** (1.167, FRV-625; `FM.FlipSearched`, `FM.PickGone`, `FM.PicksSettle`): its units are
    no longer listed at or under its "up to" price, or fewer than it buys. Its steps line turns grey ("Gone: an AH search
    at 18:52 no longer shows its cheap listings.") and about a second later, so that a purchase of your own has reached
    the log first, the pick leaves the plan, or shrinks to the units still there at its price when they still make a
    flip. The other picks stay and its gold waits for the next plan (1.172, FRV-646; with Auto-refresh on too since 1.175,
    FRV-673). The same way
    every time: Keep edits on or off, from any search (your click,
    Blizzard's Buy page, Auctionator, the sniper, the live check), in the plan and out of scope, a pick whose amount you
    set (what the market still gives toward your number; with nothing left it ends), a frozen or accepted one (cut to
    what you bought of it and what is still listed; with neither it ends, the chat says so). An answer during a pass is
    judged at the pass's end. An answer Blizzard gives in parts (the first 100 lines of a long commodity list, the first 50
    auctions of an item) counts as far up as it reaches: the cheapest lines come first, so everything up to the last line's
    price is known (`FM.livePartial`). An item search that finds only auctions with a bid counts as none listed. Until 1.166 a
    search only turned the pick grey until a new plan, which since 1.126 (FRV-455) waited for a deep scan or Refresh; an
    answer in parts, one during a pass and one with fewer units did not judge it, and a frozen flip stayed
  * **A search shows more units than a flip buys** (1.234, FRV-1124; `FM.FlipsJudged`): every search of an Underpriced or
    Buy-out pick's item also judges it upwards, on the answers that come anyway (no search is sent for it). While units of
    others are listed under its list price beyond those it still buys, they would stay under your own listing, so the flip
    rule runs again on the listings found:
    * **It buys more**: the pick takes the rule's number, its "up to" and its list price at once, "0/1" becomes "0/3", "1/1"
      (the last one bought) "1/3", and its steps line says "buy 3 up to 3g 26s (2 more since the plan, confirmed 21:46)".
      Invest, Expected, the summary, the Buying tab's Need and an item of it in the sniper follow, the sniper at the price
      you sniped it at. At most the rule's own limit with what you bought (one listing's worth, a Buy-out two), and what
      your gold pays less what your other frozen and accepted picks still need. It may go over Invest %: the other picks
      stay and the next plan evens it out. An accepted pick takes them too, saved over a new plan and a `/reload`
    * **A number you typed and a plan you froze from the menu** keep their amount and name what they leave: "(2 more at this
      price, confirmed 21:46)", "(1 more cheap one, ...)" where one of them costs more than the pick's "up to".
      A plan you froze from the menu stays so when you act on it later (`menuFrozen`)
    * **No flip any more**: it never buys only a part of what is under its price. When your gold does not pay for all of
      them the steps line says "No flip now: your gold pays for 1 of the 3 listed under its price of 4g 40s (AH search at
      21:46)." in orange, when there are more than one listing sells "No flip now: 7 more listed under its price of 4g 40s
      ...". The pick stays with Need 0 and no Invest and Expected but for the units you have, a sniped one nothing was bought
      of leaves the sniper (its click and its menu entry say why they add nothing), and the first search or plan that finds
      it a flip again brings the buy back
    * Units that disappear lower it again (above), and what is listed then is judged at once. Units you or the sniper buy at that moment wait for the next answer, and
      an answer in parts counts only when it reaches the pick's list price. A Dip buys its listing's worth from the start
    * Until 1.233 a search only ever lowered a flip: a plan made while one Sword of Corruption was listed said "buy 1
      (confirmed 21:44)" while three were there at the same price, two of which would have stayed under his own at 4g 40s
  * Searches that find nothing, browse searches (1.106, FRV-391): an AH search that shows an item has no listings
    makes its flip gone as well ("its listings are gone: the AH search at 18:52 shows none listed", or "only yours
    listed"): a full commodity search with none, a full item search with none when it is a sell search of the item
    (the Sell tab, the Upgrades buy window, the live check above) or a search of an item key a browse search listed
    (Blizzard's Buy page, Auctionator's buy view) that asked for no level range (Blizzard's Buy page sends the level
    range saved in its search bar's filters), and a complete browse search of an item's whole name (Auctionator's
    exact search, or the name typed into Blizzard's search box, any case, quotes too) without the item among its
    results. A browse search narrowed by a level range, a category, a filter other than the qualities (or qualities
    without the item's) or only a part of a name counts for nothing. A browse search's row of an item shows only its
    cheapest listing: it never confirms a flip, and ends one only when that listing is above the flip's "up to" price
    ("its cheap listings are gone: the AH search at 18:52 shows none at or under 60s 00c")
  * **Hidden picks** (1.167, FRV-627, "Hide plan from Picks" on every pick's menu, `FM.HidePick`; FRV-193's Hide this
    pick, flips only, until 1.166): no pick of the item for the time of Settings > Picks > **Hide plan for**
    (`tablePicksHideMinutes`: 15 or 30 minutes, 1, 2, 4, 8, 16 or 24 hours; 2 hours by default), "[FFM] Slayer's Skullcap:
    hidden from Picks for 2 hours." It leaves the plan at once; its gold and, once its time is over (`FM.HideTimer`), the
    pick itself wait for the next plan (1.172, FRV-646; with Auto-refresh on too since 1.175, FRV-673), one with your
    number or a frozen one is back by itself then. The item is not ignored: its rows on the other tabs
    and the sniper are untouched. A frozen or accepted pick, or one with your number, waits with its progress and comes
    back with it. The Picks footer ends with "  ·  2 hidden" in light blue (`f.hiddenPicks`): its tooltip lists them
    (item, until when), a click ends their time now (`FM.ShowHiddenPicks`). Every hidden pick is also
    listed in Items' Ignored list with "(hidden)", where right-click > Show this pick again brings one back (1.57,
    FRV-218). Saved per realm and faction (`hiddenPicks`, Data format), so they survive a `/reload`. The tooltip shows on
    plain hover like the other buttons
* Lowest price of an auction: single (non-stacking) items need at least 1s, Forever's server silently drops
  cheaper posts and the AH hangs ("Creating 0/15", throttled system never ready). Every sell price respects it;
  rows at that floor say so (no undercut possible, you queue behind the others).
* Crafts: sell = cheapest listing of others - 1c, judged against the item's last days (**The judged price**, below);
  none listed by others: your own price; none listed at all: the last price (below). Material cost = cheapest of vendor (unlimited stock), the AH
  ladder for as many crafts as the Picks budget pays for, at least 1 and at most 5 (1.233, FRV-1143, `FM.PlanFunds`; 5
  until then: with 100g to spend you make one craft of 90g, not the five whose last units are the dearer ones; a changed
  budget prices the rows again with the next plan), or crafting it yourself (learned recipes, 2 levels deep; bought instead within the
  allowance of the crafting time it saves, FRV-69, see Picks); none of these: the last price. PPG = profit / cost,
  max mat buy = main AH material price that still leaves 10% profit, min. price = the price that still
  breaks even after the 5% cut when you bought that material at max mat buy (= sell / 1.1; the two work as a
  pair), or the break-even of today's material prices when that is higher (tooltip shows both).
* Last price (1.33, FRV-48, `FM.LastPrice` in trade/calc/Prices.lua): for an item not listed in the latest snapshot, the
  cheapest price of its newest record that has one (others' when the record knows them apart, else its minimum),
  the per-scan records of 72 hours first, then the daily rollups of 60 days; nothing in 60 days = no price. It is
  marked "last" (an estimate, counted as today's) for a craft's list price and a material. Until 1.32 it was
  Auctionator's last price, mostly a copy of our own data since 1.16.
* **The judged price** (1.207, FRV-780, the rule of FRV-776; `FM.JudgedPrice` in trade/Week.lua, its numbers in
  `FM.WEEK`): what a unit is counted at when its price now is over its last days (a risen market). Crafts ask it, so
  Picks, Craft, Learn's price now and Level up; what to list at is the list price, below
  * **Its history** = the average of the item's prices of the 7 days before today, the last 3 counting double, each day
    between 50% and 125% of the usual price (`FM.WeighDays`, the weights and the clip of Learn's week). Prices of fewer
    than 3 days make none: then the price now counts
  * The price now at or under the history: the price now counts, as it stands
  * Over it: history + 0.5 x guard x (now - history), at most 150% of the history. The guard is the units bought in the
    last 8 hours per unit judged: 30 or more 1, 10 or more 0.7, 5 or more 0.4, 2 or more 0.2, under 2 none of the rise.
    A row is judged for one unit, a pick for its batch (`FM.CountAt(row, units)`). It never falls when the price now rises
  * **The list price** in a risen market (1.209, FRV-783, `FM.RisenListPrice`; in 1.207 and 1.208 the judged price too):
    half way from the history to the price now, at most 150% of the history, whoever buys at it. The Gloves of the
    Greatfather with a week of 5g 22s 52c and 7g 29s 82c now: list at 6g 26s 17c. The tooltips' List at, the Sell tab,
    Auctions' Repost at and a variant show it (a pick's steps too until 1.257); every profit of a craft row stays counted at the
    judged price, never over it
  * The tooltips name both where they differ (`FM.RisenText`): "6g 26s  (cheapest now 7g 29s, its week 5g 22s from 5 days);
    counted at 5g 22s: 1 buyer in 8 hours", else the one: "1g 25s  (cheapest now 1g 50s, its week 1g 00s, 30 buyers in 8
    hours)"; with none listed "(last seen at 7g 29s, none listed now, its week ...)"
  * **A pick into a risen market** (1.209, FRV-784) is judged at the batch the plan would take; when that does not earn
    your minimum profit, or fails another check of a pick, at 3 units, then at 1 (`FM.WEEK.TRIES`, at least one craft):
    fewer units have more buyers each, so each counts at more. The first that earns is the pick; none: no pick, with the
    usual reason. Budget, stock and what one listing sells hold for each. Units you hold (Stock) and the crafts your
    materials cover are tried the same way; an amount you set is judged at that amount alone. The tooltip of a pick that got
    fewer units than its batch: "Price risen: kept to 3 units  (cheapest now 27s 0c, its week 11s 0c, 9 buyers in 8 hours)"
  * It sets how many units such a pick has and whether it earns your minimum. What it lists at and what it is expected to bring
    are the price rule's and its Confidence's since 1.259 (FRV-1022); until 1.257 every profit of the pick counted at the judged
    price, and its Conf. was capped by the buyers of the last 8 hours
  * An older scan the pass estimates for the 3 day history counts the buyers of the 8 hours before that scan
  * Until 1.206 the price now counted in full up to 125% of the usual price and the usual price over it: with a usual
    price of 1g an item counted at 1g 24s fell to 1g when its price rose to 1g 26s
* Usual price (`FM.UsualPrice`): the median of the daily lows of the last 7 days (today left out; 8 days until 1.139,
  FRV-487: `USUAL_DAYS` in trade/calc/Usual.lua, also the flip rule's 7 days' price `u7d`, `u8d` until then, and
  `tools/fm_analyze.py`'s `USUAL_DAYS`), of an even number of days the lower one in the middle (since 1.207, FRV-781:
  the upper one of 4 days made 7g 28s of the Gloves of the Greatfather's 4g 70s, 5g, 7g 28s and 10g 64s), prices of 3
  days at least; its 4th value is how many days, and the tooltips say it under 7: "Usual price: 5g (from 4 days)"
  (`FM.UsualDaysText`). Only one with all 7 makes a dip Picks waits for (`FM.UsualFullWeek`). The Flip tab's Dip and
  the price watches' "usual" have their own (`FM.FlipUsual`): the lower of the median robust price of the last 72 hours
  and the median of the 7 days' robust prices, from 3 days on, of an even number the mean of the two in the middle;
  units of a flip you hold wait by Picks' own rule only when all 7 days have a price, whichever of the two is lower.
  A day's low is the median of the day's scans for yesterday and the day before, whose scans are all still in the 72
  hours of records, and the average over all scans of the day for an older one, those in its daily rollup and those
  still in the records together (FRV-886; west of UTC the day before yesterday is averaged too, as its rollup already
  takes the evening scans of the day before). So the price of the day three days ago, whose scans leave the records one
  by one, stays the same all day; until 1.225.12 it was the median of what was left of them, and the usual price of 2248 of
  7777 items changed within a day without a scan. The 7 days' price of `FM.FlipUsual` reads its days the same way, with
  others' prices. It comes from our own scans and rollups; since 1.33 (FRV-48) nothing else,
  before Auctionator's daily lows filled the days without either, so the usual price is the same with and without
  Auctionator.
* 3 day history (`r.track.h`, one line per scan `<t>|<flag>|key:cost:sell:maxMat:onAH;...`, flag `~` = estimated
  from records): the 3 day ranges in tooltips and picks (the "Past 3 days" tab is gone since 1.10).
* **Vendor flips** (1.89, FRV-327; the **Vendor** tab until 1.88, "Vendor resell" until 1.10): the items a vendor sells
  for less than the AH pays are Flip rows of strategy **Vendor flip** (`FM.VendorFlipRow` and `FM.FlipTabRows` in
  trade/calc/FlipTab.lua). Buy reads "N at <price>": N units at the vendor's price, never more than a vendor's limited stock;
  N follows the demand rules of a Vendor pick (`FM.VendorFlipSizer` in trade/picks/Remake.lua: the room, the settings page's
  share of C/24h, one 8h listing's batch less what you list already, at most 7 days of stock listed by others, at most
  20% of what others list), not the plan's gold, budget or minimum profit, as the tab's AH flips have none; an item
  those rules give no units has no row. List at is `row.sell` (the Vendor tab's List at), listed now ("now, 8h");
  Sells, Profit and Worst are `FM.FlipOutcome`'s as for an AH flip. No Vendor column: the vendor, its price, its
  limited stock and where it is are in the row tooltip (Where: since 1.177 the nearest one that asks no more, as the
  steps name it; Vendor price, the price notes, limited stock, how many vendors sell it with the next two nearest, Profit per unit, Min. price, Sell, Usual price, Market; until 1.151 also Buy, Gold needed, Sells,
  Expected profit, Worst case and a Why note of how the units were sized, which the columns show or, the sizing, the
  help's word "Vendor flip" and the Strategy column's tooltip say since 1.152, FRV-551), and right-click keeps
  **Track <NPC>**. The Vendor tab's rules come along: only items that
  circulated in the last 3 days, sold at most at the usual price (the Flip tab's tooltip says so; its footer until
  1.97), Hide outlier rows hides one
  listed at 10 times its vendor price or more. Favorites and the Watchlist take a Vendor flip as an item's best use
  like any other Flip row. Until 1.88 the Vendor tab's columns were Item, PPG, Vendor price, List at, On AH, C/8h,
  C/24h and Vendor (the NPC and zone, "limited n" in orange first)
* **No place filter since 1.164** (FRV-622; 1.36, FRV-99): the **Continent** and **Zone** dropdowns of Flip and Picks, which
  kept only vendor flips from vendors there, are gone: both show every vendor, the cheapest one first. Their saved
  `settings.tablePlace` is removed at load. `trade/Places.lua` still finds a vendor's and a character's place on the
  game's map (a vendor without a map by its zone's name) for the order of the characters (the character dropdown, above)
* **Flip** (1.73, FRV-135; until 1.10 "AH resell"; the Buy-out and the Dip's depth 1.79, FRV-279; the Dip of an item
  over 5g and a commodity's shallow Dip 1.92, FRV-310, FRV-311, FRV-319; a thin market's Buy-out 1.96, FRV-336): the
  flips of
  **the flip rule** (`FM.FlipRule` in `trade/calc/FlipRule.lua`, one rule for this tab and for Flip picks), measured and
  backtested on the saved data in FRV-137, FRV-274 and FRV-308: the Confluence page [ForeverFreeMarket Flip: the
  strategies and the rule (Underpriced, Buy-out, Dip), with the
  backtest](https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24641538) has
  every constant with its reason, the backtest and worked examples; `tools/fm_analyze.py flips` measures it again on
  later data (FRV-139). Three strategies, tried in this order; rising prices and buying out a thin market above the
  usual price lost money in every variant of the backtest and are not built. Next to these AH flips the tab lists the
  **Vendor flips** (1.89, FRV-327, above), and its filter row has **Exclude dip flips**, **Exclude vendor flips** and
  **Exclude AH flips** (no Filters button: Flip has nothing else to filter), the footer says what they hide and where
  the Vendor flips' vendors are ("1-20 of 48  ·  AH flips hidden  ·  vendors in Darnassus"; what the three strategies
  and the Vendor flips are is the Flip tab's tooltip since 1.98, FRV-27). **A flip never leaves cheap units of others under its list price when buying them all is affordable and
  pays**:
  * **Underpriced**: cheap listings of others under a wall (the first price above them where max(3, 10% of the units
    listed) units of others wait, at least 85% of the usual price). Buy the k cheapest price levels in full and list
    them now for 8h 1c under the cheapest listing that stays, at most 110% of the usual price ("Under the cheapest
    listing that stays (7g 0s 0c): a flip lists at most 110% of the usual price 5g 40s 0c ..." says so,
    `FM.FlipCapText`). From 1.56 to 1.72 the cap followed today's price and the last 2 days' where they were higher
    (FRV-214, the report's Thunderwood); measured again on the saved data of FRV-137 (FRV-139), the 85 flips that cap
    lifted over 110% of the usual price lost 6% where the rest gained 21%, so the rule caps at the usual price again,
    which now follows the last 72 hours. **A flip never lists above a listing of
    others that stays on the AH after its buy** (1.46, FRV-172): a thin level is bought too when the margin holds, else
    the list price is just under it. Every k is tried, the one that promises the most wins; when its units are more
    than one listing sells (the batch, below) they are the market, not a flip, and the item may still be a Buy-out or
    a Dip. Underpriced over one listing lost in every cut of FRV-274's backtest, so it stays one listing.
    **Its Expected** (1.101, FRV-356, measured in FRV-342) counts its own share of the listing sold in 8h
    (`FLIP.SELLS_UNDER`): an item's 55%, a commodity's 80%, in place of the 75% / 40% of every other flip listed now.
    On the hours the records cover (FRV-355) an Underpriced item's listing sold 53 to 64% in its first 8 hours and a
    commodity's 81 to 84%: the commodity's units are cheap against the wall, and they go first. With the shares of
    every listing an item's Expected stood at +24% of the gold where its rows brought +16 to +17%, a commodity's at
    +18% where they brought +28 to +31%; with its own shares +19% and +29% (FRV-355's run, the strict count +15% and
    +32%). So an Underpriced item shows less
    Profit than before (some cheap items fall under the Flip tab's minimum profit and leave Picks), a commodity more;
    its Sells cell says 55% or 80%. Which flips the rule finds did not change: it picks its levels by what they
    promise, not by the Expected; the Buy-out, a thin market's Buy-out, the Dip and the Vendor flips keep their
    shares
  * **Buy-out** (1.79, FRV-279; the maintainer's Thick War Axe, 4 listings at 11s and nothing else, where the Dip
    bought 2 and waited for the 2 it left at 11s): the whole market is under its usual price (the Dip's gates, below)
    and every unit under the list price fits two listings (two batches): buy them all, the k cheapest levels in full,
    and list them **now** for 8h, 1c under the cheapest listing that stays: at most 110% of usual under a wall of the
    real market, else at most the Dip's target, 95% of usual ("Under the cheapest listing that stays (18s): a Buy-out
    lists at most at 95% of the usual price ..."); with nothing of others left, at the target. Every unit earns the
    margin, the k of the highest Expected wins. A pick buys the Buy-out of the most Expected its gold pays for (fewer
    whole levels, listed under the next one, so nothing of others stays under it either); when none fits it is no pick,
    and no Dip takes its place. Backtest (FRV-487's run on covered hours, 25.8 days): 64 rows, items +52% (strict
    +49%), commodities +51% (+49%); 1.136 to 1.139 FRV-376's on 21.8 days, 50 rows, items +48% (+48%), commodities
    +52% (+50%); 1.101 to 1.135 FRV-355's on 20.8 days, 51 rows, commodities +45% (+43%); 1.97
    to 1.100 FRV-340's by the clock, items strict +41%; until 1.96 FRV-274's 32 rows, items +55% (+43%), commodities
    +33% (+34%)
    **A thin market's Buy-out** (1.96, FRV-336, measured in FRV-313): an item (not a commodity) with 3 to under 10
    buyers a day (`FLIP.THIN_BUYERS` to `FLIP.MIN_BUYERS`), too few for any flip until then, gets the Buy-out alone,
    never Underpriced or a Dip. It takes a price level only while its unit costs at most 40% of the usual price
    (`FLIP.THIN_TOP`), and the whole buy costs 5g at most (`FLIP.THIN_GOLD`, on top of the pick's own limits); every
    other gate of the Buy-out stays (the Dip's gates, the margin and 1s, fresh prices, two listings: under 10 buyers
    a listing is one unit, so it buys two at most). Its Expected and the Sells cell count 60% of the listing sold
    (`FLIP.THIN_SELLS`, not 75%). Else it is no flip, with why: "a thin market: no unit at 40% of the usual price or
    under", "a thin market: a buy over 5g", "a thin market: more cheap units than two listings sell", "a thin
    market: a Buy-out only, of a market at 75% of its usual price or under". FRV-313's backtest (the strict count):
    20 buy-outs on the full ladders, +219% on the gold, every one with a gain; under 3 buyers a day they lost or the
    halves of the days disagreed, the band from 40 to 50% of usual earned 12% on the ladders and lost by the lower
    bound, and without the 5g the dear ones lost it all (-28% on 229g). The row tooltip says "Thin market: 5 buyers a
    day, bought at most at 40% of the usual price and for 5g at most." and its backtest line ("25 buy-outs, +209% by
    the strict count, every one with a gain": FRV-487's run of the tool on 25.8 days, on covered hours; FRV-376's 21,
    +220% on 21.8 days 1.136 to 1.139; FRV-355's 20, +234% on 20.8 days 1.101 to 1.135; FRV-340's 21, +206% by the clock 1.97 to 1.100; FRV-313's 20 until 1.96); an amount you set
    in Picks plans such an item as before, every strategy and no thin limit. `fm_analyze.py flips` reports these
    rows apart ("Buy-out, thin market") with a table of their variants (40% against 30, 50 and 60%, 5g against 1g, 10g
    and any gold, 3 buyers against 2, 4 and 5, the swing gate off)
  * **Dip**: the whole market is under its usual price: the robust price now (where 2% of the units listed, at least
    2, are reached) at most 75% of usual, above that within the last day (else it is a new price, not a dip), fewer
    than 1.5 times the usual units listed (else a flood) and a price that holds (the 72h robust prices' p90 - p10 under
    60% of their median), and no Buy-out. Buy one batch of the cheapest units with the margin at the target (the last
    level in part; a commodity's clean Dip two, below) and list them once the price is back at 95% of usual. Since 1.79 (FRV-279) only behind at most 24
    hours of buyers: the units of others still under the target after its buy (its depth) over the buyers per hour;
    more is no Dip ("376 units of others under the target: about 30h of buyers (a Dip waits behind 24h at most)", the
    maintainer's Distilled Firewater and Dark Phantom Cape; that bin lost 25%). Its chances and hours come from that
    depth (`FLIP.WAIT`, `FM.FlipWait`). An item's (measured on 128 dips): up to 8 hours of buyers 70% / 85% / 95% within
    8h / a day / 2 days, about 4 hours; 8 to 24 hours 40% / 85% / 95%, 10 hours. **A commodity's by 14 cells** (1.246,
    FRV-852, measured in FRV-832 on 1,055 Dips of 112 full ladders): the hours of buyers and whether a slide came before the
    Dip, that is the day before the newest record (`med24`) under 95% of usual (`FLIP.SLIDE`, `FM.FlipSlid`; a day not known
    counts as one):

    | Hours of buyers under the target | No slide: within 8h / a day / 2 days, about | After a slide |
    | --- | --- | --- |
    | up to 2 | 84% / 94% / 97%, 2h | 68% / 88% / 92%, 4h |
    | over 2 to 4 | 72% / 91% / 97%, 4h | 45% / 75% / 91%, 10h |
    | over 4 to 6 | 62% / 88% / 97%, 5h | 40% / 75% / 85%, 10h |
    | over 6 to 8 | 48% / 73% / 89%, 9h | 31% / 60% / 78%, 15h |
    | over 8 to 12 | 44% / 70% / 81%, 11h | 30% / 55% / 78%, 20h |
    | over 12 to 16 | 26% / 63% / 81%, 13h | 20% / 54% / 72%, 24h |
    | over 16 to 24 | 17% / 50% / 69%, 24h | 12% / 45% / 63%, 27h |

    A commodity whose usual price is over 1g (`FLIP.DEAR_COMMODITY`) takes a cell of its own where that promises less within
    2 days: no slide 48% / 62% / 81%, 11h; after a slide 20% / 34% / 57%, 41h (it rests on 56 Dips). A Dip never says
    fewer hours than its depth is of buyers (1.215.3, FRV-831: a price is not back before the buyers took what is listed
    under it), rounded up. The cells say better how long a Dip waits; that they earn more was not measured. From 1.79 to
    1.245 a commodity had two cells, 60% / 85% / 93% up to 8 hours and 20% / 65% / 78% to 24, its hours since 1.215.3 1.5
    times the depth up to 11.
    **A commodity's clean Dip buys two batches** (1.246, FRV-853, measured in FRV-832): no slide before it, and at most 8
    hours of buyers (`FLIP.DEPTH_NEAR`) left under the target after both (`FLIP.DIP_BATCHES`). There the second batch paid
    +13% of its gold, its unit bringing 96% of the first's yield (`FLIP.SECOND`), and so it counts in Expected; both are one
    listing. Every other Dip buys one. A pick's gold and your amount win over the second batch, and the 10g of a shallow Dip
    are those of one batch, so two cost up to about 20g. Units you hold fill the two first, so a pick bought in part still
    buys its rest.
    **An item over 5g** (its usual price over `FLIP.DEAR`; 1.92, FRV-310, FRV-311) is
    a Dip only with two more gates; a commodity, a cheaper item, and a dear item's Buy-out or Underpriced flip do not
    have them. Its robust price now is at most 70% of usual (`FLIP.DIP_DEAR`; else "an item over 5g: a Dip only at
    70% of the usual price or under": from 70 to 76% of usual the dear items' Dips lost 15 to 38% in the backtest).
    And it comes after no slide: the median robust price of the last 24 hours' records before the newest one (the
    newest record is the dip itself) is at least 95% of usual (`FLIP.SLIDE`; else "under usual for a day: a slide,
    not a dip"). The usual price follows a slide days late, so a slid item looks like a dip with its old price as the
    target, which it does not come back to; an item with no record in that day has no slide. An amount you set in
    Picks passes both gates, as it passes the market's other gates. Measured in FRV-308 (18.7 days, the strict
    count): with both the Dip of items went from -39.0g (-12%, 100 rows) to +12.9g (+6%, 93 rows) on the full ladders
    and from -17.3g (-1%, 516 rows) to +136.4g (+16%, 480 rows) on the hourly records, a gain in 85% and 100% of
    4,000 resamples of the items; `fm_analyze.py flips` measures both again (its table of the Dip's guards).
    **A commodity in a shallow dip** (1.92, FRV-319) is a Dip too: its robust price now is over 75% of usual and at
    most 87% (`FLIP.SHALLOW`), with the same gates (no flood, a price that holds) and two of its own. The units
    bought are those up to 82% of usual (`FLIP.SHALLOW_BUY`), not only those with the margin at the target, which
    would be 75% (none: "a shallow dip: no unit at 82% of the usual price or under"). And one batch of
    them costs 10g at most (`FLIP.SHALLOW_COST`; else "a shallow dip: a buy over 10g": the market's lot counts, not
    the part a pick's gold would buy). It has no Buy-out; an item at such a price is no dip, and the price watch
    keeps its line of 75%. An amount you set in Picks passes the 10g. From 1.92 to 1.135 it also needed the day
    before the newest record known and no slide (its median robust price at least 95% of usual, `FLIP.SLIDE`; else
    "under usual for a day: a slide, not a dip", or "a shallow dip: no price of the day before") and a lot of 5g at
    most. FRV-357 measured both bounds again by the fixed count (the strict count on the hours the records cover) on
    21.8 days, 60 full ladders: the rows the slide guard refused earned +14% (89 rows on the full ladders, 173 on
    the hourly records) and those of a lot of 5 to 10g +13% and +10% (19 and 38 rows), as the kept ones did (+13%),
    in both halves of the days; without both the whole rule gained +37.5g on the full ladders and +46.1g on the
    hourly records, in both halves and in every one of 4,000 resamples of the items. So since 1.136 (FRV-376) a
    shallow Dip is no longer refused after a slide, reads no price of the day before, and takes a lot up to 10g (over
    it 2 and 6 rows, their halves apart). `fm_analyze.py flips` of 1.136 on the same data (the run of
    `FLIP.BACKTEST` from 1.136 to 1.139; since 1.140 it comes from FRV-487's run): 303 shallow rows on the full ladders, 243 counted, +61.4g by the strict count on 468.9g (+13%,
    84% of them with a gain; 1.135: 156 rows, 126 counted, +19.4g, +13%), 715 counted on the hourly records, +12%
    (1.135: 496, +13%); the whole rule +262.9g by the strict count on the full ladders against +227.1g (a shallow
    Dip keeps its item busy for 8h, so 16 ordinary Dips and 3 other rows of commodities fewer), the Dip of
    commodities on the hourly records +243.8g against +197.6g; the newest full ladder (06.12. 18:19) 28 rows that
    expect 5.81g in place of 21 and 3.92g. FRV-319 measured the rule of 1.92 with `fm_analyze.py flips` on 19.8 days
    (the strict count): the shallow rows earned +14.6g on 136.5g (+11%, 110 rows)
    on the full ladders and +56.7g on 499.1g (+11%, 420 rows) on the hourly records, in both halves of the days and
    in every one of 4,000 resamples of the items; with a lot of any gold +7% and +8%. **Its Profit** was far lower
    than that from 1.92 to 1.94: a Dip's Expected counted its listing as one made now (40% of a commodity's sells at
    the target, the rest at 85% of it), so a shallow Dip bought near 82% of usual had no Expected profit, and the
    Flip tab's minimum profit per item hid about six of seven shallow rows and Picks left them. From 1.95 (FRV-341,
    "A Dip's Expected" below) most of them have one: 97 of the 110 on the full ladders and 389 of the 420 on the
    hourly records (Expected +6% and +5% of their gold, strict +10% and +12%), and the tab lists those of 1c per
    item or more with its default settings (89 and 378). The ones without one were mostly bought near 82% of usual
    behind 8 to 24 hours of buyers (12 of the 13, 23 of the 31); "Min. profit per item" at 0g 0s 0c showed them
    all (since 1.155, FRV-559: Min. Flip profit with neither box checked). From 1.110 (FRV-375, measured in FRV-357 by the fixed count on 21.8 days) a shallow Dip's listing counts by
    a pair of its own, 100% of the target and 0.3 deposits (its rows brought 101% and 0.26): Expected +8% of the gold
    against +13% brought, in both halves of the days and on the hourly records, and the tab lists 124 of the 126
    shallow rows of the full ladders (105 by the commodity pair before). Its row tooltip says that it is a shallow dip
    and has the backtest line of these rows
  * For all three: the usual price is the lower of the median robust price of the last 72h records (24 records at least)
    and the median of the 7 days before today (yesterday and the day before: their records' median robust price; an older
    day: the average cheapest of others over all its scans, folded into its rollup or not, FRV-886); a record's robust price is one a single cheap unit cannot move (`FM.FlipRobust`:
    the cheapest when 2% of the listed, at least 2, are within 5% of it, else 1.1 x it with them within 20%, else 1.2 x
    it plus 0.3 of how far the median is above that; never under the cheapest of others in a record with yours). The
    buy earns 20% after the 5% cut on the dearest unit bought (buy <= list x 0.95 / 1.20) and 1s in all; the item needs
    10 buyers a day (3 for a thin market's Buy-out, above; a commodity 100; Picks' buyers, `FM.Buyers`), others list
    at most 2 days of them, and one listing
    is half the buyers of 8h (a commodity 6%). Expected (`FM.FlipOutcome`): 75% of one listing's units sell (40% of a
    commodity's, 60% in a thin market's Buy-out; an Underpriced flip's 55% of an item's and 80% of a commodity's,
    below), the rest later at 85% with the 8h deposit lost; every unit beyond one listing (a Buy-out of two, units
    you hold) counts at half the list price less its deposit (FRV-279: a buy over one batch sold 40% within 24h; the
    second batch of a commodity's clean Dip at 96% of the first's yield, above).
    **A Dip's Expected** (1.95, FRV-341; its numbers since 1.110, FRV-375, measured in FRV-357) has two cases. With
    the chance of its depth that the price is back within 2 days (`FLIP.WAIT`'s P48), a unit of its one listing
    brings `FLIP.BACK`'s yield of the target after the cut, less its deposits: an item 94% and 0.9 times its 8h
    deposit, a commodity 98% and 0.4 times, a commodity's shallow Dip 100% and 0.3 times. Else it sells near the
    price now (85% of the robust price, the deposit lost), which is also its Worst case. The numbers come from what
    the Dips' listings brought once the price was back by the fixed count (the strict count on the hours the records
    cover, FRV-355; 21.8 days to 06.12., 60 full ladders): an item's 96% and 0.78 times (in the halves of the days 93%
    and 99%), a shallow Dip's 101% and 0.26, a commodity's other Dips 97% and 0.36. An item's pair is the highest
    that promises no more than its rows brought in either half: Expected +14% of the gold against +20% brought (on
    the hourly records +20% against +29%); a shallow Dip shows +8% against +13%, a commodity's other Dips +14%
    against +19%. A commodity's listing sold most of its units in its first 8h, listed a little over the target (the
    price had passed it). From 1.95 to 1.109 the pairs were FRV-339's (an item 90% and 1.1, every commodity Dip 98%
    and 0.4), measured by the count that found no buyer in the hours without records (FRV-342): an item's Dip showed
    +7% where its rows brought +20%, a shallow Dip +5% against +13%, and the Flip tab's minimum profit per item hid
    32 of the 104 item Dips (they earned +13%) and 21 of the 126 shallow ones (+15%), which Picks left too; now the
    tab lists all 104 and 124 of the 126. Until 1.94 a Dip's listing was counted as one made now (40% of a
    commodity's sell, 75% of an item's), which put a commodity's Dip far under what it earned (Expected +2% of the
    gold, strict +16%) and an item's far over it (+22% against +6% on the full ladders, +30% against +17% on the
    hourly records). Which Dips the rule finds changed with neither, nor Underpriced and the Buy-out: a Dip's
    Expected gates nothing in the rule, it is the row's Profit, which the tab's minimum, its order and Picks read.
    `fm_analyze.py flips` prints each strategy's Expected with its share of the gold next to the strict count, so a
    market that no longer fits the two numbers shows. Worst case: nothing sells in time (Underpriced, Buy-out) or
    the price does not come back (Dip).
    The signals come from the item's records (`FM.FlipSignals`), so the first pass of a snapshot parses every item's
    records, once (1.169, FRV-566, "One parse per item" below). Never an item with random suffixes
    or gear not checked yet, never your own listings (they are not in the ladder)
  * Columns: Item, **Strategy** (Underpriced / Buy-out / Dip / Vendor flip), **Buy** ("7 up to 1g 20s 07c", a Vendor
    flip "20 at 90c": its units at the vendor's price), **List at** (the price,
    grey "now, 8h" or a Dip's "wait ~6h"), **Sells** ("75% in 8h", an Underpriced item "55% in 8h" and commodity "80% in 8h",
    a buy over one listing "75% of one listing (6) in 8h", a Dip "85% back in a day"), **Profit** (Expected; the default sort, by
    the profit per 8 hours of the gold tied up, a Dip's wait counted: expected x 8 / (8 + hours)), **Worst**, **Gold**.
    On AH and the buyers are in the row tooltip: what to do (a Dip's chance within 8h / a day / 2 days, "about 70%
    within 8h, ..."; a Buy-out's Sells, one listing's share and the rest at half the list price; Min. price, "break-even
    of your buy"; List at with what waits above it, "next: 16 at 9g 29s" or "79s 99c  next: 1 at 80s, 18 more up to
    1g 05s", `FM.FlipNextText`; nothing of others left above a Buy-out: "nothing of others stays"), then why
    (the usual price, the price now and how far under, the wall, **Under your price**: a Buy-out "none
    of others: all 4 are bought", a Dip "25 of others (about 6h of buyers)", the buyers and one listing, the units listed
    against 2 days of buyers), the backtest's line of its strategy and kind under the header "Backtest" with a grey
    "measured on the author's realm, Nov to Dec 2026" (1.131, FRV-428: on another realm an estimate, not a measurement
    of its market; the player README says the same) (rows with a gain, gold, strict count;
    every line from one run of `fm_analyze.py flips` since 1.140, FRV-487: 25.8 days to 10.12., 78 full ladders, the
    strict count on the hours the records cover; 1.136 to 1.139 FRV-376's on 21.8 days, 1.101 to 1.135 FRV-355's on
    20.8 days, 1.97 to 1.100 FRV-340's by the clock, until 1.96 FRV-274's 15 days): Underpriced items 89%, +19%, 83%,
    +14%, commodities 95%, +31%, 95%, +31%; Buy-out items 98%, +52%, 87%, +49%, commodities 100%, +51%, 92%, +49%;
    Dip items 94%, +23%, 80%, +18%, commodities 88%, +22%, 88%, +20% (the ordinary Dip; a shallow one has its own
    line, 83%, +13%, 81%, +12%; a thin market's Buy-out "25 buy-outs, +209% by the strict count, every one with a
    gain"), the market, and an orange note: "Cheap listings go fast: a click searches the AH.", or "Prices from 14:05: a
    click searches the AH." for a row with old prices. Since 1.152 (FRV-551) the tooltip leaves out what the row's
    columns show: Buy, Gold needed, Expected profit, Worst case and a plain flip's Sells, the deposit note of Min. price,
    the usual price's two parts and the Dip chance's "measured on the author's realm" (the Backtest header keeps it).
    A flip shown on Favorites, Ignored or the Watchlist keeps Buy, Gold needed, Sells, Expected profit and Worst case
    (`FlipTooltip(row, onList)`, `VendorTooltip(row, onList)`): no column of those lists shows them
  * **Dip rows are hidden while Exclude dip flips is checked** (1.74, FRV-259, the default; in Flip's filter row since
    1.89, in its Filters dialog until then; the footer says "dip flips hidden"): only the flips that wait for the price; a Buy-out lists now
    and stays (FRV-279). Uncheck it to see all three strategies
  * **Old prices**: the cheap units of an Underpriced row were gone within the hour in 86% of the backtest's rows, a
    Dip's buy was still there in 52%. A row whose prices are 15 minutes old (Underpriced, Buy-out) or an hour (Dip), counted from
    its snapshot or a newer AH search of its item that still shows its buy (`FM.FlipStale`), is grey with "prices from 18:52" after the item's
    name, stays clickable and is no Flip pick; from 15 minutes on a line above the header says it for the whole tab
    ("Prices are 25m old (from 18:52): Underpriced and Buy-out rows grey, ...", `FLIP_STALE`)
  * **The Flip tab judges a row as Picks judges its pick** (1.106, FRV-390): on the newest AH search of the item that
    is newer than the deep scan when there is one (the live check of flip picks below, and the searches that find
    nothing), at once after each search. A search that leaves no flip takes the row away, and Picks' "Not in the
    picks" says why ("its cheap listings are gone: the AH search at 18:52 shows none that earn the margin", "you bought
    5 since the scan: list them once they are in your bags"); one that leaves a smaller flip shows that flip's numbers
    and On AH; one that still shows the whole buy makes the row fresh by the search's time. Such a row's tooltip says
    "From the AH search at 18:52: its listings now, newer than the deep scan." A row without a newer search is the deep
    scan's, grey once its prices are old
  * The actions stay: a click opens the item on the Buy tab, Shift+click snipes the buy at its "up to" price
    (`FM.SnipeFromTable`), Ctrl+Alt+click the sticky tooltip, the right-click menu. A Vendor flip is bought from its vendor:
    nothing of it is sniped (Shift+click links it, the menu has no Snipe), also where it is a favorite's best use
  **An item vendors sell is never an AH flip** (1.63, FRV-233; the report: Balanced Throwing Dagger as pick #1, "Buy 3
  up to 12s > list at 22s"): a vendor supplies it, usually cheaper and without limit, which is the Vendor flips' and
  the vendor picks' business, and the vendor's price caps what buyers pay on the AH. An item a vendor sells without a
  stock limit gets no row here and no Flip pick; an item whose every known vendor offer has limited stock is a flip
  only of the price levels under the cheapest such offer (the rule's `under`). Which items vendors sell
  (`FM.VendorSold` in `trade/sources/Items.lua`): ForeverArtisan's Trade Contacts, a merchant you saw selling it without a
  limit (`vendorSeen`), and the vendors QuestieDB names that are friendly to your faction, also while you have not
  opened them (`FM.QuestieSells` in `trade/QuestieVendors.lua`; no price is known then, and QuestieDB does not say
  whether stock is limited, so such an item counts as sold without limit). "Exclude vendor flips" does not bring such
  an item back as an AH flip: the rule does not read the filters. Where the AH alone would make a flip, the item's
  "Not in the picks" reason says "sold by vendors: a vendor flip, not an AH flip" (or "a vendor sells it for 13s 0c
  (limited stock): an AH flip only under that price"), unless the item is a vendor resell, which keeps its own reason
  (`FM.FlipOf`, `out.flipVendorWhy`).
  Before 1.73 the rule (`FM.FlipPlan`, FRV-172) took the cheapest units only up to 25% of the listed and with 15%
  margin, priced by the median daily low of the week, listed whatever the buyers, and knew no dip: the tab was mostly
  empty. Until 1.45 the list price was 1c under the wall, so thin levels stayed under it (Recipe: Cleric's Elixir,
  2026-11-25: "buy 2 up to 1g 04s, list at 1g 30s" over the listings at 1g 05s 09c and 1g 10s 98c). Until 1.8 a flip
  had to be listed under 70% of the usual price, which almost never happened.
* **Min. price** (Craft, Flip; Vendor until 1.88; 1.13, until 1.14 "Min item sell") includes one lost deposit per unit for listing a stack: of the length
  the listing runs, 2h or 8h (**Listing length**, below), for one stack at the row's List at and the cost Min. price covers;
  the tooltip line says which and why ("incl. a lost 2h deposit (10c per unit; the margin of 1s 20c is under 5.4 x the 8h
  deposit of 40c)")
  (`row.depUnit`, `row.depHours`, `row.depWhy`; deposits from trade/Cost.lua). Until 1.215 it was the 8h deposit when 100+
  units circulate in 24h, else the 24h one. Before 1.13 only Picks counted deposits.
* **Listing length** (1.216, FRV-828, measured in FRV-803 on the maintainer's posts; `FM.ListingLength` in trade/calc/SellShare.lua, one
  rule for the Sell tab's Length (the picks' too from 1.220, FRV-830, to 1.257), Min. price and the Expected result's waiting units): 2 or 8 hours, the one that brings more per
  unit, E(L) = q(L) x m - (1 - q(L)) x d(L), as much from both 8h:
  * q(8h) = the share of one 8h listing that sells (`FM.SellShare`); q(2h) = 0.8 x that for an item sold per auction, 0.75 x
    for a commodity (`FM.SELL_2H`): 82% of an 8h item post's sales come in its first 2 hours, a commodity's 79% per post and
    66% per unit
  * m = the price after the 5% cut less what the unit cost; its vendor price where that is not known (a looted unit's 0 is known)
  * d = the deposit of the length (`FM.Deposit`)
  * So 2h wins while m is under (0.75 - 0.8 q) / (0.2 q) times the 8h deposit: 14.75 times at q = 20%, 5.4 at 40%, 2.25 at
    60%, 0.17 at 90%; a commodity (0.75 - 0.8125 q) / (0.25 q)
  * No price, no buyers known (and no listings of yours that tell the share) or no deposit: 8h
  * 24h never comes out: of what 24h posts sold, 83% sold within 8 hours, and each further sale costs about 2.2 times the
    item's vendor price in lost deposits. It stays a choice by hand (the bar's Length, "Selling tab length")
* **The Confidence** (1.255, FRV-1020, `FM.Confidence` in trade/Confidence.lua; measured in FRV-1015 on every closed listing of
  the maintainer's data): the real chance that a unit listed at a price for 2, 8 or 24 hours sells, kept within 1% and 99%.
  The item tooltip shows it with Shift (FRV-1021) and Picks counts by it (FRV-1022), both since 1.259.
  The chance of 8 hours is a sum on the scale logit(p) = ln(p / (1 - p)); its terms are the parts a caller gets, so it can
  name what lowers the chance most. A term whose input is not known counts nothing
  * An item sold per auction: 1.438 - 0.566 x ln(units / buyers of 8 hours) + 0.661 x race - 3.092 x over - 0.408 x ln(1 +
    unsold) - 1.159 x ln(1 + gain in gold), - 0.640 when the price after the cut is under the cost, - 0.555 when the cost is
    not known (looted units, held before), and with a view + 0.370 - 0.296 x ln(1 + units of others cheaper + half of those at the
    price). 2 hours: -0.567 + 0.945 x that; 24 hours: + 0.325
  * units = the listing's and yours already on the AH; buyers of 8 hours = Picks' Demand a day / 3 + 0.1. No buyers known: 46%
  * race = ln((buyers + 0.5) / (buyers + answers + 1)), both a day over 7 days: the last 72 hours' records and the daily lines
    that hold them (Data format, `items[key].r`), under 2 hours of scans not known. Many answers and few buyers: whatever you
    list is undercut before somebody comes
  * over = ln(price / usual price) above the usual price, at most 1.5; gain = 95% of the price less the cost
  * unsold = your listings of it of the last 3 days at that price, up to 1% dearer, or cheaper that did not sell out: with a
    cancelled auction from the cancel on, else once they stood 30 minutes
  * a view = your last complete search of the item, also as it was saved before a reload, else the latest scan, at most 90
    minutes old; the Market Data's estimated prices are none
  * A commodity: -0.709 - 0.535 x ln(units / buyers of 8 hours) - 2.013 x (price / median - 1) above the median of the last 7
    days' average prices. 2 hours: -0.563 + 0.891 x that; 24 hours: + 0.325 (an item's: too few 24h posts of commodities). No
    buyers known: 79%
* **The price rule** (1.259, FRV-1021, `FM.ConfidencePrices` and `FM.ConfidencePrice` in trade/Confidence.lua): the price to list
  units at for 2, 8 or 24 hours. Of the candidates it takes the one with the most gain x Confidence, gain = units x (Confidence
  x (95% of the price - cost) - (1 - Confidence) x the deposit of the length); a cost that is not known counts as 0
  * Candidates of an item sold per auction: "Sell at least", every 2.5% above it, one copper under each price of others and
    the usual price; none over 1.5 x the dearer of the usual price and the cheapest price of others. Your own auctions are no
    price to go under. Of a commodity: "Sell at least", one copper under the cheapest price of others and, when that is lower,
    the median of its last 7 days' average prices
  * Prices of others: the view of the Confidence, else the last ones seen, however old (the Market Data's estimates too); an
    old one gives prices to go under, not the Confidence's term for a view
  * Left out: a price with more units of others under it than buyers come in the hours of the listing (at least 1), one whose
    Confidence is lower than the one the shorter length shows, one under 15%, and one without a gain
  * No buyers known: every price has the same Confidence, so nothing above one copper under others (without any: the usual price)
* **C/8h** and **C/24h** (1.16, until then one "Circ. 12h" column) come from the deep scan diffs (intervals up to
  8h, at least 2h covered): units that left the AH before their time ran out, bought or taken down (Forever hides
  sellers, so both look the same). One measured rate shown over both listing durations, so a row says straight away
  whether an 8h or a 24h listing sells. Grey = taken from the 3 day window.
* **Farm** (trade/Farm.lua, trade/FarmQuestie.lua, trade/FarmAreas.lua, trade/FarmRoutes.lua, trade/FarmPlayers.lua, scan/FarmLog.lua,
  scan/GatherLog.lua, scan/RunLog.lua) = **farming areas** (since
  1.192, FRV-700, FRV-701; one row per mob until 1.191): places of a zone where many hostile mobs of the Mob level range
  stand, with the mobs worth killing there; with Elites the elites that stand nowhere in numbers (Routes, below; since
  1.197, FRV-703); and the herb nodes (since 1.146, FRV-525) and ore veins (since 1.161,
  FRV-538) of your own gathers, with Dungeons your own dungeon runs (since 1.197, FRV-704) and the mobs of dungeons. Ranked
  by gold per hour. Mobs, spawns and drop rates
  from Questie (its table from Wowhead for ~2000 items quests use: cloth, leather, meat), replaced by your own drops after
  20 kills, until then by other players' counts with the optional AddOn Forever Drop Tables Data (1.195, FRV-699, Other
  players' counts below); coins from your kills after 5 (else your average at that level); skins from ForeverArtisan's
  skinning log, or your own skins for a mob it has not, for a beast with under 5 of them the skins of its level (1.190,
  FRV-695, below);
  prices: the lower of the last deep scan's (cheapest of others - 1c) and the item's usual price of 7 days, after the cut,
  or the vendor price when that is more (1.183, FRV-694, below). **Gold/h is an ordinary hour**: rare drops count apart,
  as the row's Luck (1.183, FRV-693, below). Kills per hour: your own in the area after 30 minutes of kills in it (1.195,
  FRV-702, Your own pace in an area below), until then yours on mobs of their level after 30 minutes of kills there,
  else 60 (1.190, FRV-698, Pace below), less where the mobs stand far apart, have few spawn points or share the place with
  elites (Areas, below).
  Columns (1.192): Area (the place in its zone: the subzone most of your kills there had, else the direction on the map,
  "north-east"; an orange "!" with hostile elites), Mobs (those worth killing, the ones with the most points first, up to
  three names, then "+2"), Lvl, Per kill, Kills/h, Gold/h, Luck (gold an hour on average), Spots (how many areas of
  this kind the zone has), Conf. The row of a dungeon's mob, a node or a vein has its zone in Area and its name in Mobs;
  a route's (1.197) "Route" and its zone in Area and "3 points" in Spots; your runs' the dungeon in Area and "your 4 runs"
  in Mobs.
  Until 1.191 Mob, Zone, Level, Gold/h, Per kill, Kills/h, Best drop, Conf. Click = TomTom arrow to the area, of several
  spots or of a route's spawn points the nearest one while you are in their zone, else the best or first
  (`FM.FarmNearestSpot`; a dungeon row and your runs: to the dungeon's entrance); without TomTom the click prints the place in the chat and the row's hint says so (1.113, FRV-421).
  **The areas need Questie** (its map of where mobs stand): without it the tab lists what your own logs know, the mobs of
  the farm log whose level it has (learned while Questie was there), the beasts of ForeverArtisan's skinning log, and herb
  nodes and ore veins, one row each, and says so above the list or in the empty one (`FM.FARM_NO_MAP`). With Questie and
  no area for the level range: "No area for these levels. Widen Mob level or switch on Elites in Filters.". In the seconds
  after a login, before Questie has read its mobs and its drop table, the pass is not the last word (`state.early`): an
  empty tab says so, and the open tab computes again within 15 seconds of Questie being ready (with Auto-refresh on by the trigger
  "Data loaded late"; unticked it waits for Refresh, FRV-950). A Questie that calls itself ready without its mobs, or is
  still not ready 2 minutes after the first pass that waited, will not get there: the empty tab then says that Questie's
  data could not be read (`FM.QuestieUnread`, FRV-908). The client, too, tells a
  vendor's price only for an item it has loaded, which after a login most of Questie's 1,200 rated items and of your farm
  log's are not (1.210.5, FRV-757): the rows do not wait for them. Once they show, the pass asks for what it counted
  without its data, and when an answer brings a vendor's price over what the item counted at (`state.late`), the open tab
  computes once more within 15 seconds; until 1.210.3 only the next pass counted them. While the farm log has no
  pace of yours yet, the line above the list says "These are estimates. Kill and loot, and the rows learn your pace and
  your drops."
  * **Areas** (1.192, FRV-700, trade/FarmAreas.lua, pure logic; Farm's pass hands it Questie's points):
    * **Points:** per zone every spawn point of the mobs of the level range, rank 0, with Elites also rank 1, in yards:
      percent of the map x the map's size (`C_Map.GetMapWorldSize`; a zone without a size has no areas). Hostile
      (below), and no NPC friendly to the other faction unless Questie rates a drop for it or you killed it 5 times
      (towns are full of them), nor one with quests and no faction: Questie has no faction of Forever's new NPCs, so their
      quest givers read as hostile to both (`FM.FarmAreaMob`)
    * **Circles:** the circle of 150 yards around a point that holds the most points not in an area yet becomes an area
      and takes them, until the best one holds fewer than 8. The search looks into buckets of 150 yards and runs in slices
      of what a frame has time for; it gives the areas a search over every pair of points gives. The areas of a level range
      are kept for the session. A mob with points in two areas counts in both, by its points in each
    * **Mobs worth killing:** the most valuable one, the best two, the best three...: what an hour of each set brings is
      worked out, and of the sets within 10% of the best the largest is taken (a kill's worth is an estimate; it must not
      send you past a bear worth 22s to a chimaerok worth 25s). The others are in the tooltip as skipped. Forever's new
      mobs have no spawn points in Questie, only places where players saw one: a set needs 5 of them
    * **Pace:** the mean time a kill of the set's mobs takes at your pace, longer by the walk where its points are over 30
      yards apart on average (at 7 yards a second; the first 30 yards are in your pace already), and at most 12 kills an
      hour per point while every mob of the set has real spawn points (Pace, below)
    * **Elites:** an area with hostile elites or rare elites in its circle or within 40 yards of it carries a warning: "!" in
      the list, their names and levels in the tooltip. One 10 or more levels below you is none. A solo player cannot stay
      among them, so only the share of the area's mobs that stand 40 yards clear of them counts for the pace, and it ranks
      below an equal area without; one whose every mob stands beside elites leaves nothing to pull and has no row. With
      the Elites filter on nothing is taken off, and the elites you farm are no warning; one with a route of its own
      (below) is none of them: the area counts nothing of it and warns of it
    * **Your own pace in an area** (1.195, FRV-702, `FM.FarmAreaCells`): your kills and seconds of the farm log's cells
      (`R.farm.cells`, FRV-696, Farm log below) whose middle lies inside the circle, of the mobs worth killing there
      alone. From 30 minutes of them (`MEASURED_FROM`) kills / time is the row's Kills/h in place of the model: the walk,
      the respawn, other players and the elites are all in it, so nothing is taken off. The set of mobs worth killing is
      still chosen by the model. Under 30 minutes the model stays and the tooltip tells what there is so far. The subzone
      most of all your kills there had is the area's name (of two with as many the first by name; until 1.194 the one most
      of its points stood in)
    * **Rows:** areas of one zone with the same mobs worth killing are one row (a mob with under 1 in 10 of those points
      makes no difference; areas with and without elites stay apart) with the best one's numbers, Spots and every centre.
      An area with your own pace is a row of its own (1.195, FRV-702), unless its gold an hour is within 1% (`ALIKE`) of
      the others': then it stays in their row and is the one it shows
    * **Row tooltip:** level range, zone, place and coordinates of the best spot, "n in this zone with the same mobs", the
      elites, Confidence (an estimate only); the mobs with their share of the spawns, a kill's worth out of the corpse and
      the skin with the source of each, then the skipped ones with theirs; a kill there on average (coins, other loot, every item "units x
      value = per kill", with the market's depth and its trend); Kills per hour with what made it (your pace, the walk,
      the spawn points, the elites), with your own pace there (1.195) "Measured: 72 kills an hour over 59 minutes here"
      beside "Modelled: 70", under 30 minutes "Measured so far: 29 an hour over 12 minutes (not counted yet)" (from the
      first minute on), On paper, Luck
  * **Routes** (1.197, FRV-703, trade/FarmRoutes.lua, with the Elites filter only): an elite that walks alone, as
    Un'Goro's devilsaurs with 3, 2 and 1 spawn points, has a row of its own instead of a place among the mobs of the areas
    it walks through (until 1.196 a devilsaur in an area of dinosaurs was killed there at the elites' full pace).
    * **Which elites** (`FM.FarmRoutes`): rank 1, in the level range, hostile, and in no area whose circle holds 8 or more
      points of elites, its own among them: where elites stand in numbers the area is farmed as before. It needs real
      spawn points (an NPC ID under 200000, Pace below). Its zone is the one with most of its points. Rank 2 and above
      never show
    * **Pace** (`FM.FarmRoutePace`): the elites' (Pace, below: yours after 30 minutes of elite kills, else 25), but at most
      what its points give back: points x 3600 / respawn. A respawn is taken as **10 minutes**, 6 kills an hour a point.
      Your own kills replace that: an elite's entry in the farm log's cells keeps the times of its last 10 kills there
      (`at`, Farm log below), the kills within 150 yards of one of its points count to that point, and with 5 gaps of 1
      to 30 minutes between them the middle one is the point's (`FM.FarmRouteRespawn`); of several points the shortest:
      where you came back the soonest tells the most about the respawn. A longer gap was a break, a shorter one two mobs.
      Two of its points within 150 yards of each other take turns, so they tell nothing
    * **Value:** a kill as any mob's, its skin too (Special leathers, below)
    * **Row tooltip:** "A route: 3 spawn points in the zone, shared by everyone on the realm. At most 18 kills an hour.",
      then a mob's, with the limit and whose respawn it is under Kills per hour. Conf. is Estimate while the limit is the
      assumed respawn's. The pass lists every route; By zone and Only what I measured (below) leave them out
  * **Zone** and **By zone** (1.192, FRV-701, `farmZone`, `farmByZone`, in the filter row right of Filters; they apply
    at once): Zone shows the rows of one zone. By zone puts the areas of a zone on one line, its best area's, with "6 of
    39" in Spots: 6 of its 39 spots come within 80% of the best. Sorted by the second-best spot (`FM.FarmZoneRows`,
    `FM.FarmZoneBefore`): where somebody else may be at the best one, a zone with a second good one is worth more.
    **Only what I measured** (1.195, FRV-702, `farmMeasured`, off by default, right of By zone) shows the rows with a pace
    of yours at their very place (`FM.FarmMeasured`): areas with 30 minutes of your kills, herb nodes and ore veins with
    your gathers an hour, your dungeon runs (1.197); no route, no dungeon's mob (it has no pace) and no mob's row without Questie (its pace is your level's)
  * Filters (1.86, FRV-298, `tableFilters.farm`): **Mob level** from / to, two boxes on one row (`farmMinLevel`,
    `farmMaxLevel`; 0 or an emptied box follows your level: 15 below it, at least 1, to 2 above it, shown grey; a box
    left without typing keeps following it), so a 60 sees the Blasted Lands' 46 to 53; a mob shows when any of its
    levels is in the range (`FM.FarmLevelRange`, `FM.FarmLevelFits`). **Elites** (`farmElites`, off by default): the
    open world's elites (Questie's rank 1) too, "elite" after their level; rank 2 (rare elite), 3 (boss) and 4 (rare)
    never (`FM.FarmRankListed`). An elite's pace is 25 kills an
    hour until the farm log holds 30 minutes of your elite kills, then yours (Pace, below). A change waits for
    the next pass (`FM.FarmWaits`, 1.175, FRV-673; until 1.174 it ran one); the footer names the range in use ("mobs 45-62 and elites") and both paces at your level
    (1.190, FRV-698), "(yours)" or "(default)" (1.98, FRV-27; the Farm tab's tooltip says when your own pace counts). **Dungeons**
    (`farmDungeons`, 1.93, FRV-303) and **Nodes** (`farmNodes`, 1.146, FRV-525, on by default), below. **Session**
    (`farmSession`, 1.180, FRV-599, 1 to 8 hours, 2 by default): how long you farm in one go, for the market depth
  * Luck (1.183, FRV-693): what falls too rarely to plan an hour on is not in Gold/h, Per kill or the order of the
    rows, but in the Luck column: the row's luck, a number of its own (`row.luck`: gold an hour on average; `row.luckKill` a
    kill; `row.luckParts`). One ring of 100g in 40 kills put its mob on top of the tab until 1.182. Luck is:
    * an item **your average** (below) saw fewer than 3 times (`POOL_SEEN_FROM`) over all the corpses it counts
    * a drop of **your own kills** of the mob (20 or more) that came once and is worth a quarter or more of everything
      its corpses gave you, coins and drops (`OWN_LUCK_SHARE`, `FM.FarmLuckyDrop`); one that came twice is ordinary. The
      farm log counts units, so "once" is one unit
    * a drop **Questie rates** that falls less than once an hour at the row's kills per hour (FRV-697, `RARE_AN_HOUR`,
      `FM.FarmRareDrop`); a dungeon row has no pace, there the pace of its rank tells (60, an elite 25, or yours)

    The tooltip's last section "Luck (rare drops, not in Gold/h)", only with a rare drop: what they add an hour on
    average (a dungeon row: a kill), then the five that add the most with "about 1 in N kills" and their price, then how
    many more there are; a rate that is your average's, not the mob's own, reads "about 1 in N kills (your average)" (since
    1.212, FRV-741; an area's when none of its mobs has a rate of its own for the item); a checkbox in the settings' Tooltips tab. The market's depth applies to both parts. An area's
    luck is its mobs' by their share of the points. A mob that gives nothing but rare drops is not listed. Skins and node rows have no luck
    (a node's rare item is rated over every zone instead)
  * Questie's rates without artifacts (1.183, FRV-697, `FM.FarmRateMedian`, `FM.FarmRateArtifact`): a rate of 1% or more
    that is over 5 times the median of the item's rates, for an item rated on 20 or more mobs, is one drop in a handful
    of kills Wowhead saw (a libram at 3.85% on Scarlet Medic, 0.06% on most others) and is left out of the mob's row;
    an item rated on fewer mobs (Vulture Gizzard, the quest items) keeps every rate
  * Other players' counts (1.195, FRV-699, trade/FarmPlayers.lua): with the optional AddOn **Forever Drop Tables Data**
    (folder `DropTables_Data`, github.com/valcheffnet/DropTables, data under CC BY-SA 4.0) installed and "Use Forever Drop
    Tables Data" on (Settings > Marketplace > Farm, `farmDropTables`, on by default, greyed without the AddOn). It is read
    in the game only (`DropTablesData.GetMob(npcID)` and, for the list of its mobs, `DropTablesData.mobs`, while
    `DropTablesData.format` is 1); nothing of it is in this
    repository, in the AddOn or in the saved data. Every field is checked: another layout, a missing field or an unknown
    mob leaves the row as it is without the AddOn. A change of the setting waits for the next pass ("settings changed").
    Most of its items are drops you never saw, and the client tells a vendor's price only for an item it has loaded: the
    pass asks for the others (`FM.FarmPlayersLoad`, 100 every tenth of a second) and goes on once they are answered, after
    8 seconds at most; one without an answer counts nothing until the next pass. The items of your dungeon runs are
    waited for the same way, all others are asked for once the rows show (Farm, above).
    The functions: `FM.FarmPlayersMob(npcID)` (a mob's corpse and skins), `FM.FarmPlayersKind(npcIDs)` (the skins of a
    leather's mobs together, 1.214) and `FM.FarmPlayersItem(key)` (the mobs that dropped an item with their chance, for
    Learn, 1.214, and the row tooltips of Items, 1.215): that one reads which mob dropped what once a session, in slices, when an item is first asked for, and
    draws the open tab again when it is done.
    **The order of the sources:**
    * **Corpse:** your own drops from 20 kills of the mob; else other players' from 20 looted corpses (`CORPSES_FROM`);
      else Questie's rates with your average loot. Only kills of solo players count (a group shares coins and drops). A
      kill = the share of the kills that left a lootable corpse x what a looted corpse held, coins and every drop. The
      counts leave quest items out, so those Questie rates are added at its rates (`FM.FarmQuestItem`, the client's item
      class); nothing of your average comes on top. Luck (above) is a drop seen on fewer than 3 corpses, or one that
      falls less than once an hour
    * **Skin:** your skins of the mob from 5; your skins of its kind once those are 50 (below); else other players' of
      the mob from 5 skins (`SKINS_FROM`; 10 until 1.213); else, for a mob known for a special leather (below), other
      players' skins of all the mobs known for it, counted together, from 10 (`KIND_SKINS_FROM`, 1.214, FRV-798); all for
      a skinner whose skill may skin it; else the skins of its level. No other mobs are counted together.
      Every item of them counts, also one seen once: on the 90 mobs with 80 or more shared skins 10 skins drawn at
      random were 27% off what all of them say on average, and 33% with the items seen under 3 times left out. 5 are
      enough: between the builds of 2026-12-16 and 2026-12-20 what a skin is worth moved by a typical 1.10 times where
      the earlier one had 5 to 9 skins and 1.05 times at 10 to 19, a corpse with 20 to 29 looted ones by 1.30 times
    The tooltip names them: "79 corpses of other players, quest items at Questie's rates", "17 skins of other players",
    "11 skins of other players on the 3 mobs known for Devilsaur Leather", and ends with "Drop chances from Forever Drop
    Tables, CC BY-SA 4.0"
  * Prices (1.183, FRV-694, `FM.FarmSellPrice`): a unit of a mob's, node's or vein's item counts at the lower of its
    listing price (one copper under the cheapest of others) and its usual price (`FM.UsualPrice`, the 7 days before
    today), after the cut, at least the vendor's price: a farm sells over days, not into one scan's spike. Without a
    usual price the listing price alone. Until 1.182 the usual price counted only with under 3 units of others listed.
    Only Farm does so. Where the usual price itself moved by a quarter or more since 7 days before the pass
    (`FM.FarmPartTrend`), a grey line under the item in the tooltip says so: "Fel Hide: rising (usual 2g 19s to 3g 69s in
    7 days)", or falling
  * Market depth (1.86, FRV-297, `FM.FarmDepthValue`): a row's AH goods count at the AH price only for a quarter of
    the item's buyers per day (`FM.Buyers`, as Picks and the flip rule read them), the rest of what one session
    brings (kills per hour x the hours of the filter Session, 2 by default, x the drop rate) at the vendor price, 0 without one; an item without a buyers figure
    keeps its full value. Drops, your average's items and skins alike. Gold/h and Per kill are after it; the tooltip
    says under a cut drop "the AH buys about 23 a day, 2 hours of farming bring 8", under Other loot how many of its
    items were cut (with its value on paper), and gives the row "On paper" (every unit at the AH price) when that
    differs. An area's items are cut as its mobs' are, each at your pace
  * Your average (1.86, FRV-299, `FM.FarmAverage`): while a row's drops are not your own (under 20 kills), it gets
    your average per corpse of the mobs you looted within 3 levels of it (10 corpses at least): coins (when you have
    not killed the mob 5 times) and "Other loot", every item at the pass's value, AH or vendor (grey and white items,
    gear) that those corpses gave 3 times or more (a rarer one is the row's luck, above), but none of the items
    Questie's drop table rates mob by mob, which the row counts from its own rates; until 1.85.10 the average held only coins and vendor-priced items, and only for a mob you had never killed 5 times.
    **The open world's corpses and the dungeons' apart** (1.183, FRV-693; until then together, so a dungeon's elites
    paid into every open-world row): an open-world row averages only corpses of the open world, a dungeon row only
    those of dungeons. A corpse is a dungeon's when the farm log's zone has the name of one of Questie's dungeons, or
    every spawn point Questie knows of the mob is in one (`FM.FarmDungeonCorpse`; Questie knows no spawn of many mobs in
    Forever's new dungeons, the zone tells those).
    **Only of mobs like the row's** (1.174, FRV-664; until then of every mob at that level, so a beast got the coins,
    greens and cloth of humanoids and the average Hyjal beast was shown at twice its worth): `FM.FarmLootKind` tells three
    kinds. **coins**: a coin was in any of your corpses of it, or, under 3 corpses, Questie rates a cloth (Linen to Runecloth) at 5% or more for it (65 of the maintainer's
    66 such mobs drop coins); **beast**: no coins, and skinned (your skins, a special leather it is known for, or one from Light
    to Rugged Leather that Questie names for it) or with a drop of Questie's table that only beasts have (`BEAST_ITEMS`:
    spiders by Ironweb Spider Silk, scorpids by Glowing Scorpid Blood, buzzards and rocs by Buzzard Wing, gorillas by
    Gorilla Fang, Un'Goro's silithids by Gorishi Scent Gland, bats by Evil Bat Eye) or on the list of the other hostile beasts
    Questie rates a drop for (`BEASTS` and, for those without a skin, `BEASTS_NO_SKIN`, by NPC ID: hippogryphs,
    wyverns, chimaeras, spiders and silithids without silk, ...); **none**: 3 corpses without a coin, no beast (elementals,
    lashers). A mob none of it tells about keeps the average of all until you have looted 3 (most drop coins: 250 of the
    maintainer's 299 such mobs with 3 corpses; some do not, as an elemental). A mob's corpses are those
    you looted, or your skins of it when they are more: a corpse without loot opens no loot window (Hyjal Stag: 5 looted,
    13 skinned); `FM.FarmKills` counts them too. Under 10 corpses of its kind a mob with coins takes the
    average of all mobs too, a beast or a mob without coins none at all: it is then worth its skin and rated drops.
    A beast's or a coinless mob's row has no average coins. The tooltip says whose average it is: "your average of
    beasts without coins at this level, n corpses"
  * Pace (1.190, FRV-698; until 1.189 one pace for every level: 95 an hour at 20 to 30 and 55 at 56 to 60 gave one
    number for both): the farm log's cells (below) summed over bands of 5 mob levels (1 to 5, ... 56 to 60; a cell's
    mob by its level in the log, elites in bands of their own; `FM.FarmBands`). A row takes the kills an hour of the
    band its middle level is in from 30 minutes there, else of the nearest band that has them, of two as near the
    higher (`FM.FarmBandPace`). While no band has 30 minutes (the cells began empty with 1.190) the pace of the looted
    corpses over every level counts as before (`FM.FarmPace`), and without 30 minutes of those the default, 60, an
    elite's 25. The row tooltip says which: "your pace for level 56 to 60", "..., the nearest with 30 minutes of your
    kills", "your pace over all levels; by level after 30 minutes of kills" or "default, until 30 minutes of your
    kills". All but the default count as yours for Conf.
    The cap of 12 kills an hour per spawn point (`FM.FarmSpawnCap`) takes the points in the area (until 1.191 those of the
    mob's zone), and only of an NPC ID under 200000 (`SIGHTINGS_FROM`): those of Forever's new mobs are places where Questie's players saw one
    (128 for a Hyjal mob, 3 for another), not spawn points
  * Conf. (1.86, FRV-299; "Sure" until 1.173; `FM.FarmConf`): whose numbers a row has (1.192, FRV-701; until 1.191 yours,
    rates or guess). **Yours** = drops and coins from 20+ of your kills of every mob worth killing there, a skin of your
    own skins of it or of its kind (the mobs known for one leather, 1.195; until 1.194 only from 5 of its own), and, for an
    area, your own pace in it (1.195, FRV-702; until 1.194 the pace of your level was enough, as it still is for a mob's
    row). **Players** (1.195, FRV-699) = other players' counts give the corpse or the skin of any of them
    (`FM.FarmWorth`, `FM.FarmWeaker`: the weakest source decides), at a pace of yours, there or of their level.
    **Estimate** = any of it is Questie's rates, your average of other mobs, the default pace or the skins of its
    level (1.190, FRV-695), or your own drops at a pace you have not measured in the area.
    The tooltip's Confidence line, for Players and Estimate, names every reason. An item without a buyers figure or cut
    by the market's depth no longer makes a row a guess: its own line in the tooltip says it
  * Row tooltip of a mob's row (a dungeon's, or without Questie): one line per part with its source (Coins, Other
    loot, each drop as "rate x value = per kill", the rest of the drops past 10 in one line, Skin, with each of a
    skin's items on a line of its own when it has several and a Scarce material marked "(Scarce)", 1.128, FRV-413:
    Legacy perks, Bountiful Harvest), Kills per hour and whose pace (Pace above), On paper and Luck (1.183, above). Until
    1.151 also the Per kill total, "per kill x kills = gold per hour" and a grey footnote
    of 3 lines on drop rates and prices: the Gold/h column's tooltip and the help's Farm text say it since 1.152
  * Hostile (1.85.10, FRV-296): Questie's own `friendly` flag is true for a mob hostile to both factions, so until
    1.85.7 the tab dropped every ordinary mob and showed only the beasts of ForeverArtisan's skinning log. A mob is
    hostile when QuestieDB's `friendlyToFaction` is empty (hostile to both) or names only the other faction
    (`H` for an Alliance character, `A` for a Horde one); `AH` and your own faction's NPCs are left out
  * Where (1.85.10, FRV-296): only spawn points outside dungeons (Questie's dungeon zones) are in an area. Dungeon mobs
    are left out, also ones you killed (unless Dungeons is checked, below), and so is a mob Questie knows no spawn of. The
    tab lists every area, every route and every dungeon of your runs (1.197), and the best 60 of the other rows with a rate
  * Special leathers (1.93, FRV-300, `KNOWN_SKINS`; FRV-761): the mobs known for one are Devilsaur Leather's Devilsaur,
    Ironhide Devilsaur and Tyrant Devilsaur (NPCs 6498, 6499, 6500: QuestieDB has no source for the leather) and, for
    Fel Leather, the mobs QuestieDB's `npcDrops` names for it (Hyjal Bear and Stag, ...).
    **Nothing is assumed** (the maintainer's rule of 2026-12-19, in every row since 1.198.4; until then one unit a skin,
    of Fel Leather 4.5% Fel Hide, and only a Route row left it out): the leather counts once it was counted, from 5 skins
    of the mob in ForeverArtisan's log or the farm log's own, from 50 of its kind (below), from 5 skins of other players
    or from 10 of theirs of its kind (`FM.FarmSkinSource`). Until then the mob has the skin of its level (below) and its tooltip names the leather
    with its price (`row.skinLeft`): "Its Devilsaur Leather (78s 11c each) is not counted until you have skinned 5 of
    them", in an area's tooltip one line per leather with its mobs. Such a mob is a candidate even without a drop rate.
    Without Questie nothing says which mobs those are: there a mob is known for a leather once a skin of it held it, in
    either log, and everything here holds for it too; a mob the farm log has no name for is left out, its skins are in
    ForeverArtisan's log under their name.
    **Skins of its kind** (1.174, FRV-664, `FM.FarmSkinPool`): once your skins of all the mobs known for one leather are
    50 (`POOL_SKINS_FROM`; per mob the longer of ForeverArtisan's log and the farm log, which book the same skins),
    every one of those mobs counts what they gave a skin, Rugged Leather, Hides and Scarce materials with it, until it
    has 100 skins of its own (`POOL_OWN_FROM`: a Fel Hide is one skin in 30 and worth about 20 Fel Leathers, so a few
    skins of one mob say little). On the maintainer's 94 skins of 9 mobs (2026-12-16) that is 0.54 Fel Leather, 0.49
    Rugged Leather, 0.03 Fel Hide and 0.10 Pristine Hide a skin. The tooltip says "your 94 skins of the 9 mobs known for
    Fel Leather"
  * Skin of its level (1.190, FRV-695, `FM.FarmLevelSkins`; until 1.189 a beast you never skinned had no skin, so its
    row was worth its drops alone): a beast (Your average, above) with under 5 skins of its own in either log
    (since 1.198.4, FRV-761, also one known for a special leather) counts what your skins of every other mob within 2
    levels of it (`LEVEL_SKINS`; a mob's level is the mean over its skins in ForeverArtisan's log, else the farm log's)
    gave a skin, for a skinner whose skill may skin it. The mobs known for a leather (`KNOWN_SKINS`) are not in that pool, and an item it gave fewer than 3 times
    (`POOL_SEEN_FROM`) is left out; under 20 skins (`LEVEL_SKINS_FROM`) there is none. ForeverArtisan's skins of such a
    beast count from the first 5 too, where they counted from the first until 1.189: on the maintainer's 27 mobs with 20+
    skins one to four skins of a mob's own were further off its value (typically x1.43 to x1.16 off, one in ten by
    x2.05 to x1.61) than its level's pool (x1.18 and x1.53). Without a pool they count from the first as before. A beast
    no knife works on gets none unless you skinned one: a spider, a vulture, crow or roc, a silithid, a crab, told by
    its ID (`BEASTS_NO_SKIN`) or by the silk, wing or gland only such a beast drops (`NO_SKIN_ITEMS`). The tooltip says
    "skins of its level, your 152 of the 19 mobs within 2 levels"; it is an estimate
  * Dungeons (1.93, FRV-303, the Farm filter **Dungeons**, off by default): the mobs whose every spawn point is in a
    dungeon (Questie's `ZoneDB.IsDungeonZone`; Alterac Valley, Warsong Gulch and Arathi Basin, which Questie's
    dungeon table holds too, are none), rank 0 or 1 whatever Elites says (rare, rare elite and boss never), in the
    level range, from Questie's rates (`FM.FarmDungeonMob`). For a character that skins also the beasts Questie rates
    under 5c a kill or not at all, for the skin of their level (1.215, FRV-838). Such a row has the dungeon as its zone (Questie's name),
    its value per kill (its drops at full value: no pace, so no market depth cut) and no rate: Gold/h and Kills/h are
    empty, the tooltip has one grey line in place of the Per hour part ("what you can kill alone and how a group
    shares the loot is yours to judge"). Sorted by Gold/h either way the rows without a rate stay
    below the rows with one, among themselves the most per kill first (`FM.FarmGphBefore` for the pass, the table's
    tie-break); the pass keeps the best 60 of each kind. A click sets a TomTom arrow to the dungeon's entrance where
    Questie knows it (`ZoneDB:GetDungeonLocation`), else prints the dungeon's name (and the entrance's place) in the
    chat
  * Your dungeon runs (1.197, FRV-704, trade/Farm.lua `RunRows`, with the Dungeons filter, above the rows of the mobs):
    what a dungeon brings you alone is a whole run's, not a kill's. One row per dungeon with 2 runs or more of the
    logged-in character in the run log (below), whatever the level range: Area the dungeon, Mobs "your 4 runs", Per kill the
    gold of the **median run** (coins and every item at the pass's value, AH after the cut or vendor, without the market's
    depth), Kills/h the runs an hour, 60 / (the median run's minutes + 1 to reset), **at most 5**: the game lets a
    character enter 5 instances an hour; Gold/h their product; Luck what the average run brought above the median one, an
    hour: one blue in ten runs; Conf. Yours. Of an even number of runs the two in the middle count half each. Tooltip: the
    median run's coins and best items, the 8 newest runs with their day, minutes and gold, "Runs per hour: 4.3  13
    minutes a run (the median) and one to reset, 5 entries an hour at most". A finished run is new data for the pass. The pass
    waits for the runs' items the client has not loaded yet, as for those of other players' counts (above): a vendor's price
    is nothing before. A click goes to the dungeon's entrance, as from its mobs' rows
  * Herb nodes (1.146, FRV-525, the Farm filter **Nodes**, on by default; FRV-301's rule stands: nothing on a guess, a
    row only from your own gathers): one row per herb node and zone that the gather log (below) holds 20 or more
    gathers of, from every character of the realm (`FM.FarmNodeListed`), named by the item most of its gathers gave
    (the herb, its icon in front) with "(n gathered)", the zone of the gathers' map, "skill n" in Level for the lowest
    Herbalism it was gathered at. A character sees it while its own Herbalism (the client's profession list, while it
    cannot be read ForeverArtisan's Herbalism data, `FM.GatherSkill`) is at least that skill; a character without Herbalism sees no
    node rows, and the mob rows are the same either way. Per kill is the value per node: each item's units per gather
    at what selling it brings, with the market's depth as the mob rows count it (a session's units = nodes per hour x
    2 x the units per gather); a herb seed at its Best (1.147, FRV-528: sold, planted in a Greenhouse someone placed or
    combined, as its item tooltip says, In game, but each price the lower one of FRV-694, above; planted or combined it
    takes no depth cut and its tooltip line says
    "(planted)" or "(combined)"); an item that fewer than 1 in 10 of the node's gathers gave, over every zone together
    (a seed, a Scarce material), counts at its rate over all gathers of that node in every zone, not at the zone's few
    (`FM.FarmNodeRates`). Kills/h is the nodes per hour from the gather log's own active time in that zone (every herb
    gathered there, the gaps of up to 5 minutes, `FM.FarmNodePace`), Gold/h = value per node x nodes per hour; a zone
    with no such gap yet leaves the row without a rate (empty Gold/h and Kills/h, sorted with the dungeon rows). Conf.:
    yours (your gathers and pace). Tooltip: the zone and place, one line per item "units a node x value = per node" (a Scarce material marked, a pooled one "(all zones)"),
    Bountiful Harvest's grey line naming your gathers, nodes per hour with the gathers and minutes behind the pace,
    On paper, and "From n of your gathers since <date>." (Per node, gold per hour and the longer footnote until 1.151,
    FRV-551). A click sets a TomTom arrow to the middle of where
    you gathered it (else the place in the chat). Lines the seed log marked a plant's result (`p`) are no world node and
    are skipped. A new line of the gather log is new data for the pass (`FM.EnsureFarm`, with Auto-refresh on); the footer adds your
    herbalism. No Questie needed: without it the node rows still show
  * Ore veins (1.161, FRV-538, the same Nodes checkbox): one row per kind of vein and zone with 20 or more **veins** in
    the gather log, from every character of the realm, by the herb nodes' rules with one vein in place of one gather. A
    vein takes several hits (2 to 4 on the maintainer's log, about 4 s apart) and the log has a line for each: the hits
    with one mark at one node within 5 minutes are one vein (`FM.VeinSums`, scan/GatherLog.lua), so 20 hits of seven
    veins make no row, and the value per vein is everything all its hits gave (ore, stone, gems, Scarce materials). Objects
    of one name (the client has three Copper Veins) are one kind, under the first one's ID. The row is named by the vein
    ("Tin Vein", its ore's icon in front) with "(n mined)" and "skill n" in Level, the Mining the vein asks for: both
    from `FM.VEINS` (trade/MiningData.lua: object ID -> skill, ore, name, kind), where the skill is the vein's lock in
    the client's data. A character sees the row while its own Mining (the client's profession list) reaches that skill,
    whatever the vein was mined at; a vein the table does not have is named by its main item and asks for the lowest
    skill it was mined at. An item that came in fewer than 1 in 10 veins of the kind, over every zone together (a gem),
    counts at its rate over all of them, with "(all zones)" in the tooltip. Kills/h is the veins per hour from the log's
    active time in that zone, every ore mined there: from the last hit before a vein (at most 5 minutes earlier, on the
    same character) to the vein's own last hit, so the time its hits take is in it. Tooltip: the zone and place with the
    skill it asks for, the hits per vein, one line per item "units a vein x value = per vein" and its share of the
    vein's value in percent, Bountiful Harvest's line naming your veins, veins per hour with the veins and minutes behind
    them, On paper, and "From n of your veins since <date>." The footer adds your mining; herb rows are the same with and
    without veins in the log
  * Farm log `R.farm.mobs[npcID] = { n, z, lv, el = true for an elite, l = corpses looted, k = kills by the kill event
    or experience, c = coins, s = skins, d = drops, sk = skin loot }`: corpses from the loot window sources (GUID -> NPC
    ID; the client keeps the combat log from AddOns), kills without loot from the kill event and from "X dies, you gain
    N experience". **The kill event** (1.190, FRV-696): `PARTY_KILL(attackerGUID, targetGUID)` counts a kill when the
    attacker is you or your pet, the target a creature and you stand outside dungeons and raids; until 1.189 a mob at
    level 60 that left no loot counted nowhere (no experience there). Either GUID can be secret, then it counts nothing.
    One kill counts once: the event sets `k` one above the mob's kills so far, so its loot only catches up, and the
    experience message (a name, no GUID) waits 2 seconds for an event of that name and counts only without one. Nothing
    booked before 1.190 is changed, and `FM.FarmKills` stays the highest of `l`, `k` and `s`.
    **Where and how fast** (1.190, FRV-696): each kill of the event goes to `R.farm.cells[uiMapID][cell][npcID] = { k =
    kills, t = seconds }`, the map you stand on in 50 x 50 cells (`FM.FarmCell`: row x 50 + column from the top left, 0 to
    2499), with the seconds since the event's kill before it (`R.farm.killLast`), none when that is over 5 minutes ago;
    `R.farm.cellNames[uiMapID][cell]` is the subzone's name last read there. An elite's entry also keeps `at`, the times
    of its last 10 kills in that cell (1.197, FRV-703), from which a route's respawn is read. No cell from a place the client does not
    tell or keeps secret; at most one entry per cell and mob. Farm's pace by level reads them (above). `PARTY_KILL` is
    not yet verified in game. The pace over every level: `R.farm.active`
    (seconds of farming: the gaps of up to 5 minutes between kills), `kills` and `last`; since 1.86 (FRV-298) an
    elite's kill (QuestieDB's rank 1, read when its corpse is looted) counts apart in `eliteKills`, `eliteActive` and
    `eliteLast`, so it no longer changes the ordinary pace: the time since the last kill of either kind goes to the
    clock of the kind killed now, so an elite's fight is never ordinary farming time; a kill inside a dungeon or raid
    (`IsInInstance`: group play, where most mobs are elites) books its loot but counts in neither pace, the Farm tab
    lists the open world only (the kills before 1.86 stay where they were counted). A skin (1.85.10, FRV-295) is
    the loot window that follows your own Skinning cast within 2 seconds, as ForeverArtisan tells one (the first window
    after the cast ends it; with coins or several corpses it is the loot of kills); a corpse opened again without it (loot left in it, the window shown once
    more) adds nothing. Until 1.85.7 every later loot window of a known corpse counted as a skin with its items (54%
    of the skins were such); the one-time repair of 1.85.10 (`R.farm.skinRepair` = 1) clears every mob's skins (`s`,
    `sk`) and keeps kills, coins and drops, and a chat line says how many went. ForeverArtisan's log keeps the real
    ones.
  * Run log (1.197, FRV-704, scan/RunLog.lua, `R.runs`, format in Data format): the dungeon runs you make alone, per
    character. A run starts when you come into a dungeon (`PLAYER_ENTERING_WORLD`; instance type "party" of
    `GetInstanceInfo`, so no raid and no battleground) without a group, and ends when you leave it: its seconds from door
    to door, the coins and items looted inside. The loot is what the farm log books, each corpse and skin once, and what
    it leaves out: chests and herbs once, an ore vein with every hit.
    * A death does not end it: out as a ghost and in again is the same run, the way back in its time. A spirit healer ends
      it at the moment you left the dungeon (known 2 seconds after the loading screen or the resurrection)
    * Somebody in your group at any moment of the stay makes it no run; so does a stay under 3 minutes
    * A `/reload` inside goes on with it. Logging out inside drops it, and the stay you log in to is none: it is not from
      the door
    * The newest 20 runs per dungeon count; a dungeon with several wings (the Scarlet Monastery, Dire Maul) is one to the
      client, so their runs are one list
    Nothing is saved before the first run. It calls nothing that moves gold or items and does not reset instances. Not yet
    verified in game
  * Gather log (1.146, FRV-524, scan/GatherLog.lua, `R.gather`, format in Data format): every herb pick and ore vein
    hit of the player's own. A gather is your own cast of a gather spell (`UNIT_SPELLCAST_SUCCEEDED` on a frame of its
    own for "player"; a secret spell ID is skipped): Herbalism's "Herb Gathering" (1235236 and its four
    ranks 2366, 2368, 3570, 11993; until 1.222 only the first rank, so no pick past skill 75 was booked, FRV-917) or
    Mining's "Mining" (1235230, 2575, 2576, 3564, 10248), or a spell with the client's name of any of them. Its loot comes within 3
    seconds: from the loot window (`LOOT_READY`; each slot's units per source from `GetLootSourceInfo`; the GameObject
    source with the most units gives the node, its GUID's object ID, and the mark, the last 6 characters of its spawn
    part), else, when auto loot skipped the window, from the rise of the bag counts at the next `BAG_UPDATE_DELAYED`
    (node "i" and the main item: the item of the most units). One cast books one line; a cast without loot and loot
    without a cast book nothing; a loot window of corpses ends the cast without a line (that is the farm log's loot).
    The farm log and the item cost pool are not touched: a gathered unit costs nothing. Each hit of an ore vein is a
    line of its own; the hits of one vein share its mark (`FM.GatherVeins`, FRV-531; `FM.VeinSums`, the sums below with
    one vein as one gather, FRV-538). Read by `FM.GatherSums` (per
    node and map, per node over every map, per map with its active time: the gaps of up to 5 minutes between one
    character's gathers of the skill line, to the map of the gather that closes the gap; a line without a GUID takes
    the object node whose lines most often had its main item). Your own skill (`FM.GatherSkill`) is the client's
    profession list's; ForeverArtisan's Herbalism or Mining data answers only while that list cannot be read, so a
    profession you dropped counts as 0 (1.161, FRV-542). Seen in game for ore veins (the maintainer's log of
    2026-12-13: 89 hits, every one with its object's ID and mark); a herb node is not yet verified in game
  * Seed log (1.147, FRV-526, scan/SeedLog.lua, `R.seeds` and `R.seedPlants`, format in Data format): what your own
    herb seed plants and Seed Hybridizer combines gave, read by the seed's worth (In game, What this seed is worth) and
    Farm's herb node rows. A **plant** is your cast of one of the four seeds' plant spells or their item use spells
    (1282389, 1282398 Commonplace; 1282731, 1282736 Uncommon; 1282732, 1282737 Unusual; 1282734, 1282738 Scarce, from
    the client's spell tables; a second within 2 seconds is the same plant), kept open with its map and place. Its
    result is the first of these 7 to 16 minutes later on the same map within 30 yards (the map's size from
    `C_Map.GetMapWorldSize`; without one 1% of the map): a Herbalism gather of yours (the gather log books it as ever
    and marks its line `p`: no world node, so Farm's node rows skip it), or loot from one of the 27 herbs as a creature
    (the grown herb's other form, once per corpse). Two open plants in reach: the nearest takes it, the newest of a
    tie; a plant with no result after 16 minutes is booked as one that gave nothing (checked at login, entering the
    world and every minute). A **combine** is your cast of "Hybridize Seeds" (1282617 Commonplace, 1282618 Uncommon,
    1282619 Unusual): the counts of the four seeds and Ruined Herb Seeds in your bags when the cast starts against
    the next bag update within 3 seconds that shows something came out: the change, plus the two seeds that went in.
    A cast whose bags show no change is never booked, so one that gave back exactly its two seeds is missed. Which
    spell IDs the live client reports, the grown herb's two forms and the 30 yards are not yet verified in game
* Battle.net feed (scan/Feed.lua): `services/forever-market-feed` writes the load-on-demand AddOn
  `ForeverFreeMarket_DataFeed` (`ForeverMarketFeedData`: per snapshot a string of `itemKey|deep record` lines, the newest
  fingerprints, since 1.55 (FRV-201) its gear variants `last.gear` in the format of a deep scan's, items seen with two
  bonus lists = suffix variants). At login the records newer than `r.feedT` are
  appended, except those whose interval (time - gap) starts before the latest in-game deep scan; the newest snapshot
  becomes `r.last` (`source = "api"`, own auctions tagged `@` with the own pool, `gear` when the feed's is a table of
  strings, else none); each snapshot gets a scans log entry
  with source `api` (Backfill of "Past 3 days" skips them: their items only have records when something
  changed). Feed records only exist when something happened or the market changed, else a full record every 4
  hours (never `=`: the record it refers to may be skipped). Records never land before an item's newest record, so an
  import cut short by a /reload is safe to repeat; deep scans wait while an import runs (`FM.feedImporting`).
  Only the realm bucket the feed was matched to imports (`bucket`), `ForeverMarketDB.feedImported[bucket]` tells
  the feed what the game already has.
* **The settings page** (`/ffm options`, the gear in the window's title bar; 1.85, FRV-255: tabs; one long column of options
  before). Every tab has the same header: the title with the version, the
  one-line description, and at the top right **Defaults** (below) and **Settings scope** (1.75, FRV-254, see Filters). Under it Blizzard's top tabs (`PanelTopTabButtonTemplate`, the
  macro window's); the tab used last comes back for the session, also through the gear and `/ffm options`. On each tab
  the options sit in groups, each a thin bordered box with a gold header (1.91, FRV-331: the gap from the line under
  the tabs to the first header is the gap from a header to its box, on every tab), short labels and the explanation in the
  tooltip; an option that depends on another is indented under it and greyed while it is off; a part that is off
  greys its controls on every tab. Percentages and hours are sliders with a value box (Blizzard's
  `MinimalSliderWithSteppersTemplate`, the Settings window's own; drag, the arrows or type into the box, Enter or a
  click elsewhere applies, Esc keeps the saved value; a drag plans the picks once, when it rests), money is gold,
  silver and copper boxes; every control shows its value from the first look on (1.75, FRV-251: boxes filled at load
  and again a frame after the page or a tab shows). A tab taller than the page scrolls (each its own
  `ScrollFrameTemplate`). The tabs and their groups, with the saved keys (unchanged by FRV-255 and by FRV-587, which
  in 1.173 ordered the tabs General, Marketplace, Picks, Sniper, Watchlist, Tabs, Tooltips, About, named the groups
  after where a thing happens and put the number inputs most players never change into an *Advanced* group at the end):
  * **General**: *Marketplace and sniper* (*Parts* until 1.163) "Enable marketplace", "Enable sniper" (`marketEnabled`, `sniperEnabled`; see below), "Open marketplace" and "Open
    sniper", each with its key as bound now ("key: U", "no key"), and where the keys are changed;
    *At the Auction House* (*Scanning* until 1.172) "Deep scan when the AH opens" (`autoDeepScan`) and under it "Repeat every 15 min while it stays open"
    (`rescanWhileOpen`, greyed while the first is off, its choice kept; FRV-251: the scan repeats only with both on),
    "Undercut scan when the AH opens" (`undercutOnOpen`, on), "Check the plan's flips at the AH" (`flipCheck`, on; 1.188,
    FRV-729: off, `FM.FlipCheckTick` asks for nothing), "Show the FFM: buttons on the Auction House window"
    (`ahButtons`, on), "Open the marketplace when the AH opens" (`openWithAH`, off) and under it "Close it with the AH"
    (`closeWithAH`, off; those but the flips' 1.173, FRV-596), "Open the Auction House on" (`ahOpensOn`, 1.219, FRV-809:
    Blizzard's Buy, Buying, Selling, Cancelling; a tab off in Settings > Tabs is greyed there and the AH then opens on
    Blizzard's Buy, all of it greyed while Auctionator's tabs are used), "Right-click an item while the AH is open"
    (`ahRightClick`, 1.248, FRV-1239: Puts it into Selling, the default, or Puts it into Blizzard's Sell; greyed the same
    way, and with Selling off the item goes into Blizzard's Sell whatever is chosen); *Auto-refresh triggers* (on Picks until 1.198, FRV-765)
    "Auto-refresh", the title bar's checkbox once more, and its ten triggers (the table under Auto-refresh, Picks);
    *Keybinds* the clicks on the marketplace's rows (`clicks`,
    1.182, FRV-710, see The clicks on a row); *Windows* "Marketplace
    window priority" (`windowMarket`), "Sniper window priority" (`windowSniper`), each with "Scale [100] %" beside it
    (`scaleMarket`, `scaleSniper`, 70 to 130), the note "Same priority: the
    window you clicked last is on top." and "Reset window positions" (1.180, FRV-597, see Window scale and places);
    *Display* "Date format" (`dateFormat`, 1.180, FRV-600, see Dates); *Chat* "Chat lines for automatic scans" (`chatSummary`, on) and "Chat line at
    login with the keys" (`chatLogin`, on, 1.173, FRV-595) and "Chat line after each computing" (`timingChat`, off, 1.205.2,
    FRV-637: what `/ffm perf on` sets); *Shared market data* "Share market data" (1.237, FRV-1171; no setting but the
    account's `shareAnswer`, see Shared channel; Defaults leave it alone); *Integrations* (*Other AddOns* until 1.198) "Feed Auctionator from Forever Free Market"
    (`feedAuctionator`; with Chat one group *Integration and display* until 1.172; "Show Forever Free Market's lines on
    item tooltips", `tooltip`, there until 1.150)
  * **Marketplace**: *Table* "Hide outlier rows (Craft, Flip)" (`tableNoOutliers`; "Tooltips only while Shift is held",
    `tableShiftTips`, here until 1.150; "Ctrl+Alt+click an item: find it in the Items tab", `databaseClick`, until 1.197: now an
    Inventory action of General > Keybinds), ""Selling tab length" (`tableSellLength`, Automatic, 2, 8 or 24 hours, 1.180, FRV-599, see Sell tab), "Starting bid on the Selling tab" (`tableSellBid`, off, 1.219, FRV-810, see Sell tab), "Check price before selling at a loss" (`tableSellCheck`, on, 1.247, FRV-1232, see Sell tab), "Show cost and profit in the profession window" (`recipeLine`, on, 1.221, FRV-499, see The profession window's lines), "Action key at the AH" (`ahKey`, "SPACE", "NONE" = off, 1.222, FRV-505, see The action key); *Rows* (1.155, FRV-559; one "Min. profit per item (Craft, Flip)", `tableMinProfit`, until 1.154) 'Min. Craft profit
    when "Profitable" is checked' and "Min. Flip profit", each "[x] [10] % of what one item costs"
    (`tableMinCraftPctOn`, `tableMinCraftPct` / `tableMinFlip...`, 0 to 999), "[ ] [g] [s] [c] per item"
    (`...AmountOn`, `...Amount`) and "When both are checked:" Min. higher value / Min. lower value / Min. sum of values
    (`...Logic`: `higher`, `lower`, `sum`); an input greyed while its box is unchecked, the dropdown while not both
    are (`FM.SettingPairLive`); under the Settings scope, no input of the plan; see Outliers and the minimum below; *Farm* (1.195,
    FRV-699) "Use Forever Drop Tables Data" (`farmDropTables`, default on, for every character; greyed without the AddOn; see Farm, Other
    players' counts); *Characters* (1.93, FRV-11, never greyed: the item tooltip uses it
    too) "Count my other characters" (`stockOtherChars`, default on, under the Settings scope; see Characters; since 1.99,
    FRV-12, also their professions, see Your other characters' professions); *Advanced* (*Materials* until 1.172; never greyed: the item tooltips use them too)
    "Material price: average of the last [8] hours" (`tableMatRefHours`, 0 to 24) and "Buy a material you could craft:
    up to [2] % dearer per second saved" (`tableTimePct`, 0 to 20)
  * **Tabs** (1.89, FRV-330): one group per group of the market table's tab strip, each with "All <group> tabs" and a
    checkbox per tab (`tableTabs`; see Tabs, Settings > Tabs, at the top of this guide); under them *Tab buttons*
    "Tab size" and "Font size" (`tableTabSize`, `tableTabFont`, 1.91, FRV-332; see Settings > Tabs > Tab buttons)
  * **Tooltips** (1.151, FRV-546): *Row tooltips* "Enable row tooltips" (`rowTips`), under it "Extended Materials tooltip"
    (`rowTipMaterialNotes`), "Extended Result tooltip" (`rowTipResultMore`), "Click hints" (`rowTipHints`) and "Show full tooltip
    while holding Shift" (`rowTipShiftFull`, 1.152, FRV-553); one group per group of the tab strip with a checkbox per section of each tab's row tooltip (`rowTipSections`); *Other tooltips*
    "Show Forever Free Market's lines on item tooltips" (`tooltip`), under it "Show disenchant value" (`disenchantTooltip`,
    off, 1.256, FRV-550), and "Tooltips only while Shift is held"
    (`tableShiftTips`, on by default since 1.224), moved here with their keys and tips; see Settings > Tooltips
  * **Picks**: *Budget* "Allow a budget over your gold (up to 999%)" (`tablePicksOverGold`) and, under "When % and
    amount are both checked in the Picks row:", "Invest" (`tableInvestLogic`) and "Profit" (`tableProfitLogic`);
    *Plan size* "Let the plan choose the number of picks" (`tablePicksDynamic`); *Completed and hidden picks* (1.167)
    "Hide completed plans automatically" (`tablePicksHideDone`, on, FRV-626) and "Hide plan for"
    (`tablePicksHideMinutes`, 2 hours, FRV-627), neither an input of the plan; *Advanced* (in *Plan size* until 1.172)
    "A pick sells at most [25] % of the item's sales in 24 hours (C/24h)" (`tableCircPct`, 1 to 100) and "First pick of
    an item you never sold: [2] % of its C/24h" (`tableFirstPct`, 1 to 10). The group *Thresholds* (1.107, FRV-389) is
    gone since 1.173 (FRV-587): its four boxes are in the Picks Filters dialog (see Exclude already listed items)
  * **Sniper**: *Budget* (1.180, FRV-597) the line "The budget is set in the sniper window." with **Open sniper**;
    *Purchases* "Enable offer sound" and "Enable purchase sound" (1.155, FRV-560; one "Sounds for an offer
    and a purchase", `snipeSound`, until 1.154), each with Sound, Sound channel and "Time between sounds for the same
    item" indented under it (see the sniper's Settings), "Flash the taskbar icon on an offer" (`snipeOfferFlash`, off,
    1.180, FRV-599), then "Confirm every purchase with a second wheel step"
    (`snipeConfirmClick`) and "Chat lines for purchases and plan changes" (`snipeChat`, on, 1.173, FRV-595); *Sniper
    window* "Reopen it with the Auction House" (`snipeReopen`, on, 1.173, FRV-596); *Max units* (1.141, FRV-506) "Every sniped item needs max units" (`snipeRequireUnits`), "After
    adding an item without a plan to the sniper" (`snipeNoPlan`) and its footnote; *Price thresholds* (1.155,
    FRV-558; see the sniper's Price thresholds)
  * **Watchlist** (a tab of its own: FRV-145, FRV-147 and FRV-151 came after FRV-255 was written): *Notifications*
    "Chat line when a watch is met" (`watchChat`, on), "Text on the screen" (`watchText`, on), "Sound" (`watchSound`,
    on) with the list of every sound of the game A-Z (`watchSoundKit`, default `ALARM_CLOCK_WARNING_2`, the game
    clock's alarm; picking one plays it, resting the mouse on one plays it after a moment, the play button right of
    it plays the one chosen; greyed while Sound is off), "Flash the taskbar icon" (`watchFlash`, off), "Quiet time per
    watch [60] minutes" (`watchQuietMin`, 0 to 999, every watch) and **Test** (1.82, FRV-147: a sample notification
    with the settings as they are, at once); *New watches* "Min. units" (`watchMinUnits`, 1 to 999, default 1) and
    "Changes by [10] %" (`watchChangePct`, 1 to 999); *Live checks* "Check watched items while the sniper window is
    open" (`watchLiveCheck`, on, FRV-151: needs the marketplace and the sniper on). Greyed while the marketplace is
    off, account-wide, no input of the plan. The section's own Defaults button of 1.81 is gone: the header's Defaults
    covers the page
  * **Defaults** (1.178, FRV-601, `ui/SettingsDefaults.lua`; until 1.177 a click reset every tab at once and turned both
    parts on): a question on the page, which waits under it: "This tab (Picks): 2 settings differ from the defaults"
    (chosen; greyed on About, which has none) or "All tabs: ..."; the box "Also what is set in the windows", off each
    time: the Picks row (picks, Invest, Profit, the formula; Auto-refresh is the Picks tab's own since 1.184), every tab's filters (`FM.CHAR_FILTERS`,
    Buy's "Only what is left to buy", Items' and Upgrades' Level range, Upgrades' Spec) and the sniper window's budget (its %, the
    automatic refresh, the manual amount); "3 of these are shared by all characters." when any is the account's; Reset
    (greyed with nothing to reset) and Cancel. A hidden tab, a tooltip section and a filter count one each
    * Enable marketplace, Enable sniper, the Settings scope, saved data and the windows' places are never touched. With
      "Allow a budget over your gold" back off, Invest's % goes back within 100
    * The chat line ("Free Market settings: the Picks tab back to the defaults, 2 settings changed. [Undo]") undoes that
      reset with a click on [Undo] (`addon:ForeverFreeMarket:undo:<id>`), once, until the next `/reload`: every value it
      changed goes back where it was, the account's or the character's own, also after a switch of the scope
    * The game's own Defaults ("All Settings", the page's `OnDefault`) resets every tab the same way, nothing of the
      windows, without this question, with the same Undo
  * **About**: "Author: Matej Kadlec (Jim Morioriarty)" (1.91, FRV-331), the version, the realm, the items tracked and
    the last deep scan; **Open help**, the help page (1.121, FRV-449, above), and next to it **Start the tour** ("Stop the
    tour" while it runs; 1.127, FRV-161, Guided tour above); the commands of `/ffm help`
    (`FM.HELP_LINES`, core/SlashCommands.lua: one list for both, built from the help source
    `core/Guide.lua` since 1.120, FRV-448); where to report a bug or an idea (the repository's
    GitHub issues, the link in a box to copy it from)
* **Enable marketplace / Enable sniper** (1.75, FRV-253; `/ffm on`, `/ffm off` for both, `/ffm market <on|off>`,
  `/ffm sniper <on|off>`; account-wide, both on, no `/reload` needed): the marketplace off, the market table does not
  open (`U`, `/ffm`, `/ffm upgrades` say "The marketplace is disabled: /ffm options"; the AH's "FFM: table" is hidden), its window
  closes and nothing of it runs (no plan in the background, no Upgrades scoring, no Profit tab); its options on the
  page are greyed. The sniper off, its window does not open (`Y`, `/ffm snipe` say so; the AH's "FFM: snipe" is hidden) and closes, it
  puts nothing on the mouse wheel at the AH, the market table's Shift+click and row menu say the sniper is off instead
  of sniping, and its options are greyed. The deep scans, the feed import, the logs (posts, sales, purchases), the item
  tooltips and Auctionator's prices go on, and the sniper's items and budgets are kept, so a part turned on again works
  at once with current data. The login line names a part that is off.
* Outliers (settings, Marketplace tab, on by default, `tableNoOutliers`) hides rows whose PPG is beyond 3x the
  interquartile range of the tab (on Flip its AH flips and its Vendor flips each against their own kind, 1.89.1), and vendor items listed at over 10x the vendor price. Min. Craft
  profit and Min. Flip profit (1.155, FRV-559, Settings > Marketplace > Rows; until 1.154 one amount for both, "Min.
  profit per item (Craft, Flip)", `tableMinProfit`, retired without migration: "Market table: ..." until 1.41, "Craft,
  Vendor and Flip tabs: minimum profit per item" until 1.84, "(Craft, Vendor, Flip)" until 1.88) hide the rows of
  their tab that earn less per item: `FM.TableMinProfit` (ui/table/Rows.lua) makes the pair a rule (`FM.SettingRule`,
  core/Defaults.lua: the % of what one item costs and / or the amount, with both the higher, the lower or their sum,
  `FM.PicksMinUnit`) against what one item costs (a craft's cost over what one craft makes, `FM.CraftYield`; a flip's
  over its units) and the profit per item (on Flip the expected profit per unit bought, a Vendor flip's too); default
  10%, the amount unchecked; neither box checked: no minimum. On Craft it counts only while its filter Profitable
  is checked (1.80, FRV-291), which also hides a craft under 1c and one without a known profit, and unchecked lists
  every craft; on Flip always (every flip the tab finds already earns its own floor: an AH flip's promised profit at
  least `FLIP.MIN_PROFIT`, 1s, a Vendor flip `VENDOR_MIN_PROFIT`, 10c per unit). The drop names in the empty table's
  text are "Min. Craft profit (Settings)" and "Min. Flip profit (Settings)"; the footers of Craft (while Profitable
  is checked) and Flip name the minimum ("min. profit per item 10%"), so do Craft's and Flip's tab tooltips and Is
  profitable's tooltip; a change starts both lists at their first row and plans nothing. Picks has its own
  minimum since 1.42, Profit in its budget row (FRV-126; from 1.17 to 1.41 the plan left such picks out). Below it the Picks' share of an
  item's C/24h one pick may plan (1.19, `tableCircPct`), the first batch of a commodity without your sales (1.31,
  FRV-71, `tableFirstPct`; see Picks, Room on the AH), the buy or craft rate (1.33, FRV-69, `tableTimePct`: "Buy a
  material you could craft: up to [N] % dearer per second saved", 0 to 20, default 2, 0 = always
  the cheaper route; see Picks, buy or craft) and the materials' reference window (1.50, FRV-196,
  `tableMatRefHours`: "Material price: average of the last [N] hours", 0 to 24, default 8, 0 = the latest scan alone;
  see Material prices); the shares and the hours are sliders with a value box since 1.85 (FRV-255). The Picks tab's
  checkbox "Allow a budget over your gold (up to 999%)" (1.35, FRV-95, `tablePicksOverGold`, off; "Allow picks budget
  over current gold (...)" until 1.84) is the budget row's: see Picks; off brings a % over 100
  back to 100. Under it "Let the plan choose the number of picks" (1.76, FRV-268, `tablePicksDynamic`, per character, on by default; see
  Picks, How many picks). Two dropdowns (1.42, FRV-126, Blizzard's `WowStyle1DropdownTemplate`)
  under "When % and amount are both checked in the Picks row:" ("% + manual invest logic" / "% + manual profit
  logic" until 1.84): "Invest" (`tableInvestLogic`, default "The smaller budget") and "Profit" (`tableProfitLogic`,
  default "One is enough"), how the budget row's % and amount combine with both boxes checked (see Picks); each
  choice's meaning is in its tooltip. The next plan uses what you change here (Auto-refresh, under Picks). Between "Plan
  size" and the rest the group **Auto-refresh triggers** (1.184, FRV-721): "Auto-refresh" again and its ten triggers.
* **Window priority** (1.60, FRV-219, `ui/Layers.lua`): on the General tab's Windows group, "Marketplace window
  priority" (`windowMarket`) and "Sniper window priority" (`windowSniper`), each a dropdown of three choices, with the
  small grey note "Same priority: the window you clicked last is on top." under them. A choice applies at
  once, without a `/reload`.
  * **Standard** (the default for both): the window behaves like the game's own windows. It sits in their layer (the
    MEDIUM strata, the Auction House frame's) and is toplevel, so the window you click comes to the front: a click
    on the Auction House puts the Marketplace or the Sniper window behind it, a click on them brings them back.
  * **Above the game's windows** (what the Marketplace window did until 1.59): the HIGH strata, always above the game's windows,
    whatever you click.
  * **Above all windows** (what the Sniper window did until 1.59): the DIALOG strata, above everything a window can be
    above; menus (FULLSCREEN_DIALOG) and tooltips (TOOLTIP) still show above it. Only a window with the same setting
    can be above it.
  * Between the Marketplace and the Sniper window the one you clicked last is on top, unless the other one is
    "Above all windows" and it is not. A window clicked under the other one's layer borrows that layer for as long as
    it is the one clicked last (a Standard Sniper clicked comes above a Marketplace above the game's windows); a click on
    another window of the game (the Auction House, your bags' window: a toplevel frame) sends it back to its own
    layer, behind that window. A click on the world, an action bar, a menu or a tooltip changes nothing.
  * The Marketplace's other windows (the item history, the sticky row tooltips, the filters dialogs, the upgrade buy
    window) follow the Marketplace window's setting and stay above it: after every click on the Marketplace they are
    raised again in the order you last used them. A click on the Sniper or on another window brings that window in
    front of them too, and closing a window (also the Marketplace, whose sticky windows stay open) leaves them
    behind whatever you clicked after the Marketplace.
  * How: every mouse click is seen through `GLOBAL_MOUSE_DOWN` and `GetMouseFoci()`; the window it landed on is found
    by walking up its parents (`FM.LayerRegister`, `FM.LayerClicked`, `FM.LayersApply`). Until 1.59 the layers were
    fixed: the Marketplace HIGH, the Sniper and the Marketplace's other windows DIALOG, so the Sniper was always on
    top, the Marketplace always second, and a click on the Auction House never brought it in front of them.
* **Window scale and places** (1.180, FRV-597, `ui/Layers.lua`): "Scale [100] %" beside each window priority, 70 to
  130, applied at once. The marketplace's also holds for its own windows (the Filters dialogs, the sticky tooltips, the
  item history, the help page, the price watch and the other dialogs), the sniper window has its own.
  * A window keeps its place when its scale changes: the saved places are in the screen's units (`UIParent`'s), so one
    saved at 100% is the same place at 130%, and those saved before 1.180 are as they were. Over 100% a scale goes only
    as far as the window (with the tabs that hang under the marketplace) still fits the screen, never under 100% for
    that, and follows a change of the resolution or of the game's UI scale.
  * **Reset window positions** forgets the seven saved places (`FM.WINDOW_PLACES`: `tablePos`, `snipePos`,
    `tableFiltersPos`, `tableStickyPos`, `priceGraphPos`, `helpPos`, `watchDialogPos`) and puts every window, an open
    one at once, where a new install opens it: the sniper window beside the Auction House again. Scales, priorities
    and all else stay; the page's Defaults resets the scales and never the places.
* **Dates** (1.180, FRV-600, `FM.FormatDate` in core/Core.lua): "Date format" on General > Display says how every date of
  numbers in the windows, the item history, the Profit tab, the tooltips and the logs' lines is written:
  * **Automatic** (the default): the game's order, as its own `FormatShortDate` decides it: day first (18/11/2026) where
    the client's `LOCALE_enGB` is set, else month first (11/18/2026).
  * **MM/DD/YYYY** (11/18/2026), **DD.MM.YYYY** (18.11.2026) or **YYYY-MM-DD** (2026-11-18). A place without room for the
    year leaves it out (11/18, 18.11., 11-18). Names of months ("November 2026") and times stay as they are. This guide
    writes the dates it quotes month first.
* The first three are number inputs since 1.32 (FRV-86; dropdowns before), the rate one since it came (1.33): minimum profit "[X]g [Y]s [Z]c" like the AH's
  price inputs (default 0g 0s 1c, silver and copper 0 to 99, gold up to 999), the two shares "[N]%" (1 to 100, default
  25; the first batch 1 to 10, default 2, the bounds of its dropdown), the rate "[N]% more per second ..." (0 to 20,
  default 2). Whole numbers only; Enter or a click elsewhere applies (out of range is clamped, nothing typed keeps the
  saved value) and plans the picks again as the dropdowns did, Esc shows the saved value again. The ranges are
  `FM.SETTING_RANGE` in core/Defaults.lua; at load a saved dropdown step stays, the old "Any" (no value saved) becomes
  the default 1c, a broken value its default.
* Click a row at the open AH to buy only what you would buy there: it opens the [Buy tab](#buy-tab-1148-frv-97-tradebuylua-uibuy-scansearchqueuelua)
  (since 1.181, FRV-503; `OpenOnBuy`, ui/table/Actions.lua); away from the AH the chat says that the click opens it there
  * A pick of the plan shown opens the Plan list with its own group in it, the group's first row with something to buy
    selected; every other row (Craft, Learn, Flip, Items and its lists, Upgrades, Auctions, a pick out of the plan's
    scope) the Selection list with the row's shopping list (below). A flip brings its units and the price it buys up to,
    an Upgrades or gear row one piece of its own "of the ..." variant
  * Until 1.180 the click searched at the AH: in Auctionator's Shopping tab when it was loaded, else in Blizzard's Buy
    list, switching the AH's page for it. With the Buying tab hidden it does so again, in Blizzard's list since 1.186
    (FRV-738) and, with "Use Auctionator tabs on the auction house" on, in Auctionator's Shopping tab since 1.217
    (FRV-807; Blizzard's list when Auctionator refuses the names): `FM.SearchAtAH`, ui/AHButton.lua
  * The list is `FM.ShoppingList` in trade/picks/Candidates.lua (1.27, FRV-79): a craft (Craft, Learn, a favorite whose best use
    is a craft) its AH materials, an intermediate the table crafts replaced by its materials (two levels deep), never
    vendor materials and never the item itself, the pattern first when the cheapest way to learn the recipe is the
    AH; a pick exactly the AH purchases of its plan (`pick.shopping`: the pattern it buys on the AH, `pick.buys`, a
    tool it buys there); Flip, vendor resells and items without a craft the item itself. With nothing to buy on the
    AH a chat line says so. A pick opened this way is accepted (1.167, FRV-626). Before 1.27 it searched the item and
    its recipe's top-level materials

  Shift+click: snipe what it buys at the AH, added to what each item already snipes, with the AH open or not (since
  1.182, FRV-709; until then only at the AH), else link to chat; Shift+right-click: the same with Bought now from 0; see
  Sniper). On a pick since 1.167 (FRV-626) Add plan to
  sniper, with the AH open or not: what is still to buy of every AH purchase of its plan, and the pick is accepted, also
  when it has nothing to snipe (the chat says so; with the sniper disabled the click does nothing but say that); on a
  completed pick it hides it. Linking is Link item to chat in the menu there.
  Right-click: the menu above, with Snipe on every row Shift+click snipes from (also away from the AH). Ctrl+Alt+click:
  the row's tooltip as a sticky window (below; Alt+click until 1.181). Ctrl+click: the row's recipe in its profession
  window (below). Alt+click a pick: Freeze this plan / Unfreeze this plan. Middle click: the item's price history.
* **The clicks on a row** (1.182, FRV-709, FRV-710, designed in FRV-636; `core/Clicks.lua`, `OnRowClick` in
  ui/table/Actions.lua): each thing a click does is an action of the registry `FM.CLICK_ACTIONS` with its default click,
  and Settings > General > *Keybinds* changes it:

  | Action | Rows | Default |
  | --- | --- | --- |
  | Add plan to sniper (on a completed pick: hide it) | Picks | Shift+LMB |
  | Snipe item | Craft, Flip, Learn, Level up, Items and its lists | Shift+LMB |
  | Snipe again from 0 | those and Picks | Shift+RMB |
  | Freeze or unfreeze plan | Picks | Alt+LMB |
  | Make tooltip sticky | every row | Ctrl+Alt+LMB |
  | Make full tooltip sticky | every row | Ctrl+Alt+Shift+LMB |
  | Open price watch | every row with an item | not bound |
  | Show price history | every row with an item | MMB |
  | Open recipe | Craft, Flip, Learn, Level up, Items and its lists | Ctrl+LMB |
  | Open pick's recipe (away from the AH) | Picks | LMB |
  | Add pick to craft queue | Picks | Ctrl+LMB |
  | Buy listing (at the AH) | Upgrades and the Gear views | Shift+LMB |
  | Try on | Upgrades and the Gear views | Ctrl+LMB |

  * A click on a row does the first of these that applies: (1) a plain right-click opens the row's menu, always; (2)
    while a chat input is open, the game's chat link click (`IsModifiedClick("CHATLINK")`, Shift+click unless changed)
    links the item and does nothing else; (3) the action of the row's tab with that click; (4) the action of every row
    with it; (5) the chat link click links the item; (6) a plain click does the row's main action (the Buy tab, a
    selected row on Sell, TomTom on Farm). An action with nothing to do on the row is passed over (Buy listing away from
    the AH, a row with nothing to snipe, a pick without a craft); one that says why it cannot (sold per auction, a recipe
    not learned) has done its work. Any other click does nothing, only a right-click with a modifier nobody has opens the menu
  * Its modifiers are those held when the mouse button goes down (1.225.15, FRV-949), also when Shift, Ctrl or Alt is let
    go before the button; with none held then, those held when it comes up. The same on a pick's Amount and status icon
  * A click is written short, in the settings, every tooltip's hint, the help page and the tour alike (1.199, FRV-764;
    "Click", "Right-click", "Middle click", "Button 4" until 1.198): LMB, RMB and MMB, the left, right and middle mouse
    button, MB4 and more the extra ones, the modifiers before it ("Ctrl+Alt+Shift+LMB"; `FM.ClickBindingText`). The
    settings' button is as wide as the longest of them (116 px in the game's font)
  * A binding is the mouse button (any, also the extra ones) with Shift, Ctrl and Alt exactly as held. Two actions of the
    same rows never have the same click: the one set last takes it and the other is not bound. An action of one tab and
    one of every row may share a click: on that tab its own goes first. The plain right-click is refused. Two actions can
    both be without a click
  * Saved is what differs from the defaults, for all characters: `clicks[action id]` = `"ALT-CTRL-BUTTON1"` (the
    modifiers in that order) or `"NONE"`; a saved value that is no binding, or one refused, reads as the default
  * **Settings**: under *Marketplace actions* a button per action with its click. Click it ("Click now..."), then click it
    again with the click you want; Esc (not in combat, where it opens the game's menu), a click elsewhere, another
    button or leaving the page keeps the old one; a right-click on a button that does not wait leaves the action without
    a click. A line under the buttons says what was refused and why, or which action lost its click; the next change
    clears it. A button's tooltip says what the action does and which action shares its click. Greyed while the
    marketplace is off; Defaults puts all back
  * The tooltips' hints, the help page's Clicks and the tour name the clicks in use: a hint of an action without a click
    is left out, also one whose click does something else on that tab. Not yet verified in game
* **The clicks on an item anywhere** (1.198, FRV-711 to FRV-713, designed in FRV-636; `ui/ItemClicks.lua`; Ctrl+Alt+click
  opened the item on Items until 1.197): the *Inventory actions* of Settings > General > *Keybinds*:

  | Action | Does | Default |
  | --- | --- | --- |
  | Open item in Forever Free Market | Items with that item found ([Items tab](#items-tab-184-frv-77-tradedatabaselua-uidatabaselua-database-until-188)) | Ctrl+LMB |
  | Add item to sniper | its craft materials or the item itself, below | not bound |
  | Show price history | the history window, also with the marketplace off | MMB |
  | Open price watch | the price watch dialog | not bound |

  * They share no click among themselves, but may have one of the Marketplace actions: those are for the marketplace's rows,
    these for every other item. A plain click and a plain right-click are refused (they pick the item up and use it). Saved
    like the others in `clicks`
  * **Left and right clicks** are seen where the game handles a modified item click, after its own handling:
    `HandleModifiedItemClick` (hooked): bags, bank and account bank, chat links (`SetItemRef`), the character window's slots,
    loot, the profession window's product, bag AddOns whose buttons use it (Bagnon); the AH's browse list
    (`AuctionHouseFrame.BrowseResultsFrame:OnBrowseResultSelected`, hooked) and the item at the top of a Buy page (its
    `ItemDisplay`'s and its icon's `OnClick`, hooked); the profession window's reagents (their buttons link only on Shift, so
    each gets an `OnMouseUp` hook once, from a hook on `ProfessionsFrame.CraftingPage.SchematicForm:Init`)
  * **The middle and extra buttons**, which the game's item buttons do not take, are seen by `GLOBAL_MOUSE_DOWN` and
    `GLOBAL_MOUSE_UP`, listened to only while an Inventory action has such a button: the item is the one `GameTooltip` shows
    for the frame under the mouse (its owner, a part of it, or the frame it is a part of; never the world), at the press
    and with the mouse still there at the release. A frame without an item tooltip does nothing. A secret or missing answer
    is no item. `/ffm status` says what became of the last one: "Last item click: MMB (the mouse button),
    ContainerFrame1Item3, Linen Cloth: Show price history", or why nothing ran
  * While you type in the chat, the game's chat link click (`CHATLINK`, Shift+click) only links. One action per click and
    item, also when a bag AddOn's button and the game's both report it
  * **"Also apply for gear items"** (`clickFindGear`, on): matters while Open item has the game's Dressing Room click
    (`DRESSUP`, Ctrl+click) and the item can be tried on (`C_Item.IsDressableItemByID`). On: the item opens, and the Dressing
    Room this click opened closes again (not in combat; one open before stays, showing the item; with the marketplace off
    or Items hidden nothing opens, so the Dressing Room stays). Off: only the Dressing Room
  * **Add item to sniper** (FRV-712): with "Add craft materials to sniper instead" (`clickSnipeMaterials`, on) an item with a
    recipe (its Craft or Learn row's, `FM.TableCraftUse`) opens **Snipe materials...**; with "Only switch to materials if
    craftable" (`clickSnipeCraftable`, on) only when this character knows the recipe and has every crafting station it needs,
    or the skill to place a bought one (`FM.ClickCraftable`; a station whose skill is not known yet counts, whether one is for
    sale does not). Every other item opens in the sniper window's add row with the cursor in the price, one sniped already
    for editing: no price and no number is chosen for you, nothing is added before you confirm it. An item sold per auction
    and the sniper switched off only say so in the chat. With no numbers in this session yet the dialog asks for them
  * **Keys** (FRV-713): Options > Keybindings > Jim's Forever AddOns has "Item under the mouse: open in Forever Free Market",
    "... add to sniper", "... show price history", "... open price watch", without a default key. They take the item of the
    marketplace's row under the mouse, else the tooltip's as above, else say "No item under the mouse." in the chat. The gear
    option is no matter there: a key opens no Dressing Room
  * An orange text right of a button says what else its click does on an item, read from the game's own clicks
    (`GetModifiedClick`) and the loaded AddOns: link to chat, AH search, split a stack; Dressing Room (not on Open item, which
    has its option); the game's item details; on Alt+Click Auctionator (posts a bag item at the AH) and Bagnon (flashes the
    same items). A bag AddOn that acts on a click without checking the other modifiers acts on yours too, and ForeverFreeMarket
    cannot stop another AddOn's click: ForeverForge Bags destroys an item on Alt+click (not installed where this was
    written), so try a click with Alt on an item you can spare
  * An install that had "Ctrl+Alt+click an item: find it in the Items tab" off has Open item without a click, set once
    (`db.itemClick` = 1, `FM.MigrateItemClick`)
  * Not yet verified in game: which frames the middle click works on, the Dressing Room, a mouse button bound in Options >
    Keybindings while the mouse is over a window
* **A craft pick's clicks** (1.172, FRV-647): with the AH closed a click opens its recipe in the profession window (what
  Ctrl+click did until 1.171, next entry), with the AH open it searches as on every row. **Ctrl+click** adds it to
  Forever Craft Queue (`ui/CraftQueue.lua`, its `ForeverCraftQueueAPI`; an optional AddOn: without it the click only says
  "Forever Craft Queue is not installed, get it on CurseForge", or "is not enabled in the AddOns list", "is too old, update it", and since 1.178,
  FRV-651, neither the tooltip's hint nor the menu's entry is there); so does **Add plan to queue** in its row menu:
  * The crafts the plan has left of it (`FM.PickRunsLeft`: 3 of 10 made, 7); a recipe queued already gets that count,
    never more on top. "[FFM] Added to the craft queue: Tough Scorpid Breastplate x4 (plan 4)", "Craft queue updated: ...
    x4 (was x2, plan 4)", "Already in the craft queue: ..."
  * First the materials its steps craft (bars, cured leather, thread): the units the plan crafts of each
    (`pick.mats[key].craft`) less what you crafted of it since, shared among the picks in their order; where a number you
    set made the plan of the crafts left only, what those take beyond your stock. Their rows go before the pick's
  * Before those a pick of the plan that still makes a material of it (1.187, FRV-722, Linked picks), with its own count;
    one that cannot be queued (the Salt Shaker's) is named in a chat line of its own
  * The count is always the whole sum over the picks queued, so two picks that need one leather do not overwrite each
    other ("plan 7, 110 for other picks")
  * Nothing, with one line why: a completed pick, a flip or Stock pick, another character's pick, a recipe not learned
    (a Learn pick works once it is), one made with an item (the Salt Shaker; as a material it is named and left out)
  * No profession window opens for it: the row is made of the recipe's data here, so several clicks in a row work
* **The profession window's lines** (1.221, FRV-499; as Auctionator's since 1.233, FRV-939; `trade/RecipeLine.lua`,
  `ui/RecipeLine.lua`): for the recipe selected in your own profession window (not a linked, a guild's or an NPC's), under
  its reagents: "To Craft: 1g 12s" and "Profit: 40s", the numbers of the recipe's row on the Craft tab as this character
  makes it (the Learn tab's for one not learned yet), its tooltip on hover, with List at. A loss is red with a minus.
  Nothing for a recipe without reagents
  * A recipe without a row (just learned, an enchant, the marketplace not opened yet) has the numbers its row would have
    (1.254, FRV-1258): worked out for that recipe alone, as the Craft tab prices it (as many crafts as the budget pays
    for, at most 5; materials you can craft yourself, a vendor's; the sell price held to the item's last days). No
    computing starts for it. It is kept until the prices, your recipes, the settings or the budget change. Not as the item
    tooltip prices a craft (one craft, the newest listings): the number would change when the row comes
  * A material without a price is named, "To Craft: no price for Strange Dust"; with several, "no price for 2 materials"
    and each on hover, with how to get its price. Without any prices a grey line says "Scan the AH once for prices"
  * Profit only for what the AH takes: an enchant (it makes no item), a soulbound and a quest item have To Craft alone. An
    item nobody lists and no sale is known of: "Profit: never seen on the AH". While the client has not told whether an
    item can be sold the line is left out, and comes by itself
  * They stand where Auctionator writes its two, in its font and with its coins, and Auctionator's are hidden: only their
    text (`Total` of `AuctionatorCraftingInfoProfessionsFrame`), so its Search button, its files and its settings stay as
    they are, and other lines its options add to that text go with it. Without Auctionator, or with its lines switched off
    there, ours stand at the same place. Until 1.233 the two AddOns showed two profits
  * The page is only read and hooked, nothing is written onto Blizzard's frames
  * "Show cost and profit in the profession window" (Settings > Marketplace, on) switches them off, "Enable marketplace" too: Auctionator's lines are back then
* Ctrl+click on a craft row of the other tabs (1.44, FRV-132, `ui/OpenRecipe.lua`; not the Salt Shaker's, which says why), until 1.171 also on Picks: a craft pick ("Craft and sell", "Craft and wait"), a
  Craft row, a favorite or ignored item whose best use is a craft, or a Learn row of a recipe you already know opens
  that recipe's profession window (`C_TradeSkillUI.OpenTradeSkill` with the profession's base skill line, the call
  ForeverCraftQueue opens professions with, verified in game on 2026-11-24; the ticket asked for a secure action
  button over the row, which would have made the table's own frames protected in combat) and selects the recipe,
  scrolled into view (Blizzard's `RecipeList:SelectRecipe`). A pick also puts its crafts into the count box
  (Deviate Scale Belt, "make 2": 2), so Create (Create All) crafts the plan; Blizzard clamps the box to what your
  bags allow and the chat says so ("count 1, the materials in your bags make 1 of the plan's 2"; no materials for one
  craft, `GetCraftableCount` 0: not set; a box Blizzard greys out for a requirement or a cooldown, a fire, an anvil,
  gets the count too, which Blizzard keeps when it enables the box, and the chat says Create waits). Behind Camelot's
  overview page the recipe is selected on the crafting page and the chat says that its side tab shows it. With that
  profession's window open already only the recipe is selected. A search text or a
  filter of the window that hides the recipe is cleared once (`SearchBoxTemplate_ClearText`,
  `Professions.SetDefaultFilters(true)`: the skill line stays) and the rebuilt list searched again; a recipe still
  not in the list is shown in the form all the same. The window is looked at every 0.25 s for 10 s after the click
  (then a chat line). In combat nothing happens but a chat line; rows without a craft you know say why ("not a
  craft", "a Stock pick: nothing to craft", "you don't know this recipe yet"). The skill lines: Leatherworking 165,
  Cooking 185, First Aid 129, Tailoring 197, Blacksmithing 164, Alchemy 171, Engineering 202, Mining 186 (1.150,
  FRV-537: whether it opens a window that lists the smelts is not verified in game; if not, the chat line after 10 s
  says so), or the one the open
  window reports for the profession (`GetBaseProfessionInfo`), or, for a profession not listed here such as Enchanting,
  the one saved with a recipe read from its window (`windowCrafts`; 1.171, FRV-641, also after a `/reload`). A craft pick keeps its crafts as `pick.runs`
  (trade/picks/). Verified in game on 2026-11-24 (FRV-132's test: opening from every window closed and from another
  profession, the selection, the count, a box greyed out away from a fire, a cleared search, combat, the reasons of a
  Vendor row and a Stock pick; then the window's side tabs, and a reopen from the micro button after a side tab click,
  work without a blocked popup); not seen in game: a recipe the list never shows, the chat line behind the overview
  page, a box greyed out by a cooldown, the 10 s timeout, "you don't know this recipe yet", and a reopen from the micro
  button straight after Ctrl+click (inferred from the side tab result)
* Row tooltips are about 340 px wide in every tab (1.49, FRV-195, the maintainer's "max-width": in 1.48 a pick's
  tooltip ran across half the screen): every line of a row's tooltip wraps (the "label: value" lines, the drops of a
  Farm row, the click hints; the item's name, the headings and since 1.94 the material lines stay one line), and the tooltip's
  minimum width is `FM.ROW_TIP_WIDTH`, so they wrap at it (`FM.RowTipWidth`: `SetMinimumWidth`, set back to 0 when the
  tooltip hides, a hook on its `OnHide`, so the bags' and Blizzard's tooltips keep their own width). A sticky window
  (Alt+click) has the same width. The material lines of 1.94 (FRV-68) keep their columns instead of wrapping: the
  tooltip grows to the widest of them, a sticky window too (up to 720 px). A pick's plan cell that would make its line
  wider than 720 px goes on in lines of its own that start at the plan column (1.98, FRV-343; a sticky window cut it
  with "..." before). Not yet verified in game
* One layout for a craft's row tooltip (1.94, FRV-68, ui/RowTips.lua): a craft hovered on Craft, Learn or the Items tab's
  Watchlist, Favorites and Ignored lists (its list of every item keeps its own tooltip) and the same craft as a pick on Picks show the same sections in this order, with the same names
  and numbers: the recipe line (with the specialization, reputation and skill-up lines; since 1.151, FRV-547, only
  when the recipe's name differs from the item's or it makes more than one, then since 1.164, FRV-622, who can craft or learn it), **Learn it** (a recipe still to learn: Craft lists every way, a pick the way its plan takes), on Picks
  **What to do** (1.253, FRV-1213) and the plan (**One listing**: Make once some are crafted, You hold, Deposit "77s 49c  for 8h", a 2h pick's "for 2h",
  Profit per item for a wait, Worst case per item, Stops there; Gold needed and Expected profit until 1.150, FRV-547;
  **Why wait** for a wait), **Materials per craft** (Craft: "priced for N crafts", as many as the budget pays for, at most 5, FRV-1143; Picks: **Materials for N crafts**, its own table since 1.253, FRV-1211, both under Picks above),
  **Result per craft** (Cost, After the 5% AH cut, Profit, on Picks each with the plan's total, the value times its
  crafts: "Cost:  66s 15c  (4g 63s total)", 1.151, FRV-547; then PPG, PPD, Craft time (on Picks "1m 14s  (8m 35s total)"),
  Max <main material>, Min. price), **Sell** (List at and how it was worked out, a wait's target; Last 3 days,
  with its scans until 1.150, "what a unit counted at" behind it in a risen market, 1.209, FRV-783), **Market** (On AH with yours, C/8h, C/24h, C/24h over 3 days, Buyers, Your sales); then Picks'
  Room on the AH and Confidence ("75% at 1g 10s 95c for 8h", what lowers it the most while it is under 50%, and why a 2h listing is
  one; 1.259, FRV-1022: until 1.257 Market had "Sells" and Confidence the notes that lowered the old one), Craft's picks status.
  - Each material line has its columns, each starting at one position on every line: the item with its icon ("8x
    Cured Thick Hide"), the price of one unit (right-aligned) and where it comes from ("AH", "vendor", "last seen"; a
    material you can craft: its AH price and "(craft price 14s 77c)", the cheaper green). On Picks since 1.253 (ui/MaterialTips.lua
    draws both): the item, "17/20", the price of one unit and what to do ("craft 3, enough for 8"); the source and what the plan
    uses ("your 14 (bags and bank)", "from the mailbox 90", "from Bankalt 20", what an earlier pick takes: "your 30 (bank; of your
    150, pick #1 uses 120)") are its grey note. A material that is crafted lists its own
    materials under it, indented and counted for all its units ("6x Salt" for 2 that need 3 each); the reasons are grey
    lines under a line. The columns are measured in the tooltip's font and padded with a transparent texture
    (`Media/Spacer.tga`)
  - A pick's tooltip no longer has Profit per item (Result per craft has the profit; a wait keeps the line, at its
    target price), Listed by others and Yours listed (On AH has both) or its own Last 3 days (Sell's, with the scans,
    as on Craft). A vendor resell pick and a Stock pick share Sell and Market with the Vendor flips; Flip's rows use
    the same Sell and Market (an AH flip's Buyers stay in its Why), flip picks keep their own lines. Not yet verified
    in game
* The bottom of a row tooltip is one line in light blue, "Hold Shift to show details" (1.250, FRV-948), on every tab, Buying,
  Selling and Cancelling too. While Shift is held the click hints stand in its place, at once and without moving the pointer,
  also with "Show full tooltip while holding Shift" off (Settings > Tooltips; with "Click hints" off the line is gone, and
  Shift shows the hints only with that checkbox on). A sticky window has neither
* The click hints of a row tooltip (1.28, FRV-81; until 1.249 shown without Shift, on Buying, Selling and Cancelling only with
  it since 1.224, FRV-938), one per line in light blue, the click in its short form since 1.199 (FRV-764: "LMB: search at the AH",
  "Shift+LMB: link to chat", "RMB for more options"; below as they read until 1.198): "Click: search at the
  AH" (1.33, FRV-47; "Click: create shopping list" from 1.28 to 1.32), "Shift+click: link to chat" (where the row has something to snipe, until 1.181 only at the AH, "Shift+click: snipe ... (adds to what it already snipes)", naming the units it sends, on a craft "snipe its materials" (1.248, FRV-1233); on a pick, since 1.167 also away from the AH and "Shift+click: hide it" on a completed one, how many AH purchases it sends, "Shift+click: add plan to sniper (3 AH purchases)", "(2 AH purchases still to buy)" for a pick that bought some since the plan (1.151, FRV-547; until 1.150 with every purchase's units), for one the sniper has in part what the click adds, "add plan to sniper (adds 5 Rune Thread)" (1.158, FRV-608), for one it has in full "already sniped for this plan, adds nothing", for one that bought all "nothing left to buy at the AH for this pick, adds nothing" (FRV-185), for a row whose AH purchases are all sold per auction a grey "Shift+click: cannot snipe, sold per auction" (1.51, FRV-192), and
  "Shift+right-click: snipe it with Bought now from 0", 1.43, FRV-128), "Ctrl+click: open in Leatherworking" (1.44,
  FRV-132: the profession's name, only on rows where Ctrl+click works, `FM.CraftHint`; on a craft pick, since 1.172, FRV-647, "Click: open in the
  profession window" away from the AH and "Ctrl+click: add 3 Cured Heavy Hide and 10 Barbaric Bracers to the craft queue", every craft the click adds since 1.253 (FRV-1213; "add the plan's 7 ..." until then), `FM.QueueHint`, only with Forever Craft Queue loaded),
  "Alt+Click: freeze this plan" on a pick (1.182, FRV-709), "Ctrl+Alt+Click: make this tooltip sticky"
  ("Ctrl+Alt+Shift+Click: make the full tooltip sticky" while Shift is held, 1.152,
  FRV-553, `FM.RowStickyHint` in core/Guide.lua), "Middle click: price history" (1.182), "Right-click for more options" (the first line "Click: buy it on the Buy tab" since 1.181, FRV-503; until 1.28 one line "Click: search at the AH
  (Auctionator)   Shift-click: link" and "Right-click: " with the menu's entries). Farm: "Click: TomTom arrow to the
  area" (of several spots "to the nearest of its spots"), "Shift+click: link the best drop to chat", the sticky line; the column headers say "Shift+click" too. Since 1.182 each
  names the click of Settings > General > Keybinds.
* Sticky row tooltips (1.28, FRV-80, ui/StickyTooltip.lua): Ctrl+Alt+click (Alt+click until 1.181) a row on any tab and its tooltip becomes a
  window of its own with the same lines (the builders of the hover tooltip write into either, `RowTooltipLines`
  in ui/table/Tooltips.lua), without the click hints; opaque (`FM.OpaqueBack`, 1.167, FRV-628: Blizzard's `TooltipBackdropTemplate` lets 24% through), "as of HH:MM" at the
  top left, refresh and X at the top right. One window per item (an area on Farm): the same click on an item that has one
  brings it to the front; as many windows as you like. They are movable; a new one opens where the last one was
  left (`tableStickyPos`, its top left corner; right of the screen's middle the first time), moved down and right
  while another open window sits there. Long content scrolls (Blizzard's `ScrollFrameTemplate`, from 520 px).
  Closing the marketplace leaves them, Esc closes them all at once (`UISpecialFrames`, which closes the table
  too). Their content follows the table's refreshes (`FM.StickyRefresh` from `FM.RefreshTable`): every pass updates
  them (a Farm window the farm pass) and an edit of a pick; with "Auto-refresh" off a pass is Refresh, the
  table's or a window's. A window's refresh button is the table's (`FM.TableRefresh`), so all of them update. A row no longer in its
  tab after a refresh (no longer a pick, or filtered out: the tab's filters, not the name search; ignored, or no longer ignored on Ignored) keeps its last
  content with an orange note at the top. Clicking a window does nothing but raise it.
  * **All** (1.152, FRV-553): a checkbox left of the refresh button, off when a window opens, shows the window's full
    tooltip (`FM.StickyContent(tabId, id, full)`, `RowLines(tab, row, full)`: every section, both Extended parts, as
    `FM.RowTipView(tab, true)`) and keeps it through the refreshes; per window, not saved. Ctrl+Alt+Shift+click on a row
    opens its window with All on (`FM.StickyOpen(id, tabId, label, lines, full)`), or turns All on in the item's open
    window; Ctrl+Alt+click alone never turns it off
* **Settings > Tooltips** (1.151, FRV-546; `FM.ROW_TIP_TABS` in ui/RowTips.lua, the settings page's Tooltips tab):
  what each tab's row tooltip shows. *Row tooltips*: "Enable row tooltips" (`rowTips`, on; off: no row tooltip on
  hover on any tab, Ctrl+Alt+click still opens a sticky window, the checkboxes below greyed with their choice kept), under
  it "Extended Materials" (`rowTipMaterialNotes`, on; off drops the grey notes under the material lines (and all but the nearest of a pick's vendors, FRV-650) but keeps the
  red ones and those that say why the dearer way was taken: too few listed, "crafted: too few on the AH for a batch",
  no units left to craft it, recipe not learned, a cooldown, no price), "Extended Result" (`rowTipResultMore`, off:
  Result per craft shows Cost, After the 5% AH cut, Profit and PPD (1.231, FRV-1144), with the estimates' note; on adds
  PPG, Craft time, Max <main material>, Min. price and Break-even today), "Click hints" (`rowTipHints`, on: the line "Hold Shift to show
  details" and, while Shift is held, the clicks; off: neither, FRV-948) and, not under the
  master, "Show full tooltip while holding Shift" (`rowTipShiftFull`, on, account-wide; 1.152, FRV-553): while Shift is
  held over a row its tooltip is the full one (`FM.RowTipView(tab, true)`: every section, both Extended parts and the
  hints, also with "Click hints" off), also with "Enable row tooltips" off or every section of the tab off; with the checkbox off
  Shift swaps only the line for the click hints (FRV-948); a `MODIFIER_STATE_CHANGED` handler of
  ui/table/Tooltips.lua draws the hovered row's tooltip again once on a press or release of Shift (not while a box of
  the table has the keyboard, `FM.TableTipWanted`; on Upgrades always, for the worn item beside it). The checkbox is
  clickable only while a switch leaves something out of some tab's tooltip (`FM.RowTipShortened()`: "Enable row
  tooltips", a section, Extended Materials, Extended Result or Click hints off). Then one group
  per group of the tab strip, in its color: per tab its name and a checkbox per section of its tooltip in the
  tooltip's order, 41 in all, each with a tooltip of what it holds (`rowTipSections`, account-wide like the other
  tooltip settings, saved as `[tab][section] = true/false` only where it differs from the default; Defaults clears
  it). Unticked by default: Market on Picks, Craft and Items, Room on the AH on Picks, Backtest on Flip. A section
  that is off writes no line: its heading, its lines and the blank line before it go (the builders write into
  `FM.RowTipWriter`, `FM.TipSection(tt, id)` before each heading; a pick's headings carry their section as the third
  field of `pick.reasons`). The lines outside a section (the name, the recipe under it, a note under the name, You
  have, Also on) stay while one section of the tab is on; with every section of a tab off its rows show no tooltip
  (no name, no hints). A sticky window follows the same switches, one that would be empty shows every section. Buy
  and Upgrades have no sections and follow only the master; Profit has no rows. The Watchlist, Favorites and Ignored
  lists show a row as the tab of its best use does (an item in no tab: Items'), which mobs drop it by Items' Item (1.215,
  FRV-800), the Watchlist's Price watch by its
  own checkbox. `FM.RowTipView(tab, full)` reads every switch in one place (`full`: everything on). "Show Forever
  Free Market's lines on item tooltips" (`tooltip`) and "Tooltips only while Shift is held" (`tableShiftTips`) moved
  here from General and Marketplace (*Other tooltips*), their keys and tips unchanged. Not yet verified in game

* No "~" in game texts (1.15.3): it doesn't render well in the game's font; estimates are marked with a grey "*"
  (material prices from short or stored ladders); the Farm tab's estimates show in its Conf. column (1.86, FRV-299).

### What a pass computes (1.169, FRV-564 to FRV-566: trade/calc/, core/Timing.lua)

One pass (started by `FM.RequestPass` alone, Auto-refresh under Picks) makes the rows of Craft, Flip, Learn and "Past 3 days" and the plan of Picks in 14 steps,
cut into slices of a few milliseconds a frame (below): 1 the recipes, vendors and materials' prices, 2 the craft rows, 3 the price caps and this
scan's history, 4 the history of scans no pass saw, 5 the past averages, 6 and 7 the sold rates, 8 Learn, 9 your other
characters' recipes, 10 the vendor resells, 11 the flips, 12 the rows of your set picks, 13 the deposits, 14 the plan.

* **A plan on the rows shown** (FRV-565): a changed input of Picks with its trigger ticked ("inputs", 1.184), and since
  1.210 (FRV-767) a new plan after your mail, bags, a purchase or a craft, needs a plan,
  not new rows: it keeps them and runs steps 12 to 14 only, 0.2 s instead of 4 s on the maintainer's data (60 frames a
  second), the same rows and the same plan as a whole pass at that moment. It is a plan like any other (`pickAt`, the plan log, the sniper follows it, Keep edits and frozen picks stay).
  * It does so while `FM.RowsStand` says the rows are what a pass would make again: they are of a pass without an error,
    and their signature (`FM.RowsSignature`, taken at that pass's start, kept as `trade.rowsOf`) is unchanged. Else
    everything is computed.
  * The rows' time (`step`, `FM.RowsStep`, 1.210; until 1.209 rows older than 10 minutes were made anew): they count sales,
    buyers, prices and averages over the scans of the last 8, 12, 24 and 72 hours and over whole days, by the scans'
    times. So the minutes that pass change nothing until a scan leaves one of those windows or a day begins, with a data
    import an hour a few minutes of each hour.
  * The signature, by name: the realm's saved data (`realm`), its newest snapshot (`last`, `t`), the character (`char`),
    the recipes and vendors (`sources`), and the counters of what changes behind them: the market's records and all other
    saved data (`data`, `FM.RowsVersion`), your posts and auction lists (`listings`), what a post turned out to be
    (`posts`), your sale mails (`sales`), what the rows asked of your stock with the units it was then (`held`, 1.210,
    `FM.AskHeld`: only the turn-ins of a reputation route; your other units are no part of the rows, and no row reads a
    pattern or a crafting station you carry, the plan does), known recipes (`recipes`), vendors and trainers
    opened (`visits`), reputation (`reputation`), item data the client had not loaded when a row asked for it (`items`);
    and the settings those steps read, by value (`FM.ROW_SETTINGS`): `stockOtherChars`,
    `tableMatRefHours`, `tableTimePct`, `tableCircPct`, `tableFirstPct`. **A step before the plan that reads one more
    setting needs its name there**: a test reads what they ask for and fails while one is missing.
  * Item data (`items`, 1.248.3, FRV-1216, core/ItemAnswers.lua): the client has forgotten an item's data seconds after it
    told them, so an answer is read when it comes and kept, "nothing there" too, and the same question is asked once a
    session. The counter rises only when an answer told something the rows lacked: an item really not loaded still makes
    the next plan compute them. Until 1.248.2 a row asked again in every pass, for about 5,600 items on the maintainer's
    data; their answers counted as news each time, and so no plan ever kept its rows in the game. The vendor price and
    the stack size are saved (`facts`), so a later session asks for them only when the client has a new build
  * Reputation (`reputation`, 1.248.3): it counts a changed standing and a changed value of a faction a route asked for,
    not every `UPDATE_FACTION`, which also comes with nothing changed. The numbers are read a second after the event;
    until then no rows stand, whatever they were made of
  * After your mail, bags, a purchase or a craft `listings`, `posts` and `sales` do not count (1.210): of your auctions the
    rows read only how fast your pieces sell (Learn) and a vendor flip's room, which no plan reads. With "Your auctions"
    ticked they do.
  * Kept current another way: the Flip rows follow your AH searches since the newest snapshot (`FM.FlipFollowSearch`;
    with Auto-refresh off also while the other rows are of an older one, FRV-673), and so
    does a plan made on kept rows; a craft's cast time is known once per session and stays. A purchase since the snapshot
    changes only the reason text of a flip that is gone, at most 10 minutes late.
  * `FM.dataVersion` still rises with every change the windows and tooltips read; a change only of the view (a setting the
    rows do not read, an AH search) goes through `FM.ViewChanged()`, which `FM.RowsVersion()` leaves out.
  * Everything is computed, whatever changed, for Refresh and every other trigger. What is asked for while a pass runs: next.
* **A light pass: the plan shown read again** (1.210, FRV-768, `FM.LightPass` in trade/calc/Light.lua; tests
  `lightplan_test.lua`): what it shows and when it is a new plan instead stands under Auto-refresh. It is the planner itself
  (`FM.PlanPass` with `ctx.light`), so there is no second copy of the sourcing rules: each pick of the plan is handed to it
  as a pick with a number you set would be (`FM.PlanPin`: `pick.amount` = its number, its kind, its rank), for this one
  time. `r.setPicks` and `r.frozenPicks` are not written, no plan is logged.
  * A plan all of whose picks wait for a crafting station cannot be held (1.249, FRV-1215).
  * It runs no step of the rows and judges only the plan's picks, those out of scope and, last, the rows outside the plan
    with units that came or left (rule 4, 1.211): some 5 to 50 candidates instead of 230 to 1,200. Sliced like every work
    (`FM.FRAME_BUDGET`).
  * Rules 3 and 4 need the plan's start: `FM.PlanMade` keeps with `trade.pickRows` what the plan left unused
    (`trade.pickUnused`) and your units then (`trade.pickUnits`, anew after each light pass). None is a field of the plan
    (`FM.PICK_FIELDS`), so a plan shown with other rows or after a login starts without them, and cannot be held anyway.
  * It is no pass to the table: `FM.TradeBusy` and `FM.PlanPending` say no, so edits are taken. An edit of the plan or
    another such trigger while it runs starts it again (3 times at most, then a new plan); a pass that starts meanwhile
    ends it, and its cause waits for the next plan (`FM.PassOwed`).
  * A Stock pick is not judged again: it stays with its units while you hold them (`FM.PinStock`).
  * It rests on the realm, the snapshot, the market's data, the character and `FM.ROW_SETTINGS` of the signature above, not
    on the rest of it (`FM.LightStands`): it computes no row. Recipes and vendors dropped since (`FM.sources`, a skill-up)
    are built again first, in a frame of their own.
  * The sniper follows it within the plan. Units it buys again for some that are gone (FRV-739) are among the pick's
    purchases after a light pass and no longer named lost: its limit keeps them (`FM.SnipeFollowPlan`'s `reread`).
* **What a plan keeps for the next one** (1.211, FRV-770, `FM.kept`: this session only, never saved; tests
  `keptpieces_test.lua`: after random events the same plan with and without it). A whole pass, a new plan on the rows shown
  and a light pass use the same pieces, each made again only when what it is made from changed:
  * Your posts, auction events and sale mails split into fields (`FM.LogLines`: until the log, `FM.postsVersion` or
    `FM.listingsVersion` changes), your auction lists (`FM.KeptOf`), the deposit shares, the prices of the snapshot, and
    for the minute they are made in the record of your listings (`FM.ListingsRecord`).
  * The candidate of each craft's row, and the picks judged of a candidate (the last 4). While one is made, what it asks is
    noted (`P.asked`): your units, sales, listings and deposits of an item, the vendor a step names. It is used again
    while each of these has the same answer and the rest is the same: the rows, snapshot, settings, recipes, skills and the
    step of the time; for a judged pick also the gold and the tools the plan has at that point. A flip, a wait, a pick with
    your number and one carried from the plan before are judged each time.
  * A light pass so asks only for the picks out of scope whose items changed, or all of them when the gold the plan leaves
    changed. On the maintainer's data (work, the old and the new code measured in turn): some looted units 75 to 35 ms,
    nothing changed 75 to 30 ms, a unit bought for a pick 74 to 58 ms (the gold changes for every pick), a new plan on the
    rows shown 760 to 695 ms.
* **What is asked for while a pass runs** (1.170, FRV-568; until 1.169 it waited and became a second pass, a whole one for
  most events: "Computing again..." from 0, several seconds more). What the running pass is made of is compared by the
  signature above, taken at its start, when the request comes; tests `tradequeue_test.lua`:
  * Nothing the rows are made of changed (a Picks input changed while the pass runs): the pass takes it along. Whether and how to plan is
    decided in step 14, with the settings as they are then, so a request in steps 1 to 13 costs nothing more; the rows of
    your set picks and the deposits (steps 12, 13) are made again there when they were done before it. One that comes
    in step 14 runs as a plan alone right after the pass.
  * Something they are made of changed (a recipe learned, a new snapshot, ...): the pass is given up and
    starts again at step 1 in the next frame, its loader from 0 ("Computing again... 0%"); the rows shown stay until it is
    done. A newer snapshot that comes in steps 1 to 3 waits for the line those steps store of the one before, so every
    scan keeps its line in the history; a line the pass had stored itself is written again, never twice, and a scan's
    own line never as an estimate. The plan asked for is kept, and the picks that left the list for the plan given up
    are still told to the sniper.
  * At most 3 such starts in a row (`RESTARTS`), then the pass runs to its end and one whole pass follows: a stream of
    events never keeps the marketplace from getting its numbers. Several requests are always one; every `onDone` runs
    once, when the pass that serves it has ended.
  * `items` alone does not count while a pass runs: the pass itself asks the client for that data.
  * The data deleted meanwhile (`/ffm wipe confirm`): a pass that would start its work ends without numbers instead, and
    the next scan's computes again.
  * A pick made again after an edit (`FM.ReplanPicks`) is no pass: its row alone, in one go.
* **The session's first pass runs in the background after login** (1.179, FRV-569; tests `firstpass_test.lua`): with
  the trigger "Game reload or login" ticked (1.184, FRV-721; not by default) it starts 5 seconds after login (`FM.BACKGROUND_DELAY`) with the marketplace closed, for the newest
  snapshot, so the marketplace opens with rows and a plan instead of the loader (5.8 s at 60 frames a second on the
  maintainer's data until 1.178, at every `/reload`). The pass takes about 10 s there, at the small budget of a frame
  (below). It is a pass like any other (`FM.RequestPass("login")`):
  * It makes the plan the plan step's own rules ask for: the one saved at logout while it stands, else a new one.
  * It stays out of the way (`FM.BackgroundHeld`, the Items tab's rules): in combat, while a deep scan is read or saved
    and while the feed is imported it does not start, and stops between two slices when that begins, also while it waits
    for Questie's data (the read stops with it); every 0.5 s it looks whether it may go on. Once you open the marketplace
    nothing holds it.
  * Nothing runs twice: a pass a feed import or a deep scan started is the first one; the marketplace opened while it
    runs shows its loader and gets its rows, at the loader's budget from then on. The Items tab's own pass comes after it.
  * An item's data the client loads late, asked for by the pass itself (`FM.DataMoved(why, late)`), is read in the
    background too while the marketplace is closed, at most three times a session, with "Data loaded late" ticked. A real change of the data since waits
    for the opening, as ever: the rows before show under the loader meanwhile.
  * Without the trigger nothing runs at login: the marketplace's first opening makes the rows and shows the saved plan;
    nor with the marketplace off or without a snapshot.
* **The session's first pass waits for Questie's data** (1.170, FRV-568): its first step reads QuestieDB's patterns and
  vendors, which are read once per session in the background (`trade/QuestieVendors.lua`). Until 1.169 the pass ran
  without them and the end of that read asked for a second whole pass: the "Computing again..." of every first opening
  after a login or `/reload` with Questie. Now `FM.QuestieWhenRead` starts it when they are there (the loader shows 0%
  meanwhile; without QuestieDB, or when its read fails, it starts at once). Other late sources (the feed's import,
  Legacy ranks, the profession window) start a running pass again only when they changed something.
* **How the work is spread over the frames** (1.170, FRV-567, core/Timing.lua `FM.FrameTimeLeft`): the game draws nothing
  while an AddOn works, so long work is cut into slices. Until 1.169 a slice was a fixed number of items (a step of the
  pass at least one frame), so a frame held 1 ms or 60 ms, by the items. Now all sliced work of one frame shares one
  deadline (`FM.FRAME_BUDGET`): **8 ms** while a loader of the marketplace is on the screen (you wait for it), **4 ms**
  otherwise (the window closed, a scan being saved, an import at login) and always in combat. `FM.RunSliced(list,
  perFrame, fn, onDone, timing, alive)` works through a list until the deadline, looking at the clock after every
  entry; the steps of a pass go on at once while the frame has time left, else in the next one (`FM.NextFrame(fn, run,
  alive)`, 1.179: `alive()` is asked there, false drops the work, a number holds it that many seconds). Two works
  side by side share the frame's time. Where a frame ends changes no result: the same rows, plan and saved records.
  Without `debugprofilestop` the old fixed counts (`perFrame`) apply.
  * A block that cannot be cut takes longer than the budget: on the maintainer's data (2026-12-15, outside the game) the
    recipes and vendors read (step 1, about 0.12 s), the craft rows (0.04 s), the past averages (0.04 to 0.11 s) and
    single Learn, vendor and flip slices (up to 0.17 s). Until 1.178 the plan too (0.12 to 0.35 s by the gold): next.
  * Saving a deep scan is smooth and takes longer: 7,348 items in 394 frames, 6.6 s at 60 frames a second, instead of
    30 frames of up to 0.19 s. The scan counts once it is saved, as before; a logout or `/reload` meanwhile finishes it
    at once (`PLAYER_LOGOUT`, the gold in its record the last one recorded: the client says 0 there).
  * **Work nobody waits for** (1.248, FRV-1217; tests `worthtimes_test.lua`): `FM.InPieces(work, alive, done)` runs a long
    function as a coroutine that stops at its `FM.PieceBreak()` once the frame's time is up, at `FM.PieceBreak(true)`
    always; called by anybody else the same function runs through. So does the first reading of what you hold, 40 s after a
    login (`scan/WorthTimes.lua`), which finds nothing kept: the recipes and vendors, what the posts' deposits were, whose
    the old purchase lines are, the character's book, the book of all characters (`FM.BasisBookAhead`), what the first item
    tooltip needs, then the reading (`FM.RecordWorth`), a look at one moment as before. A log that changes between two
    pieces starts that book again, at most 3 times; who asks for a book meanwhile gets a whole one at once. The pieces wait
    behind a pass, a scan, an import and a fight. Outside the game, on the maintainer's data (2026-12-28):
    one frame of 0.44 to 0.6 s before (0.96 s in the game); now 0.06 to 0.1 s for the recipes and vendors, still one piece,
    0.03 to 0.05 s for the reading itself, the rest at most 0.03 s. Consumables or recipes that wait for their use (`FM.OwnUse`) add their own replay to the reading.
  * **Not in a fight** (FRV-1217): `FM.AfterFight(key, fn)` runs `fn` now, in a fight once at its end (one work a frame).
    The readings of what you hold (`FM.ReadWorth`) and the check of your worn gear go through it; the logout's reading never waits.
  * Own budgets of their own files stay: the deep scan's walk, Level up's route, the Items tab, the clean-up of old
    records. Upgrades' scoring shares the frame's time since 1.176 (FRV-571; 6 ms of its own until then).
* **The plan, candidate by candidate** (1.179, FRV-570, trade/picks/; tests `planframes_test.lua`): a plan judges its
  candidates several times over (230 to 1,200 evaluations on the maintainer's data, up to 1 ms each in the game); until
  1.178 one whole look at them was a single frame, the hitch when a plan appeared. Now its work (`FM.PlanPass`) is a
  coroutine that stops between two candidates once the frame's time is up (`FM.PlanBreak`) and goes on there in the next
  frame; an evaluation itself is never cut (Lua 5.1 cannot leave a `pcall` like that). Measured (15 plans each of two
  characters, outside the game): the same plans, their longest frame 190 to 840 ms before, 17 to 28 ms now. A plan waits
  longer than its work for it: 8 ms of a 16.7 ms frame are the loader's budget, so 0.2 s of work take about 0.4 s at 60
  frames a second.
  * Where its frames end changes nothing: the gold, your listings and deposits are read at its start, the units you hold
    once per item, and its state waits aside between its frames, so an edit or a tooltip judging a pick of its own does not
    reach it.
  * Units that came or left between two of its frames (`FM.StockTables` tells whether to look, `FM.PlanUnitsMoved`
    compares what the plan has read) start it again, at most 3 times (`FM.PLAN_RESTARTS`); what you buy for a pick
    meanwhile is its progress, no new units.
  * Given up (the pass starts again, FRV-568) it is dropped: the plan shown stays as it is until a whole new one is there.
    An error in one of its later frames ends the pass, as one in its first frame does.
* **One parse per item** (FRV-566): an item's records are one text (`d`, below). The first step that needs a number of them
  splits them and works out every number a pass may ask for (`Reading`: the reference price, the last price, the usual
  price and the price of each day of the last week, the sold rates, the buyers and the units listed, the flip signals); the later steps and the plan find them. The
  numbers are kept while the pass runs, the split records never (about 7,800 items). Only "Past 3 days" after scans no
  pass saw (step 4) reads whole records once more. `FM.Split` splits a text of at most 1,000 characters with the client's
  `strsplit`, a longer one (a list that grows with the data) with a loop. Together 38% less work in a first pass on
  the maintainer's data (3.8 to 2.3 s), the same rows and plan.
* **`/ffm perf`** (FRV-564) prints what started the last eight passes (1.184, FRV-721: the time, the cause, whether it made
  a new Picks plan or, 1.210, read the plan shown again and whether a new one was needed then, 1.211 by which of the four
  rules (`FM.TIMING_BROKE`, a letter in the record's flags), or, 1.213, whether it gave way to another pass, whether
  Auto-refresh was on) and up to five older ones that computed everything (1.213, FRV-772), what the last pass that computed everything took (a line per step over 1 ms, then the
  frames, the work, the wall time, the longest frame, the planning passes and the candidates judged), the last new plan
  on the rows shown (each with what it started again for and what it took along, 1.170), the last light pass, and the last
  scoring run of Upgrades (its rows, those inside the filters, the item data asked for, loaded per second and left out,
  the loaded ones of items whose variants differ in level or rarity, 1.176, the calls and time of `C_Item.GetItemInfo`
  and of Pawn). It ends with **the passes counted** (1.213, FRV-772): a line per kind (light pass, new plan on the rows
  shown, everything computed) and trigger (`FM.AUTO_TRIGGERS`; a cause without one by its own words, "Refresh"), the most
  frequent first: how many, the median and the most of their work and of the time until they were done, their longest
  frame; then how many light passes became a new plan, with a number per rule, and how many gave way to another pass. Each
  kind keeps its own last records (`KEEP`: 200 light passes, 50 of each other kind), so an evening of light passes pushes
  no whole one out. `lightsession_test.lua` plays such an evening with the default triggers and checks counts, never times:
  no pass computes a row, a light pass judges the picks shown and the rows whose units moved alone, at most two of its
  17 events make a new plan. One you cancelled (`z`, 1.252, FRV-1208) is listed as such and not counted. **`/ffm perf on`** / **`off`**, or "Chat line after each computing" in
  Settings > General > Chat (1.205.2, FRV-637; account-wide `timingChat`, off by default), adds a chat line after each of them. Work is read with
  `debugprofilestop()`, wall time with `GetTime()`, twice per frame of work; without `debugprofilestop` nothing is timed.
  Nothing else reads the records (`timings`, below). Not yet verified in game

## Buy tab (1.148, FRV-97: trade/Buy.lua, ui/buy/, scan/SearchQueue.lua)

What to buy, with live prices that stay while you buy: since 1.217 (FRV-806) the tab "Buying" of the Auction House
window (`ui/ah/BuyPage.lua`, a view of the marketplace's table), until 1.216 the first tab of the marketplace's Auction
House group; below still "the Buy tab". With "Use Auctionator tabs on the auction house" (FRV-807) it is hidden and
a row's click searches on Auctionator's Shopping tab. While Auctionator's tabs are hidden, what another AddOn sends to its
public searches (`Auctionator.API.v1.MultiSearch`, `MultiSearchExact`, `MultiSearchAdvanced`; hooked, 1.219, FRV-812) shows
here (`FM.BuyShowSent`): the terms that are an item's exact name on the Selection list, named after the caller, a term's
quantity as its Need; a single term that is none is searched by its text, of several the bar says how many were left out.
The design is the analysis FRV-493's (the maintainer uses only Auctionator's Shopping tab); nothing of
Auctionator's code is used. `trade/Buy.lua` holds the lists, the name search, the browse query, the history, the bar's
numbers and the order of Check all; `ui/buy/` the tab's columns, rows, row tooltip, texts, filter-row controls, the
listings panel and the bar as `FM` fields (loaded before the marketplace's files in `ui/table/`, which have only the
branches that call them); the panel's frames are the Sell tab's too (`ui/Listings.lua`, FRV-734). No call into `AuctionHouseFrame`: only `C_AuctionHouse` functions and events.

* **Layout:** the filter row, under it the search's line (1.202, FRV-732; the header, the list and the panel start one row
  lower for it, `ListShift`), then the list on the left (540 px, `FM.BUY_LIST_W`), the selected row's listings on the right, the bar under
  both (the last two rows, as Sell's post bar)
* **Lists** (the List dropdown right of the search box, saved for the account as `buyList`, Plan by default):
  * **Plan**: one group per pick of the plan shown (not the picks out of its scope, `pick.extra`, or hidden for now),
    headed "Pick 2: Heavy Leather": its AH purchases with what is still to buy (`FM.PickBuysLeft`: what you bought
    since the plan goes to the plan's picks in their order) and the plan's max price as Up to, last a crafting station it
    buys (FRV-740) or the missing materials of one it crafts (FRV-1064); vendor and bag materials are none of them. A material two picks share is in both groups, each with its own units
  * **Flips**: the Flip tab's AH flips as it lists them (its filters too, `FM.TableTabRows("flips")`), their units and
    the price they buy up to; Vendor flips and ignored items are none of them
  * **Favorites**, **Watchlist**: no number; an item's price watch gives its "Drops to" price as Up to
  * **Selection**: what a row's menu sent with **Show on Buying tab** (every other tab's rows; the row's shopping list,
    what a click at the AH opens: a pick's AH purchases with what is still to buy, a craft's AH materials, a flip's item
    with its units and price, one piece of an Upgrades row's variant, else the item itself), titled after the row; since
    1.181 (FRV-503) also what a plain click on such a row opens. With the Buy tab hidden (Settings > Tabs) that click
    searches it on the Auction House's own Buy tab instead (1.186, FRV-738): one item by its name in the search box,
    several as one list, the Buy tab shown. The menu's entry is greyed away from the AH, with the
    Buy tab hidden, or with nothing to buy at the AH. Two "of the ..." variants of one item are two rows, each with its
    own listings. A pick's numbers follow the plan as on Plan while the plan shown has the pick (1.225.3, FRV-897): what the
    sniper or Blizzard's own buy window bought for it leaves the Need too. All others are the numbers it was sent with, less what
    you buy from this list
  * **Your own lists** (1.206, FRV-500; `trade/BuyLists.lua`, `ui/BuyLists.lua`): under the tab's own lists, by name with their
    number of items; saved for the account (`buyLists`: `{ id, name, items = { { key, need, upTo, bonus, name } } }`, shown
    by `buyList` = "list:<id>", an ID never given twice). **Add to list** in every row's menu offers them (one that has the item greyed) and
    **New list...**; an Upgrades row or a variant's row adds that "of the ..." variant, a row of its own. The same menu of
    a row of the list shown has **Remove from list**. The units and the price typed in the bar are kept with the row
    (emptied or 0: none; units and prices selected in the listings are not kept); without a price the item's watch
    price counts. What you buy from a row leaves its Need until you log out or reload, the number saved stays, so a list can be bought
    again. An ignored item stays on it. The dropdown also has **Import list...** and for the list shown **Rename
    list...**, **Export list...** and **Delete list**, which asks once. A name is given once (any case) and is none of the tab's own
    * Export: one line per item, `<item ID>, <number>, <price>, <name>` ("2318, 20, 1g 50s, Light Leather"; a variant's ID
      is `<item ID>/<bonus>`). Import always makes a new list: commas, semicolons or tabs between the fields, the number
      and the price may be missing, the name is only read for a variant; an item that comes twice stands once with its last line's
      numbers; a line that cannot be read (no item ID, an item the client does not know, a number that is none) is
      skipped and counted in the answer; with no readable line no list is made
    * **Import from Auctionator...** (1.221, FRV-811): in the dropdown while Auctionator is loaded with
      `Auctionator.API.v1.GetShoppingListItems` and `ConvertFromSearchString` (its public API, nothing else of it is read;
      it cannot list its lists, so the dialog asks for the name, capital letters as in Auctionator). Each search whose text
      is the exact name (any case) of one item Forever Free Market knows becomes that item as a whole, its quantity the units, no price; its
      filters do not matter then. A search that is no item's name, a name two items share and a quantity that is none are
      skipped and counted. The new list has the same name (its first 30 letters); a list of yours of that name gets the
      items it lacks after a second click, those on it stay as they are
  * **All items** (the menu's first entry; "Search", its last, until 1.223): with an empty search box, no category and no
    Filter every item of the latest snapshot (1.224, FRV-936; `FM.BuyIsAll`, `trade/BuyAll.lua`), with its cheapest price
    and units from it ("~") until you select one. The snapshot's prices are read in slices of 6 ms a frame ("Reading the prices of
    the latest scan..."), the rows made and sorted once per snapshot and sort; a redraw changes only those searched,
    watched or browsed since. The footer: "prices of the latest scan, 3 checked live". Check all is off for it: thousands of searches
    * Typing into the search box shows it too: the items whose name holds the text (any case) from the names
    Forever Free Market knows, at once, sorted by name (at most 200). **Enter** or **Search** also asks the AH: one
    `C_AuctionHouse.SendBrowseQuery` (`FM.BuyQuery`; by price, then name; since 1.199 always with the level range, 0 to 0
    for none, and the qualities, every one unless Filter says less) (`SecretArguments` AllowedWhenUntainted,
    no `HasRestrictions`; Blizzard's search bar builds the same query), its answer from
    `AUCTION_HOUSE_BROWSE_RESULTS_UPDATED` (`GetBrowseResults`) and `_ADDED`: every row of an item ID is one key (its
    cheapest `minPrice`, all its `totalQuantity`), added after the known names; an item with "of the ..." variants is one
    row per variant instead (1.202, FRV-732: the item key's `itemSuffix`, `scan/VariantKeys.lua`), with the variant's name,
    price and units. The rows keep the browse's prices ("~") until one is selected. A browse query anyone else sends after
    ours (Blizzard's search bar, another AddOn: `hooksecurefunc` on `SendBrowseQuery`) makes its answer not ours. The
    search goes into **Recent** (the dropdown left of List): the last 30, newest first, the same one in
    another case once, saved for the account as `buyHistory`; a click searches it again, "Clear the history" empties it
* **The search's line** (1.202, FRV-732), under the search box, for the session (`FM.BuyFilter()`): nothing in it asks the
  AH before Enter or Search
  * **Category**: "All categories", then Blizzard's own `AuctionCategories` as they are at that moment, with their
    subcategories as submenus; each level can be chosen itself. Read only, without the WoW Token's; off while the AH is
    closed. A category needs no text
  * **Level** from and to: empty is no limit, a range the wrong way round is turned
  * **Filter**: Usable only (off) and the qualities Poor to Epic (all on; "Epic and better" stands for Legendary and
    Artifact too). "Filter (2)" counts what differs from that. With no quality checked nothing is asked, and the chat says so
  * A search with any of them lists the AH's answer alone, in no way the names Forever Free Market knows: those tell no
    category
  * **Long answers** come in batches (`HasFullBrowseResults`): while the list is at its end the tab's loop asks for the
    next one (`FM.BuyBrowseMore`, `RequestMoreBrowseResults`; one at a time, again after 5 s without it, and not while the
    throttle is busy). The footer reads "120 items, more on scrolling", then "All 342 items". Once another browse query
    was sent (Blizzard's search bar, a check that looks for an item's variants) the rest cannot come any more
  * **No answer** in 10 s, or the AH's word that the search failed (`AUCTION_HOUSE_BROWSE_FAILURE`; 1.244, FRV-1041): the empty
    list, or the footer under the names Forever Free Market knows, says "The AH did not answer: press Search again." An answer
    that comes later still counts
  * **Recent** keeps the category, the levels and the filters with the text, as "Armor > Plate: silver" or "Armor (level 20
    to 30, usable only, no Poor)": a table in `buyHistory` (`{ text, path, min, max, usable, off }`), a plain text a string
    as before
* **Only what is left to buy** (a checkbox, on by default, `buyLeftOnly`): hides the rows whose Need is 0
* **Columns:** Item (its quality's color, the watch eye) | Need (the units still to buy; "-" on a list without a number)
  | Up to (the most to pay per unit) | Cheapest (the cheapest unit of others now: green at or under Up to, orange above
  it; a grey "~" before it while the price is the latest snapshot's or a search's, not checked live) | Listed (the units of others, "60+"
  when the AH sent only the first batch of a longer list, FRV-899, as in the panel and the tooltip;
  yours in the row tooltip, which holds what no column shows: the listings of others now, yours, the units at or under
  Up to and where the prices are from; Need, Up to and Listed lines until 1.151, FRV-551; no sections of its own in
  Settings > Tooltips: one Market block, the master switches it). Each column sorts; a group stays together under its heading (Plan, and a list of more than one group), its
  rows sorted within it
* **One price check per row** (1.224, FRV-934), as on Blizzard's Buy page: Buy is grey from the click on the row until its
  answer, at most 8 s when the item has an older price (`FM.CHECK_WAIT`, a fight not counted: then the bar says how old the
  prices are), and stays on from then, however long you wait. Nothing is lost by it: the server names the price of a
  stackable item and a dearer one asks for a second click, an auction is bought by its ID at its own buyout, and never
  above Up to. Until 1.223 a price over a minute old turned the button into "Check price"
* **Live prices: only when you ask** (1.188, FRV-729). Until 1.187 the tab checked every row of its list in turn and the
  selected one every 40 s. Now an item is searched by:
  * **a row selected**: by a click, as the row another tab sent or as the one the selection moved on to after a purchase;
    not while its live price is under a minute old (`FM.PRICE_FRESH` 60 s). Once more when a newer snapshot takes its live price away. A list another tab sends is not checked as a whole, only its selected row
  * **Refresh** (on the listings panel): the selected row, always; it stays on while a check waits (1.186, FRV-728)
  * **Check all** (right of "Only what is left to buy"): every row of the list shown once, in its order, as background
    work of the search queue, two at a time (`FM.BuyCheckAllNext`). The footer counts ("12 of 40 checked live") and names
    what it waits for; the button reads "Stop", and a second click, another list, the tab hidden or the AH closed stops
    it. Favorites' "Search all at the AH" opens the tab with it started
  * **a purchase**: the item bought once more, at once (an auction: 1.5 s after it, since a click buys the next one
    meanwhile; one that failed: at once)
  * **anything else you did to the selected item** (1.242, FRV-1040: a purchase elsewhere, a post, a cancel): at once, and up to twice more, 10 s apart, while no answer comes
  * **Enter** or **Search**: the browse query; its rows keep that price until you select one

  Nothing starts by time, when the AH opens or when the tab shows again. Which search fits the item is the search
  queue's rule (below). The answers (`FM.live`, scan/Search.lua, which calls `FM.BuySearched`) price the rows and the
  panel at once; a price newer than the latest snapshot wins. The tab hidden, another list or a selection sent: its
  requests that have not gone out leave the queue (`FM.SearchRequestDrop("buy")`)
* **One variant's answer** (1.186, FRV-727): Blizzard's own Buy page of "Gladius of the Boar" searches that variant alone.
  Its answer, and since 1.201 (FRV-759) that of the tab's own check of a variant's row, changes that variant's listings only; until 1.185 it replaced the item's, and a row of "of the Gorilla" read
  "none listed". A variant's row counts as checked at the newer of the two times, and the panel counts the listings of
  the row's variant ("3 listed"), as the row does. An item no full search of this visit told: the answer prices that
  variant's row and says nothing of the others (no price watch, no Undercut, no saved search record)
* **Every check ends on screen** (1.182.2, FRV-726): the bar says "Loading the item's data...", "Checking the price at
  the AH...", or what the check waits for (1.186, FRV-728: "A deep scan is reading the AH: the check follows it.", "A
  purchase is on its way: the check follows it.", "The AH is busy: a moment.", "In combat: the check waits.", "The sniper
  has the AH: the check goes out in its turn."; Check all also for a page of Blizzard's), then the row has its live price or reads "none listed". A search without an answer in 3 s, or one the
  client refuses, goes out once more by itself (one the client's throttle dropped at once, up to 5 times, 1.242, FRV-1040); when that one fails too, the bar says "The AH did not answer the check of
  this item. Refresh tries again.", the row keeps its "~" price and Refresh is on. Only an answer counts as checked
  ("12 of 15 checked live"); a failed item is tried again when you ask (1.188, FRV-729).
  Until 1.182.1 a check without an answer counted as checked, and gear whose stack size the client had not told was
  searched as a stackable good, which finds no gear: such a row never turned live
* **When an answer is read** (1.257, FRV-1223; `scan/Search.lua`): a complete answer with listings in the frame after its
  event, and the selected row of Buying, like Selling's price, is drawn in the frame after that. Until 1.256 every answer
  waited 0.6 s and Buying's draw 0.25 s more, which made 0.85 of the 1.1 s from a click to the listings. The 0.6 s stay for
  an answer the client does not call complete (its first batch is then known as a part of the list, as before), for one
  without a listing ("none listed" is a price too, so a list still on its way must not be taken for it), and while the AH has
  not yet responded to the item's newest search: the event may be a later one of the search before. An event that finds the
  list complete meanwhile ends the wait. The AH sends up to three results events for one search
  ([forever-api-notes](../../docs/forever-api-notes.md)): each is read, but the same listings (price, units, auctions, bids,
  which are yours) are saved and drawn once. A draw for the answers of other rows still waits 0.25 s, since Check all's come one by one
* **How old a list is** (1.242, FRV-1040; `scan/SearchSent.lua`): "Checked N ago", on Buying, Selling and Cancelling alike,
  counts from the moment its search was sent, not from its answer or its read. A list asked for before
  you bought, posted or cancelled units of the item does not know of it, however
  late it is read: Buying's Cheapest and Listed are grey, the panel's lines pale, and the panel says "Listings from before your
  purchase" ("from before your post", "from before an auction of yours ended") in place of "Checked", until the list asked for after it comes. The units you
  bought are taken off every list asked for before the purchase, so they are never listed again. Nothing is read from the
  client once the AH closed
* **The listings panel:** the selected item's icon and name, Refresh, where its listings are from ("Checked 0m ago · 340
  listed, 20 yours" or "Snapshot of 14m ago · not checked live"), then its listings, cheapest first. A stackable item:
  Price, Units, Total units, Total gold (of others). An item sold per auction: each auction (scan/Search.lua keeps every
  row of an item search with its link since 1.148, `FM.live[key].list`; nothing of it is saved) with its name ("of the
  ...": the link), its bid (the lowest the AH takes now, "-" when it takes none), its buyout and its time left; those
  without a buyout follow the others, by their bid, and count in no price ("3 listed, 2 without a buyout"; Bidding
  below); one with your bid the highest reads "your bid". The listings the bar's units take up to its price are tinted green, the
  auction the next click buys stronger. Every line reacts to a click or says in its tooltip why it does not (1.188,
  FRV-730; `line.state` of `FM.BuyListingLines`, the click `FM.BuyLineClick`); the first two are lit under the pointer:

  | Line | Tooltip | Click |
  | ---- | ------- | ----- |
  | An auction you can buy (`buy`) | "LMB: Buy takes this auction" and its other three clicks | Selects auctions (Selecting, below): Buy takes the selected ones, also above Up to |
  | An auction without a buyout (`bid`) | "LMB: bid on this auction (it has no buyout)" and the other three | The same; its bid box shows beside Buy while it is the only one selected, and Buy is off for it |
  | A live price of a stackable item (`level`) | "LMB: buy down to this price" | Units = all of others down to it, at most the row's Need (Shift held: all), Up to = this price. A right-click on a green one, also with Shift: Units and Up to down to the price above it. Neither while a purchase is on its way |
  | Yours (`own`) | "Your own auction." | - |
  | One whose purchase has no clear answer yet, dim (`unsure`, 1.226.16, FRV-1034): "no answer", "not found" or "refused" | What the AH said to your click, and that a new list tells | - (Buy is off meanwhile) |
  | One you clicked without buying it, still listed (`buy` or `bid`): "failed" | "Your last click did not buy it, and the AH still lists it." | As any other |
  | A snapshot's price, dim (`old`) | "A snapshot's price. Refresh checks it live." | - |

  A row of one "of the ..." variant lists that variant's auctions only, with one last line "+ 12 auctions of other
  variants" (`others`); before a live check the snapshot's prices of that variant (`FM.GearListings`), else the row's own
  * **Selecting** (1.196, FRV-756; `FM.BuyLineClick(line, button)`, `U.picked` in `ui/buy/Frames.lua`). A selected line is green.
    An item sold per auction: a click selects that auction alone, Shift+click it and every one above it, a right-click
    unselects a green one, Shift+right-click it and every green one below it. Until you click one, the green ones are the
    cheapest Buy would take (Need, Up to); a right-click on one of them keeps the others as your selection. Every one
    unselected: Buy takes nothing. While some are selected Units counts them and Up to shows the dearest one's price.
    A line that holds several auctions at one price (`quantity`) counts as many as the row still needs, at least one;
    units you type are shared out over the selected lines (one each, the rest to the cheapest); with none selected
    they are the cheapest ones again; with a price typed
    the selected ones above it are not bought, until the price allows them again. One that the AH's answer does not list any
    more leaves the selection, and Buy takes no click for half a second; one whose purchase failed stays while it is listed;
    a newer snapshot takes none away, and the first
    part of a long list only those under the price it reached. While no selected one can be bought for such a reason Units
    is locked.
    The selection ends when its last auction is bought (then the cheapest is next again, after half a second) or another
    row is selected; its row stays in the list meanwhile, also at Need 0
  * A stackable item cannot be bought by the line: the AH sells the cheapest units first, whatever is shown (a commodity
    purchase names only the item and the units). So its prices are selected from the cheapest down, and one comes off
    together with the dearer ones below it
* **The bar:** the selected row's name, **Units** (its Need by default, 1 without one), **Up to** (gold / silver /
  copper, the row's Up to by default, else the cheapest price as it was checked, which only falls by itself:
  it rises with the answer to the row's check or Refresh, with Buy off for half a second, and when you click the row again,
  never after a purchase or with another search's answer, where a dearer listing needs one of those, a click on its line
  or a typed price; empty: any price), **Total** (what the units cost from the cheapest listings of
  others up to Up to and your gold, with the average each, `FM.BuyTake`; since 1.251 (FRV-1131) as large as the numbers in
  the Up to boxes, the average small behind it, or in the total's tooltip when both do not fit) and **Buy** (next point; "Open in the AH" until
  1.180). The line under them says what the last purchase did (until the next click, since 1.226.16), what the next click buys or why Buy is off (its price is being checked, combat, another purchase on its way, nothing at or under Up to, not enough gold);
  "Only 12 at or under Up to" when the listings run out ("12 at or under Up to in the part the AH sent" while a first batch
  does not reach above Up to: more may be listed, FRV-899).
  You can type into every box of Buying and Selling while the game's stack split window is open (Shift+click on a stack in
  the bags); splitting a stack takes the cursor out of the box, so the number you type then is the split's (1.226.3,
  FRV-963, `FM.AHInput`). A locked box is grey, has no cursor and takes none, and the line under the bar says why
* **Buying** (1.181, FRV-496; `FM.BuyClick`, the steps in `trade/Purchase.lua`). Never above Up to, never your own
  auctions, never in combat:
  * **A stackable item (commodity):** a click starts one purchase of the bar's units (`StartCommoditiesPurchase`), at most
    what is listed at or under Up to and what your gold pays. The server answers with its price for them. At or under
    the Total shown it is bought at once; above it, as long as every unit can be at or under Up to
    (`FM.PurchaseCap`, or all units at one price at or under it), the button reads "Confirm 1g 24s" and a second click
    buys at that total. It takes a click only after the new total showed for half a second, so a double click never
    accepts it unseen; Units and Up to are locked while a purchase is on its way; and it counts only for the row you see:
    with another row chosen, the row gone from the list (a search typed) or the tab hidden, nothing is bought at the
    dearer price. Not clicked before the price runs out (the server's time, `GetQuoteDurationRemaining`), above Up
    to, above your gold or without an answer in 5 s: nothing is bought, the line says why and the item is checked again
  * **An item sold per auction:** a click buys one auction at its buyout (`PlaceBid`): the cheapest of others at or under
    Up to, or those you selected in the listings panel, cheapest first (Selecting, above). After the answer the next one is
    chosen, until Need is 0 or nothing is left under Up to, with a selection until all of it is bought. An auction without a buyout is never bought
    (Bidding, below): with only such selected Buy is off and buys no other one instead
  * **No clear answer** (1.226.16, FRV-1034; until 1.226.11 such an auction stayed greyed as "gone" until `/reload`, also
    while every later search listed it). No answer in 10 s is not "gone", and the AH's errors name no auction ("Item not
    found" may answer something else you did). So the auction is undecided (`FM.PurchaseUndecided`): its line is dim, and
    **nothing else of the item is bought**, here or in the Upgrades buy window, or a Need of 1 could buy two. The item is
    checked at once, and every 10 s while its row is selected. What decides:
    * the AH's own answer for that auction, however late: bought. So does your gold being less by exactly its price, at the
      AH and within a minute of the click, when no other purchase can have cost that: none of the same price without an
      answer, none whose gold is still to leave, none you asked for elsewhere since or in the 10 s before
    * an answer to a search sent after the wait ended (an error: at least 1 s after the click) that still lists it: not
      bought. Buy is on for the same auction, its line reads "failed", the bar "Not bought: no answer came. It is still
      listed: Buy tries it again." For 60 s from its click **this auction goes before any other of the item**, also before a
      cheaper one listed meanwhile (1.240, FRV-1178): its late answer can still come, and with another one bought a Need of 1
      would get two. A click on another line, or an auction no longer listed, changes that
    * such an answer without it: "it is not listed any more, and your gold is still there", and the next one is chosen
      (while your gold cannot tell, because something else may have cost it, the bar sends you to your mail). A first
      batch that ends before its price tells nothing; when the next one does too, your gold decides
    * an answer to an older search decides nothing: its list was made before the purchase; nor does the answer of another
      "of the ..." variant
    * **Not found twice** and still listed: the AH goes on listing auctions its server no longer has (measured for
      commodities, FRV-610). It counts in no price, Buy goes on to the next one, and a click on its line tries it again
    * The mark "failed" ends with the visit, and with a list without the auction: the bar then says "it is not listed any
      more", and Buy takes no click for half a second
  * **The client sells only from its last item search** (1.229.17, FRV-1123; `scan/ItemList.lua`, measured in
    [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md)): once another item was searched, a click on Buy or Bid
    does nothing at all. So:
    * **The tab keeps the list.** While an item sold per auction is selected, Check all, Undercut scan and the check of flips
      wait and the sniper rests ("Paused while you buy an item sold per auction, ..."), until 60 s after your last click on the
      tab (a row, a line of the listings, Refresh, Buy, Bid), the tab is hidden or a stackable item is selected. Your own
      click on Check all goes first: it ends the hold until your next click
    * **Another item searched** all the same, by whomever: Buy and Bid go off ("Checking the listing at the AH...") and the
      row is searched again at once, without a click; Up to stays as it is. After the 60 s nothing is searched by itself:
      the button reads "Check", and a click on it searches the row, then Buy is on
    * **Gear with "of the ..." variants** has a list per variant and one for the item without a suffix, and the check of the
      whole item searches them one after another: Buy waits for the list of its own auction, which is searched once more
      when another one came last (the queue's request of the item without a suffix alone: bonus "s0", `FM.ListBonus`)
  * **The client did not take the click** (it shows in the same frame; until 1.229.15 the bar only asked for the same click
    again): "The AH did not take the click. Checking the listing...", the item is searched again at once, then "Checked
    again: click Buy.". An auction gone from that list counts as gone only from a search sent 1 s after the click, and
    nothing else of the item is bought before it is decided. **After two such clicks in a row** for an item the button is
    "Open in the AH" and the bar says why; Refresh, a click on the row or another item brings Buy back
  * **The AH dropped the call** (1.226.16, FRV-1034; "The AH dropped it, click again."): Buy is on again at once for the
    same auction, without a mark
  * **Afterwards** the list stays: Need, Cheapest and Listed follow at once (`FM.PurchaseView` takes what you bought off
    the listings shown until the next check), the item is checked again, and at Need 0 the next row with something to buy
    is selected. The button does not move, so you can go through the list with clicks in one place; after a stackable
    item was bought or the selection moved on it takes no click for half a second, so a double click buys once
  * **One purchase at a time** for the Buy tab, the sniper and Blizzard's own buy window: while one waits for its
    answer, the Buy button says so and the sniper starts none (`FM.PurchaseHoldsSniper`, `FM.SnipeBusyReason`); neither the
    search queue nor the sniper sends a search until the Buy tab's purchase has its answer (`FM.PurchaseWaits`). A purchase another window starts lets ours go
  * **A click sends its call or the bar says why** (1.244, FRV-1041). Buy, Confirm and Bid send while the AH is busy too: the
    game keeps the call and sends it in its turn. It keeps one, so while your last click still waits there (a cancel, for
    one) the next sends nothing: "The AH is sending your last click: again in a moment." A click on a price level
    while a purchase is on its way, or while a new price waits for Confirm, says that too
  * **A stackable item without an answer** in 15 s: nothing is said to be bought, and no purchase starts for 30 s more (60 s until
    1.243); the line counts them down, "the answer to an earlier purchase is late, at most 24 s more". It ends sooner when the
    outcome shows (1.244, FRV-1041): the answer itself, your gold less by exactly the price (bought), or a check of the item sent
    after the purchase with your gold still there ("No answer came, and your gold is still there: you can buy again."). Gold that
    leaves in the last 2 s of the 15 counts as bought when they are over (1.245.7, FRV-1194). One your
    gold proves goes into the purchase log at once; after the others the next answer is the next purchase's. The AH's
    "bought" names no item: it counts for ours only in that time and while nobody else started a purchase since (1.240,
    FRV-1039; until then one made ten minutes later in Blizzard's window did). A call the game dropped was never asked: nothing
    waits for it
  * **Blocked by the game** (`ADDON_ACTION_BLOCKED`): Buy stays off until `/reload`, here and in the Upgrades buy window,
    and the button becomes "Open in the AH": one `SearchForItemKeys`, whose answer Blizzard's own Buy tab lists
  * The purchases are in the purchase log and on Profit as any other (a commodity by `trade/Cost.lua`, an auction by the
    `PlaceBid` hook and its mail); the sniper's budget is not touched. The last 100 attempts are kept for looking into a
    problem (`R.buyLog`, Data format)
* **Bidding** (1.194, FRV-735; `FM.BuyBidClick`, `FM.PurchaseBid` in `trade/Purchase.lua`). The only auction selected in the panel,
  when it takes bids, shows a money box and **Bid** left of Buy. The box starts at the auction's lowest bid and follows it
  until you type an amount. A click places that bid (`PlaceBid`), one per click, by Buy's rules: the row's price checked,
  not in combat, never on your own auction, one purchase or bid at a time
  * The line under the bar says why Bid is off: under the lowest bid, at or above the buyout ("Use Buy: the bid reaches
    the buyout."), over your gold, your bid already the highest
  * **A bid is no purchase:** Need stays, nothing is booked and the sniper's budget is not touched. The gold is bound until
    someone outbids you (it comes back by mail) or the auction ends. An auction won is booked from its "Auction won" mail
    as any other purchase (`FM.PoolMail`), so its cost counts from the moment you open the mailbox; the plan's Need learns
    of it when the item is in your bags
  * After a bid the item is checked once. Until that answer the line already reads "your bid"; one without a clear answer
    is undecided as a purchase is (above): Bid and Buy wait until the list shows it as yours or not, or your gold is less by the bid
  * Auctions without a buyout are in no price: not in Cheapest, Listed, the plan, List at, watches, flips or Undercut
    (`FM.live[key].bids`, apart from `list` and `ladder`; not saved). An item with nothing else reads "only bids"
* **Clicks:** a click selects the row (its listings, the bar), Shift+click links the item, Ctrl+Alt+click keeps its tooltip
  open, right-click the menu; a click on a line of the listings panel: see there
* **The search queue** (scan/SearchQueue.lua) since 1.148: the Sell tab, Undercut scan and the Buy tab ask through
  one short list, never an item twice, since 1.186 (FRV-728) also the live check of flips. It has two classes:
  * **Asked**, the price somebody waits for: the selected row of Buying and of Selling, Refresh, the check after a purchase. The newest goes first and replaces its tab's older one
  * **Background**: Check all of the Buy tab, Undercut scan, the live check of flips. First in first out, at most 8, only
    while no asked one waits, and never on the bar of Buy or Sell: each bar tells its own tab's check only
  * **Blizzard's pages:** background work waits while Blizzard shows a commodity's Sell or Buy page (a search of an item
    sold per auction also over an item's), since such a page's list follows every search result. An asked one goes out;
    is it the page's own item, the page's answer of the last minute is taken and nothing is searched (Refresh
    searches all the same). Until 1.185 every
    check waited until you left the page, and the bar kept saying "Checking the price at the AH..."
  * **Your purchase of single auctions** (1.229.17, FRV-1123): background work waits while Buying or the Upgrades buy window
    keeps the client's list for the item you are buying (Buying, above)
  * **Your cancels** (1.227, FRV-1007): background work also waits while a cancel is on its way and a moment after a click on
    Cancelling, since a search keeps the AH's throttle busy for it. Asked ones and the sniper go on
  * **At least half of the time is yours** (1.244, FRV-1041): after each background search the next one waits as long as that one
    kept the AH busy, from its send to the throttle's "ready". Asked ones do not wait for it. A search the game did nothing
    with (no answer, the throttle free) starts no rest (1.245.9, FRV-1202)
  * While the sniper snipes, the list
  goes in the sniper's slot once the sniper has nothing to search or the request has waited 2 s since it was asked and
  since the last request went out: the sniper and the list take turns (since 1.168 each request waits up to 30 s while a
  sniped item is busy, FRV-615); while the sniper rests for one of Blizzard's pages an asked one goes out at once
  * **Which search fits an item** (1.182.2, FRV-726; `FM.SearchKind`): one rule for the Buy tab, the Sell tab, Undercut
    scan and the live check of flips. A stackable good (a commodity) is searched with `SendSearchQuery`, an item sold per
    auction as Blizzard's own pages search one, sorted by Buyout, then Bid (`FM.ItemSearchSorts`, 1.191, FRV-744), in one
    of three forms (1.196.5, FRV-758; `ItemForms` in `scan/SearchForms.lua`). The second search of a request takes the
    other form, and the form that brought listings last goes first for the rest of the session:
    * `key`: the Buy page's `SendSearchQuery(itemKey, sorts, true)` of the item's own key, with its item level, as the AH
      showed it (your auctions, the bag item, a browse row, an answer's rows); an item that is no gear
      (`GetItemKeyInfo`'s `isEquipment`, else its item class) without such a key takes the bare item ID
    * `level`: the same with a key made of the item's own item level (`GetDetailedItemLevelInfo`) while the AH showed none;
      its empty answer does not count as "none listed". Gear the client has not loaded tells no item level: the request
      asks for its data and waits for it, at most 2 s. An item that is no gear takes this form second, so a check of one
      that nobody lists can end as "no answer" while the AH has not shown its key
    * `item`: the Sell page's `SendSellSearchQuery(itemKey, sorts, false)` of the bare item ID. The last resort: for an
      item the AH shows at several item levels, and where nothing tells a key and no browse search may go out
    * Why not `item` first: in the maintainer's saved log of 2026-12-19 (ForeverFreeMarket 1.196.5 and later) none of 42 such searches got an answer, while
      7 of 8 searches by key did. The same call was answered until the morning of 2026-12-15
  * **Gear with "of the ..." variants** (1.201, FRV-759; `NextSearch` in `scan/SearchQueue.lua`, the keys in
    `scan/VariantKeys.lua`): the AH lists each variant under a key of its own (`itemSuffix`), so a check of a row of one
    variant searches that variant alone, and two variants of one item are two checks:
    1. its key is known (your auctions, the bag item, a browse search or an answer showed it): the search by it
    2. else a browse search of the item's name, whose rows show every key listed, read on for up to 4 batches until the
       variant's is there. It replaces the list of Blizzard's Browse page, so only a check you asked for sends one (a row
       selected, Refresh, Check all, the Upgrades buy window), never Undercut scan or the check of flips
    3. the client's name of a key tells which variant it is. Where it does not, up to 3 of the untold keys are searched,
       the cheapest first: the links of their answers tell
    4. a browse answer read to its end without the variant: "none listed"
  * Gear nothing tells a key of at all takes the browse search too, and so does gear whose `level` search is answered empty
    (1.245.7, FRV-1200): its variants may be listed under keys of their own. Until then the `item` search followed, which the
    AH hardly ever answers
  * **The item as a whole** (a row without a variant): its variants are searched by their keys, the cheapest 3, and their
    listings put together. With more variants, or one that did not answer, that is the cheapest part of a longer list: it
    is known up to the price of the cheapest variant not read, as the first part of a long answer is. No search record is
    saved of it
  * One variant's answer is never the item's: the others keep their prices, and none of them reads "none listed" by it
  * The first source that tells the kind decides: the
    AH's word for the item in your bags (`GetItemCommodityStatus`, at the AH), its stack size (`FM.ItemStacks`), gear and
    items with "of the ..." variants (sold per auction), the item's last saved search, the AH's info of the item key
    (`GetItemKeyInfo`, `isCommodity`)
  * **Nothing tells:** the client is asked for the item's data and the request waits for it, at most 2 s; then the item
    search goes out, and the plain one once when that one finds nothing or brings no answer. "None listed" only after
    both found nothing
  * The last 100 searches of the list are kept for looking into a problem (`R.searchLog`, Data format)
* Tests `buy_test.lua`, `searchqueue_test.lua`, `buycheck_test.lua` (a live check from the tab's loop to the row and the
  bar), `purchase_test.lua` (the rules and steps of a purchase) and
  `buyclick_test.lua` (the whole tab: what a click opens and buys), `buybid_test.lua` (bids, end to end, with a random test). The maintainer's in-game test of the Buy button passed
  (1.181.3, 2026-12-17; no detail beyond the pass was recorded). His `R.buyLog` of 2026-12-20 holds one auction bought with a
  click (that day, 1.181.5; here or in the Upgrades buy window, the log does not say which) and no commodity, no second click
  on a dearer price and no refused auction. Not yet verified in game: `SendBrowseQuery` from AddOn code and the browse
  events (`docs/forever-api-notes.md`)

## Sell tab (1.72, FRV-50: ui/sell/, ui/Listings.lua, scan/SearchQueue.lua, trade/Variants.lua)

What you hold in your bags with a price to list at, and the button that posts it: since 1.218 (FRV-808) the tab "Selling" of
the Auction House window (`ui/ah/SellPage.lua`), until 1.217 a tab of the marketplace; below still "the Sell tab". `ui/sell/` holds the tab's columns, rows, row tooltip, texts and the
post bar as `FM` fields (loaded before the marketplace's files in `ui/table/`, which have only the branches that call
them).

* **Layout:** the table on the left (515 px, `FM.SELL_LIST_W`), the selected row's listings right of it (1.193, FRV-734),
  the post bar under both
* **Rows:** one per item of your bags that can go to the AH: not soulbound (the slot's `isBound`), not bind on pickup,
  no quest item (`FM.NeverSellable`); all its stacks summed (`FM.BagSlots`, `trade/sources/Owned.lua`), read again after every
  change of the bags. Gear with "of the ..." variants has one row per variant you hold (1.191, FRV-504; below), named as
  the bag's link names it ("Bandit Cloak of the Eagle"). Units in the bank are named in the row tooltip ("+40 in the bank"): they can't be posted from
  there. Ignored items show in Items' Ignored list only, as in every tab
* **Columns:** Item | Units (in your bags) | List at (per unit) | Length | You get (all units
  after the 5% cut, the default sort, largest first) | Profit (You get less the gold these units cost, `FM.PaidBasis`:
  your pool of the item as the item tooltip's cost section shows it, looted units at no cost (1.105, FRV-395), so a
  looted-only item's Profit is all of You get; for the part with a known cost when only some units have one; red = a
  loss; "-" when what they cost is not known). The deposit of all units is in the post bar and the row tooltip (a column
  until 1.217)
  * List at = the marketplace's one rule (`FM.SellListAt`, `trade/calc/SellShare.lua`): `SellPrice` (1c under the cheapest
    auction of others, never under the 1s floor of an item that does not stack; with none listed your own price, else
    the last seen); over the average of the item's last 7 days half way back to it, at most 150% of it (the list price,
    Price rules, The judged price; You get and Profit are at List at; in 1.207 and 1.208 by its buyers, until 1.206 the
    usual price when over 125% of it); your own cheapest auction is never undercut: while no other is cheaper it is the
    price ("own"), also where the way back to the average ends under it (1.210.5). Priced from the newest search of the
    item when it is newer than the latest snapshot (`FM.live`, which keeps your own units and cheapest price too since
    1.72), else from the latest snapshot.
    **Which read of your auctions counts** (1.210.5, FRV-755, `FM.OwnCheapest`, for an item and an "of the ..." variant
    alike): beside your auctions in the search, those of a read of your auctions made after it, so one you posted since is
    not undercut either. The addon asks for that read 3 seconds after your last post; until it is in, a minute at most, what
    you posted on this tab counts at its price (`FM.OwnPosted`). A read from before the search counts only for a
    variant the search's first part did not show, from that part's last price up. An auction of yours with a bid price
    alone counts for nothing.
    Orange: the cheapest listing is under 80% of the usual price (the market is low today)
  * Length = that of the item's pick on the Picks tab, one that lists now (1.220, FRV-830; `FM.PickHours`), else 2h or 8h by the
    rule Listing length (1.216, FRV-828; until then 8h when 100+ units circulate in 24h, else 24h)
    for the row's units at List at, with what they cost you and your units already listed (an "of the ..." variant's: your auctions of all
    the item's variants, as its buyers are; `FM.OwnListings`); or the
    one length of Settings > Marketplace > "Selling tab length" for every item (`tableSellLength`, `FM.SellLength`, 1.180,
    FRV-599: Automatic, the default, or 2, 8 or 24 hours). Only the Sell tab reads it: Min. price, the plan and Expected
    do not follow the setting
  * Deposit: the AH's calculator at the AH (`CalculateCommodityDeposit` for a commodity, `CalculateItemDeposit` of one
    auction times the units for an item sold per auction, FRV-234), else the estimate of `trade/Cost.lua`
* **Row tooltip:** the bank's units ("+40 in the bank"; the bags' are the Units column's, 1.152, FRV-551), the price levels of others now, the usual price, your cheapest auction,
  the units of others at or under your price, where the prices come from (a search n ago, or the latest snapshot),
  List at and why, Length and why, the deposit for 2h, 8h and 24h, how long the units take to sell at the measured rate ("about 6h at 40
  per 12h"), how many of your units sold ("Sold in the last 30 days: 9 of 12 (75%)", 1.234.5, FRV-1010, as in
  the item tooltip) and Profit (You get is the column's since 1.152). Click: select it for the post bar; Shift+click: link to chat; Ctrl+Alt+click: sticky;
  right-click: the menu (Watch item price..., Add to Favorites, Ignore, Show price history; no Snipe)
* **The listings panel** (1.193, FRV-734; the Buy tab's, `ui/Listings.lua`): the selected item's icon and name, Refresh
  (searches the item again, also a fresh price), where its listings are from ("Checked 0m ago · 34 listed, 5 yours", "34+
  listed" for the first part of a long list, or "Snapshot of 14m ago · not checked live", dimmed), then the listings,
  cheapest first. A stackable item: Price, Units, Total units (of others); an item sold per auction: Auction, Buyout, Time
  left; a variant's row: that variant's alone, as the Buy tab lists them. Yours read "yours", your cheapest is tinted blue
  * **A click on a line** sets the bar's price, as if typed: 1c under another's (an item sold per auction: at least 1s),
    yours at its own price, also from a snapshot's line. The post bar's guards apply to it (under half the cheapest asks
    once more; under what the units cost you it is checked, 1.247: Check price, below). Not while a post waits for its Confirm. A box with the cursor lets go of it
  * **Where your price stands**, under the list, with every change of the price: "34 units of others are cheaper than your
    price", "Yours would be the cheapest", "None cheaper, 4 units of others at your price", "Only your own auctions are
    cheaper". Over the last price of a long list's first part it says "At least ..."
* **A bag item right-clicked at the AH** (1.193, FRV-733; from any page since 1.247, FRV-1231): Selling comes to the front with
  its row selected, the variant's own for gear, whatever page showed, Blizzard's Buy, Sell and Auctions too (until 1.246 only
  from one of our tabs). A text in Selling's search that hides the item is cleared. With Settings > General > "Right-click an
  item while the AH is open" on "Puts it into Blizzard's Sell" (1.248, FRV-1239) Blizzard's Sell page shows with the item in
  its slot instead, from every page, and Selling selects the row behind it (one its search hides stays unselected). That
  page also stays when Selling is off (Settings > Tabs, Auctionator's tabs in its place) or has no row for the item, and for an item dropped on its slot,
  whose row is still selected behind it: the drop is told by `GetMouseButtonClicked` ("LeftButton"), or, when that names no
  button, by the item on the cursor (`C_Cursor.GetCursorItem`: Blizzard's page clears the cursor only after the call); when
  neither tells, Selling comes. `hooksecurefunc` on `AuctionHouseFrame.SetPostItem`, set once, after Blizzard's code. Blizzard's page searches
  the item itself and its answer prices the row (its first part of a long list only when it proved to come cheapest
  first); without one in 3 s the tab checks it, only while it shows. An item without a row in the table as shown
  (soulbound, ignored, filtered out), or the marketplace off: nothing is selected, without a message
* **The post bar** (the last two rows of the list). Its first line: the selected row's name, Units (a box, all by
  default; at the AH at most `GetAvailablePostCount`; **Max** right of it sets all of them again, 1.191, FRV-731), Price
  (gold / silver / copper, List at by default, as the row's one check gives it, until you type one or click a
  listing; since 1.224 it stays from then on, whatever else is searched), Length
  (8 / 24 / 2 hours; the row's Length as of that check, until you choose one). A late answer that moves the price or the length
  Post offers keeps it off for half a second. And one button that always sits in the same place. Its second line: what
  the button does or what the last post did (8 s), and right of it **Deposit**, **You get** and **Profit** for the
  units, price and length the bar holds, by the columns' rules (so they are the row's while nothing is typed): You get =
  units x price after the 5% cut, Profit = You get less what those units cost, green or red, "-" while no cost is known
* **One price check per row** (1.224, FRV-933), as Blizzard's Sell page makes one: a click on a row at the AH searches the item, unless its price is under a minute old, and so
  does the row after a post, once; Refresh checks again; nothing else does by itself (1.188,
  FRV-729), and each visit starts without a selected row. It goes through the search queue (`FM.SearchRequest`; which search: its rule, see Buy tab) and takes an empty answer of
  the item search as "none listed". The answer prices the row. **Post is grey** from the click until then (the line says what the check waits for, as
  on Buying), at most 8 s (`FM.CHECK_WAIT`, a fight not counted) or until two searches had no answer (1.182.2, FRV-726):
  then the last price known counts, and the line says in orange how old it is. After that Post stays on however old the
  price gets; the line says "Price checked 4m ago.", with Refresh right of the table
  * **Why it was grey at random until 1.223:** the button read "Check price" once the price was a minute old, and it follows
    the AH's throttle, which every search keeps busy for about half a second. So while Selling shows the sniper pauses
    ("Paused while Selling shows, so that Post stays ready. Another tab goes on.") and Undercut scan and the check of flips
    wait (`FM.SnipePageInTheWay`), the read of your own auctions waits until you leave Selling or have not clicked there for
    30 s (1.244, FRV-1041; `SELLING_QUIET`, `scan/OwnedList.lua`), and what the AH said once of a bag item's kind counts for
    the session (a stack just split or moved is "not loaded" for a moment)
  * **Post is the one button that follows the AH's throttle** (1.244, FRV-1041). Every other call of a click the game keeps
    while the AH is busy and sends in its turn; a post on a busy throttle may be lost without a word, and Blizzard's own page and
    Auctionator never send one then. So Post is grey while the AH is busy, from the moment it gets busy ("The AH is busy (its
    throttle): a moment."), and a click that still lands in that instant is told: "The AH was busy this instant: click again."
  * **A button that changed its meaning takes no click for half a second**, so a double click never answers a question: "Post at
    X?", Confirm (the AH's own warning is shown beside it) and the next row's Post after a post
  * Not yet verified in game
* **Check price** (1.247, FRV-1232; `Doubt` in `ui/sell/Post.lua`, `ui/sell/Ask.lua`): a price nobody typed (List at, or a click on
  a listing) that is under what the units cost you is not posted by a click or the action key. The bar's Profit is under zero
  then (a stack with only some units' cost known by those units); units without a known cost, or that cost nothing, are checked
  when the price is under half of the item's usual price, and without a usual price nothing changes
  * The button reads "Check price", the line "Under what it cost you (10g 20s 0c each)." in orange, and its tooltip, which shows
    without Shift, what you would lose. The guards above it still come first (a vendor pays more, units, gold)
  * A price typed into the boxes brings Post back at once, also one under the cost: it is yours until another row is selected
  * **A right-click on it** asks "Are you sure?" in a window of its own (never one of Blizzard's popups): units, item, price, bid,
    length, cost and loss, with Back and Confirm. Confirm posts exactly that from its own click; the AH's own question, when it
    has one, is the bar's Confirm as after Post. Back and Esc close it (it reads Esc itself, so the Auction House stays open),
    no key confirms. It closes by itself, nothing posted, when anything it shows changes: the row, price, length, bid, units,
    cost, your bags, a check that starts, a fight, another page, the AH closed. While the AH is busy Confirm is grey. A
    right-click on Post does nothing
  * "Check price before selling at a loss" (`tableSellCheck`, Settings > Marketplace, on) turns it off
  * Not yet verified in game
* **The calls**, from the `OnClick` of the button, or of Confirm in the window Check price opens, only, never from a timer or an event and never in combat:
  `C_AuctionHouse.PostCommodity(location, duration, units, unitPrice)` for a commodity, `PostItem(location, duration,
  units, bid, buyout per item)` for anything else (bid: nil, or with "Starting bid on the Selling tab" on what the bar's
  Bid box holds, 1.219, FRV-810: 1c to under the price, else Post says why; `GetItemCommodityStatus` of the first stack's
  `ItemLocation:CreateFromBagAndSlot`, `IsSellItemValid(location, false)`). When it returns `needsConfirmation` the
  button reads "Confirm" and the next click calls `ConfirmPostCommodity` / `ConfirmPostItem` with the same arguments
  (1.72.3: only while that bag slot still holds the item with its units, `C_Item.DoesItemExist` / `C_Item.GetItemID` /
  `GetAvailablePostCount`; bags sorted or a stack moved meanwhile drop the Confirm and nothing is posted; Post checks
  the slot's item the same way; while Confirm waits the bar's inputs are locked and show that post);
  Blizzard's own `AUCTION_HOUSE_POST_WARNING` popup (its Accept confirms only Blizzard's own pending post) is hidden
  at once (`StaticPopup_Hide`, `AuctionHouseFrame:SetDialogOverlayShown(false)`, also on the next frame)
* **After the click** (1.240, FRV-1039; `ui/sell/Sent.lua`) nothing waits for the AH's answer, as on Blizzard's page: the next
  row of the list as shown is selected (and searched), every row, line and box can be used at once, and one click after
  another lists your bags. Only while a post of several single auctions runs (the client makes them one by one) Post waits
  for the last of them, as Blizzard's page does, or until 10 s passed without a step; the line counts them down, and it ends
  as soon as your bags show the last one gone. No event of the AH names a post, so **only your bags tell what became of it**:

  | What is known | The bar says |
  | --- | --- |
  | the call went out | "Sent: 25 Light Leather at 2s 04c for 24h." |
  | an error of the AH came, of this post or of anything else | its words: "The AH says: ...". It decides nothing |
  | the game did not take the call at all (none of the throttle's events came with it; 1.244, FRV-1041) | "The AH did not take the click: click again.", at once; its row stays selected |
  | the units left your bags, however late (the item is watched for 60 s) | "Posted 25 Light Leather at 2s 04c for 24h." in green, and List at counts the auction from then on |
  | the units are still in your bags 5 s after the click (after the last auction that was made, for several) | "Light Leather is still in your bags: the AH did not take it.", with the AH's last error; they can be posted again |
  | the game blocked the call | "Failed to post Light Leather: the game blocked the call.", and its row is selected again |

  * Until one of these is known the units on their way are not offered a second time: Units holds what is left of the row, and
    a row with nothing left cannot be posted
  * Until 1.239 the tab waited up to 15 s for `AUCTION_HOUSE_AUCTION_CREATED`, took any error, any auction made meanwhile and
    the AH's closing for its answer, and then said "Failed to post" of units that went up all the same: the next click posted
    more of them
  * A message stays 8 s from when the bar first shows it; what a post did while another tab showed is there when you come back
  * The post is logged by `scan/Ledger.lua`'s hooks like one made in Blizzard's window
* **Guards**, each disables the button and says why: a single item under 1s ("the AH drops a cheaper post"), a price
  that nets less after the 5% cut than a vendor pays ("A vendor pays more"), the deposit over your gold, the AH's
  throttle not ready (`IsThrottledMessageSystemReady`), combat, the AH closed ("Open the Auction House to post"); a
  typed price under half the fresh cheapest listing, or an estimate nobody changed, needs a second click on "Post at <price>?" (within 10 s, with the
  same units, price and length)
* **The search queue** (`scan/SearchQueue.lua`): the sniper's paced search became a module both use: one search at a
  time (the next waits for the answer, at most 3 s), at least 0.65 s apart (since 1.200 the sniper's own follow the AH's
  pace, see Sniper), only with the AH's throttle ready, never
  in combat, for a deep scan or during a purchase, and over Blizzard's commodity Sell page and the Buy page of an item
  not sniped only for the row you look at (1.186; see Buy tab). While the sniper snipes its searches come first: a Sell tab
  search goes in the sniper's slot once the sniper has nothing to search or the request has waited 2 s (since
  1.168 up to 30 s while a sniped item is busy, FRV-615); until 1.147 the
  newest request replaced an older one, since 1.148 (FRV-97, the Buy tab) requests wait in a short list (see Buy tab)
* **Items with variants** (1.191, FRV-504, FRV-744; `trade/Variants.lua`; until 1.190 "type a price"): gear with
  "of the ..." variants (`FM.HasVariants`; gear never checked for them, `FM.SuffixUnknown`, when its link or the latest
  snapshot's listings have bonus IDs: `FM.IsVariant`) shares one item ID and one list at the AH, so each variant is a row
  of its own with prices of its own. A variant is told by the bonus IDs of the link (`FM.LinkBonus`)
  * **List at**, the best source first, never empty (`FM.VariantPrice`):
    1. the variant's auctions in a search newer than the latest snapshot, else in that snapshot: 1c under the cheapest of
       others, at least 1s, over the average of the variant's own prices of its last 7 days half way back to it (the list
       price, Price rules, The judged price, of 3 days at least; until 1.206 its usual price when over 125% of it),
       never under your own cheapest auction of it. A search's first batch without the variant proves nothing: the snapshot's
       listings count on
    2. none listed: your own auction's price
    3. its usual price: the median of its daily prices of the last 7 days (`r.gearDays`, Data format)
    4. an **estimate**, orange: the median of the other variants' cheapest auctions now, else of their usual prices, else
       the item's usual or last price; never under what nets a vendor's price after the cut. On the maintainer's data of
       2026-12-18 (the 20,197 variants of 1,492 items listed) it was 0.98 of the variant's real cheapest listing in the
       middle, between 0.54 and 1.43 of it for half of them: a starting point, as the tooltip and the bar say, so posting
       at an untouched estimate takes a second click ("Post at 47s 0c?"), also when the variant was listed since the bar took that price
  * A long list comes cheapest first and its first part may lack a dear variant, which proves only that it is not listed
    under the part's last price: an estimate is then never lower than that price and takes the other variants from the
    snapshot, your own auction of the variant counts as your auctions' last read has it (List at, above), and no text says
    that nobody lists it. A listing of the variant in the snapshot or an own auction in a read from before the search
    under that price is gone and counts for nothing
  * The row tooltip's Market part is the variant's: its Others now, usual price, the range of the other variants ("19
    other variants list from 13s 64c to 80s 0c.") and how many listings are left out because the AH did not tell their
    variant (a link whose name the client had not loaded)
  * Post goes only while the slot holds that variant, and takes the first stack of it. A bag link whose name is not
    loaded yet is a row without its suffix and with an estimate; the bags are read again each second, at most 10 times
* SavedVariables: `r.gearDays` (Data format). Verified in game by the maintainer's `qa1` of 1.72.5 (2026-11-28): `PostCommodity` and
  `PostItem` from the Post button's click. Not yet verified in game: the confirm (`needsConfirmation`,
  `ConfirmPostCommodity` / `ConfirmPostItem`) with Blizzard's popup hidden, the multisell events of a post of several
  single auctions, what the checks before a post returned (`IsSellItemValid`, `GetItemCommodityStatus`,
  `GetAvailablePostCount`), the item search in the forms of 1.196.5 (`searchLog` tells) and the hook on `SetPostItem`
  (`docs/forever-api-notes.md`). Tests `sell_test.lua`, `selllistings_test.lua` (the panel, the bag click and Check price in
  the whole AddOn)

## Auctions tab (1.86, FRV-136: ui/Auctions.lua)

Your auctions of the character you play, one row per auction: since 1.218 (FRV-808) the tab "Cancelling" of the Auction
House window (`ui/ah/AuctionsPage.lua`), until 1.217 a tab of the marketplace; below still "the Auctions tab". It is built from what
ForeverFreeMarket records anyway (no second ledger): the last read of your auctions at the AH, your posts since, what those
reads saw sold or gone, what the AH tells you while you are online (that an auction sold or expired), your last visit
to a mailbox and the full views of the AH (deep scans, the Battle.net feed's snapshot, searches of the item).
Blizzard's own Auctions tab is the reference (1.88.1, the maintainer's in-game test of FRV-51).

* **Rows:** every running auction of the last read of your auctions (each visit to the AH reads them, and again after
  each post or a word of the AH) and every auction posted since (an item post of 5 is 5 auctions of one unit), plus the
  sold and expired ones you have not collected yet. A cancelled auction is not listed; ignored items are listed too
  (they are yours). A sale that two reads logged (a read between them came back without it) is one row; a part of a
  stack that sold while you were away is a Sold row of its own, also when its sold row was gone before your next visit
* **Columns:** Item | **Time left** | **Price** (per unit) | **Units** (all your running units of the item in
  the tooltip, a column Total until 1.217) | **Undercut** | **Ahead** | **Lowest** | **Profit** | **Cancel** (1.88, a ban icon in each running row, see Cancelling
  below)
  * **Time left** counts down from the seconds left the AH gave at the read (an auction posted since: its post time
    plus its length, 2/8/24h), redrawn every 30 seconds; "?" when the AH gave none. An ended auction shows only what is
    known, never a guess:
    * **Sold** (the whole row green, as in Auctionator's Auctions tab): the AH lists it sold, a read found it gone
      before it could run out, a part of it was bought, or the AH told you it sold (the chat line "A buyer has been
      found for your auction of ..."). Listed while its money is on its way, as Blizzard's list shows it, and after that
      until you open your mailbox: once you opened it after the money came, the money is in your hands and the row goes.
      A sale a read found already gone (its money sent between that read and the one before) is listed only while you
      opened no mailbox since the read before: a visit in between may have taken its money (1.88.2). The AH's word of a
      sale turns a running row only when it came after the last read of your auctions: at the AH the read a moment
      after a sale lists the rest of the auction running and the sale as its own Sold row
    * **Expired** (red): the AH told you it expired. Listed until you open your mailbox
    * An auction whose time ran out with no word of how it ended (you were offline, or the AH's word is not tied to it)
      is not listed; your next visit to the AH reads what became of it. The default sort is Time left with the running
      ones first, the longest first, then the ended ones
  * **Undercut** / **Ahead** / **Lowest** come only from a full view of the item's auctions: the latest snapshot (your
    deep scan, or the Battle.net feed's when it is newer) or a search of the item at the AH newer than it (the Undercut
    scan below; a long answer's first batch counts too when it is sorted by price: it holds the cheapest listings).
    Ahead = the units of others that sell before yours: those under your price and, at exactly your price, those the AH
    sells first (1.227, FRV-1005; in brackets their auctions, where the view tells them: a snapshot, or an item sold per auction; "+" when there may be
    more). Lowest = the cheapest unit of others. Your own auctions never count, and each of several at one price has its own
    Ahead. Nothing on an ended row
  * **Undercut** (1.233.1, FRV-1142) = **Yes** when at least one unit of somebody else is known to sell before yours: a lower
    price, or exactly your price and listed after yours. **No** only when nobody sells before yours. **"?"** when nobody is
    known to, but others are at your price and the view does not tell the order (below), or the first part of a long answer
    ends before your auction; Ahead ("0+") and Lowest stay shown then. Cancel undercut, its number, the footer, the sort and
    the Undercut scan's result go by the same Yes
  * **At exactly your price** the AH sells the newest auction first, and a newer auction has a higher ID: a search of an item
    sold per auction tells which of the others stand before yours. A stackable good's answer (one row per price), a snapshot
    (no IDs) and a row of the AH that holds yours and others' do not tell it: Ahead then counts what is known with a "+"
    ("0+", never a plain 0). The tooltip tells the three apart: "At your price: 2 were listed after yours and sell first, 3
    sell after yours, 4 whose order is not known", and whether the Undercut scan can tell it: of a stackable good it cannot
  * **"?"** (1.227, FRV-1016): no view tells of this auction. A search of an item sold per auction counts only when it lists
    the auction itself, by its ID: a search on its way while you post comes back without it. A view without IDs counts from
    the minute after the post on (posts are stamped with their minute), a stackable good's search in that minute when it
    shows as many units of yours at the price as you have running there. And a view that knows nobody before yours is good for
    5 minutes, since others go on posting: then Undercut, Ahead, Lowest and Sells in say "?" and the tooltip what it was ("Not undercut
    12 min ago"). A Yes, also one at the same price, stays, grey and with its age ("Yes 12m") once its view is over 5 minutes old (1.242, FRV-1040; an hour before). While an Undercut scan runs, each row turns from "?" to
    its answer as soon as its item was searched; the tooltip says why a row says "?" and which view it has
  * An item whose "of the ..." variants share its listings (gear) is judged on the listings of your auction's own
    variant only, read from your auctions at the AH: a search tells each variant's listings, a snapshot the cheapest of
    each variant and how many there are ("1+" when more of it may lie under your price). "?" until the read told your
    auction's variant (an auction posted since: the read after it), and while listings whose variant is not known yet
    lie under your price and none of your variant is known to sell before yours (the Undercut scan tells). The Battle.net feed's snapshot counts your own
    auctions too (every character's); they are taken out by the last reads of your auctions (1.225.3, FRV-911,
    `FM.OwnInFeed`). When your own is the variant's cheapest and the count says that others list it, a dearer one of yours
    reads "?", never undercut: the snapshot does not tell their price. So it does while the cheapest has the price of an
    auction of yours of the item that was cancelled, sold or gone after the snapshot: the log of events does not tell that
    one's variant
  * Its name has the "of the ..." (1.191, FRV-744; `FM.VariantName`: the client's name of the item string with the
    auction's bonus IDs) once a read of your auctions told it, else from the AH's notification of its end; the table's
    search finds it ("eagle"), as on Sell
  * **Profit**: what the auction brings after the AH's 5% cut, less what its units cost you: what they left your bags
    with when you posted them (else what the units you hold cost, as on the Sell tab); looted units cost nothing
    (1.105, FRV-395), so a looted-only auction's Profit is all it brings; red = a loss, "-" when no cost is known
* **Tooltip:** time left and where it comes from, the state of an ended auction (when a sold row's money comes, or
  that it waits in your mailbox; that a sale the AH told of may be a part of a stack), "Running: 20 of the item" (your
  running units of it), when it was posted and for how long; Market: others' units at your price, before and after yours
  (with those under it when there are both), and, for an undercut auction of an item without variants, **Repost at** (the Sell tab's List at on the same view; "hold" when it would sell under what the
  units cost you) and **Sells in** (1.88, see Cancelling below), with the view's source and age; Money: what it brings
  and its cost; for a running auction **If you cancel**: the deposit, which the AH does not return, and what the
  AH charges to cancel it when someone has bid on it; for an ended one the deposit it lost. Price, Units, Undercut,
  Ahead, Lowest and Profit are the columns' and left the tooltip in 1.152 (FRV-551)
* **Footer:** "1-20 of 34 auctions", then how many run (their units), how many are undercut, sold and expired, when your
  auctions were last read and how old the latest snapshot is. Their gold left it in 1.251 for the text over Cancel undercut
* **Total on AH: 317g 5s 6c (incoming 84g 17s 5c)** (1.251, FRV-1127, `ui/AuctionsCancel.lua`; only the idea of Auctionator's
  line): at the right end of the search box's row, over Cancel undercut. The total is what all your running auctions bring at
  their price (one with a bid only at its bid), before the AH's cut; incoming the money of the sold ones until you open
  your mailbox, after the 5% cut. Every auction counts, also one the search hides. Nothing sold: no brackets; nothing
  running: "Total on AH: 0c (incoming ...)"; hidden until your auctions were read once. Its tooltip: how many run and sold,
  and how much of incoming is still on its way and how much waits in the mailbox
* Click: search the item at the AH; Shift+click: link it; Ctrl+Alt+click: a sticky tooltip; right-click: the menu (no
  Snipe: it is your own auction)
* Only the character you play; your other characters' auctions are not listed (their reads are kept, a later change
  can add them)

### Cancelling (1.88, FRV-51: ui/AuctionsCancel.lua)

Cancelling your auctions works only at the Auction House and never in combat, one auction per click, as Blizzard's own
Cancel button does. A cancelled auction's deposit is not returned (an auction that expires loses it too) and its units
come back by mail; a new listing pays a new deposit. Only the idea of Auctionator's Cancelling tab, none of its code.

* **The ban icon** (the last column, in each running row): cancels that auction at once, also while the AH is busy (its
  message throttle; 1.227, FRV-1007), which until 1.226 greyed the icons, so with a
  search on its way most clicks did nothing. One look per state: **red** it can be cancelled, **orange** a bid's second click
  waits, **yellow dots** its cancel is on its way, the **whole row dimmed with "Cancelled"** once it is cancelled (until it
  leaves the list), **grey** it cannot be cancelled: away from the AH, in combat, until the Undercut scan that starts by
  itself when the AH opens is through (below), when the AH does not let you (it sold or
  ended) and for an auction posted since the last read of your auctions (the AH gives it its ID in the read that follows, a
  moment later at the AH); its tooltip says why. When someone has bid on
  the auction the AH charges for the cancel: the first click names the cost in chat and the icon turns orange, a
  second click within 10 seconds cancels, at that charge only: it is read again at the click, and when somebody bid once more
  meanwhile the chat names the new charge, nothing is cancelled and the next click counts (1.242, FRV-1040). A click cancels only the auction that was under the pointer when you
  pressed the button (1.91.3): when the list draws again before you release it (a search's answer, the time left
  ticking) and puts another auction there, nothing is cancelled and chat says so; click again
* **Cancel undercut** (above the list, right): each click cancels one auction, the first row of the list as you see it
  (your search and sort) that is undercut by a view of the AH of the last 5 minutes (1.242, FRV-1040; an hour before), then the next, until none
  is left. A row whose Yes is older it leaves alone, since the others may be gone and a cancel costs the deposit: the button
  counts those apart, "Cancel undercut (2, 1 old)", its tooltip and the chat say "1 older than 5 minutes: scan first."
  Undercut scan makes them count again; the row's own ban icon cancels one whatever its age.
  The button counts exactly these: rows on their way, cancelled ones and those a search in the table hides are not in the
  number (with a search on its tooltip says so), nor are those whose Undercut is "?"; with none chat says why. A bid on it asks once more, as above. Sort by the
  Cancel column to see them first
* **When you open the AH** (1.227.2, FRV-1007) the ban icons and Cancel undercut stay grey while your auctions are read and
  the Undercut scan checks them, their tooltips say how far it is; when it is through they turn red, once, and stay red:
  neither a later scan nor any other search greys them again. A click on Undercut scan stops it, and they are red at once.
  When nothing comes for 30 seconds (the time a deep scan takes apart, ours or Auctionator's) they turn red too; Auctionator's
  scan counts for the first 3 minutes of the visit at most (1.244, FRV-1094: one that never gets an answer kept them grey until
  you left). With "Undercut scan when the AH
  opens" off nothing is waited for
* A cancel does not wait for the answer to the one before it, nor for the AH's message throttle: the game keeps its message
  and sends it as soon as the AH takes one. It keeps only one: of five cancels in a second four were lost (seen in game on
  20 Dec 2026). So while one waits there the next click sends nothing, and chat says "The AH is sending your last click: again in
  a moment." (1.244, FRV-1041). Cancel undercut's tooltip shows how long the last cancel took:
  its wait for the busy AH, the AH's answer and the throttle ready again
* **While a cancel's outcome is not known** (1.240, FRV-1039; `scan/OpenCancels.lua`) its row keeps the yellow dots, and a click
  on them sends nothing: "Already cancelling: its cancel is on its way." Only the AH's word on that auction, however late,
  or a list of your auctions asked for after the click ends that:

  | What comes | The tab and chat |
  | --- | --- |
  | the AH's word that this auction is cancelled | the row reads "Cancelled" and leaves the list |
  | nothing for 15 s | "No answer yet to the cancel of Light Leather: your auctions are read again to see." |
  | an error of the AH, which names no auction | "The AH says: ... Maybe about the cancel of Light Leather: your auctions are read again to see." |
  | a message the AH dropped, it does not say which | "The AH dropped a message, maybe the cancel of Light Leather: ...", unless that cancel is known to have gone out |
  | a list without the auction | it is cancelled: the row leaves |
  | a list that still has it | "Light Leather is still in your auctions: its cancel has not gone through. You can cancel it again.", the icon is red again |
  | the AH's window closes, `/reload`, a logout | nothing: the cancel stays open and the next visit's list tells |
  | the game blocked the call | "Failed to cancel Light Leather: the game blocked the call.", the icon is red again |
  | the game did not take the call (none of the throttle's events came with it) | "Light Leather: The AH did not take the click: click again.", at once; the icon is red again |

  * An auction with an open cancel that left the list is **never logged as sold** without the AH's word (until 1.239 one
    cancelled just before the AH closed was): it is logged as cancelled, or, when it could have run out or an hour passed
    (a sold auction is listed that long), as ended, and its mail tells
  * Until 1.239 an error of any other request, 15 s or the closing window said "Failed to cancel", or "It was not cancelled:
    click again", of cancels that went through
* Your clicks come first: while a cancel is on its way, and 1.5 seconds after a click on this tab (one on a grey icon does not count), the Undercut scan, the live
  check of flips and Buying's Check all send nothing, then they go on where they were
* After a click on a ban icon, and when a cancel is answered (also one of Cancel undercut), the rows stay where
  they are while the pointer is over the list (1.88.2; the answer since 1.88.3): a
  cancelled auction's row keeps its place, dimmed, so the rows under it do not move up under the pointer and
  your next click hits the auction you aimed at. The list draws again when the pointer leaves it
* **Undercut scan** (above the list, left): searches each item of your running auctions once at the AH, one after
  another through the search queue the sniper and the Sell tab share (the row you look at on Selling or Buying goes first), so
  Undercut and Ahead are fresh, per variant for gear. It runs by itself each time you open the AH, once your auctions
  are read ("Undercut scan when the AH opens" off, Settings > General: only its button starts it, 1.173, FRV-596); its progress is on its button ("Undercut scan 3/9"), a click runs it again, a click while it runs stops it,
  and its tooltip says what the last one found: how many items came in full, and in orange (1.91.3) the items whose
  answer came only as its first part with all of it under your price (Ahead counts those listings only, more may lie
  under your price) and the items that got no answer (their Undercut and Ahead are from an older view)
* **Sells in** (the tooltip): how long Ahead plus your auction's units take to sell at the rate the item sold lately
  (the units per 12h behind C/24h), "in time" or "not in time" against its time left; "never" when none sold lately,
  "not measured yet" when too few scans saw its sales
* No line of text above the list: what fails (and a bid's cost) goes to chat; a successful cancel is Blizzard's own
  "Auction canceled." line. A cancel is logged at once, also when you close the AH before your auctions are read again,
  and its row leaves the tab when the pointer leaves the list. When units of a stack sold between the last read and
  the cancel, the next read of your auctions moves them from cancelled to sold (1.91.3; for a stack it comes a few
  seconds after your last cancel)

### The action key (1.222, FRV-505: ui/ah/ActionKey.lua)

One key presses the main button of the tab of ours shown in the Auction House window: Buy on Buying, Post on Selling, Cancel undercut on Cancelling.

- **The key** is the setting `ahKey` (Settings > Marketplace > Marketplace and Auction House ("Table" until 1.234.1), "Action key at the AH", for every character), a key as the bindings name it: "SPACE" by default, "NONE" without one, a broken value reads as the default. Its button takes the next key pressed with Alt, Ctrl and Shift as held; a modifier alone goes on to the game; Esc, a click elsewhere, a fight and leaving the page keep the old one; a right-click leaves none. In combat it does not listen (`SetPropagateKeyboardInput` is restricted there)
- **When it is ours:** a priority override binding (`SetOverrideBindingClick`) on a hidden button, only while one of the three pages shows at the open AH, out of combat. Blizzard's pages, Auctionator's, a closed or hidden window and a fight clear it (`PLAYER_REGEN_DISABLED` comes just before the lockdown), so the key keeps its own action there; `PLAYER_REGEN_ENABLED` sets it again when a page still shows. A changed setting works at once
- **A press** runs the shown button's own `OnClick`, so every check, and a second press where a click asks for one, is the click's. The press acts, not the release, and a key held down counts once (a press within 1 second of the last one without a release between them is the same press). A greyed button does nothing, nor does a press while a text box has the keyboard
- **A blocked call:** `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` naming ForeverFreeMarket during a press, or naming one of the calls a press makes within half a second after it, switches the key off until `/reload`; the chat says so once. The buttons go on working: `trade/Purchase.lua` does not end buying for it (it does for a click's), and a post or a cancel whose call was blocked is said to have failed at once: that one is known
- The tooltips of the three buttons name the key while there is one
- Not verified in game yet: that the client takes `PostItem`, `PostCommodity`, `PlaceBid` and `CancelAuction` from such a binding (`docs/forever-api-notes.md`)

## Items tab (1.84, FRV-77: trade/Database.lua, ui/Database.lua; "Database" until 1.88)

Every item ForeverFreeMarket has prices for (deep scans, the Battle.net feed, your AH searches: `R.items`; and the Market
Data's items, 1.245, FRV-817, whose names come from the client and are not saved), whatever its
profit, to look any item up by name. Ignored items are listed too, marked "(ignored)". The tab is the last of the
Overview group; its tooltip says what it holds.

* **The list** (1.89, FRV-328): a dropdown right of the search box picks what Items lists: **All items** (the
  default), **Watchlist (n)** ("Watchlist (5, 2 met)" while watches are met), **Favorites (n)** or **Ignored (n)**.
  Each list is the tab it was until 1.88 (Favorites, Watchlist and Ignored, below), with its columns, rows, sort,
  search text, tooltips, right-click actions, footer and Gear view; each entry's tooltip is the old tab's. The list
  shown is saved for the account (`settings.tableItemsList`, "all"); a change starts from the first row. What opened
  those tabs opens Items with that list: the Watchlist link of a watch's chat line, `/ffm watchlist`, the old saved
  tab. An item opened from outside always shows among All items

* **Filters:** the search box (part of the name, any case), **Rarities** (the tab's own selection, saved like the other
  tabs' in `tableRarities.database`) and **Level** (the required level, 1 to 60 by default, for the session). An item
  whose quality or level the game has not told yet stays listed
* **Columns** (10 since 1.138, FRV-486: the maintainer's order and headers; 12 with Lvl and Vendor until 1.137, whose
  headers ran into each other): Item 258 px, Type / Slot 104 (gear its slot, a weapon its kind, else its subtype,
  from `C_Item.GetItemInfoInstant`), Price 88 (the cheapest unit price of others now: `FM.FreshUnitPrice`, the item
  tooltip's, your last search when it is newer than the snapshot), 7d Avg 88 (the usual price, `FM.UsualPrice`: the
  median daily low of 7 days; "Usual" until 1.137), 7d Diff 68 (the usual price against the one of 7 days before,
  green up, red down; "Trend 7d"), On AH 70 (yours in brackets), C/8h 54, C/24h 64 (grey from the 3 day window), Bags
  54 (this character's bags and bank; "You have"), Last seen 84 (since it was last listed: its newest record or search
  with a price, else its newest daily rollup; "-" beyond 60 days). They fill the window's 932 px (it has one width).
  Each sorts; by name by default; a sort saved by a column that is gone (Lvl, Vendor) starts by Item (`SortState`:
  the saved sort follows its columns only while all of them are there). Every header fits its column with its sort
  arrow: its text in `GameFontNormal` (Friz Quadrata at 12 px) as the font file's advances give it, taken 20% wider
  for the client's rounding, plus the arrow and its gap (14 px), the header's inset (2) and the button's (4);
  `database_test.lua` checks it with the advances. A long item name ends in "..." (the tooltip has it whole)
* **Row tooltip:** the item (required level, "Vendor:" what a vendor pays (the type in full until 1.151: the Type
  column shows it, FRV-551), `FM.VendorPays`: the
  client's answer, else the one kept for a deposit; "Vendor pays:" until 1.137), the market (cheapest now, usual price, the
  trend with the usual price of 7 days before, On AH, C/8h, C/24h, last seen with its date) and what you have. Under the
  item **Drops from** (1.215, FRV-800, `FM.ItemDrops`, `FM.TipItemDrops`), with other players' counts (Farm, above:
  Forever Drop Tables Data installed and its setting on): up to three mobs, the best chance first, as "Flesh Eater,
  Duskwood  1 in 20 kills, by 100 looted corpses", then "and N more" and the counts' credit. Only mobs with a chance
  (20 looted corpses and 3 drops, as Learn's dropped patterns) are listed and counted in N; mobs of one name in one zone
  are one. An item more than 20 mobs dropped, with a chance or not, says "Drops widely, from 57 mobs. The best:" and names
  three. Name and zone are QuestieDB's in the client's language, else the counts' name and the map they killed it on.
  Nothing for any other item, and no line that says so. The Watchlist, Favorites and Ignored lists show it too, under
  what the item's best use says (not their Gear view, which has Upgrades' tooltip); on all four it belongs to the
  section Item of Items (Settings > Tooltips). Click
  opens the item on the Buy tab; Shift+click snipes as on Favorites (the item's best use among
  Craft, Flip and Learn), else links it; Ctrl+click opens its recipe where its best use is a craft; Ctrl+Alt+click makes the
  tooltip sticky; right-click: Add to Favorites, Ignore, Snipe (where Shift+click snipes), Watch item price..., Track, Show
  history
* **Speed** (the maintainer's data of 2026-12-02: 7,674 items): the rows are made once per data change (21 ms); the
  numbers of every row parse its records once (`FM.DatabaseNumbers`, the same functions as the other tabs, with the
  records passed in), about 3 s of work in all, done 6 ms per frame, again whenever the latest snapshot or the day
  changes; a row on screen is worked out at once when its numbers are older than the data. Since 1.138 (FRV-485) the
  pass runs in the background: 5 s after login (`LOGIN_DELAY`) and after every saved deep scan or feed import
  (`FM.DatabaseStartPass` from `FM.OnDeepScanSaved`), each with its trigger of Auto-refresh ticked (1.184, FRV-721), else
  for Refresh and the first view of a session, and Refresh glows on newer data (`FM.DatabaseWaits`);
  it waits (`Held`, every 0.5 s) in combat, while a deep scan is read or saved, the feed is imported or another pass
  runs (the trade pass, after login the session's first one before it, 1.179, FRV-569; Farm's, Pawn's scoring), and not
  at all while the marketplace is off. So the tab opens on
  numbers worked out already, never under the loader; the footer says "prices of n of m items worked out..." while
  the pass runs. The numbers stay in memory, never in the saved variables. No incremental pass (measured on the
  maintainer's data of 2026-12-10, 7,795 items, 3.25 s a pass: 7,265 items were listed in the latest snapshot, so
  their price and On AH change with each snapshot, and C/8h and C/24h count records up to now, so any item with a
  record in the last 3 days changes with time; the rows that could be skipped exactly took 0.2% of the pass). Sorting
  all rows takes about 30 ms and is kept until the rows, levels, numbers or (for Bags) your bags change; typing
  filters the sorted list (2 ms). The required level and vendor price of items the game has not loaded are asked for
  25 per frame while the pass runs
* **Open item in Forever Free Market** (Ctrl+LMB by default, 1.198; Ctrl+Alt+click until 1.197) on any item opens the
  marketplace on this tab with the item found: its name in the search box, its row lit and scrolled into view, listed
  whatever Rarities and Level say until you type in the search box (an item without prices: the empty list says so). Where it
  works and how it is changed: *The clicks on an item anywhere*, above. With Items hidden (Settings > Tabs) it opens nothing
  and says so in chat ("Items is hidden: Settings > Tabs")
* SavedVariables: `settings.tableRarities.database` and `settings.tableItemsList`; nothing
  else is saved

## Upgrades (1.53, FRV-202: trade/Upgrades.lua; the tab since 1.54)

The logic of the Upgrades tab (Epic FRV-190; the tab and its buy window below): the gear of the latest snapshot that
the logged-in character can wear and that beats what it wears, scored live by
[Pawn](https://www.curseforge.com/wow/addons/pawn) (optional; every Pawn call of ForeverFreeMarket is in this file, each in
`pcall`, Pawn's globals read only when called). No score is saved: a score depends on the character, its gear, its level and Pawn's scales, and Pawn needs the
item's data, which a scan of 100,000 gear auctions cannot wait for. The results are kept for the session.

* **Rows** (`FM.UpgradeCandidates()`): one per gear item and bonus key of the latest snapshot's gear variants (Gear
  variants, above), at its cheapest listing that can still run (snapshot age up to 30 min / 2 h / 12 h / 48 h for the
  time left short / medium / long / very long) and its auctions summed; never trinkets (Pawn scores none), shirts,
  tabards, bags, quivers or ammo. None while the latest snapshot has no gear data. Once its item is loaded
  (`C_Item.GetItemInfo` of `FM.GearLink` at the character's level) a row has its link and name (with the suffix),
  rarity and required level
* **Wearable:** dropped when Pawn says the class can never use the item type (`CanEquip == false`: for a hunter wands,
  maces, plate, shields), when the game says it cannot use it at or under its level (`C_PlayerInfo.CanUseItem`: a
  class-only item, a weapon skill not trained), or when it is unique and the character wears it. An item above the
  character's level stays (`tooHigh`), the tab's level range decides
* **Score** (`FM.UpgradeScore`): `PawnGetItemData`, then one `PawnIsItemAnUpgrade` for every visible scale: per scale
  the upgrade % (a fraction; Pawn handles rings against the weaker one, the ranged slot, the
  armor type by class and level, and calls under 0.5% no upgrade; one- and two-handers against each other are
  ForeverFreeMarket's own since 1.159, Both hands below), none for an upgrade without a number (an empty slot, or worn gear
  worth nothing on the scale, told apart by what you wear since 1.225.6, FRV-884), the item it replaces, the item's value on that scale (unenchanted, the one the % is made of) and the gain: the value
  above the replaced item's, `value * pct / (1 + pct)`, or the whole value without a %. No upgrade for any visible
  scale = no row; no item data from Pawn yet = again a second later, up to 5 times
* **The scale** (`FM.UpgradeScale(name)`): the one asked for when Pawn shows it, else Pawn's first visible scale (Forever
  has no spec detection in Pawn: the player ticks the scales to show); none without Pawn, before Pawn is ready or
  without a visible scale. Every visible scale's result is kept, so switching the scale (the Spec dropdown, FRV-205)
  scores nothing again
* **Work in slices** (`FM.EnsureUpgrades(filter)`): only the rows inside the filter (required level range, rarities) are
  loaded and scored, within the frame's shared time (`FM.FrameTimeLeft`, 8 ms under the loader, else 4; 6 ms of its own
  until 1.175); the table follows every 0.5 s. `FM.UpgradeRows(filter)` returns the scored upgrades for the filter's
  scale, also while more are being scored
  * **What is loaded** (1.176, FRV-571): each gear item's required level and rarity are kept over sessions
    (`ForeverMarketDB.gearInfo`, below), learned when the scoring or the Items tab reads an item. A row whose item's are
    outside Level or Rarities is done at once: not loaded, not scored. Favorites and ignored items are worked whatever
    they are (the Gear view shows them). A variant whose own level or rarity differs from its item's marks the item as
    varying: its rows are loaded always and go by their own. The rows known to be inside come first, then those of items
    nothing is known of. The first run after a client patch, with nothing kept, loads every item's data and takes as long as the
    client needs for them
  * The **counter** ("611 / 3,338") counts only the rows that can matter, those inside and those not known yet, and
    never goes back within a run
  * **Slots** is no part of it: the typical price, the 100% of Cost-Benefit, set bundles and weapon pairs are worked out
    over the rows of every slot, so a slot left unscored would change the numbers of the others
  * **Waiting for item data** (1.176, FRV-572): an item the client does not have (`C_Item.IsItemDataCachedByID`) is asked
    for once for all its rows, 25 items a frame, 100 open at once (`LOADS_PER_SLICE`, `LOADS_OPEN`), and its rows are read
    when its event comes (`ITEM_DATA_LOAD_RESULT` or `GET_ITEM_INFO_RECEIVED`), about one `C_Item.GetItemInfo` per row. Without
    an answer it is looked at and asked for again after 10 s, then after 20, 40, 40 and 40 s more (`LOAD_WAITS`). It is given up
    when every request stayed without an answer (150 s), or after two (30 s) once the client has answered nothing at all for
    10 s; `success` false leaves its rows out at once. A later answer or Refresh takes a given-up item up again. Until 1.175
    each row was read again every second and left out after 10 s: on the maintainer's data 4,302 and 4,998 rows of two
    runs (`/ffm perf`, 2026-12-16)
  * Measured outside the game on his data (28,111 rows, 3,338 inside Level 7 to 13, 200 answers a second): 6.3 s and 900
    items asked for with the levels kept, 36.9 s without; 1.175 took 29.6 s and scored 2,002 of the 3,338. Not yet
    verified in game
* **Stale:** an equipment change, a level-up and Pawn's own reset (`PawnResetTooltips`, called when a scale or option
  changes) throw the results away (a second later); a new snapshot keeps the scores of the rows it still lists
* **Cost-Benefit** (`FM.CostBenefit(rows)`, trade/CostBenefit.lua since 1.252): typical = the median price of the rows; gain / (price + typical), as a whole
  % of the best row (100; a row above 0 at least 1). The benefit is the value gained, not the %: 40% of a ring worth 12
  is +4.8, 30% of a chest worth 40 is +12. The typical price added keeps a 3% upgrade listed for 2s from being the best
  deal by far and pushing every other row under 15%: a row far cheaper than usual is ranked by what it gives, a row far
  dearer by what it gives per gold. It is worked out over the rows after the level and rarity filters and before the
  name search, so typing a name changes no number
* **Gear you own** (1.55, FRV-206; never a row since 1.154, FRV-605): the weapons and armor in your bags, your bank and
  the account bank are candidates too, next to the AH listings, one per item and suffix (bonus key) at the nearest
  place: bags, then bank, then account bank. Equipped items are never candidates: Pawn compares against them. Since
  1.154 they are only a set bundle's free pieces (Set, below) and, since 1.159, the other hand of a weapon while you wield a
  two-hander (Both hands, below): scored by the same code with the same cache and the same staleness rules while Set is
  checked (the other hand always), never listed as rows of their own (from 1.55 to 1.153 "Owned" listed the ones
  that are an upgrade, "(bags)" after the name and a green "owned" price). Where they come from (`trade/sources/Owned.lua`,
  `scan/Characters.lua`):
  * the bags: read live, slot by slot (`C_Container.GetContainerItemInfo`'s `hyperlink`), again after every bag change;
    nothing is saved for them
  * your bank: read while it is open (when it opens and after every item move, the same reads as its counts for
    Picks), saved as it closes from that last reading, never from a read as it closes (`R.gearBank[char]`, the same way
    and at the same moments as `R.bank`), so it is known after a `/reload` and a new login without opening it
  * the account bank: read while the bank is open and Blizzard lets the character view it, saved at each read
    (`R.accountGear`, once per realm bucket, next to `R.accountBank`)
  * kept as item key and variant (`FM.GearVariant` of the item's link: its suffix), "key/variant"; the format is under
    Data format
  * not in scope: gear on your other characters (it has to be mailed first, and soulbound gear cannot move at all)
* **Gear you own has no price:** Cost-Benefit and its typical price stay the AH rows' own (`FM.CostBenefit` gets the AH
  rows only), so owning something never changes a number of the listings, apart from a weapon's other hand (Both hands,
  below); with Set (FRV-289) a set bundle with a piece
  you own costs only its listings, and when it is the best deal its 100% moves the listings' Cost-Benefit

### The Upgrades tab (1.54, FRV-203, FRV-205: ui/Upgrades.lua)

The last tab of the group "what next" (Learn, Farm, Upgrades; Profit is the last tab since 1.72, FRV-25) (`/ffm upgrades`, or the key `U` and the tab): the rows above, one per item and suffix.

* **Columns:** Item (the name with its suffix, in its quality color), Slot (the game's name of it; sorts in the
  character sheet's order), Lvl (the required level, red above yours), Price (always gold, silver and copper,
  "1g 33s 15c"; red when it is more than your gold), Upgrade (Pawn's %, rounded as Pawn's tooltip shows it, "<1%"
  under 1, "999%+" from 1000% on, where you wear nothing and where what you wear is worth nothing for your spec (1.226.5,
  FRV-960; "empty slot" and "+79.9 pts" until then): the last two have no % and sort above every %, among themselves by the
  points they add; a weapon's counts both hands, below), Cost-Benefit (the default sort,
  largest first; the best row of the list is 100%). Header tooltips say what Upgrade and Cost-Benefit are
* **Filters** right of the search box (their tooltips while Shift is held): **Level** [min] - [max] on the required
  level, your level - 5 to your level + 1 (within 1 to 60) until a `/reload` or a level-up, not saved; **Rarities**
  (checkboxes in their quality colors, Uncommon to Legendary by default, saved in `settings.upgradeRarities`, quality ->
  checked); **Slots** (one checkbox per slot, all by default, "Slots: 3" while not all are checked, saved in
  `settings.upgradeSlots`: an equipLoc set to false is not listed, one set to true is, one without a value takes its
  default; since 1.109, FRV-358, Thrown is unchecked by default for a Hunter, whose shots need a bow, gun or crossbow
  (with a thrown weapon only Throw is left, while Pawn scores the weapon as an upgrade by its DPS): the default is read
  for the character logged in (`UnitClass`); a check or
  uncheck that differs from the default of the character logged in is kept as true or false and wins over any class's
  default, one that equals it keeps nothing (since 1.118, FRV-403); the Thrown entry's tooltip says why for a Hunter,
  and so does the dropdown's); **Spec** (the scales Pawn shows for this character, in
  Pawn's order, only while it shows more than one; saved for this character, a scale Pawn no longer shows falls back
  to the first one; its entries and its selection name the spec only, "Marksmanship" for Pawn's "Hunter:
  Marksmanship", since 1.78, FRV-244: the prefix of the player's class name and ": " goes, the class's name as
  `UnitClass` gives it or as `C_CreatureInfo.GetClassInfo` does, the one Pawn's names use; a custom scale without
  that prefix keeps its full name; the footer keeps Pawn's full name); **Upgrade** (1.78, FRV-244, below; checked by
  default, saved in `settings.upgradeOnly`); **BIS** and **BCS** (1.154, FRV-605, below: the best
  of each slot among the AH upgrade rows, BIS by Upgrade, BCS by Cost-Benefit; BIS checked by default, saved in
  `settings.upgradeBIS` and `settings.upgradeBCS`); **Set** (1.100, FRV-289, below: the item set bonuses; checked by
  default, saved in `settings.upgradeSets`). The row right of the search box: Level, Rarities, Slots, Spec, Upgrade,
  BIS, BCS, Set, before Refresh. "Owned" (1.55 to 1.153, FRV-206, `settings.upgradeOwned`) is gone: gear you own is no
  row, and its saved key is removed at load
* **BIS and BCS** (1.154, FRV-605; the maintainer saw "BiS" show Oak Mallet of the Gorilla, Upgrade 18%, as the
  two-hander to buy while Prospector Axe, Upgrade 50%, was listed at Cost-Benefit 99%): two checkboxes that work as a
  switch: checking one unchecks the other, both may be unchecked (every row shows), never both are checked (a saved
  pair of both reads as BIS). Each keeps of every slot one row, of the rings (two ring slots) the two best; Chest and
  Robe are one slot. A listing found gone at the AH ranks below every one still there, so it never hides one you can
  buy
  * **BIS**, best in slot (checked by default): the biggest upgrade, the Upgrade column's order, whatever its price: a
    row without a % (an empty slot, worn gear worth nothing) above every % (among those the larger gain, the Pawn points it adds), else the higher %; a tie goes to
    the higher Cost-Benefit, then the lower price, then the item. Tooltip: "Best in slot: only the biggest upgrade of
    each slot (the two best rings), whatever its price. Excludes BCS. A set bundle or a pair for both hands shows in
    place of the rows of its slots when it beats them."
  * **BCS**, best cost-benefit (the "BiS" of 1.100 to 1.153, "BIS" 1.78 to 1.99, "Best per slot" before, unchanged):
    the highest Cost-Benefit, then the lower price, then the item. Tooltip: "Best cost-benefit: only the best deal of
    each slot (the two best rings). Excludes BIS. A set bundle or a pair for both hands shows in place of the rows of its
    slots when it beats them."
  * a set bundle (Set, below): BIS shows it in place of the rows of its slots when its gain beats the gains of those
    rows together, BCS when its Cost-Benefit beats the best row of each slot (details under Set)
  * a pair for both hands (Both hands, below): next to the two-hander you wield the one-handers and the off-hand items
    are one place, each of them measured against the whole two-hander, so BIS shows a pair when its gain beats the best
    single one of them (not their sum), BCS when its Cost-Benefit does, and then none of their rows; else they all
    stay. One pair at most. Two-Hand is a slot of its own and keeps its best row. A set bundle with a one-hander or an
    off-hand item is judged the same way, plus the rows of its other slots
  * the old key `settings.upgradeBestPerSlot` is removed at load: everyone starts on BIS
* **Upgrade** (1.78, FRV-244, the maintainer saw rows that are no upgrade for him on a level 51 Marksmanship hunter):
  checked (the default) the tab lists only what Pawn calls an upgrade for the chosen spec, as until 1.77: Upgrade above
  0% as Pawn's tooltip shows it (Pawn counts 0.5% and more), or an empty slot; gear above your level (red Lvl) stays,
  you can wear it soon. Unchecked it also lists the wearable gear inside Level, Rarities and Slots that is no upgrade,
  its Upgrade in grey: its % against what it would replace, from Pawn's values (`PawnGetSingleValueFromItem`, the
  unenchanted value, as for the upgrades): the item you wear in that slot, of two rings or one-handers the weaker one,
  for a two-hander both hands, for a one-hander or an off-hand item the two-hander you wield (`FM.UpgradeReplaced` in
  `trade/Upgrades.lua`; read once per session per slot and spec, again after an equipment change). Usually 0% or
  below; above 0% where Pawn's own rules call it none (not your best armor type, weapons its options hide, under
  0.5%). Such rows have no Cost-Benefit and stay out of its typical price, so checking or unchecking changes no
  number of the upgrades; BIS and BCS pick among the upgrades and leave them listed; their tooltip says "Upgrade: none: -25%
  against [the item]". Its tooltip: "Only gear that is an upgrade for the chosen spec. Uncheck to see the other gear you
  can wear too." With it unchecked an empty list says "No gear you can wear in this level range and these rarities
  right now." Not yet verified in game
  * **What the rows that are no upgrade were:** no path of the code lists a row that Pawn does not call an upgrade
    for the chosen scale: a row is listed only with a `PawnIsItemAnUpgrade` entry of that scale (`ApplyScale`), the
    session's scores go at an equipment change, a level-up and a change of Pawn's scales, and the hover tooltip is
    Pawn's own for the same link. They were Pawn's upgrades that are none for a Marksmanship hunter in play: Pawn (2.14.8,
    the maintainer's copy) calls every off-hand item with a value an upgrade of an "empty slot" while the off-hand slot
    is empty next to a one-hander (no worn item there: `PercentUpgrade` = `PawnBigUpgradeThreshold`), and compares a
    thrown weapon with the bow in the ranged slot by its DPS (Marksmanship weighs ranged DPS 6.5, melee DPS 2). The
    maintainer's hunter has Slots set to hide Off Hand (with Shield), Held In Off-hand and Thrown (Thrown is unchecked
    for a Hunter by default since 1.109, FRV-358). Upgrade does not change Pawn's answer for these: an empty off-hand
    slot is an empty slot
* **Gear you own** (1.55 to 1.153, FRV-206): no row since 1.154 (FRV-605), in no combination of the filters: nothing
  to buy. It counts only as a set bundle's free piece ("owned (bags)" in the bundle's tooltip) and as a weapon's other
  hand (Both hands, below). The buy window still
  buys nothing of it: one chat line says "Slayer's Skullcap is yours already: it is in your bank."
* **Which numbers move:** Cost-Benefit is worked out over the upgrade rows inside Level and Rarities for the chosen
  spec. The search (it matches the name with its suffix), Slots, Upgrade, BIS and BCS only pick which of those rows show, so
  they never change a number; another spec does, at once and without scoring again, and so does Set (it changes how
  the rows are scored, below)
* **Around the list:** an empty list says why: "Upgrades needs the Pawn AddOn ...", "Pawn shows no scale for this
  character ...", "Waiting for Pawn to start...", "No gear data yet: run a deep scan ...", "Scoring gear with Pawn...
  420 / 2,900" (the title bar's "computing..." while rows are already shown; "Waiting for the game's item data... 420 /
  2,900" while nothing but item data is missing, 1.176, FRV-572), else "No upgrades in this level range and
  these rarities right now."; a scoring that runs longer than 0.2 s (the first look after a deep scan) shows the
  loader every table has (The loader over a table above; 1.91, FRV-293, half a second until 1.112): the list, its
  header and rows dimmed, a blue progress bar a third down it with the same text above it
  (the filter row stays usable, the title's "computing..." and the footer stay as they are; a short scoring after an
  equipment change shows nothing); from an hour on a line above the list says the listings are that old; the footer reads
  "1-20 of 214 upgrades  ·  scored with Pawn's scale Hunter: Marksmanship" ("1-20 of 530 items" while Upgrade is
  unchecked, 1.78); without a scale (no Pawn, Pawn starting, no scale shown) it names none (until 1.112 it read
  "scored with Pawn's scale nopawn", FRV-422)
* **Row tooltip:** the item's own tooltip (Pawn adds its lines to it), then
  "Upgrade: 30% over [what you wear]" (the item's link; until 1.78.2 Pawn's raw item string, "item:11913::::...") or
  "fills an empty slot", or "better than [what you wear], worth nothing for your spec" (from 1000% on the exact %, where the
  column says "999%+"), a grey "1.6 Pawn points for 95s" (what its Cost-Benefit is made of; without one the points alone where
  the column says "999%+"), the time left when
  scanned and the snapshot's age, a red "Requires
  level 48" above your level. Hold Shift to see the item you wear beside it. Until 1.151 also the price ("the cheapest
  of 3 listed"), "Scored with" the scale and the Cost-Benefit number with the typical price of the list: the Price and
  Cost-Benefit columns, the Spec dropdown and the footer show them (1.152, FRV-551; an item not listed keeps its
  "not listed" Price line)
* **Clicks:** a click opens the row's variant on the Buy tab; Ctrl+Alt+click makes the tooltip a sticky window; Ctrl+click tries the
  item on in the Dressing Room (Blizzard's `DressUpLink`; nothing for a ring or a neck); Shift+click at the AH opens the
  buy window below, away from it links the item with its suffix in the chat; right-click: Buy this listing (at the AH),
  Watch item price..., Add to Favorites, Ignore, Show price history. An Upgrades row never goes to the sniper (it buys commodities only)

### Both hands (1.159, FRV-609: trade/Upgrades.lua, trade/UpgradePairs.lua)

Pawn compares no one-hander and no off-hand item with a two-hander you wield, and no two-hander with two hands: it says
nothing about either. Until 1.158 the tab then showed none of them as an upgrade, put a sword alone against the whole
two-hander in the grey rows (half of the hands always loses), and left out every one-hander, shield and off-hand item
where the two-hander you wield is worth nothing on the scale (the maintainer's paladin with a two-hander on
"Protection", which marks two-handers as unusable). Now weapons count by what both hands hold after the swap:

* **A two-hander while your hands hold something else:** against the main hand and the off hand together (an empty one
  counts nothing): an upgrade from Pawn's own 0.5% on, its tooltip "Upgrade: 20% over [sword] and [shield]". Two empty
  hands stay Pawn's "empty slot"
* **A one-hander or an off-hand item while you wield a two-hander, and you own the other hand for it:** the item keeps
  its own row and price, and its Upgrade and Cost-Benefit are those of it and the best other hand you own together
  against the two-hander; its tooltip: "Counted with [name] in your other hand (bags)." The other hand is gear in your
  bags, bank or account bank that you can wear now (whatever Set, Level and Rarities say), or a listing the buy window
  bought since the last scan ("bought")
* **You own none:** the item alone against the two-hander, an upgrade only when it beats it alone; its tooltip says so
  ("Counted alone: ...")
* **A pair to buy:** two listings that beat the two-hander together are one row, whatever Set says: "Iron Sword +
  Shield" (a shared first word once), the slots of both, the price of both together, the pair's Upgrade and
  Cost-Benefit, the higher required level. Every one-hander and off-hand item that beats the one you own for that hand
  gets one pair: with the other hand that gives the most (BIS checked) or the best Cost-Benefit (else), among the slots
  checked. A pair that is a set bundle too shows once, as the bundle. Its clicks are a set bundle's (below): Shift+click
  at the AH opens the buy window on its first piece. Once that one is bought the pair row goes and the other piece has
  its own row, counted with the bought one
* **Worth nothing on the scale:** what you wield then counts nothing: an item (or pair) with any points has no %, its
  Upgrade reads "999%+" (1.226.5, FRV-960, in every slot), its gain all its points, the tooltip "better than [two-hander],
  worth nothing for your spec" with those points. A weapon
  that is itself worth nothing is no upgrade, listed with Upgrade unchecked
* **Never an upgrade** (listed with Upgrade unchecked): what Pawn's options of the scale hide ("show upgrades for"
  one-handers or two-handers), and an off-hand weapon for a character who cannot wield two (the game's `CanDualWield()`,
  and a scale that marks off-hand weapons as unusable). Without it a one-hander goes in the main hand only: no pair of
  two one-handers, and next to a worn one-hander it is compared with the main hand, not with the shield. One
  listing is never both hands; two suffixes of one weapon are two weapons, and so are a listing and the same one you
  own, unless the item is unique
* **Set bonuses** (Set checked): a row with its other hand and a pair count the bonuses both pieces reach or break,
  a bonus once; a set bundle with a weapon takes the two-hander out once and counts its own pieces only
* **Which numbers move:** no Upgrade of another slot. Cost-Benefit is relative to the list's best deal and typical price,
  so weapons that are upgrades now can change the other rows' Cost-Benefit; the best pair always takes part in the 100%,
  shown or not, so Slots, BIS, BCS and the search still change no number. The typical price stays the single rows'
  (without any, the median price of the pieces)
* The Gear view of Favorites and Ignored counts a weapon with the other hand you own too; it lists single items, so no
  pairs. Not yet verified in game

### Item set bonuses (1.100, FRV-289: trade/UpgradeSets.lua, trade/ItemSetData.lua)

Pawn scores an item's own stats only: it stops reading a tooltip at the set's "Beaststalker Armor (3/8)" line, so a
piece that completes a set bonus looked no better than its stats, and a piece that breaks one looked no worse. With
**Set** checked (the default; "Count item set bonuses: the pieces you wear or own, the bonuses a piece adds or a
replacement loses, and pieces of one set bought together. Unchecked: each item on its own stats.") the tab counts
them; unchecked it shows the rows and numbers of before.

* **A row:** its swap is the item in and what Pawn compares it with out (the weaker ring or one-hander, both hands for a
  two-hander, the two-hander for a one-hander or an off-hand item, as Upgrade's own rule). When that changes how many
  pieces of a set you wear, the bonuses it reaches count for it and the ones it breaks count against it: its gain and
  its Upgrade (against the same item as Pawn's %) move by the bonuses' value, and so its Cost-Benefit. A piece Pawn
  calls no upgrade becomes one when its bonus takes it to Pawn's 0.5%, an upgrade becomes none when a lost bonus takes
  it below (listed only with Upgrade unchecked, its % grey); a row Pawn calls none for its own rules (not your best
  armor type, weapons its options hide) stays none. An empty slot and worn gear worth nothing stay without a %
  ("999%+"), their gain with the bonus
* **A bundle:** pieces of one set that reach a bonus only together (your pieces of the set + 2 or more): one row with
  their names, the words they share once ("Beaststalker's Bindings + Gloves + Belt", in the Slot column's order), their
  slots ("Wrist, Hands, Waist"), the highest required level and rarity of them, the price of the listings together
  (a piece in your bags or bank counts at no price, until 1.153 only with "Owned" checked, and so does a listing the
  buy window bought, until the
  next scan; a bundle needs at least one listing, and a bonus above the highest one the pieces you wear and own or
  bought reach together without a listing), Upgrade = their
  gain with the bonus against what leaves their slots, and its Cost-Benefit on the same typical price as the rows
  (that stays the AH upgrade rows' own). Few of them: per set and bonus count the best one by Cost-Benefit, of the 10
  pieces of a set with the most gain on their own, and only where a bonus Pawn can value comes with it. Its pieces are
  the set's rows inside Level and Rarities (upgrades or not), one per item (yours first, else the cheapest listing),
  not ignored, not found gone at the AH (a listing the buy window bought stays, as yours), none Pawn rules out for its
  own rules. Slots hides a bundle with a slot not
  checked; the search matches its name. BCS (the "BiS" of 1.100 to 1.153) shows it in place of the rows of its slots
  when its Cost-Benefit beats the best row of each of them (a slot one bundle took is no other's), else those slots
  keep their rows. BIS (1.154, FRV-605) shows it in place of the rows of its slots when its gain beats the gains of
  those rows summed: per slot it fills, as many of that slot's best rows (BIS's order) as it puts pieces there (a
  bundle with one ring against the best ring, and the second ring stays; with two rings against both), a listing found
  gone counting nothing; the bundles with the larger gain are judged first, a place one bundle took is no other's. The
  sum is a fair rival: a bundle's gain and a row's are the same measure (Pawn points over what you wear in those
  slots, on the chosen scale, the set bonuses counted), so the bundle shows only when buying it adds more than buying
  the rows it hides would
* **The bonuses' value:** Pawn reads a bonus's text as it reads an item's stat line ("+40 Attack Power" is 40 attack
  power) and values it with the scale's own weights, the same basis as an item's value. An effect it cannot read (a
  proc such as "a 4% chance of restoring 200 mana") is not counted, and the tooltip names it
* **Where the bonuses come from:** an item's set is `C_Item.GetItemInfo`'s 16th return (setID); a set's bonuses are the
  lines of an item's tooltip (`C_TooltipInfo.GetHyperlink`): "(4) Set: +40 Attack Power." for a bonus not active (its
  piece count on it, the client's `ITEM_SET_BONUS_GRAY`), and an active one as the client writes it; a line without a
  count ("Set: ...", `ITEM_SET_BONUS`) takes it from the client's own table `ItemSetSpell` (`trade/ItemSetData.lua`,
  `FM.ITEM_SET_THRESHOLDS`, made by `tools/build_itemsets.py`, below) when that table has one count per line, else it
  is not counted and the tooltip says so. A bonus text the client has not loaded yet is read again a second later
  (up to 10 times); the reads are kept for the session and go with the scores (an equipment change, a level-up,
  Pawn's reset)
* **Tooltips:** a row whose swap changes a set: "Set: Beaststalker Armor: 3 pieces worn, 4 with it", each bonus reached
  in green and lost in red with its Pawn points ("+ (4) Set: +40 Attack Power.  +20.0 points"), the ones not counted,
  and "Higher with the set bonuses; Pawn alone, on its own stats: 10%". A bundle: its pieces with their slots and
  prices ("owned (bags)" for yours, "bought" for a piece the buy window bought), "Price: 95s 00c together", Upgrade over what they replace, the set lines, the
  scale and Cost-Benefit
* **A bundle's clicks:** a click at the AH opens its listings on the Buy tab; Shift+click there opens the buy window on its
  first piece still listed (a piece the buy window bought counts as yours until the next scan, so the next
  Shift+click buys the one after it, and the bundle's price is what is left to buy),
  away from it links every piece in the chat; Ctrl+click tries every piece on; right-click: "Buy <piece>" for each
  listing (at the AH) and "Try them on"; a bundle has no Favorites, Ignore, watch or history of its own (each piece's
  row has them). Not yet verified in game

### Buying a listing (1.54, FRV-204: ui/UpgradeBuy.lua)

Shift+click on an Upgrades row at the Auction House (or its menu's Buy this listing) opens a small window with the
item. It looks the listing up live as a check of the search queue somebody waits for (since 1.201, FRV-759: the variant by
its own key, see [Buy tab](#buy-tab-1148-frv-97-tradebuylua-uibuy-scansearchqueuelua); until 1.200 one search by the
bare item ID, which the AH answers no more), says what the check waits for, never starts in combat, and offers the cheapest
auction of the row's suffix with a buyout that is not yours:

* found at the scanned price or below: "Buyout: 1g 33s 15c", Buy on; found only dearer: the price in orange and "was
  1g 33s 15c when scanned", Buy on; above your gold: the price in red and "You have 4g 02s 62c", Buy off
* not found: "This listing is gone (sold, cancelled or expired).", Buy off, and the row is grey with "(gone)" in the tab
  until the next snapshot; no answer after two searches: it says so
* not to be told apart (1.54.2, review round 2): a listing whose suffix the client cannot read yet is never bought, and
  when it, or a row whose suffix the deep scan could not read while the AH lists other suffixes, leaves the row's listing
  unclear, the window says so and offers "Show on Buying tab" (1.181, FRV-503; the row is not greyed)
* **Buy** buys that one auction with its buyout, on your click only (`C_AuctionHouse.PlaceBid`), one click one auction;
  it stays off until the Auction House answers ("Bought. It arrives by mail.", the row turns grey). Since 1.181 (FRV-496)
  the purchase itself is the Buy tab's (`FM.PurchaseAuction`, `trade/Purchase.lua`) with its rules for a click without a clear
  answer (1.226.16, FRV-1034): the window looks the listing up again by itself, says what happened, and Buy is on again for
  the same listing while it is still listed, else for the next one; after a click the AH dropped, at once. It waits the
  same way while such a click was on another "of the ..." variant of the item, and asks for that variant first
* The client sells only from its last item search (1.229.17, FRV-1123; Buying, above): while the window shows a listing no
  background search goes out and the sniper rests, until 60 s after your last click there. Another item searched since: the
  listing is looked up again by itself, after the 60 s by the button, which reads "Check" then. After two clicks in a row the
  client did not take, Buy is off and "Open in the AH" lists the item on the Auction House's own Buy page
* While a purchase of another listing is on its way, from this window or the Buying tab, Buy is off and the second line says
  "Buy waits: another purchase waits for its answer". Within a second after that one ended Buy is on again by itself
  (1.245.18, FRV-1045: until then it stayed grey without a reason)
* If the game does not let the AddOn buy, Buy stays off until `/reload` and a "Show on Buying tab" button shows the item
  there, whose button opens it at the Auction House. Cancel, Esc and closing the AH close the window
* The purchase needs no log of its own: the "Auction won" mail books it like any won auction, and equipping it marks it
  as your gear on the Profit tab

## Profit tab (1.15, named Performance until 1.15.11: scan/Worth.lua, trade/Performance.lua, ui/Performance.lua)

Your **Realized result** (called the AH result until 1.134, FRV-474) as a line from 0 with one dot per day, week or
month (**Daily** / **Weekly** / **Monthly** in the filter row, the last 30 days / 26 weeks / 12 months, from the first
AH money on; weeks start on Monday). Only the AH counts, and since 1.134 the vendor trades of what has a cost from the
AH (below): loot, quests, trainers, repairs and flights never move it.

* **Realized / Expected** (1.134, FRV-473, FRV-474; `trade/Expected.lua`): two buttons left of the character dropdown
  switch the graph, saved in the Settings scope (`perfView`, Realized on a fresh install). Their tooltips: Realized "Gold your sales actually brought in, after the cut, costs and lost deposits." Expected "Realized
  result plus what the items you have for sale should still bring: each by the share of a listing that sells, over
  its next three listings, less the deposits it would lose. An estimate."
  * Expected = Realized + what the items you have for sale should still bring at the end of each dot's period (the
    last dot right now); the Realized line stays under it as a thin grey line. The title reads "Expected result, all
    characters", the header "Held from the AH 344g 62s (expected to bring +39g 16s)", a dot's tooltip "Expected result
    so far" in its corner with the lines "Realized +12g 30s" and "Still for sale, expected +39g 16s", each with its
    change against the period before; the last dot lists up to 5 items ("Pristine Scorpid Leggings +18g 39s (50% of one
    listing)"), and a day before 1.134 says in grey "Estimated from your posts: the market of that day is not saved."
  * For sale: units with a cost from the AH (bought there, or crafted from what you bought) that run in your auctions,
    or that you hold of an item one of your characters posted within 7 days (waiting). A unit without a cost (loot), a
    material you never post and an item not posted for 7 days are not for sale. Each unit: q = the item's share of a
    listing that sells (the Listings rule, `FM.SellShare`, of all its units for sale), then over 3 listings: q x (price
    after the 5% cut - what it cost) - (1 - q) x the deposit of the listing, each next listing reached by (1 - q) x 0.85
    at 95% of the price before. A running unit starts at its auction's price; a waiting one at 95% of the item's
    newest post, 0.85 x two listings, with the deposit of the length the rule gives it at that price (Listing length). It can be negative (a unit listed under its cost)
  * "Ignore non-profit purchases" leaves out the share of the waiting units that is your own use
  * Saved once a day per character (`R.expected[char]`: `stamp,own,all,ownIgnore,allIgnore[,b]`, replaced by every
    reading of the day, never by one marked `x`; 800 days), so the past keeps the market of its day; a day without a
    line takes the newest before it. All characters take the newest line of any character (of one day a reading
    before an estimate). The days before 1.134 were filled once from your posts (`R.expectedFill`; marked `b`: no
    buyers known, so each item counts at the share of an item without buyers)
* **Vendors** (1.134, FRV-469; `scan/Vendor.lua`, `R.vendor`): while a merchant's window is open the AddOn logs what
  you sell to it (new entries of its buyback list; a buyback takes the sale back) and what you buy from it for gold
  (the units that reach your bags, at its price per unit). A unit you bought on the AH, or crafted from what you bought
  there, and sold to a vendor counts as sold at the vendor's money against what it cost ("Thick Leather (vendor)" in
  Sold, under cost a real loss), also with Ignore non-profit purchases (it is no own use). A unit you bought from a
  vendor and sold on the AH counts against the vendor's price (a vendor flip). Loot sold to a vendor counts nothing.
  Since 1.140.2 (FRV-492) the purchase lines are also the only units the cost pool counts "from a vendor" ("What your
  units cost" in the item tooltip above): what reaches your bags at a merchant without one is looted. The
  maintainer's saved data of 2026-12-11 holds 57 purchase lines of two characters (Elfiehu, Shapri) from 2026-12-09
  on, as he clicked them (stacks of 20 Hot Spices, 5 Morning Glory Dew), so the purchase hooks record in game; that
  no purchase is ever missed is not proven. Sales were partly logged twice there (the 12 sales of 20:25 again at 20:28
  on 2026-12-10, FRV-508): until 1.142 the list read at the window's close, or the next visit's first reads (a list
  not loaded yet, its entries at 0 copper), became the base, and the next full read counted every entry again. Since
  1.143 the list is read only while the window is open, once a run of changes has settled (0.3 s after the last:
  a read in the middle of a junk seller's sale saw the list out of order), a read with an entry not loaded yet is no read, a list
  shorter than the base never replaces it, and a full list explains old entries only by keeping one of them. A
  one-time repair (`vendorRepair`, a chat line) removed the sales logged twice: each character's sales replayed
  against its buyback list as the log has it (its last 12 sales within 12 hours), a run of 2 or more lines in one
  second that repeats the list (or that second's lines) goes, a sale at 0 copper goes, one listed line between two
  that went goes; on the maintainer's data 156 lines (42g 57s 81c, almost all of it Elfiehu's lists read again on
  2026-12-10 and 11), purchases untouched

* **Before any AH activity** (1.115, FRV-425: `series.activity`, `FM.PerfEmptyText`): while the logs hold no AH
  purchase, post or AH mail of the character shown (or of any, with "All characters"), a text stands in the graph's
  place instead of a lone dot at 0: that none is logged yet, what Profit counts (since the first reading of what you
  hold, its date, when one is saved) and that the graph starts with your first purchase, post or sale at the AH. The
  header (Gold, Held from the AH) stays; the footer leaves out "hover a dot"

* **Ignore non-profit purchases** (1.130, FRV-467; `FM.OwnUse`, `FM.UnitFates`): a checkbox right of Monthly,
  **checked by default** and saved for the character you are logged in with like the character dropdown. Checked,
  the tab tracks only what you earn on the AH by crafting and flipping; what you bought for normal play leaves it
  completely, on every day back to the start: not in the AH's money, not in Held from the AH, not in Sold, Bought or
  Real losses ("Paid over the usual price" included), so the line moves neither when you buy it nor when you use it.
  Unchecked, every AH purchase counts as it did before, own use too: the real expenses; the title then reads "AH
  result, all characters, every purchase" and the footer "every purchase, your own use too" (checked: "purchases for
  your own use left out"). Its tooltip (Shift held): "Ignore items that were purchased for a reason other than making
  a profit. Includes, but is not limited to: consumables, gear, ammo, poisons, mounts, pets, toys.", then the rule in
  short in grey. The rule, with no list of single items:
  * **A purchase counts once its units are traded**: listed on the AH again by any of your characters, sold, or
    crafted into something that was listed (through the crafts the tab already follows, several steps deep)
  * **Consumables, ammo, recipes, mounts and companion pets** (by item class: food, drink, potions, elixirs,
    flasks, bandages, scrolls, poisons, arrows and bullets, patterns, plans, formulae, Blueprints) **not listed
    within an hour** of the purchase are your own use, held or not. The hour is measured on the maintainer's data:
    164 of the 193 listings after purchases of such items came within 41 minutes of the purchase, the next one only
    13.5 hours later. Forever has no toy box, so a toy counts as below
  * **Everything else** (materials, gear, bags) counts at what it cost while you hold it; once units leave your hands
    without ever having been listed (worn, used, destroyed, crafted into something that itself was never listed, as
    a skill-up craft is) they were your own use
  * **Crafting stations** (a Camping recipe's product such as a Sewing Machine or a Tanning Rack, a station your
    recipes name, an item whose Blueprint is known) are a cost of your crafting, as Picks plans them: never own use.
    A station's Blueprint is a recipe like any other
  * **A unit listed after all**, later than the hour, is a flip again: its sale counts against its purchase cost, not
    as profit at no cost
  * **What stays a real loss**: a traded unit that later leaves without a sale, an expired deposit, a sale under cost,
    paying over the usual price for units that were traded
  * **Which units a post lists**: those that came back unsold first (an expired or cancelled auction posted again),
    then the newest ones you hold (you list what you just bought or made). A sale takes the listed units; a craft,
    and what a reading of your items no longer finds, the units not listed (the listed ones are on the AH, sold, or on
    their way back, and the reading counts them, the sales of your other characters whose mail they have not read yet
    too)
  * **All characters**: listed by any of them. **One character**: a unit it mailed to another of yours keeps the rule
    of every purchase in its own view (the other character used it, not this one). A mail takes the newest units the
    character bought or crafted of the item before it, not those it still holds; units it looted or bought from a
    vendor are not known, so a mail of them changes nothing. The sender's log of such mails (`R.mailed`) starts with
    1.130: older mails are not known, and their units follow the rule of all characters
  * **When units left**: no saved reading says which item left when, only what you held in gold. Units still held
    count exactly; learned and worn units leave at once; the others' drop is spread evenly over the readings between
    their arrival (or the first reading of what you held, when it found them) and the next purchase of the same item
    (or now), for a character you are not logged in with up to its last reading. On the maintainer's data of
    2026-12-09: 26,788 units of 194 purchases are own use, 2,822 of them still held, 109 learned or worn, 1,447 gone
    before the first reading or in a craft that made nothing, 22,410 (mostly ammo) spread
  * `/ffm held` lists what the tab leaves out of Held from the AH right now as your own use
  * Vendor flips are not touched: an item bought from a vendor is no AH purchase, and a vendor's money for an AH
    purchase is not logged, so such a unit leaves unlisted as own use (counting the vendor's money is FRV-469)
* **The y-axis in four equal steps** (1.58, FRV-217, replacing the round steps of 1.43, FRV-117; `FM.ChartSteps` /
  `FM.ChartStepText` in `ui/Chart.lua`, the chart's `roundSteps`, which only this tab turns on: the item history
  keeps its 4 evenly spaced lines): the lines above 0 are 0, s, 2s, 3s and 4s, evenly spaced. The step s is a round
  size from 1, 2, 2.5 and 5 times a power of ten (... 10s, 20s, 25s, 50s, 1g, 2g, 2.5g, 5g, 10g, 20g, 25g, 50g, 100g,
  200g, 250g, 500g, 1000g ...): the smallest one with 4s above the highest dot, strictly (a highest dot of exactly
  100g gives steps of 50g up to 200g). +82g: 25g, 50g, 75g, 100g; +150g or +194g: 50g to 200g; +252g: 100g to 400g;
  +450g: 200g to 800g; +900g: 250g to 1000g; +7g: 2g to 8g; +60s: 20s to 80s. Under 0 the same step goes on downward
  as far as the lowest dot needs, the fewest steps whose bottom is under it (a dip to -30g under a high of 82g: -25g
  and -50g), so every line is the same distance from the next; when the negative side is the larger one, the step
  comes from it and the positive side goes as far as it needs. 0 is always a line, and without any dot above 0 only
  the negative side shows. Labels are the round value only, in the coin colors: "75g", "2.5g", "1,000g", "20s".
  From 1.43 to 1.57 the steps followed 10 - 25 - 50 - 100 - 250 with three lines above 0 (the top one the first step
  the line did not reach, +252g under a 500g top); before 1.43 the 4 lines were spaced evenly over the data's range
  ("30g 77s", "61g 54s", "92g 31s")
* **The numbers stand still while nothing happens** (1.58, FRV-216). A post's deposit is worked out from the item's
  vendor price, which only the client knows, and the client only answers for items it has loaded. Until 1.57 the tab
  asked each time it drew: a deposit counted while its item was loaded and was 0 while it was not, so the same logs
  gave different totals from one draw to the next (today's dot changing under the mouse while the table computed)
  and across a `/reload` (the maintainer's total went from +252g to +194g on 2026-11-27, with the same logs).
  Now:
  * the vendor price and the stack size are kept in the saved data once the client has told them (`R.facts[key]`,
    `"sell:stack"`, core/ItemAnswers.lua), and a deposit is worked out from the kept answer: the same number whatever the
    client has loaded, also after a `/reload`
  * an item nobody asked about before is asked for. While a post's deposit waits for that answer (at most 10
    seconds, `FM.DepositsPending`) the tab shows the **last finished numbers**, the header says "updating..." and a
    dot's tooltip "Updating: these are the last finished numbers"; the first look after a login, with no finished
    numbers yet, shows what is known so far with the same note. The answer (or the 10 seconds) ends it, and the tab
    draws again by itself. An answer ends an item's wait for good, also one that brings no price (an item the client
    can no longer load): its deposit counts 0 and it is not waited for again
  * no reading of what you hold is taken during that wait (it would hold less than the next one)
  * the deposit rule itself is corrected (trade/Cost.lua, `FM.Deposit`), from the real deposits in the maintainer's
    1,791 sale mails: an item that does not stack pays its share of the vendor price per auction (20% for 8 hours,
    60% for 24, rounded down, at least 1c) and no 1s floor, where the tab had counted 1s per auction (a Light
    Leather Reagent Bag pays 20c: every unsold bag showed as a loss of 1s); a commodity pays the share for the whole
    post and at least 1s, also where Blizzard's calculator answers less for a few units (that 1s went for posts since
    2026-11-18 with 1.76.0, FRV-242, below)
  * so what a reading counts changed, and the readings start again under the rule `c4`: the readings of 1.38 to 1.57
    (`c3`) no longer count for what you held, the days before the first new reading come from the logs (below), and
    the first new reading says again which bought units are gone
  * a percent that is not 0 never reads "0.0%": under 0.05% in size it is "+0.1%" or "-0.1%", an exact 0 is "0.0%"
    (`FM.PerfPercentText`)
* **A post's deposit as it was really paid** (1.70, FRV-226): the rule above is still an estimate, and for an auction
  that expires the estimate was all the tab had (the "Expired deposit" loss). Now a post keeps its deposit:
  * **With the post** (`scan/Ledger.lua`): two fields at the end of its line, `paid` and `calc`. `calc` is what the
    client's own calculator says for the post right when it is made (`C_AuctionHouse.CalculateCommodityDeposit`, at
    least the 1c a commodity post pays; 1.70 to 1.75 raised it to 1s, below; `C_AuctionHouse.CalculateItemDeposit`
    for single auctions: the number the
    AH's sell page shows). `paid` is the gold that left you after the post: every fall of your gold from the post on
    belongs to it until the next post, 3 quiet seconds (each auction a post of several makes, and each fall, starts
    them again), the AH closing or a logout. A post the AH answers late (a slow AH, a post it asks to confirm) is not
    settled by the quiet seconds while its auction ID is still waited for (30 seconds, 1.70.1): the ID and the gold
    that leaves then still reach its line. A purchase or a cancel asked for in that time leaves `paid` empty: its
    gold cannot be told from the deposit's. So does a post of several auctions that was not seen to make all of them
    (it still runs after a minute, or the AH closes on it): what left by then is only a part, and the calculator's
    answer for the whole post stands (1.70.4). The 0 your gold reads while you log out is no fall. The tab takes `paid`, then `calc`. Which of the two the AH really takes
    for every kind of post is only seen in the game (the in-game test of this version), so both are saved.
  * **Older posts, and posts without the fields**, take their deposit from your sale mails, which name the real one
    (`FM.PostDepositKnown` in `trade/Cost.lua`): each mail takes the units of the oldest post of its character and
    item that it can be of (as the lots below match them). A post's sold units count at what their mails gave back,
    its other units at the same deposit per unit (a post of 3 White Spider Meat that sold one for 33c back: 99c); a
    post that sold nothing takes the rate of the item's other posts of the same duration (a commodity: the lowest
    deposit per unit any of them shows, since a small post's 1s from before 2026-11-18 is no rate, with the 1s floor
    for a post made before 2026-11-18 06:11 CET and at least 1c since; single auctions: the deposit most of their
    mails name); with no such mail, the rule, as of the post's own time.
  * **The 1s commodity floor is gone** (1.76.0, FRV-242): the AH took at least 1s for a commodity post until
    2026-11-17 and stopped between a post of 11-17 22:29 CET (the last seen with it) and one of 11-18 06:11 CET (the
    first seen without it; `docs/forever-api-notes.md`, Auction House). A new commodity post's `calc` is the
    calculator's answer, at least 1c (one Giant Egg for 8 hours: 30c, where 1.70 to 1.75 wrote 1s). `FM.Deposit` and
    the sale mails' rate estimate a commodity post made from 2026-11-18 06:11 CET on (`FLOOR_UNTIL` in
    `trade/Cost.lua`, the post's own time: a mail of 11-18 can belong to an older post that paid the 1s) without the
    floor, an older post with it; everything that estimates a post now (Picks, Flip, Sell, the item tooltip) has no
    floor. Lines written by 1.70 to 1.75 keep the `calc` they saved: a commodity post of theirs under 1s reads 1s
    there, which counts only where its `paid` is empty. Single auctions are unchanged: their estimate has had no
    floor since 1.58 (before the change the AH took 1s per such auction; their sale mails give that back). The
    readings' rule stays `c4`: a reading counts only the posts of the last 3 days, whose lines carry `paid` or `calc`
    since 1.70 and are not rewritten, so a reading of a running auction stays as it was.
  * On the maintainer's data of 2026-11-27 (865 posts, 1,816 sale mails, 1,797 of them matched to a post): the sum of
    the differences between the deposit booked for a sold auction and the one its mail gave back falls from 89s 76c
    (the rule; 1,698 of 1,814 exact) to 22s 36c (1,806 exact); 796 posts get their deposit from mails, 69 keep the
    rule. The "Expired deposit" losses of the 13 days move from 72g 89s 82c to 72g 88s 38c, the hunter's Realized result
    from 95g 25s 96c to 94g 75s 75c: the rule had charged about 50s less than the mails gave back.
* **The character dropdown** (1.69, FRV-231; at the right end of the row of Daily / Weekly / Monthly, its right edge
  16 px in from the window's; until 1.71 under the Upgrades tab's button, which moved to the bottom edge with FRV-25): **All characters**, the default, then every known character of this realm and faction
  (`FM.Characters`, the list of `/ffm chars`), each with its full name in its class color: `Elfiehu Ntress`,
  `Forever Free Market`. It is always there, also with one known character. The graph, the total, the dots' tooltips
  and their top 3 lists follow the choice (`FM.PerfWho`, `FM.PerfSetWho`, `FM.PerfSeries(mode, now, who)` in
  `trade/Performance.lua`).
  * **One character** is that character's own result, whether or not you are logged in with it: its own posts,
    purchases and mails, its own Gold and Held from the AH in the header. For the character you are logged in with,
    what it holds is read right now; for another one it is its last saved reading (`worth[char]`) and its gold as last
    recorded, the header's second line says "as last saved for this character", and the header's tooltip says how
    old the reading is ("Elfiehu Ntress is not logged in: what it holds is its last saved reading, taken 2h ago").
    The title names the character ("Realized result, Elfiehu Ntress").
  * The choice is the own one of the character you are logged in with, like the table's filters (`perfChar`, FRV-228: `*`
    or a character's key). A character removed with `/ffm forget` is no longer listed, and a saved choice of it falls
    back to All characters. Until a choice is made, "This character" of the switch below stays this character.
  * Until 1.68 two buttons, **This character** / **All characters** (1.24, FRV-37, `perfScope`), stood right of Daily /
    Weekly / Monthly, shown only once more than one character had AH logs, and one such character was shown alone
    without a switch. FRV-74's question, whether to offer "All characters" in more cases, is settled: always, by default.
  Everything below describes one character; all characters together:
  * The AH's money is the money of all of them, and the lists (Sold, Bought, Real losses) hold all of them; a sale
    is "under cost" against what its units cost any of them.
  * What you hold from the AH is one number for all of them: the units of each item bought there by any character
    and not sold there by any character since, that any of them still holds: the logged-in one live (as for one
    character), the others from their saved bags, bank and mailbox (their purchases after their last look into the
    mailbox wait in the mail), the mail on its way between them (above), the account bank, and the auctions of all
    of them with their deposits and sold money on its way. So an item one character buys and mails to another is no
    loss at the mailing, and its sale there counts against its purchase. For one character alone the same mail is
    still a loss for the sender and the sale all profit for the seller: that is what **This character** shows.
  * **Lines without a character** (1.64, FRV-230): a purchase line written before 1.15.5 names no character. Until
    1.63 such a line counted for every character, so a character made later showed the first one's old purchases in
    its own view, without what they became: the report's new level 1 character at **-35g 37s 1c**, the hunter's 16
    purchases of 11/17 and 11/18 (200x Thick Hide, 200x Deeprock Salt, ...). Such a line belongs to the character
    that wrote it. The data cannot say who that was, so it is read as the line of the character whose own log line
    is nearest to it in time: the gold records, posts, AH mails, purchases and crafts that name their character (a
    tie goes to the earlier line); with one character known at that time, that is the one, and a line older than
    every other belongs to the character with the oldest line (`FM.LineOwner`, `FM.BuyOwner` in `core/Store.lua`).
    Nothing in the saved data is rewritten, the rule is applied at every read, in every reader of the purchase log:
    this tab (`Purchases` in `trade/Performance.lua`, and through it what your units cost, `trade/Basis.lua`), what
    still waits in the mail and what was spent since a reading (`InTransit`, `SpentSince` in `scan/Worth.lua`), the
    craft log's lots (`trade/Crafts.lua`), what you bought since a plan and the price of your latest purchases
    (`FM.BoughtSince`, `FM.BoughtUnit` in `trade/Cost.lua`) and an item's activity in its price history
    (`FM.ItemActivity`). An own-gear mark of such a purchase still finds it (the mark names the line's character
    field as it is written). While no log names any character, such a line counts for every character as before.
    On the maintainer's data of 2026-11-27: the new character's own view no longer holds those purchases, the
    hunter's own result (95g 25s 96c) and All characters (138g 19s 59c) are the same before and after.
  * Every reading holds both numbers (`worth[char]`: `held` for the character, `all` for all of them as known at
    that moment, `saw` = a short hash of which readings counted: each character's bags, bank and mailbox, and the
    account bank). The joint line is the `all` of every character's readings in time order; a step counts only
    between readings that saw the same, so the first look at another character's bank, a character's first saved
    bags or a forgotten character are no gain and no loss; such a reading stays as its own line.
  * The header shows what all of them hold and their gold (this character's right now, the others' as last
    recorded).

* Realized result = the AH's money + what you hold from the AH. The AH's money: sales after the cut plus their deposit back
  (from the sale mails, counted when you read the mail: until then the readings still hold the auction or its sold
  money; mails read before 1.15.13 count when they were sent), less purchases (`buys`, kept a year now) and won auctions (a commodity purchase's own mail
  left out, also counted when its mail was read) and the deposits paid at posting.
* **What you hold from the AH counts at what it cost you** (1.38, FRV-106, trade/Basis.lua; the usual AH price until
  1.37). The logs are replayed into lots:
  * a purchase (`buys`, or a won auction's mail, also of a variant with a suffix since 1.225, FRV-929: `FM.MailKey`) is a
    lot of its units at its price
  * a craft (`crafts`, the craft log) takes its materials from their lots, the oldest first, and makes a lot of its
    product at what they cost. Units of a material beyond your lots (skinned, looted, from a vendor: the craft line
    says how many you held) cost nothing and are used first, as the craft log counts them
  * a sale (a seller mail, when you read it) takes the oldest units of its item's lots: that is what the sold units
    cost. Units no lot covers cost the vendor's price when you bought them from a vendor (1.134, FRV-469, the oldest
    vendor purchase first), else nothing (loot), unless you craft the item: then its craft was not recorded and its
    materials leave their lots with the sale, by its recipe (your first recorded craft of it, else a learned recipe
    that ForeverArtisan counted crafts of; a learned recipe alone does not say that you make the item)
  * a sale to a vendor (1.134, FRV-469) takes the oldest units of its item's lots that are not on the AH; the
    vendor's money counts for the units the lots covered
  * own gear has no lot (below)

  What you hold (`R.worth` readings and right now): of every item with lots, the units you really hold in bags, bank
  (as scanned this session, else as last seen), mailbox (as last seen), purchases made after the last look into the
  mailbox (they wait in the mail) and your auctions, at most the lots' units, at what the newest of them cost. Units
  of an item you craft beyond its lots were made in a craft nobody recorded: what the material units missing from
  your bags cost counts for them, until the sale's mail takes those materials out of their lots. Plus the deposits of
  your running auctions and the money of sold ones still on its way.
  * Every auction has its post (1.132, FRV-471): an item post of 5 cloaks is 5 auctions, and each of them that runs
    holds its fifth of the post's deposit (until 1.132 only the first auction of a post found it: the readings were
    4g to 7g short of the deposits you had out). A sold one brings its share back with its money.
  * No running auction is dropped (1.132, FRV-470): one whose time left the client did not tell runs for its post's
    duration (until 1.132 it ended at once, and went from the readings with the next look into the mailbox), and a
    post your list of auctions does not show yet runs while that list was asked for before the post (or after it by
    less than 2 minutes); a list asked for later ends what it lacks. On 2026-12-07 and 2026-12-09 readings missed
    64g and 150g of running auctions this way. So buying, crafting and posting move gold into
  items and deposits and don't move the line; a sale moves it by its money after the cut less what its units cost,
  a lost deposit by itself, and a bought unit that leaves without a sale (used, vendored, destroyed, mailed away) by
  what it cost. An item you didn't buy on the AH (farmed, looted) counts when it sells there, all of its money.
  Vendor materials never count (they are not AH money): a crafted item's cost here is its AH materials alone.
* **The days before the first reading at cost** come from the logs alone: what you held then is the cost of the lots
  plus the deposits out (a post's deposit, less the share each sale's mail brings back, the rest gone when the
  auction ends). The readings of 1.15 to 1.37 no longer count for what you held (they still tell your gold): they
  were sums at the usual price that counted a sold stack's money several times over, and what your bags held then
  is not saved. Nor do those of 1.38 to 1.57 since 1.58 (FRV-216, above): their deposits depended on what the
  client had loaded. The first reading of 1.38 also says which bought units are simply gone (`heldBase[char]`, and `*`
  for all characters: the units it held): lot units it does not find, neither held nor in a product of an
  unrecorded craft, count as gone from the moment they were bought or made (a learned pattern, a bag in use, eaten
  food, the materials of a craft whose product never sold on the AH). The step from the logs onto that reading
  counts nothing.
* **The guard** (1.38): what you hold only rises by what you bought, by the deposits you paid and by the money of
  sold auctions on its way, or back to where it was: the part of a fall from one reading to the next that neither
  the units that left your lots nor the money of the sales whose mail was read in it explain is a reading that
  missed units (a bank not read, a list of your auctions still loading), and the next reading may rise back by it,
  which heals the fall (1.132, FRV-468: until then a sale's mail read in the fall made it heal nothing, so on
  2026-12-09 a reading that missed 146g of running auctions left every reading after it out, and 12 hours later
  the low level became the baseline). Once, 1.132 judged the readings saved with the marks `x` and `r` again by this
  rule (`heldRepair`): a reading it counts loses its mark; none gets one. A reading that rises by more than that since the
  last reading that counts (plus 1g or 5% of what you held) is a mistake of that reading, never a gain: it is saved
  with the mark `x` and left out of the dots, the reading of right now gets no step, and the chat says so once per
  session. Left out for 12 hours, the level is taken as it is: the next reading is marked `r`, a new baseline whose
  step counts nothing. No reading is made while the bags read empty (their containers not loaded). A won auction's
  mail read, or a post made, in the same minute as a reading may have come after it and explains a rise too (1.58,
  FRV-216: readings, mails and posts carry whole minutes; on 2026-11-27 a reading taken seconds before 28 won
  auctions' mails of 39g were read made the next three readings, which held those items, count as mistakes).
* **`/ffm held`** (1.38): what "Held from the AH" is made of right now: the deposits, the sold auctions' money on its
  way, and the largest items with their units, what one cost, the value and where they are (bags, bank, mail,
  auctions, other characters; "from a craft nobody recorded" where the cost is the recipe's materials). Then the
  last 8 readings (`heldLog[char]`) with their total, deposits, sold money and largest items, and (1.132, FRV-470)
  the list of your auctions they were made from: its time, whether it came complete, how many auctions ran, how
  many of them without their time left, and how long before it was read it was asked for.
* Every won auction is a purchase (1.31, FRV-75): a mail of a won auction is left out only when it is the mail of a
  commodity purchase of the purchase log (same item and quantity, within 12 hours), or one of the mails of such a
  purchase that came as several (1.40.6, FRV-113): a mail holds at most 16 stacks, so 407 Light Leather arrive as
  320 + 87, two mails sent within 2 minutes of the purchase's line whose units add up to it (`FM.SplitMails`, the
  full mails first). Until 1.40.6 each such mail counted as a won auction next to the logged purchase: the units
  and the money twice. Before 1.31 the second of two
  won auctions of the same item and quantity within 12 hours took the first one's place as "its logged purchase"
  and was left out: it was missing in Bought and in what was spent on the AH, and its money was not taken off. The
  stored history changes for such auctions: the Realized result of those days falls by the auctions that were left out.
* **Own gear** (1.31, FRV-93, scan/Worth.lua): an item bought on the AH that one of your characters equips (head to
  tabard, `GetInventoryItemID` / `GetInventoryItemLink`) is your own gear, not a trade, and its purchase leaves the
  tab: out of its day's Bought list, out of the AH's money (the day and the "+X since" total rise by its price), out
  of what was spent on the AH and of what you hold. Until it is equipped it counts as before; equipping binds it,
  so taking it off again brings nothing back. Matched by item ID (the won auction of a variant with a suffix, "of the
  Monkey": by the equipped item's name, so another variant is another purchase) against the purchases of all your characters that are not sold
  or own gear yet, the oldest first, one unit per equipped item: a character that wears 2 of an item and has 1 mark
  of it gets 1 more, so swapping gear in and out marks nothing twice; gear bought on one character and worn by
  another counts too. Checked 5 s after login (gear equipped before 1.31 as well) and a second after every
  `PLAYER_EQUIPMENT_CHANGED`. The readings of what you held counted the item from its arrival (the purchase, or the
  won auction's mail read) until it was equipped: both steps are taken back where they landed (the first reading
  after each, or the reading of right now) at the value it counted for when it was equipped (what it cost you,
  since 1.38), so neither the day it arrived nor the day it was equipped moves; that is exact for gear the same character equips while ForeverFreeMarket
  runs, and gear mailed to another character leaves "This character" of the buyer at the mailing (as before), so
  there the step back lands at the equipping. Gear the login check finds worn (equipped while ForeverFreeMarket did not
  watch, e.g. before 1.31; also what an equipment change before that check finds) was equipped at a moment nobody
  saw: none of its steps is taken back, they stay where they landed (bought and worn the same day: the day rises by
  its price; bought one day and worn another: the first shows its cost gained, the second the same lost;
  bought and worn before your first reading: nothing moves). Item IDs match whatever you wear: an item looted and
  worn while you hold a bought one of the same ID for resale marks the bought one.
* **Bags as own gear** (1.65, FRV-222, scan/Worth.lua; the report: a Traveler's Backpack bought for 18g and put into
  a bag slot showed as a loss of its day): a bag bought on the AH and put into a bag slot is own gear the same way,
  and its purchase leaves the tab (its day's Bought list, the day's total, the period total, what you hold). The bag
  slots are the character's own (the four bag slots and the reagent bag slot: `C_Container.ContainerIDToInventoryID`,
  then `GetInventoryItemID`, as Blizzard's container frames read them) and its bank's: Forever's bank has bag slots
  to buy, and the bag in slot n is item n of `Enum.BagIndex.Characterbanktab`, read while the bank is open
  (`C_Bank.FetchPurchasedBankTabIDs`, `C_Container.GetContainerItemID`; not yet verified in game); the last reading
  is kept per character (`bankBagSlots`), so the bank's bags count while it is closed. The account bank's bag slots
  are left out: every character sees them, so who put a bag there is not known. Matched like equipped gear, by item
  ID against the purchases not sold or marked yet, the oldest first, one unit per bag placed: the bags of an item in
  the slots (the character's and its bank's together) against the marks of it, so moving a bag between slots, also
  between the bags and the bank, or taking it out and putting it back marks nothing more. **A bag does not bind**:
  once a unit of the item is sold on the AH after the mark (a sale mail of any of your characters), the mark no
  longer counts, each sold unit taking the oldest mark made before it, and the purchase and the sale both count again
  (it was a flip after all); the mark stays in the saved data and is only read that way. A bag still in a slot then
  gets a new mark on the next oldest purchase (units count oldest first, as everywhere). Checked with the gear:
  5 s after login (bags placed before 1.65 are found then, and past days are computed again), a second after
  `BAG_CONTAINER_UPDATE`, `PLAYER_EQUIPMENT_CHANGED` and, at the bank, `BANKFRAME_OPENED` and
  `PLAYERBANKSLOTS_CHANGED` (the bank's slots are read at once, they are gone when it closes), and a second after a
  sale mail is read (1.67.1: the sale may have taken a mark, and the bag still in its slot is marked again at once,
  else both purchases counted against the one sale until the slots next changed). A bag found in a slot
  (by the login check, or during the first visit to the bank that reads its bag slots) was placed at a moment nobody
  saw: none of its steps is taken back, as for gear found worn.
* Your auctions: the last list of them plus what you posted after it, less what your mail sold, returned or cancelled
  since (oldest first). What the lists saw change (`osold`, `opart`, `ocancel`, `ogone`) is matched to the mails you
  read of the item (sent after the list before it and by the list that saw it, a sale's up to 2 hours later): a
  matched mail takes nothing off the running auctions. A change whose mail you haven't read is on its way by mail
  while that mail can't have been in the mailbox at your last look (without any mailbox reading: since login): a
  sale until 2 hours after the list saw it (its mail goes out up to an hour after the sale), an ended or cancelled
  one if it happened after the look. On its way: a sale's money after the cut and deposit, the units of a cancelled
  one or one gone while you were away (most likely expired; its deposit is gone).
  * A sold row of the list is one sale (1.38, FRV-106): the client gives it the sale's units and its total, and a
    stack sold in parts one row per part, all with the auction's ID. Its money counts once, the total less the cut;
    the lines logged of the same sales (an `osold` from a row, an `opart` from the count that fell) give way to the
    rows, the newest first. Until 1.37 the total was taken for the price of one unit and multiplied by the units
    again (100 Thick Leather sold for 8g 95s on 2026-11-22 counted 850g: "Held from the AH" jumped from 49g to 921g
    until the mail was read), and of several rows of one auction one was kept.
  * Money is on its way only for a sale that was seen: a sold row, an `osold` line of one (marked `s` since 1.38) or
    a count that fell (`opart`; the same fall logged again is another sale). An auction that was merely gone from a
    list (`osold` without the mark, `ogone`) counts with its units, like an ended one, until its mail tells which it
    was: a list can be a broken one. One that could not have run out (`osold` without the mark) keeps its units for
    as long as its post can still be running, also after a look into the mailbox that brings nothing of it back; a
    sale's or a return's mail of the item takes them. An `osold` or `ogone` line of an auction that is running in the last list was
    never gone (its units and the running ones are more than were posted), and the same line logged twice counts
    once; since 1.38.5 a sold row's line carries which of its auction's rows of those units and price it is (`nth`),
    so two parts of 5 at one price are two sales and a line written again after a list that lacked its row is not.
    A line can only come again while its row is listed: since 1.38.8 a sold row's line carries when its row's mail
    goes out (the list's time plus the row's seconds left), and a line of the same auction, units, price and `nth`
    after that is another sale (`nth` starts at 1 again once the rows before it left the list); a line without it
    counts again more than 61 minutes after the first (1.38.6: a row is listed at most an hour after the sale).
    Since 1.40.6 (FRV-118) a new sale whose row takes the place of a row of the same units and price whose mail went
    out between two lists is logged (before, the list's count of such rows stayed the same and the sale got no line:
    a rest that sold out was logged as cancelled, and its units counted as on their way back): of the list before
    only the rows that can still be listed count (their seconds left reach past the gap), and the new row's line has
    the `nth` the gone row had; with several rows of one units and price the line of `nth` k takes the mail time of the
    row whose mail goes out k-th soonest (1.40.7: every line took the first listed row's). So a sold row's line with a
    mail time is the same row again only when an earlier line's mail time lies within 2 minutes of its own; one
    without a mail time keeps the rule before.
    The analysis tool's `room` reads the pace the same way.
  * The list is taken only while the AH is open (1.38.1): an update that arrives as it closes hands out an empty
    list, which logged every running auction as sold (95 of them on 2026-11-22 18:41).
* Only the span all logs cover counts (`FM.CoveredFrom`): a log at its cap (`invoices` and `posts` 10000 lines,
  `buys` 10000 lines or a year, readings 10000 per character) has dropped its oldest lines, so the graph and what
  counts as bought start at its first line (an invoice: when it was read); a dropped sale can't make its purchase
  look held again. Units bought before that and still held leave what you hold when it passes them.
  The events log (`events`, its newest 4,000 lines, about 10 days) is no part of that span: what the tab reads of it, the
  auctions that came back unsold, goes on to `eventsKept` when the log drops it (1.245.16, FRV-926), which ends at the
  post log's 10000 lines. Until 1.245.14 those lines were lost, so every week older than about 10 days showed no expired
  deposit, and which units were your own use could still change in it. What was dropped before stays unknown.
* From the first reading at cost on, what you hold counts step by step between consecutive readings (the stored
  ones and one of right now), each step in the period of its later reading; that first reading is the baseline, and
  a step between readings that saw different things (`seen`: `h` + `b` bank + `m` mailbox + the rule the reading
  was made by, `c4`: counted at cost, `c3` until 1.57; e.g. the first look at the bank) or onto a reading marked `r` counts nothing;
  such a reading doesn't replace the earlier one of its hour, and neither does one that holds less than it (the
  line keeps the level before a fall). A reading marked `x` is skipped. Only readings of the current rule count:
  when what a reading counts changes, the rule's number does, the readings before tell their gold alone and the
  base and the readings' parts are taken again (`heldRule`).
* **Usual AH price** (`FM.FairPrice(key, t, strict)`): the median of the lowest prices of others (your own auctions
  left out) of all snapshots in the 72 hours before t (detail records one by one; older days through their daily
  rollup, its average weighted by its snapshot count), so one odd snapshot doesn't move it. To judge a purchase it
  needs 3 snapshots (`strict`). Since 1.38 it only judges purchases ("paid over the usual price"); what you hold
  counts at cost.
* Header: the Realized result over the dots shown (green / red), what you hold from the AH and your gold. The line is green
  when the range went up, red when down; each dot green / red by its own change. The axis starts at 0 unless the
  line goes under it.
* Hover a dot: the date (`11/18/2026`, `Week of 11/16/2026`, `November 2026`) with the Realized result up to that dot in
  small grey text in the top right corner, `+80g 93s 55c since 11/15/2026` (the start of tracking: your first reading
  or AH money; since 1.84.3 also when the range shown begins later, the Realized result before its first dot counted in,
  where until then it counted from the first dot's start; the graph has its own tooltip for that), the
  change and its % (1.83, FRV-284: the change against the Realized result before the dot, the grey amount less the change:
  +18g 59s on 206g 40s = +9.0%; the result before the range shown counts too, so a Daily range that starts after
  tracking began still gives its first dot a %, review round 2 of PR 119; none where that result is 0 or less, so
  the first dot of tracking shows its change alone; until
  1.82 the % was of the dot's capital, all that was spent on the AH by its end plus the result before, which read
  +0.9% for the same day), then the top 3 of **Sold** (sale invoices, after the cut), **Bought** (commodity purchases and won auctions) and
  **Real losses** (one list, largest first); hold **Shift** for all of their items. Expired auctions show only as
  their lost deposit. Real losses:
  * sold under cost: a sale's money after the cut under what its units cost you (bought, or crafted from bought
    materials: the lots above)
  * paid over the usual price: unit price over the usual price before the purchase + 10% (normal noise), times
    the units
  * expired deposit: the mail's share of the deposit of the post it belongs to (a post that ended by then, of at
    least the mail's units first, then the end nearest to the mail; measured or estimated)
* Readings (`R.worth`; never in a fight, then once at its end, FRV-1217): 40 s after login, every 15 minutes (at most every 10), when the AH, mailbox, bank, a vendor
  or a trade closes and at logout; about one line per hour (the first reading that saw something new stays as its own
  line, readings of the same minute keep the order they were saved in). The last dot always uses a reading of right
  now. At logout the client's gold reads 0: the reading and the gold log take the last gold the client told
  (`FM.GoldAtLogout`, scan/GoldLog.lua, 1.245.16, FRV-913; from 1.38 to 1.245.14 the gold recorded before, up to a
  whole session old, and before 1.38 every session's last gold line was 0). A gold line is written 5 s after login, with
  every snapshot, at a closed mailbox or Auction House at most every 10 minutes, and at logout when the gold changed
  since the last one; a gold of 0 counts once it stood for 5 s. The periods
  and what happened in them are cached until a log changes; gold or bag changes redraw at most every 2 seconds.
  1.15.0-1.15.1 kept an hourly money log (`R.money`, removed at login) and readings of all items (left out).

## Item history (1.26 the price graph, FRV-76; 1.37 the history, FRV-52: trade/PriceHistory.lua, ui/PriceGraph.lua, ui/Chart.lua)

Right-click an item row of the marketplace > **Show price history** (until 1.36 "Show price graph", until 1.103 "Show
history"), or `/ffm item <link or
ID>` (after its chat summary, the first item given): the item's price over time and your trading of it in its own
window (760 × 640, movable, closes with its X or Escape, above the marketplace, which stays usable; another item
replaces the one shown; the item's icon and name in the title, the position is saved in `priceGraphPos`). FRV-52
asked for about 520 × 360 next to the table: the chart, the block under it and the list of 10 do not fit that, so the
window keeps the price graph's width and place (centered at first, then where you leave it) and grows by the list. One window
for both: FRV-52 asked for a history window before FRV-76 built the price graph, and builds on it; FRV-76's price
(the average of a day's cheapest prices, carried days as hollow dots, never 0) and its Daily / Weekly / Monthly stay
in place of FRV-52's median and 30 / 60 days.

* **The price** is the cheapest unit price of others in each scan, what "List at" starts from: a deep record's
  othersMin once yours were among them, else its minimum (`FM.OthersMin`); a record with only your auctions says
  "not listed by others", an Auctionator browse record with yours among them cannot tell and is left out. A
  Battle.net feed record names no seller (the API has none): when its minimum is the price of one of your posts of
  the item running at that moment (1c either way, `posts`), it cannot tell either, in the graph and in the daily
  rollups; so while you list at the cheapest price, only your in-game scans and searches show others' price. Your AH
  searches add others' cheapest at their moment (the 11th field of a search record from 1.26 on, written only from
  a full result, a commodity row with more units than yours counting as others'; searches before add nothing;
  searches less than 15 minutes apart count once, the newest).
* **Daily / Weekly / Monthly** (like the Profit tab, Daily by default, `priceMode`): a daily dot is the average of
  that day's cheapest prices, a weekly (Monday on) or monthly dot the average of its days. Daily and Weekly come
  from the per-scan records (72 hours) and the daily rollups (60 days), Monthly also from the monthly rollups (a
  year: before 60 days a month is the average of its days that had the item).
* **Carried:** the line runs from the first scan that had the item to the last one that had it. A scan without the
  item between them counts with the price before (scan1 5g, scan2 missing -> 5g, scan3 6g), where the scan log
  (`scans`) says which scans there were and the per-scan records still cover them: a deep scan or an Auctionator
  scan writes every item listed, a Battle.net feed snapshot (`api`) only an item that changed or every 4 hours
  (`FEED_RECORD_HOURS`), so a feed snapshot without a record of the item saw what its feed record before says (the
  same price within 5 hours, or still not listed); after an in-game scan, with or without a record of the item, it
  tells nothing (the import drops the feed's first record after one, `scan/Feed.lua`). The daily rollups know only the scans that had
  the item, so there a day without it is carried as a whole. A carried dot (no scan in it had the
  item) is a grey ring at the newest price before. Once a scan after the last price of others had none, the window
  says "Not listed by others since <when>" above the chart.
* **Hover a dot:** the period, the average price, the lowest price, the scans with the item (and your searches),
  the scans without it that carried the price before, the units listed on average (yours included) and the change
  against the dot before, also in %; a carried dot says "Not listed, previous price carried".
* **Break-even:** a dashed orange line with its value at the marketplace's Min. price of a craft you know, else
  at what you paid per unit for your latest purchases of it (`FM.BoughtUnit`), else at the Min. price of a craft
  you could learn; no break-even, no line (`FM.PriceBreakEven`).
* Header: the latest dot's price and the change over the dots shown, when the item was seen first and last, and the
  break-even. The chart is the Profit tab's (`ui/Chart.lua`, shared since 1.26), the dots green when the price rose
  against the dot before, red when it fell.
* **Bars** (1.37, FRV-52): the units that left the AH in each period (bought or taken down: Forever hides sellers,
  as C/8h and C/24h count them), grey under the line on a scale of their own (the highest bar a third of the
  chart's height): a deep or feed record's sold units (field 10) since the scan before, a daily rollup's (field 7),
  in Monthly also a monthly rollup's (field 8, 1.90, FRV-317: only a month line begun from 1.90 on, with a measured
  day; an older one says "not known"); an unchanged record adds none; a period no deep diff measured (no record or rollup with a gap: browse scans alone
  measure nothing) has no bar and says "not known", one whose scans saw none leave has none either. The hover says "Left the AH 50 for 48s 10c" (their listed value, fields 12 and 8).
* **The price watch** (1.82, FRV-148, `WatchRefs`): the item's watch as dotted pink lines labeled under their right
  end, "Watch: drops to 80s", "Watch: rises to 1g 8s"; Changes by as two faint ones labeled at their left end, at its
  reference price plus and minus its step (the percent, or "and at least" when that is more; only the side its
  direction watches; none before the watch has a reference price); grey and "Watch (paused): ..." while it is paused.
  They never stretch the scale (until 1.81 every line of the chart did): a level inside the range of the drawn prices
  is a line at its height, one outside it is only its label at the chart's top or bottom edge after a chevron
  pointing out of the chart, the next one at the same edge a line further in (`FM.ChartRange`, `FM.ChartEdge`,
  edge refs). **Watch item price...** / **Edit price watch...** right of Daily / Weekly / Monthly opens the watch's
  dialog for the window's item (its "break-even" sets Rises to at the dashed line: the case the history was built
  for); saving, pausing or removing the watch changes the lines and the button at once (`FM.WatchChanged`). The
  footer's legend says "dotted = your price watch" when the item has one.
* **The usual price** (1.37): a thin light blue solid line at the item's usual price now (`FM.UsualPrice`, the median
  daily low of the last 7 days, the marketplace's tooltips' "Usual price"), labeled at its left end when the
  break-even line is drawn too (whose label is at the right end), else at its right end.
* **Your trading** (1.37, `FM.ItemActivity`): your posts (`posts`), sales (the AH's sale mails, `invoices` "seller",
  by the item's name) and purchases (the purchase log `buys`; for an item it has no line of, one sold per auction,
  won auctions' mails, "buyer") of every character, as small squares above the period's dot (blue post, green sale,
  orange purchase) and in the hover ("Posted 20 at 1s 05c", the units and the average price of the period).
* **Under the chart** (1.37): Now (others' cheapest in the latest record and the units it listed), Usual, 3 days (the
  lowest and highest cheapest price of others in the per-scan records of the last 72 hours, `FM.PriceRange3d`, with
  the scans), C/8h and C/24h (the item's row in the marketplace's pass, else its own records, `FM.SoldPerDay`); then
  your last 10 posts, sales and purchases of it, newest first (date, what, units, price per unit, and the character
  when more than one appears), or "None in the logs: ...". The window draws again on new data, a new break-even or
  new activity of the item, and on a change of its price watch.
* Data range (measured on the maintainer's saved variables, 11/20/2026: about 6,850 items listed per day, a daily
  rollup line about 31 bytes): 365 days of daily rollups would be about 75 MB (the whole file is 23 MB today), so the
  daily rollups stay 60 days (`FM.LIMITS.rollupDays`, about 12.7 MB once full) and older days fold into monthly
  rollups kept a year (`FM.LIMITS.monthlyDays`, `items[key].m`, about 2 MB once full). Others' prices apart from
  yours in a daily rollup add bytes only on days with your auctions (18 items in the 72 hours measured).

## Price watch (1.81, FRV-145: trade/Watch.lua, ui/Watch.lua; 1.82, FRV-147 to FRV-149: ui/WatchAlert.lua)

Tells you when an item's price reaches a level you care about, so you need not look (the analysis FRV-123; the
Watchlist is a list of the Items tab, in Marketplace above).

* **A watch** per item (its key, as the table's rows: the variants of one item ID are one watch) with up to six
  conditions, each on or off:
  * **Drops to X**: at least Min. units of others are listed at or under X
  * **Rises to X**: fewer than Min. units of others are listed under X, also when nobody else lists the item
  * **Changes by P %** (up or down, up, down; optionally "and at least" an amount, then both must hold): the price is
    P % away from the price at the last notification (the first time: the price when the watch was saved)
  * Three that follow the market by themselves, no price typed in (FRV-150):
    * **N % under its usual price** (a dip; `b`, 1 to 99, default 25): the Flip tab's dip test at that depth
      (`FM.FlipDip`, trade/calc/FlipRule.lua, which `FM.FlipRule` uses too: one rule for both) on the item's usual price, the
      Flip tab's (`FM.FlipUsual` on `FM.FlipSignals`: the lower of the median robust price of the last 72 hours and of
      the 7 days before today; an item needs 24 scans for it): the ladder's robust price (where max(2, 2 % of the
      listed) units of others wait: one cheap unit is no dip) at most (100 - N) % of usual, not under 75 % of usual for
      over a day already, no flood, a price that does not swing; the price that counts (Min. units) under it too. At
      the default 25 % it is what the Flip tab calls a dip (`FLIP.DIP`) for the same item and data; the two gates the
      Flip tab's Dip has more for an item over 5g (1.92, FRV-310, FRV-311: 70% of usual, not after a slide) are that
      strategy's, a watch does not read them, and a commodity's shallow dip (1.92, FRV-319: over 75% of usual) is no
      dip for a watch at 25 %. With a usual price
      of 1s and 10 %: 91c is not met, 90c is; it moves with the usual price. The state says "12% above the dip price",
      "no dip: under usual for over a day: a new price, not a dip", or "no usual price yet"
    * **Cheapest of the last N days** (`y`, 1 to 60, default 7; 1 = today): the price is at or under the lowest price of
      others of today and the N - 1 days before it (`FM.WatchLow`: the per-scan records, the daily rollups at their
      day's noon, your searches with others' cheapest; the minute of the data being checked left out, so its own
      record does not count; an item with fewer days of data uses the days it has); the days are counted as the Flip
      tab counts them (`FM.UsualDay`). State: "6% above the 7-day low"
    * **Listed again** (`a`): for an item nobody else lists: met when others list it again (at least Min. units of
      them) after a check found none (`ag`); once, and again only after the item was gone and came back. State
      "listed: met once gone and back" while it is listed and was not gone since
    * Each notifies once and stays met and silent until the price is 3 % above the dip price or the low (Listed again:
      until nobody lists it); the quiet time holds for them as for the others. Their labels: "25% under usual",
      "cheapest of 7 days" ("cheapest today"), "listed again"
  * **Min. units N** (one per watch, the settings' default, 1): the price that counts is that of the Nth cheapest unit
    of others; your own auctions ("@") never count. The raw ladder of others is used, not the tooltip's Confirmed rule:
    a far-off price is the news here, and N is the guard against a single bait unit
  * At most 100 per realm and faction (`R.watchlist`, shared by its characters); Pause keeps one quiet, Remove watch
    deletes it; `/ffm wipe confirm` keeps them (no market data)
* **The dialog** "Price watch: <item>" (right-click a row on any tab > Watch item price... / Edit price watch...,
  `/ffm watch <item link or ID>`; one dialog, another item replaces it, Esc closes it, it opens where you last moved
  it, the first time right of the marketplace): under the title the numbers to go by (cheapest now: the newest full
  search of the session when it is newer than the latest snapshot, else the snapshot; usual; the cheapest of the last
  3 days), then Drops to and Rises to (gold, silver and copper boxes, **usual** fills in the usual price, **break-even**
  the history's dashed line where the item has one), Changes by ([10] %, a dropdown up or down / up / down, "and at
  least" with its boxes), **Under usual** ([25] %), **Cheapest of** ([7] days) and **Listed again** (FRV-150, each
  off for a new watch, with a light grey note of the price each is about now: "Flip's usual 1s 20c: a dip at 90c or less
  where a few units wait" (and the last check's reason when it saw no dip), "their low 85c"), Min. units with what it means ("the price of the 20th cheapest unit of others"), a note
  (what is missing, the limit, or the watch's state), then **Save**, **Remove watch**, **Pause** / **Resume** and, at
  the right end, **Snipe at 2s 50c** (1.82, FRV-149: the price in the Drops to boxes, see The sniper below; only for
  an item the sniper takes and while Drops to has a price; the dialog stays open). Also opened by the item history's
  "Watch item price..." (1.82, FRV-148). A new
  watch starts with Drops to checked and empty: a price is never filled in by itself, a watch at the current price is
  met at once. Typing into a condition's boxes checks it. Save checks the watch at once against the newest data of
  its item; a changed condition starts over (not met; Changes by from the price now) and so does the quiet time
* **The checks**: after every deep scan and feed import (`FM.OnDeepScanSaved`) every watch against the latest
  snapshot's ladder of others (`FM.FpView(r.last)`), after every full search of one item (scan/Search.lua's `Live`,
  1.82: also the sniper's searches, which the log keeps only once per 10 minutes, and a full answer with nobody
  listing it, "none listed"; a partial answer may lack the cheapest units) its watch against that search; the usual
  price and the low are those at the data's moment. Auctionator's browse scan is no source
  (no ladder, it cannot tell your auctions apart). Data older than what a watch was last checked with changes nothing
  (a feed snapshot of before a search). Nothing runs while the marketplace is off. A watch keeps its last check: the
  price, the units at or under X, when and from where
* **Without spam**:
  1. Once per change: a condition notifies when it becomes true; then it is met and silent until a later check finds
     the price 3 % away from it (Drops to 2s 50c: above 2s 57c, or nobody listing it; Rises to: 3 % under X).
     Changes by moves its reference to the notified price, so a steady slide notifies once per P %; it shows as met
     for the quiet time
  2. Quiet time: at most one notification per watch per 60 minutes (the setting, every watch), also after it
     re-armed; a condition that turns true inside it is not marked and notifies at the first check after it
  3. One notification per check however many watches it trips; its chat line: `[FFM] Watchlist: Heavy Leather 2s 10c (drops to 2s 50c),
     Wool Cloth 85c (drops to 90c), +3 more (deep scan)` (three items by name, sorted by name), its source and age:
     "(deep scan)" ("deep scan, 3 h ago" for data older than 10 minutes, a watch saved long after the last scan),
     "(search)", "(feed, 40 min ago)"
  4. Never in the way: held back in combat and from a loading screen until 5 seconds after it (at login the feed's
     line comes then; every check that waited prints its line, then one text, one sound and one flash for all of
     them); no popup, no dialog
  5. The item names are item links, each price a link that opens that item's history, "Watchlist" a link that opens
     Items with its Watchlist: `addon:ForeverFreeMarket:history:<key>` and `addon:ForeverFreeMarket:watchlist`, which Blizzard hands
     to `EventRegistry`'s "SetItemRef" callbacks (docs/forever-api-notes.md; not yet verified in game)
* "Chat line when a watch is met" off: no line, the watch is met all the same (the tab shows it)
* **Live checks at the AH** (FRV-151, `scan/sniper/Search.lua`; the setting "Check watched items while the sniper window is
  open", `watchLiveCheck`, on, on the settings page's Watchlist tab): while the sniper window is open at the AH the
  watched items join its search round, so a watch at the AH is checked within about a minute instead of at the next
  deep scan; see Sniper, Watched items below
* **How it tells you** (1.82, FRV-147, `ui/WatchAlert.lua`; each a setting of the Watchlist section, read when it
  shows, all four off: the watch is met without a word):
  * the chat line above (on by default)
  * **Text on the screen** (on): the chat line's summary without links, its first item by name and how many more,
    "Watchlist: Heavy Leather 2s 10c (drops to 2s 50c), +3 more (deep scan)", in a box of the tooltip look
    (`TooltipBackdropTemplate`, as Camp Features' alerts, ported small: no dependency between the AddOns), large text
    on a dark background, centered, its top 150 px under a quarter of the screen above its center: under Camp
    Features' alerts at their default place and size (up to three lines and an "and X more" line), so the two never
    overlap there. About 6 seconds, then it fades in 1.5; a new one replaces it. It takes no mouse input. Its font,
    colors and place are fixed (settings for them only if asked for after seeing it)
  * **Sound** (on): one per check, the one chosen in the list of the game's sounds (every `SOUNDKIT` key A-Z by a
    readable name, "Alarm Clock Warning 2"); the default is the game clock's alarm, neither the sniper's ping
    (`MAP_PING`) nor its coin; a saved sound the client no longer has plays the default
  * **Flash the taskbar icon** (off): `FlashClientIcon()`, the game's icon in the taskbar flashes while the game is in
    the background, for a deep scan left running at the AH (docs/forever-api-notes.md)
* **The sniper** (1.82, FRV-149): a watch and a snipe hand each other the price
  * **Snipe at 2s 50c** (the row menu of an item whose watch has a Drops to, the dialog's button): the item into the
    sniper at that buyout, or its buyout set when the sniper's list has it already, its max. units and what it bought
    kept (`FM.SnipeFromTable` without units, FRV-128; an item cleared from the list has none any more, 1.158, FRV-608); a snipe paused in the sniper window snipes again once the item is
    added. An item without max units is an item without a plan (1.141, FRV-506): with the defaults the Amount dialog
    asks for them first (Esc adds nothing and keeps a pause), or the sniper window opens with its max units focused,
    as Settings > Sniper > Max units says. Not for an item the AH sells per auction (gear, a recipe): no entry, no button
  * **Watch price instead** (a sniper row's right-click menu): the snipe is paused (its buyout, max. units and what it
    bought stay, nothing is bought) and the item gets a Drops to at its buyout; a watch it has already keeps its
    other conditions and its own Drops to (a paused watch is resumed). Resuming the row makes it a snipe again; the
    watch stays
  * **Sniped and watched**: while the sniper snipes the item (in its list, not paused, not done, the sniper switched
    on), its Drops to is silent (no line, text or sound: the sniper's banner and ping are the signal, one instead of
    two) and the state reads "sniped"; Rises to and Changes by go on as before
  * **The snipe finishes** (its max. units bought): Drops to stays off with the state "done: the sniper bought 144"
    until Save in the dialog switches it on again (`so`, kept while the snipe stays done or paused); a snipe without
    max. units never finishes. A paused or removed snipe makes the watch live again: a price under Drops to notifies
    at the next check (the quiet time permitting)
  * The states go through `FM.WatchState`, so the Watchlist list, its tooltip and the dialog show them (tests
    `watchsniper_test.lua`)
* The texts: `FM.WatchLabel(w)` ("drops to 2s 50c, changes by 10% down (20+)") and `FM.WatchState(w, now, key)`
  (the tab's State); the logic is plain Lua, tested without the client (`tests/foreverfreemarket/watch_test.lua`, the tab
  `watchlist_test.lua`, the notification `watchalert_test.lua`, the sniper `watchsniper_test.lua`, the conditions
  without a price `watchconds_test.lua`, the live checks `sniperwatch_test.lua`)

## Sniper (`/ffm snipe`, key `Y`, "FFM: snipe" at the AH, scan/sniper/ + ui/sniper/)

Buys commodities the moment someone lists them at or under your price, one mouse wheel step (or a click on Buy)
per purchase.

* Window (1.34, FRV-39: one frame of 620 × 428, `BasicFrameTemplateWithInset`, opaque; its layer is the setting
  "Sniper window priority" since 1.60, FRV-219, see Settings: until 1.59 always DIALOG, above the marketplace, which
  was HIGH; the whole window drags; since 1.43, FRV-128, at least 620 wide and wider when the
  list's columns need it, see the list), top to bottom:
  * The banner (FRV-40), as wide as the window and colored by what sniping does: an offer to buy in large green with
    a short pulse and the sound ("Scroll or click Buy: 12 Heavy Leather for 25s 20c (2s 10c each)", a price per unit
    that spans several prices "(2s 10c to 2s 20c each)"), "Buying ..." blue, paused orange (combat, a deep scan,
    Blizzard's Sell page or another item's Buy page, a late answer awaited, offers at your price but too little budget
    for one unit), stopped red (the budget spent, your gold down to what it keeps, or sniping stopped by itself: then
    with a "Try again" button that starts it again without closing the window; away from the AH the banner asks for
    the AH instead, and opening the window there starts sniping again), "Bought 12 Heavy Leather for 25s 20c"
    for 3 seconds after a purchase (its chat line stays, unless it is switched off, below), else "Sniping 4 items · a round takes about 3 s" (the
    length of the last full round over the items searched in turn), "· also checking 12 watched items" after it
    while watched items join the round, "Checking 12 watched items" with nothing to snipe (FRV-151)
  * The wheel light (1.43, FRV-128) at the banner's right end, above Add ("Try again" left of it): a green **ON**
    for half a second after each wheel step that reached the sniper (its wheel catcher or its bindings below,
    `FM.SnipeLastWheel`, `FM.SnipeWheelSeen`), else a red **OFF**: it stays red while another frame takes the wheel
    (FRV-82) and while sniping is off (away from the AH; a stop forgets the last step). Its tooltip: "Lights up while
    your mouse wheel steps reach the sniper", and since 1.102 (FRV-374) that Shift + wheel scrolls a window and never
    buys
  * The add row (FRV-41): the item box (Blizzard's `SearchBoxTemplate` with "Add an item" and its own clear button),
    the buyout per unit (Blizzard's `MoneyInputFrameTemplate`: gold, silver and copper boxes, two digits for silver
    and copper), "max units" (buy at most; right-aligned since 1.43; required by default since 1.141, FRV-506: Update and Refresh
    with an empty box add nothing, say why in red and put the focus on it; empty = no limit only with "Require max
    units in sniper" off) and Add (**Update** for an
    item already sniped, "Save" until 1.42; Update keeps what was bought, with a new number or buyout too: 190 of
    200, 300 typed = 190/300). **Refresh** (1.46, FRV-153) shows left of Update while an item of the list is loaded:
    it saves the row like Update and starts the item's Bought now again at 0 with the limit kept (Turtle Scale
    180/12 -> 0/12, 20 typed -> 0/20, an empty box -> no limit and 0 with the requirement off), so a done item is active again at once;
    Bought today stays. Its tooltip: "Save this item and start its Bought now count again at 0. Max units stay."
    The window is at least as wide as the add row with both buttons (`ADD_ROW_W`). From 1.43 to 1.45 an x right of
    "max units" cleared the limit and made the next Update start the count at 0 (two steps, and the limit had to be
    typed again). A Refresh forgets the picks the item was sniped for, as every reset of the count does (below):
    its limit is yours from then on. Typing shows
    8 suggestions with icon, name and the cheapest price now (items known to be sold per auction left out, sniped
    ones marked "sniped"); the empty box with the focus shows the earlier snipes (`saved` without `list`) with their
    saved price. Up / Down mark a suggestion, Enter picks it (the first without a mark) and the focus goes to the
    price; Tab runs item, gold, silver, copper, max units and back (Shift+Tab the other way); Enter in a price box
    or in max units adds or updates. After adding, the row empties and the focus is back in the item box for the next
    one; after an update it empties too ("Updated: ... 190 bought now", or "count started again" after Refresh).
    Shift+click an item (bags, a chat link, a row of the AH) while the
    item box has the focus, or drag one onto the window: it lands in the row, also an item never scanned (its item
    ID is the key; the bag item stays where it is). With the AH open Blizzard also writes the name into the AH's
    search box, as for any Shift+click
  * Under the add row, for the picked item: "Cheapest now 2s 10c · usual price 2s 80c" (`FM.FreshUnitPrice`,
    `FM.FairPrice`; "no AH data yet" without either) and in orange "a vendor sells it for 50c" when an unlimited
    vendor offer is not dearer than the typed price. The price is never filled in from the market. The form's
    messages show there for 5 seconds or until the next input
  * The list (Blizzard's `WowScrollBoxList` + `MinimalScrollBar`, 8 rows, the bar shows with more: 15 items scroll,
    2 show no bar): Item (icon, name in its quality color, a long name on two lines), Buyout ("Max price" until 1.42;
    with a "+" after it the highest of the prices its picks have, 1.226, FRV-927), Cheapest now (the cheapest unit of others from the last search, with the units at or under your buyout in green,
    "none listed", "-" before the first search), Bought now (1.43, FRV-128: the units counted against the item's
    limit, "490/1,000", without a limit the units since the count was last reset, "490"; a 0 in grey), Bought today
    (every unit of the item the sniper bought today on this character, "980"; until 1.42 one "Bought today" column
    held both, "980  490/600") and the state in words: "at your
    price" (green row), "buying" (blue), "confirm", "budget spent", "over budget", "not stackable", "done", "paused"
    (both greyed; a done item says "done" also while paused; "paused: failed" in orange, the sniper's own pause of
    1.102 to 1.138, is gone since 1.139, FRV-482). A row with an offer has a Buy button (Confirm while its
    quote waits for a second step, see below). At the row's right end (1.39, FRV-101): pause / resume (Blizzard's
    stopwatch pair: the pause icon while it snipes, the play icon while it is paused, below) and x = stop sniping it
    (its price and number stay saved, its count starts at 0 when it is added again); without the scroll bar the rows
    reach the end of the header line, with it (more than 8 items) they make room for it
    (`ScrollUtil.AddManagedScrollBarVisibilityBehavior`; until 1.38 the room stayed empty). Every column after the
    name is as wide as the widest of its header and its values (1.43, FRV-128, `Layout`: measured with
    `GetUnboundedStringWidth` in the row's font when the window is made: a buyout of 999g 99s 99c, "999g 99s 99c
    (99,999)", "99,999/99,999", "999,999", the longest state), so nothing is cut with "..." (until 1.42 a limit of 1000
    showed "980/10..."); the window is as wide as that needs, also with the scroll bar. The headers Buyout, Cheapest
    now, Bought now and Bought today explain themselves on hover. Click a row = load it into the add row. The row
    tooltip: the buyout, "Bought now: 190 of 300 for 4g 10s" (without a limit "190 for ..."), cheapest now, units at
    or under your buyout, when it was searched, the offer, "Bought today: 37 for 1g 2s". While sniping the list and
    its bar take no wheel step (it scrolls by the bar) unless Shift is held (1.102, FRV-374: then they scroll with
    the wheel and nothing is bought, `FM.SnipeWheelBuys`, `FM.SnipeWheelChanged`), away from the AH they scroll with
    the wheel
  * The budget (FRV-94): "Automatically refresh budget [x]" (on by default: every opening of the window starts the
    budget again from your gold), "Budget [50] % [bar] [refresh icon]" (the bar: spent since the budget was last
    refreshed, of the budget; yellow from 75%, red once spent; before the budget first started today "starts when
    sniping starts at the AH"), "Set budget manually [ ] [g] [s] [c]" (off by default; while off its boxes are
    greyed out, while on the % box is; the boxes apply on Enter or a lost focus, Esc shows the saved amount again).
    Hovering the budget row shows three lines: "50% of your gold at 13:06" (or "Set manually: 5g"), "Spent by the
    sniper today" and "Left" (the budget minus what the sniper spent since its last refresh)
  * **Clear done**, **Clear paused** and **Clear all** (1.72, FRV-223, in place of FRV-171's one "Clear"), one group
    at the right end of the "Automatically refresh budget" row, in this order, Clear all's right edge on the refresh
    icon's (90 px each, 4 apart). Clear done removes every item whose Bought now reached its limit, Clear paused every
    paused item (an item both done and paused goes with either), both at once; Clear all (FRV-171's Clear, below) every
    item after its confirmation. A button with nothing to remove is greyed out; each tooltip says how many items it
    removes ("Removes 3 done items"), also over a disabled button. Removing works like each row's x
    (`FM.SnipeClear(which)`, `FM.SnipeClearCount(which)`, which = "done", "paused" or nil). Clear all (1.46, FRV-171):
    stops sniping every item of the list at once, paused ones too, as each row's x does
    (`FM.SnipeClear`: their buyouts and numbers stay remembered and are suggested again by the empty item box, Bought
    today stays, a purchase not confirmed yet is cancelled, a confirmed one is left to the server's answer). One
    confirmation step like a row's Buy -> Confirm: the first click turns it into "Confirm" for 3 seconds, the second
    click clears and the line under the add row says "Stopped sniping 8 items."; after 3 seconds, or when the window
    closes, it is "Clear all" again. Disabled while the list is empty. An add row that was editing a listed item empties
  * The `?` left of the gear: seven lines of help (the sixth since 1.141, FRV-506: max units; the fifth names the price thresholds and
    the seventh the sounds since 1.155, FRV-558, FRV-560)
* Where it opens: a dragged position (`snipePos`, also one saved by an older version: the window is clamped to the
  screen), else at the AH's right edge while the AH is open, else the screen's center. It follows the AH: when the AH
  closes the window hides (a frame later, so an Esc that closes the AH and the window together counts as closed by
  hand: Blizzard's Esc closes the AH before the special frames) and it comes back when the AH opens again in the same
  session (sniping resumes; not with "Reopen it with the Auction House" off, Settings > Sniper, 1.173, FRV-596); closed by hand (x, Esc, the key) it stays closed. Opened away from the AH it is a window
  for editing the list
* Settings (FRV-45; the Sniper tab since 1.85, FRV-255; the gear left of the window's X opens it since 1.180, FRV-597,
  as the marketplace's gear does): *Purchases* the sounds (1.155, FRV-560; one switch for both,
  "Sounds for an offer and a purchase", `snipeSound` on, until 1.154, retired without migration): "Enable offer sound"
  (`snipeOfferSound`, off: a new offer of an item at your price, the moment its hit appears while no purchase runs)
  and "Enable purchase sound" (`snipePurchaseSound`, off: `COMMODITY_PURCHASE_SUCCEEDED`), each with, indented under
  it and greyed while it is off, Sound (`snipeOfferSoundKit` default `MAP_PING`, `snipePurchaseSoundKit` default
  `LOOT_WINDOW_COIN_SOUND`: the Watchlist's picker, every SOUNDKIT sound A-Z, a preview on pick and after a moment's
  hover, a play button; a key the client no longer has plays the default), Sound channel (`snipeOfferChannel`,
  `snipePurchaseChannel`: `SFX` "Sound Effects" (default), `Music`, `Ambience`, `Dialog`, `Master`,
  `FM.SOUND_CHANNELS`; the preview plays on it) and "Time between sounds for the same item [1] seconds"
  (`snipeOfferGap`, `snipePurchaseGap`, 0 to 60, 0 = no limit; per item, the offer's and the purchase's counted apart,
  `S.soundAt`); played by `FM.PlaySoundKey` (ui/WatchAlert.lua, shared with the Watchlist: `PlaySound(id, channel)`
  in a `pcall`, a channel the client refuses with an error plays on the default, a muted channel stays silent; see
  docs/forever-api-notes.md, Sounds); under the Settings scope, as "Flash the taskbar icon on an offer"
  (`snipeOfferFlash`, off, 1.180, FRV-599: `FlashClientIcon` at each new offer, with the sound or without it, seen while
  the game is in the background). Then "Confirm every purchase with a second wheel step"
  (`snipeConfirmClick`, off; the game may switch it on itself, see below, and the chat line then names this option)
  and "Chat lines for purchases and plan changes" (`snipeChat`, on, account-wide, 1.173, FRV-595): off, "Bought 12x
  Heavy Leather for ..." and "The sniper follows the new plan: ..." say nothing; errors, stops, why a purchase failed
  and the answer to a click always print;
  the groups "Max units" (1.141, FRV-506, below) and "Price thresholds" (1.155, FRV-558, below)
* Max units (1.141, FRV-506; until then an item without a number bought what the budget allowed: one Shift+click on
  Fel Hide bought 10 for 70g each): "Every sniped item needs max units" (`snipeRequireUnits`, on) and "After adding an item
  without a plan to the sniper" (`snipeNoPlan`): Ask for its max units (`dialog`, the default, the Amount dialog), Add
  it and put the cursor in its max units box (`focus`), Add it without max units* (`none`, greyed with "Turn off "Every
  sniped item needs max units" first." while required, where it reads as the dialog; since 1.164, FRV-586, a saved choice
  of it is kept and counts again once they are not required), with the footnote "*Highly not recommended. ..." under it
  * While required no path adds an item without a number: `FM.SnipeSet` and the add row refuse one, `FM.SnipeFromPlan`
    names a purchase without units ("no max units, not added: ..."), and an item without a plan (a marketplace row
    that sends no units, a pick without AH purchases, a watch's Snipe at; no units and no number of its own: an item
    that is not in the list has none, 1.158, FRV-608, until then a row bought in full, cleared and sent again came back
    with its old number and Bought now 0 and was bought a second time) goes by the choice: the Amount dialog (nothing added until its Enter), or added with the window opened and its max units
    box focused (`FM.ShowSnipe(key, "units")`), or, with the requirement off, added as it is
  * The Amount dialog (`ForeverMarketSnipeAmount`): the item's name as its title, "Amount" and a box of up to 5 digits
    with the focus, no buttons but the X (1.248, FRV-1233; it closes as Esc does); Enter adds the item with that number
    at the price its path gave (a new item reads 0/2 for 2), an empty box or 0 adds nothing and says so in the chat, Esc closes it; one at a time
  * For a craft's row (1.248, FRV-1233: Craft, Learn, Level up, an item of Items, the Watchlist, Favorites or Ignored whose best
    use is a craft) the same window asks "Items to make", whatever `snipeNoPlan` says: empty, on Level up with the
    stretch's number of items. Enter sends the materials for that many (`FM.SnipeMaterials`, the calculation of "Snipe
    materials...", with the price threshold of the tab clicked; Shift+right-click from 0). When nothing can be sent the
    window stays open and a red line under the box says why, in the words of "Snipe materials..."
  * An item without a number while required (saved before 1.141, or added with the cursor in its box): it stays in the list,
    neither paused nor removed, but is not searched, gets no hit and is never bought; its row reads "set max units"
    (orange, greyed) with a tooltip line, its Buy page's banner says so, and one chat line names such items at the
    first start of sniping in a session. Switching the requirement (or Defaults) takes effect at once
    (`FM.SnipeUnitsRuleChanged`)
* Price thresholds (1.155, FRV-558, `trade/SnipePrice.lua`, Settings > Sniper > Price thresholds): a snipe from the
  market table (Shift+click, Shift+right-click, the row menu's Snipe and Add plan to sniper) goes in over the table's
  price, so an offer the price moved by a few copper since the scan is still bought
  * One section per tab the click comes from (`FM.SNIPE_THR_SECTIONS`, core/Defaults.lua; `FM.SnipeThrSection` by the tab's
    id): Global, Picks, Craft, Learn (Level up too), Flip, Items (All items, Watchlist, Favorites, Ignored; a row
    stands for its best use's numbers but the section is the list it was clicked in). Each: "[ ] Add [1] % to snipes"
    (`snipeThr<S>PctOn`, `snipeThr<S>Pct`, 0.1 to 999, one decimal: `FM.SETTING_RANGE`'s third value), "[ ] Add [g]
    [s] [c] to snipes" (`...AmountOn`, `...Amount`) and "When both are checked:" Add higher value / Add lower value /
    Add sum of values (`...Logic`); all but Global "Use global threshold settings" (`snipeThr<S>Global`), Picks "Use
    dynamic snipe thresholds" (`snipeThrPicksDynamic`). Defaults: Global the % checked at 1; Picks dynamic (global
    off, its own % and amount unchecked); Craft, Learn, Flip and Items global, their own % checked at 1. Under the
    Settings scope (`FM.CHAR_SETTINGS`), no input of the plan
  * Greyed (`FM.SnipeThrLive`; a greyed control keeps its value): with "Use global threshold settings" checked the
    rest of the section, Picks' dynamic too; with dynamic checked the % and amount rows and the dropdown; an input
    while its box is unchecked, the dropdown while not both are (`FM.SettingPairLive`)
  * The price sent (`FM.SnipeThrPrice`): the table's price plus `FM.PicksMinUnit(rule, price)` (the % of the price
    and / or the amount, both by the logic), rounded up to a whole copper (a float's error never adds one: 1000 x
    1.1% is 1011); neither box checked adds nothing. Defaults: a Flip row at 13s 69c goes in at 13s 83c
  * Picks dynamic (`FM.PickSnipePrices`): each AH purchase of the pick at the highest price at which it still earns
    the plan's Profit minimum (`FM.trade.pickProfit`, the rule the plan shown was made with) when every AH unit it buys
    costs that much: the plan records per pick `snipeDyn` = { v (what one item brings as the Profit check counts it:
    its profit per item plus its cost per item), other (what the plan counted of its cost outside its AH units:
    materials held or from a vendor; `FM.PickAHCounted` takes the AH units' `trial.ahCost` off), div (the items its
    cost is spread over), spend (its AH purchases at their "up to" prices, `FM.PickAHSpend`, recorded with `pick.buys`
    before a set flip's units bought since its plan come off them: review round 1 of PR 220) }; one uplift k for all its AH purchases, (`FM.MaxCostFor`(rule, v) x
    div - other) / spend - 1, each price its "up to" x (1 + k) rounded down to a copper. `FM.MaxCostFor`: the % alone
    v / (1 + %), the amount alone v - amount, both "higher" the smaller of the two, "lower" the larger, "sum" (v -
    amount) / (1 + %). A craft pick raises all its AH materials by the same share; a flip pick prices on its Expected
    per item (`FM.FlipOutcome` falls by one copper per copper of cost). No room (k at or under 0) or no numbers: the
    plan's prices. At most 1.5 times the "up to" (1.161.2, FRV-607, decided by the maintainer: k at most
    `FM.SNIPE_DYN_MAX_UPLIFT`, 0.5): a pick whose AH materials are a small share of its cost could otherwise snipe a
    cheap reagent at many times its price (a 5c reagent of a 1g 90s craft up to 1g 22s 70c); a lower k only lowers the
    cost, so the pick still earns its minimum. A pick added with your max prices ("Add item to Picks...", FRV-381: `ownPrices`) keeps them, with
    no threshold. With dynamic off or Picks on global, the section's rule as on the other tabs
  * Applied once, in ui/table/Tooltips.lua `SnipeTargets` (`FM.SnipeThrTargets`): the click's hint
    (`SnipeLabel`), `SnipedForPlan`'s comparison with the saved price, the chat line ("Sniping ... up to 13s 83c") and
    the Amount dialog (FRV-506: it keeps the price it was handed and its Enter sends it as it is) all carry the raised
    price; a craft's row (1.248, FRV-1233) gets it on each material when the number of items is entered
    (`FM.SnipeNeedsOf`), before the budget is checked; the plan's steps line keeps the plan's own price. Not raised: a price watch's Snipe at, the "Add item to
    Picks..." and "Snipe materials..." dialogs (ui/AddPick.lua) and the sniper window's own form
* Runs only while the window is open at the AH: the sniped items are searched round robin with
  `C_AuctionHouse.SendSearchQuery` through the search queue the Sell tab shares (1.72, FRV-50, `scan/SearchQueue.lua`:
  one search at a time, the sniper's first; a Sell tab search takes the sniper's slot when it has nothing to search or
  after waiting 2 s, up to 30 s while an item is busy, Search order below). The AH's throttle sets the pace (1.200, FRV-715): the next search leaves
  as soon as the AH is ready again after the last answer (`IsThrottledMessageSystemReady`,
  `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`), measured 0.46 to 0.76 s after the search before it (FRV-617), never sooner than
  0.3 s after it (`SEARCH_GAP`; until 1.199 0.65 s, longer than the AH's own wait in the early hours). Blizzard's
  documentation restricts search queries to 100 calls a minute, so only a few follow each other that fast: up to 4 saved up
  while none went out, then one every 0.63 s, every caller's counted (`FM.SearchAllowed`, `scan/SearchQueue.lua`), which is
  at most 99 in any minute. When the AH drops a
  message or answers "busy" (`AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED`, `AUCTION_HOUSE_SHOW_ERROR` 7) while sniping, the
  0.65 s are back until you close the AH, said once in the chat ("The AH could not keep up with the sniper's
  searches. Until you close it they go out at most every 0.65 s"). Searching pauses in combat, while a deep scan runs or its request waits for a free AH (1.41), on Blizzard's
  commodity Sell page and on the Buy page of
  an item you don't snipe: those pages read the results of their own item and reset on every new result, so a
  search of another item would empty them. On the Buy page of a sniped item (1.17.2, before it paused there
  too) only that item is searched, every 2 s (its list jumps to the top on every result), and its hits are
  bought with the wheel like any other: the page itself never takes a quote, only its buy window does. Setting
  or changing a snipe looks at the results the client already holds for the item, so its offers become a hit
  without waiting for a search. Units of other sellers at or under the price that fit
  the budget and the item's units still to buy become a hit (sound). Your own units are subtracted
  (`numOwnerItems`), like Blizzard's buy page does; units of your other characters count as offers (the server
  sells them like any other).
* **Search order** (1.168, FRV-615): purchases and searches share the AH's messages, and each takes the AH's wait plus its
  answer, about 0.45 to 0.75 s (measured in FRV-617; a purchase is two of them), so a search of another item between two purchases costs an offer of the busy one. An item is busy (hot) for 10 s after
  a hit, a purchase or a refused quote of it:
  * every second search is the busy item's, several of them in turn, and the first search after its purchase ends is its
    own, unless a hit of it is ready already (below); the other sniped items share the rest, and one of them goes at
    least every 30 s, also while purchases follow each other without a break
  * watched items and the search queue's other askers (the Sell tab, the Buy tab, Undercut scan) wait meanwhile, at most
    30 s each time, and then go also while a hit waits for the wheel
  * when a hit appeared less than 0.6 s ago (0.3 s until 1.199, when the next search left later; FRV-715) and the wheel moved within the last second, no search goes out: the purchase
    of the next wheel step is the client's next message
  * the banner's "a round takes about" is the time until every item (and the round's watched one) was searched; a busy
    item searched more often makes it longer
  * with no busy item the order is the plain round as before
* **Watched items** (FRV-151): while the window is open at the AH and "Check watched items while the sniper window is
  open" (`watchLiveCheck`, on; the settings page's Watchlist tab) is on, the items with a price watch join the round,
  so a watch is checked within about a minute instead of at the next deep scan (Price watch above):
  * one watched item per round, after the round's sniped items, the next one in the following round (sorted by key,
    `FM.WatchKeys`): the snipes keep their pace and a round grows by one search (about 0.5 to 0.75 s); with nothing to snipe (an
    empty list, or every row paused, done or without budget) one watched item about every 2 s. In numbers: about 30
    watched items are checked within a minute beside two snipes, more of them more slowly, and the deep scan covers
    all of them every 15 minutes anyway
  * not a paused watch, and not an item its snipe searches anyway (in the list, not paused, not done, budget left:
    searched once, by its snipe); an item the client does not know yet waits for a later turn
  * an item sold per auction (gear, a recipe) too: nothing is bought, so the sniper's limit to commodities does not
    apply; it is searched as the Sell tab's (`SendSellSearchQuery`), and its answer is no "cannot be sniped" error
  * **gear with "of the ..." variants** (1.206.1, FRV-778) is checked by its variants' own keys, as the Buy tab checks the
    item as a whole (Live prices, above): the AH leaves the search by the bare item ID unanswered for it, so until 1.206.0
    such a watch was never checked here. A browse search of the item's name shows the keys, then the cheapest 3 variants
    are searched and their listings put together
    * each of these searches takes one turn of a watched item and counts in the sniper's pace: a check is 2 to 7 turns (up
      to 4 batches of rows, up to 3 variants), and no other watched item is searched until it is over. A hit and a purchase
      go first, as before every turn
    * with more variants listed than were read, the watch knows the listings up to the price of the cheapest one left out.
      Enough units for its Min. units in them: checked as by any search, except "N % under its usual price",
      which needs the whole list. Too few: nothing changes. Only a browse answer read to its end without the item says "none listed"
    * the answer of one variant alone tells the watch nothing, only what the check put together at its end (1.206.2): the
      item's live list may still hold listings of variants not read yet, also ones sold since
    * a variant's answer that comes after the 3 s its search is waited for (1.212, FRV-792) is still that check's, for 30 s and
      while the check runs: its listings join it and the variant is not searched again. One that comes after the check's end
      updates the item's live list, but alone it tells the watch nothing either
    * somebody else asks for the item while its check runs (its row on the Buy tab, Check all, Undercut scan): the check is
      theirs and goes on in the search queue, without the sniper's turns (1.206.2); its answer reaches the watch too
    * the browse search fills the list of Blizzard's Browse page, so it waits until 5 minutes after the last browse search of
      anybody else (yours above all). The same item is checked again 30 s after its check ended, 2 minutes after one the AH
      did not answer
    * not yet verified in game that a search by a variant's key is answered: the maintainer's `searchLog` of 2026-12-20 holds
      none. The first such check of an item per visit is in that log (`asker` `watch`)
  * they wait wherever the sniper's searches wait (combat, a deep scan, a stop, Blizzard's buy window), and also while
    a hit waits for the wheel (a search of another item must never delay or replace it; one goes after 30 s all the same
    since 1.168, FRV-615, Search order above), on any Blizzard Buy or Sell
    page and on its Auctions tab (a search answer replaces those lists); never `SearchForItemKeys` (its answer
    replaces Blizzard's Buy list and Auctionator's results). Off with the setting, the marketplace or the sniper
  * the answers go the way of every search (`scan/Search.lua`: the watch's check, its notification, the price in the
    table); the log keeps them once per 10 minutes per item, as a sniped item's (`FM.SnipeSkipCapture`; an item keeps
    40 search records). Tests `sniperwatch_test.lua`
* While sniping, a mouse wheel step (up or down) anywhere on screen buys (1.30, FRV-82): an invisible full-screen
  frame above every window (`ForeverMarketSnipeWheelCatcher`, TOOLTIP strata, frame level 10000) takes the wheel
  and nothing else: clicks, hover tooltips and dragging reach the windows below, no window scrolls with the wheel
  (the marketplace, a profession window, the chat, the sniper window's own list) and the camera does not zoom. It
  shows while sniping runs (the window open at the AH) and hides with it. Under it, as before 1.30, the wheel is
  an override binding that clicks a hidden button (it fired only where no window took the wheel); when the game
  blocks a purchase call from a wheel step on the frame (not a hardware event there), the frame goes until
  `/reload`, the chat says so, and the binding buys again. One step = `StartCommoditiesPurchase(itemID, qty)` for
  the newest hit (a hit lives until the next search result of its item replaces or clears it, at most 30 s, FRV-40;
  8 s before 1.34, which let a list of 13+ items drop a hit before its item was searched again; shrunk to the budget
  and the units left when another purchase came since). A row's Buy button (1.34, FRV-40) does the same for that
  row's hit (`FM.SnipeBuyRow`), with every check of a wheel step; a click on it should count as a hardware event like the
  click the binding sends to the hidden button: the maintainer's test of the Buy tab's button, which makes the same call, passed
  (1.181.3, 2026-12-17; no such purchase is in his `R.buyLog`), this button was not looked at on its own (FRV-439,
  scene 3). When the game blocks a purchase call from it, the
  buttons go until `/reload`, the chat says so and the wheel buys as before. The quote (`COMMODITY_PRICE_UPDATED`) is confirmed
  at its own total when that is at most the hit's cap or all its units cost one price (below), its unit price not
  above your price, its units not more than the item still has to buy, it is this purchase's quote (below), and it fits
  the budget and your gold; else it is cancelled. One purchase at a time, a hit is used once.
  * The cap (1.165, FRV-612, `FM.SnipeCap(rows, qty)`): the most a hit's units may cost while the server takes them from
    the offers at or under your price that the search showed, whichever of them it takes: the dearest units of those
    offers; units they do not have count at their dearest price. With 15 at 12s 40c, 78 at 12s 43c and 100 at 12s 60c
    shown, your price 12s 80c and 160 asked, the cheapest 160 cost 19g 99s 74c and the cap is 20g 05s 80c. Until 1.164
    the total had to be at most what the cheapest units cost, so a purchase failed as soon as someone else took a few
    of them, though the next ones were at your price too. Units a refused quote showed to be gone (below) count in the
    cap (the search showed them), units just bought do not (below). Units above your price: with every offer at one price a single one
    of them puts the total over the cap; next to cheaper ones it can fit, but the quote's average never passes your
    price. The hit is sized by the cap too: as many of the cheapest units as their cap fits the budget's room, so a
    quote inside the cap is never refused for the budget it was found with. An offer of which the room does not pay one
    unit counts like one above your price: with 12g left, your price 14g and one at 10g and one at 14g listed, the one
    at 10g is a hit with a cap of 10g
  * One price above the cap (1.165, FRV-620): the AH's list can lag behind what the server sells, and the units there
    can all cost more than the offers the search showed and still no more than your price. A quote above the cap is
    confirmed too when all its units cost one price at or under yours: its total is exactly its unit price times the
    units (8 at 10s 48c shown, your price 12s 80c: 8 for 1g 1s 60c is 12s 70c each). A total that is no such multiple
    mixes prices, and a unit of it may cost more than yours, so it is cancelled (8 for 1g 2s 14c). The server tells
    only the total: a few units at different prices can add up to such a multiple (10s and 14s are two at 12s), never
    above your price on average. On 2026-12-13, 23:16 to 23:19, the cap alone confirmed 1 of 40 quotes for Rugged
    Leather (4 units), with this rule 10 (56 units). Such a quote can pass the budget it was found with: cancelled as
    "over the budget", which tells nothing of the units there
  * A quote under what the hit's units cost is confirmed at once, at its own total (the budget, Bought now's gold and
    the purchase log count that total). The server sells units the searches never showed: on 2026-12-06 38 at 39c while
    they showed 49c as the cheapest. From 1.102 to 1.164 (FRV-373) the first such quote of an item was cancelled and
    only its second within 60 s confirmed, and until 1.101 none, in case it was another purchase's quote; that is told
    apart now (next point)
  * Whose quote it is (1.165, FRV-612): the events carry no item, so two checks. A purchase of another caller
    (Blizzard's window, Auctionator) that starts while the sniper's waits for its quote or its confirm step ends the
    sniper's, without a confirm and without a cancel (the purchase pending at the server is the other one's now; chat
    "another window started a purchase"), and the sniper starts nothing until that start was answered, at most 5 s
    (`FM.OnAHRequest` in `scan/AHTraffic.lua`, which follows every `StartCommoditiesPurchase` of the client; a
    confirmed purchase of the sniper only waits for its answer). And a quote's unit price is its total divided by the
    units asked, rounded down, as in all 107 quotes of the maintainer's logs: one that is not is never confirmed
    ("the server's price is not for these units"), and the sniper waits for its own (at most 30 s)
  * Units just bought (1.165, FRV-613): a search answer that comes right after a purchase can still list the units it
    took. For 10 s after it, while a price shows exactly the units it showed before the purchase, the units bought there
    come off that row before a hit is sized, so the same units are not asked for twice; a price with another number, or
    none, is taken as it is. Cheapest now and the units at your price stay as the AH shows them. Only a purchase whose
    quote was what its rows cost says which units it took, so any other leaves no note; a new price, a pause and a
    removal of the item forget them
  * Units left after a purchase (1.168, FRV-615): what the item's last answer still shows at your price, less the units
    just bought (those of which the quote does not tell the rows are only counted off), is a hit at once, so the next
    wheel step buys it without a search in between. It lives 10 s or until the item's next answer. Until 1.167 every
    purchase was followed by a search of the item, about a second for each
* With Shift held the wheel never buys (1.102, FRV-374): Shift + wheel scrolls the window under the cursor, as without
  the sniper. The full-screen frame hides while Shift is down (`MODIFIER_STATE_CHANGED` for either Shift key, checked
  again on every tick for a release the client did not report) and shows again when it is released, only while
  sniping; a step that reaches it or the hidden button with Shift held is swallowed (nothing starts, no quote is
  confirmed, the light stays off); the sniper window's list scrolls (above). A row's Buy button still buys. Without a
  keybinding of its own, Shift + wheel would fall back onto the plain wheel's keybinding, which is the sniper's while
  sniping, so with the sniper's wheel bindings `SHIFT-MOUSEWHEELUP` and `SHIFT-MOUSEWHEELDOWN` get the plain wheel's own
  action (`GetBindingAction`, the camera's zoom by default) as override bindings of the same owner, set and cleared
  with them and never in combat; a Shift + wheel keybinding of yours is left alone (not yet verified in game,
  `docs/forever-api-notes.md`)
* The server's quotes and answers carry no item, so nothing new starts while an older one could still arrive:
  after a purchase cancelled before its quote came (until that quote comes, at most 30 s), after a confirm
  without answer in 15 s (60 s), and while Blizzard's buy window is open (answers while it is open are
  Blizzard's). A confirm without answer stays counted (gold and units); the next answer within 5 minutes is
  matched to it (answers come in order), and a late failure still keeps them counted. A refresh of the budget waits
  for it.
* The documented `COMMODITY_PURCHASED(itemID, quantity)` and `ITEM_PURCHASED(itemID)` would name the bought item,
  but they do not fire on Forever (FRV-54: logged from 1.25 to 1.29 next to every purchase event, about 30
  commodity purchases and one item purchase without either; `docs/forever-api-notes.md`), so the matching by
  order stays.
* If the game blocks the automatic confirm, the next wheel step (or the row's Confirm button) confirms
  (`snipeConfirmClick`, which the settings panel also switches on and off). A blocked or forbidden start, a confirm
  blocked even from a wheel step, 2 purchases in a row without a quote or 2 confirms in a row without answer stop
  sniping with one message, until "Try again" in the banner or the window or the AH is opened again.
* Budget per character `r.snipe.budget[name]`, one for all items together (FRV-42, FRV-94): `base` = your gold when
  the budget was last refreshed: the first sniping after the daily reset, the refresh icon, and every opening of the
  window while "Automatically refresh budget" is on; `total` = gold the sniper spent since (what counts against the
  budget); `day`, `spent[key]` and `units[key]` = gold and units the sniper spent and bought today. A refresh keeps
  the day's numbers; only the daily reset zeroes them (until 1.34 Reset dropped them with the budget, so "Spent
  today" could show 0c after a Reset; gold spent outside the sniper, at Blizzard's buy window or in Auctionator, was
  never the sniper's). All items share `snipeUniversalPct`% of `base`, or with "Set budget manually"
  (`snipeManual`) the amount typed in (`snipeManualAmount`, copper); a refresh starts that amount again too. Sniping
  never takes your gold under `base` minus the budget (the floor, which also catches gold spent elsewhere or
  anything the bookkeeping missed). Gold and units are counted when a purchase is confirmed and only given back on
  `COMMODITY_PURCHASE_FAILED`; a refresh waits while a purchase waits for its answer. Until 1.25 the universal
  threshold could be switched off for a % per item (`snipeUniversal`, `saved.pct`): that mode is gone (FRV-42), both
  are left unused in the saved data, and items saved with their own % snipe under the one budget.
* Buy at most N units (1.25, FRV-43): `saved.n` = N, `saved.got` = units bought since the count was last reset
  (1.43, FRV-128: counted with or without a number, the window's Bought now; until 1.42 only with a number, since it
  was set), `saved.paid` = what they cost. A hit takes no more than N - got, so the last purchase stops at exactly N;
  at N the item is done (grey row, "144 / 144 done", not searched, never bought) and stays in the list until you
  remove it, raise its number or reset it. Units are counted with the gold: at the confirm, given back on
  `COMMODITY_PURCHASE_FAILED` (not when the count started again since), kept when no answer comes. Since 1.43
  (FRV-128) Update keeps the count, with a new number, a new price or no number (190 of 200, 300 typed: 190/300; a
  number under what was bought leaves the item done); only the add row's Refresh (1.46, FRV-153; the x by "max units"
  followed by Update before) (`FM.SnipeSet(key, price, units, true)`) or adding the item to the list again (after
  removing it, or for the first time) starts it at 0. The marketplace's Shift-click adds its units to the limit and keeps the count, its
  Shift+right-click sets the limit and starts the count again (below, Marketplace). Until 1.42 a new number, typed
  into the box or another one from the table, started the count again. The daily reset doesn't touch it. The budget applies on top: whichever is reached first stops the item.
* Pause (1.39, FRV-101, `saved.paused`, `FM.SnipeSetPaused`): the row's pause button ("Pause sniping this item" /
  "Resume sniping this item") stops an item without removing it: a paused item is not searched in a round, has no hit
  (a new result of it only updates Cheapest now) and is never bought; pausing also cancels a purchase of it that
  waits for its quote (a confirmed one only the server's answer ends). Its price, "buy at most" and what it bought
  stay; resuming looks at the results the client holds at once. The pause is saved, so it outlasts closing the window,
  a `/reload` and a relog; a new price keeps it, an item removed and added again starts unpaused. "Sniping N items"
  counts only what is searched (not paused, not done); with nothing left to search the banner says "Every item is
  paused, done ... Resume one or add another." (with only done items: "Every item is done (its number bought) or
  cannot be sniped. Refresh a done item to buy its number again, or add another.", 1.46, FRV-153); on Blizzard's Buy page of a paused item "... is paused. Resume it, or
  go back to the item list for the others."; the marketplace's chat line ends "(paused)" for a paused item.
  * Only you pause an item (1.139, FRV-482): from 1.102 to 1.138 (FRV-373, `saved.pauseWhy`) the sniper paused an
    item itself after 3 failures in a row of the same offer, and with units the AH still shows but no longer sells that paused items whose
    next units were real. An item it paused that way resumes at the first read of the saved data; your own pauses stay
* Units really there (1.168, FRV-614, `scan/SniperQuote.lua`): the AH's search can show units the server no longer sells:
  ones just bought, or held by another buyer's purchase that waits for its confirm. The quote is the truth: the server
  fills a purchase with units above your price only when the ones at or under it ran out. So a quote that got dearer
  than your price tells how many of the units asked are there (`FM.SnipeUnitsThere`):
  * x of the units came from above your price, the cheapest ones the last answer showed there, when the other units cost
    something between their cheapest and their dearest sum at your price. 83 asked at 1s 61c, 106 listed at 1s 62c, the
    quote 1g 34s 33c: x = 70, so 13 are there. Several x can fit when the units asked span several prices: the fewest
    units are there for sure, the others may be (160 asked of 15 at 12s 40c, 78 at 12s 43c and 100 at 12s 60c, 60 more
    at 12s 90c, the quote 20g 26s 50c: 100 sure, 15 possible). When no x fits (the list is older than what the server
    sells), nothing is sure and half of the units asked are possible
  * An answer that comes between the purchase and its quote (a search already on its way) is the one the quote is read
    against. When every unit asked fits its rows at your price, none is proven gone: no note, the chat says "the offers
    changed meanwhile", the next wheel step asks for that answer's units
  * A hit of the sure units is ready at once, so the next wheel step buys them without a search; after it one of the
    possible ones, the same way. Such a hit spans several prices like any other, and lives 10 s or until the item's next
    answer. From 1.139 to 1.167 the item bought one price at a time after a refusal
  * The item's note keeps the units that are not there out of its hits while later answers still show them: an answer
    with more units at your price grows the hit by the new ones, one with fewer takes the missing ones off the units
    that are not there first. The note lasts 20 s from its quote; when the first quote after that proves it again, twice
    as long, at most 10 minutes; a purchase after it ran out starts at 20 s again. It is in memory only, and a new price,
    a pause, a removal and a new start of sniping forget it. An item whose picks have several prices has a note for each
    (1.226, FRV-927)
  * Cheapest now and the units at your price stay as the AH shows them. A refusal without a quote (the offer gone, no
    valid price, a confirmed purchase that failed) says nothing of the units there: the next answer decides
  * The chat says what the quote told: "only 13 of the 83 units are still there at your price, the next wheel step buys
    them", "at most 20 of the 40 units may still be there at your price, the next wheel step tries them", "the units at
    your price are gone"
* No ghost listings any more (1.168, FRV-616): from 1.139 to 1.167 (FRV-482) an offer the server refused twice, with the
  sniper's own search between the two still showing it, was left out of the item's offers for up to 48 hours. Most such
  rows were units just sold or held, which the AH shows a few seconds longer: on 2026-12-09 96 Murloc Eyes were refused
  twice and 98 bought within the next minute. The saved ones (`R.snipe.ghosts`) are dropped at the first read
* Each failure is said once (1.102, FRV-373): the chat line "Snipe of <item> cancelled: <reason>" (or "failed: ..."
  for a confirmed purchase) comes once per item, reason and offer, so a wheel step that meets the same refusal again
  says nothing new; a new offer or another reason says it again, and a purchase of the item forgets it. Until 1.101
  every wheel step printed its line. Every failure still goes into the log (below)
* The log (1.102, FRV-373, `R.snipe.log`): every failure is one line, with the quote's numbers next to what the search
  showed, and AH errors while sniping (`AUCTION_HOUSE_BROWSE_FAILURE`, "Internal auction error." on Blizzard's browse
  list; `AUCTION_HOUSE_SHOW_ERROR`); the last 100 lines are kept, for an analysis outside the game (Data format)
* The timing log (1.165, FRV-611, `R.snipe.times`, the last 6000 lines, 400 until 1.199, Data format): one line per purchase attempt, a
  purchase that went through too: what was asked, the cap, the quote and the result; the milliseconds of each step (the
  search's answer, the wheel step, the quote, the confirm, the server's answer); the AH's throttle events between start
  and quote and between confirm and answer; and every AH request that went out meanwhile, also another AddOn's. An AH
  error while sniping is a line with the kind of the last request before it. Since 1.200 also (FRV-716) what went on at
  the AH between two attempts at most 10 s apart (a cancelled purchase's cancel and what it got included), and a line for
  every search answer of an item within 60 s of the sniper's purchase of it or the server's refusal: how many units the AH still
  lists at those prices; and (FRV-715) a line of the search pace when sniping stops and after every 200 searches. It only
  writes: nothing the sniper does reads it
* Right-click a row (1.82, FRV-149): a menu with **Watch price instead**: the item paused and its price watched at
  its buyout (see Price watch, The sniper); resume the row to snipe it again.
* Marketplace: Shift-click a row (until 1.181 only with the AH open), or a pick's right-click menu entry **Add plan to sniper**
  (1.25, FRV-44, "Snipe its 3 AH purchases" until 1.103, and until then the other rows' "Snipe <item> up to <price>",
  now the dialog Snipe materials..., see Market table; away from the AH the items wait in the sniper and are sniped
  once its window is open at the AH), to snipe what it buys at the AH at the table's prices. Picks: every AH purchase of the plan (`pick.buys`, and the crafting station it buys, 1.203, FRV-740, or the materials of the one it crafts, 1.232, FRV-1064), each at its "up to"
  price with what is still to buy of it as its number (1.48, FRV-185, `FM.PickBuysLeft`: the plan's units less what
  was bought for the pick since the plan, by hand or by the sniper, from the purchase log, shared with the other
  picks of the plan in their order as the buy step counts it, so a pick whose next step is "Buy 31 Heavy
  Leather" snipes 31; until 1.47 always the plan's whole units, so units bought by hand before the first click were
  bought again), one chat line for all of them ("Sniping 3 items for <pick>: 31 Heavy Leather up to 2s 75c, ..."),
  a purchase bought in full left out (sent without units the sniper would buy it without a limit), items sold per
  auction left out (1.51, FRV-192: `SnipeTargets` asks `FM.SnipeKind` first, an item whose kind is still unknown
  stays in and the sniper refuses it safely; until 1.50 they were offered, a flip of gear included, and the sniper
  skipped them with "sold per auction, can't be sniped", which it still does for a click that gets one through), vendor
  purchases left out, the window opens on the main one. A row with nothing else to snipe adds nothing and says so
  ("Nothing to snipe for Slayer's Skullcap: what it buys at the AH is sold per auction, only stackable items
  (commodities) can be sniped. Nothing added."; Shift+right-click too). A pick whose AH
  purchases are all bought adds nothing and says so ("Nothing left to buy at the AH for <pick>: its plan's AH
  purchases were bought since the plan, nothing added."; Shift+right-click too, and the row menu's "Add plan to
  sniper" is greyed out with the tooltip "Nothing left to buy"). A pick with some of its purchases bought in full names them at the
  end of its chat line ("; bought since the plan: 64 Turtle Scale", 1.158, FRV-608). A flip has no progress in its
  steps line, but what was bought of it since its plan comes off too (1.158, FRV-608: `buysAt`, its pass's time or your
  edit's, `FM.FlipBoughtFor`; the plan's crafts that buy the same item are served first, crafts out of scope after it).
  Craft, Learn and Level up: asks how many items to make and sends every material still missing for them (1.248, FRV-1233;
  Max units and Snipe materials...; until 1.247 the units of its main material, at the max material price); Flip:
  its units at the buy up to price; Favorites: as in the tab of its best use. The row tooltip names what it snipes:
  on Picks how many AH purchases ("Shift+LMB: add plan to sniper (3 AH purchases)", "(2 AH purchases still to buy)"
  once some were bought; 1.151, FRV-547: until 1.150 with every purchase's units, "..., its 3 AH purchases: 31 Heavy
  Leather, 12 Thick Leather and 5 Salt"), on the other tabs with the units ("Shift+LMB: snipe 144 Heavy Leather up
  to 2s 75c"); the menu's entry is the short "Add plan to sniper", 1.104, FRV-383).
  * How many units the click adds (1.158, FRV-608, `ClickUnits` in `ui/table/Tooltips.lua`; it replaced FRV-185's
    `TracedBought` and "the same pick of the same plan adds nothing"): after it the sniper still buys, for the picks of
    the plan it buys the item for, what those picks still have to buy. The sums are compared, not the pick alone, since
    the plan hands every purchase to its picks in their order while the sniper's count takes them off in proportion: at
    most what the picks together are short of, and of that only the clicked pick's part (what it still has to buy
    beyond what the sniper has for it, and what the plan gave it of the units the sniper bought for the others, which
    those need again). Pick 2 of 11 sent first, the sniper bought 8, pick 1's steps line reads "buy 3 more": pick 1
    adds 11, 14 left to buy for the two, as their steps lines say 3 + 11. Nothing comes back for purchases by hand.
    Where the sniper holds more than the picks need now, it follows the plan shown first (`FM.SnipeFollowShown`)
  * A purchase the sniper confirmed and the server has not answered yet counts as bought (`FM.SnipeInFlight`, 1.158,
    FRV-608): it is in the purchase log only with the answer, so a click in that moment added its units again. One that
    fails gives them back and lets the item's picks follow the plan shown, also when a new plan ended while it waited
    (1.226, FRV-928): that plan counted the units as bought and asked nothing for the pick, which stays among the item's
    picks at 0 until the answer. Until 1.225 it was dropped then, and a refusal left the units bought by nobody. A pick the
    plan shown needs none for gets none. The refused item has no offer until its next search answers: the results
    the client holds still list the units the server did not have (`S.stale`). A follow leaves the offers of items
    whose limit it does not change alone.
  * A plan is one of the moment its pass began (1.158, FRV-608), since the pass takes seconds and the sniper goes on
    buying: what a pick still has to buy counts the purchases from that moment on, so your stock is read without them
    (`OwnedOf`), your gold with what you paid for them (`FM.SpentSince`) and a flip's listings with the units you bought
    since put back at what you paid (`FM.LadderAsOf`; a newer search no longer lists them). Until then the sniper's
    purchases made while a new plan was computed came off twice and a pick ended short. A plan made again after an edit
    does the same from its own moment, keeping its budget; a flip whose number you set counts from that edit.
  * Shift-click and the menu's Add plan to sniper add (1.43, FRV-128, the maintainer's rule after review round 2): the units go
    on top of the limit an item already has and what was bought stays counted, so two picks that need the same
    material add up (Heavy Leather 60 and 40: 20/100 when 20 were bought; the chat line says "40 added"); an item
    sniped without a limit gets a limit of its Bought now plus the units (20 bought, a pick of 40: 20/60), so it buys
    no more than the pick at the pick's price; a new item, or one removed and added again, gets the units from 0.
    Until 1.45 clicking the same pick twice added it twice, since then it adds what is short (below).
  * Which picks an item is sniped for (1.45, FRV-143): a pick sent from the table (Shift-click, the menu's Add plan to sniper,
    Shift+right-click) is remembered per item with its units and the time of its plan (`FM.trade.pickAt`, always at
    least a second after the plan before, so two plans of one second stay two). The same
    pick again tops it up (1.158, FRV-608): what its entry is short of what the pick still has to buy is added to its
    units, its `sent`, the item's ceiling and its limit (`Topped`), the count goes on (4/4 becomes 4/9, "(4 / 9
    bought, 5 added)"), the hint reads "Shift+LMB: add plan to sniper (adds 5 Rune Thread)" and the pick's tooltip "5
    not added yet". Only when nothing is short it adds nothing: "Already sniping 2 items for Deviate Scale Belt with
    this plan, nothing added", the hint "Shift+LMB: already sniped for this plan, adds nothing". Until 1.157 the
    plan's time alone decided it, so a pick the follow below had left short (a done row of 4 from the morning, the
    evening's plan needing 5 more; an amount you raised; a click while a plan was being made) got nothing from any
    click. Every new plan
    (Refresh; with Auto-refresh on every automatic plan; `FM.SnipeFollowPlan` at the pass's end) gives each traced
    pick that is in it (the plan or "Also good") the units its plan buys at the AH now, but the picks of an item
    together never more than they were sent with less what was bought for them (`Capped`, review rounds 1 to 3; one
    ceiling for the item, `tracedMax`, so a plan that once asked less does not lower it for good and picks cut
    unevenly never raise it): the follow buys nothing you did not click for, more comes from a Shift+click on the pick
    (until 1.90 the ceiling also held back purchases in your mail, which a plan counts since FRV-309). Over the ceiling
    each pick keeps what it has left up to what it needs, and what is free goes to the picks that are short in
    proportion (1.158, FRV-608; until then all were cut in proportion). A pick it leaves nothing stays traced at 0 while
    its plan still asks for the item. A traced pick in the plan that no longer buys the item at the AH needs none; one the plan
    does not show (a filter or profession you only look at) stays as it was ("(older plan)"). The item's limit is then
    Bought now + your own part + the picks' units, so it never buys more than they need: Heavy Leather for two picks
    (60 and 40), 20 bought and taken from the mail, the plan made again with the first needing 40: 20/100, 80 to buy,
    no Shift+right-click needed. Only the
    units follow, each pick's price stays the one it was sniped at; a Shift-click on a pick with nothing short sets this plan's "up to"
    price where that differs
    ("this plan's price, no units added", the hint "Shift+LMB: sniped for this plan, sets this plan's prices (adds
    no units)"; review round 4: before, the click could not change the price at all). A traced pick the follow did not
    reach (its follow did not run, after an error) is updated by the click the same way ("updated to the new plan");
    an item removed from the list and sent again starts from 0 with that pick alone.
    A purchase that fails after the trace was written again gives the units it took off the picks back to them, each
    pick the ones it had (1.226, FRV-927), the rest to your own part (review rounds 4 and 5; one counted before the item had a trace stays yours). One chat line names the items whose limit changed
    ("The sniper follows the new plan: Heavy Leather 65 left (was 80)"); an item no pick needs any more, with nothing
    bought, leaves the list. What was bought since a pick was sent comes off the picks that pay its price, in proportion
    to their units where several do (below); your own part is the rest of the limit (a number typed in the window, or what an item had before a
    pick came). A number set in the window, a reset (Shift+right-click, the window's Refresh) or the item added to the
    list again forgets the picks; so does the window's Clear and a row's x, whose items start without picks when they
    are added again. The sniper's row tooltip lists "Sniped for" with each pick and what it still has to buy
    ("(older plan)" for a pick traced from another plan than the one shown) and "Set by you"; the pick's tooltip in the
    table has "Sniped for this pick" with its materials.
  * What a unit may cost where picks share a material (1.226, FRV-927; until 1.225 an item had one price, the last click's,
    so a material two picks need was bought for both at it, in whichever order they were clicked). Each pick's units are
    bought up to the price the pick was sent with, its dynamic price included (Price thresholds), your own part up to the
    item's (`FM.SnipePrices`): with 5 units for a cloak up to 44s and 3 for a belt up to 60s, an offer at 59s is bought for
    the belt's 3 only, one at 44s for all 8.
    * A purchase has one price: the sniper takes the offers at or under the lowest price first, for everything it still
      buys, and only when none of those is left to buy (also when the server says so) the ones up to the next price, for
      the picks that pay it. The units bought come off the picks with the lowest price that covers them
    * A new plan hands what you hold to its picks in its own order, whatever it cost. So that the units bought for the belt
      are not bought again at 59s because the plan gave them to the cloak, a follow gives no price more units than clicks
      asked for at it and are not bought yet; what the dearer pick lacks stays with the cheaper one, at its price. A
      Shift-click on the belt gives it its units at its own price (`Priced.Follow`)
    * A price you type in the window is for every unit of the item, and so is one sent without units (a watch's "Snipe at");
      Update with the price the window shows leaves each pick its own. Units sent without a pick (Add item to Picks...,
      Snipe materials...) are your own part, at the price typed there
    * The chat line says which price is for how many units: "Sniping 8 Rune Thread up to 44s for 5 and 60s for 3". The
      window's Buyout shows the highest price with a grey "+", the row tooltip each price with its units and the price of
      each pick under "Sniped for". One pick alone and an item sniped by hand have one price, as before
  * A pick belongs to the character that sent it (1.46, FRV-169). The sniper's list is the realm's, a plan is one
    character's (its bags, bank, gold and recipes), so `FM.SnipeFollowPlan` follows only the picks the logged-in
    character sent: a plan on an alt that has the same pick but buys none or less of its material (it holds it, or
    has less gold) changes nothing, and the item stays in the list. Until 1.45 that plan dropped the pick and with it
    the item ("no pick needs Heavy Leather any more, removed"). The same pick Shift+clicked on another character is
    a pick of its own: its units add to the limit like two different picks needing one material, and each
    character's plans and clicks change only its own (`saved.picks[id] = { n, at, char, pick, p }`, id = the pick's key
    and the character). The tooltips name the character of a pick that is not the logged-in one's: "Hillman's Cloak
    (Elfiehu)" in the sniper row's "Sniped for", "sent by Elfiehu" in the pick's "Sniped for this pick". A pick
    traced by 1.45 has no character: it is followed as before and belongs to the character whose plan or click first
    changes it. What was bought comes off the picks of all characters by the same rule, whoever was logged in.
  * Purchases by hand follow at once (1.57, FRV-189): a purchase of a traced item in any other AH window (Blizzard's
    buy page, Auctionator; `trade/Cost.lua` logs it) lets every traced pick of the plan shown follow within that plan
    (`FM.SnipeFollowShown` in `trade/calc/Light.lua`, `FM.SnipeFollowPlan(picks, at, true)`): each gets what its steps line
    still has to buy (`FM.PickBuysLeft`: the plan's units less the purchases since the plan, by hand and by the
    sniper, shared over the plan's picks in their order), never more than it was sent with (`Capped`: units the
    sniper bought that wait in your mail stay counted). Before, it kept buying a traced pick's units until a new plan
    followed it. The sniper's own purchases are in that count and in its own: the follow starts its trace count again
    from there, so none is counted twice. Your own number of an item (typed in the window, not a pick's) stays yours.
    The chat line says "The sniper follows the plan: ..." for a follow within the plan shown (an amount you set, a
    purchase by hand). Not yet verified in game
  * Your bags, bank and mail are followed too (1.188, FRV-739): units of yours a traced pick of the plan shown had set
    aside that are gone (Picks: One unit, one pick) raise what the sniper buys for it by exactly that many, 1/1 becomes
    1/3, above what you sent (as only the next point does too); back in your bags, they come off again. Only for
    picks you sent, 2 seconds after the change (the look at your stock), never during combat. Not yet verified in game
  * A sniped flip an AH search gives more units (1.234, FRV-1124, Picks: A search shows more units than a flip buys;
    `FM.SnipeGrow`): the sniper buys those too, at the price you sniped the pick at, never more than the pick still
    buys. "The sniper follows the plan: Light Leather 3 left (was 1), an AH search shows more of it." An item that left
    the list stays out. Not yet verified in game
  * Shift+right-click starts again: each item's limit becomes what the pick still has to buy and Bought
    now starts at 0 ("count started again"). That fits a new plan, whose numbers already leave out what you hold: 100
    of 144 bought, Refresh, the plan asks for 44: Shift+right-click gives 0/44. It sends what is still to buy like
    Shift+click (1.48, FRV-185, the choice its ticket left open): the plan's whole units counted from 0 would buy
    again what was bought for the pick since the plan; 69 of a pick's 100 bought by hand, it gives 0/31. A material listed twice in one plan sums
    up in both. Until 1.42 a number other than the item's started the count again, the same one kept it.
* Only commodities: unstackable items (sold per auction) are refused.
* While sniping, the searches of a sniped item go into the market log once per 10 minutes at most.

## Data format (ForeverMarketDB.realms["Realm-Faction"])

`ForeverMarketDB.version` is `FM.DB_VERSION` (1; since 1.118, FRV-437, before it was set to 1 and never read), raised
whenever a build changes the saved format in a way an older build must not touch. A build that loads a higher version
(a player who went back to an older release: CurseForge offers every file) runs no one-time repair, migration or
cleanup of old data (the conversions of old settings, the fold of a stray bucket below, the item key migration and
the repairs), keeps the higher version and says once per session "Failed to check the saved data: it was saved by a
newer version of Forever Free Market. Update the AddOn; until then nothing is repaired or converted."; the settings
it reads are still filled in, and a bucket it makes itself (a new realm or faction, `/ffm wipe confirm`: no
`keyVersion` yet) gets its marks as any new bucket does, so the newer build does not repair it again. Every one-time
repair marks a bucket it has done with its number (`keyVersion`, `mailRepair`, `buysRepair`, `craftsRepair`,
`poolRepair`, `variantsRepair`, `itemSearchRepair`, `batchesFill`, `farm.skinRepair`, `heldRepair`, `vendorRepair`,
`cancelsRepair`, `targetsRepair`) and leaves a bucket at that number or above alone; until 1.118 only exactly its own number, so an
older build repaired data a newer one had repaired (the repairs are not safe twice: on the maintainer's file the invoice log lost 10 lines and the item searches' rows were
multiplied again) and wrote its lower number. A mark that is not a number counts as not done.

`ForeverMarketDB.realms["<realm>-Neutral"]` (1.222, FRV-896) holds what was read at the neutral Auction Houses, made at the
first visit of one: only `items`, `last`, `scans`, `scanLog`, `gearDays`, `depth`, `owned`, `posts`, `events`, `eventsKept` and `batches`,
each in the format below; everything else of a visit there is in the faction's bucket. Both factions of a realm share
it. The sweep after login keeps it by the same limits, `/ffm wipe confirm` deletes it with the faction's, an older build
ignores it.

The realm was `GetRealmName()`. Since the client 1.60.1.71037 it is empty on Forever (FRV-92), so 1.30.2 finds the
realm in the saved data (`FM.RealmName`): the bucket whose characters (`charInfo`) hold the logged-in character's
GUID (the one it was seen in last), else one with a character of the same server (the GUID's second part), and only
then the name the client gives (1.128, FRV-438: a client that names the realm again keeps writing into the bucket
saved under "Server <id>"; nothing is renamed), else the only realm saved for the faction when nothing says it is
another server (no readable GUID, or its characters have none saved), else "Server <id>". The texts (`/ffm status`, `/ffm chars`, `/ffm wipe`, Settings > About) name such a key "this realm (Alliance)"
(1.123, FRV-427: `FM.RealmLabel`); the key itself stays. `/ffm wipe confirm` keeps the realm's `charInfo` (which characters are its), so the key stays, and `settings`
and `settingsScope` (the characters' own settings and their scopes, FRV-228, FRV-254: no market data). A bucket the
empty name made ("-Alliance", "?-Alliance") gives its gold lines to the realm's bucket and is removed. One that
holds market data gives its logs too when its characters are the realm's own, the same keys with the same GUIDs
(1.38, FRV-106: the sessions of 2026-11-20/21 wrote a night of sales there that the Profit tab never saw): AH mail,
posts, purchases, crafts and gold, each line at its moment; the mails it logged; deposits, names, the items with full
depth and the price watches where the realm has none; its item searches (a search record at its time, the newer listing kept); a character's
list of its auctions where the realm's is not newer. It is removed when nothing of market data is left in it; what
the realm cannot take (scan records, a sniper list, a farm log) stays there, and the chat says so. A bucket of
other characters stays whole. With two characters the fold can come only in a later session, once both are known in
the realm's `charInfo`, after the realm's AH mail log was mended (`mailRepair`, below), which happens once: since
1.40.6 (FRV-114) the bucket's own mails from before 1.38 that were logged twice are paired by the same rule before
they join that log, and `mailSeen` is made again from the joined log (the bucket's entries are keyed with the other
player's name); before, those sales counted twice in the Profit tab for good. A fold before the repair leaves both
to the repair. ForeverArtisan now writes a second entry per character
("Name--GUIDPART"): `FM.ArtisanEntries` takes both, the recipes of the one read last, the highest skill.

Numbers are base36, times are base36 minutes since 2026-01-01 00:00 UTC. Item keys are plain item IDs
(random suffix variants share one key, like in Auctionator on Forever; `items[key].v = 1` marks such items,
whose prices mix variants of different value, so flips skip them). The replicate list
only has base names, so a deep scan reads one auction link per weapon/armor item never checked: a suffix ID
or a longer link name = variants (`v = 1`), else `v = 0`. Flips skip gear that was never checked. The feed's list of
items seen with two bonus lists marks its items at every load of the feed (since 1.45, FRV-138; before only when it
brought new snapshots). Since 1.45 (FRV-138) an empty name (taken to be an item whose data the client has not loaded
yet, the replicate list giving ""; inferred from this code and the maintainer's saved variables, not yet seen in
game: [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#auction-house), Full scans) is no name, in the snapshot's two-names check, in the deep scan's link check (an auction
with an empty replicate name or an empty link name decides nothing) and in item searches; and an item that stacks
(`FM.ItemStacks`: a commodity) never has a suffix: it is never marked and a saved mark of it does not count
(`FM.HasVariants`). Until then "" in front of the real name counted as a second name: on the maintainer's data of
2026-11-24 the mark was on 7,109 of 7,539 items, 1,366 of them commodities (Heavy Leather, Silk Cloth), so Flip
showed nothing and Picks skipped them. The one-time repair (`variantsRepair` = 1, `variantsRepaired` = { t, dropped },
`FM.RepairVariants` in core/Store.lua, from `FM.R` after the other repairs) drops every `v = 1` of the bucket and
keeps `v = 0`; the feed's list (1,602 items that day, none of them stacking) marks its items again at the same load,
and gear is checked again by the next deep scan's link check (until then it counts as not checked, which Flip and
Picks skip).

* `items[key].d` deep `r` / browse `b` records, `;` separated. Deep fields:
  `r<t>, min, qty, auctions, qty≤min+5%, qty≤min+20%, median, yours, gapMin, sold, soldAuctions, soldValue,
  ambiguous, reposted, new, newMin, ladder(full depth), sales(full depth), newLadder(full depth), yourMin, othersMin,
  soldLow, scans, buyScans`. soldLow (since 1.4) = sold units priced at or below the cheapest previous auction that is still
  listed (buyers take the cheapest first, so the rest were most likely cancelled); empty in older records.
  `r<t>,=,<gap>[,<scans>]` = market unchanged since the previous full deep record.
  scans (1.137, FRV-436) = the scans a merged record holds, empty (one) otherwise; buyScans = those of them in which
  buyers took units, empty (none) when none did. The record of a scan that came at
  most `LIMITS.detailMergeMinutes` (30) after the one before joins the item's newest record (`FM.MergeDetail` from
  `FM.AppendDetail`, core/Store.lua) when that record is of the scan right before, both together cover at most
  twice the limit, and others' cheapest price (othersMin, else min) is in both or in neither and the newer one is not
  under 75% of the older one (`FM.OUTLIER_DROP`: the drop "Cheapest now" waits to see confirmed keeps the scan before
  as its own record): the newer scan's time and market state, gap, sold, soldAuctions, soldValue, ambiguous, reposted,
  new and scans summed, the cheaper newMin, both sales lists (at most 40 sales) and new listings ladders (the
  cheapest 6 price levels), soldLow the units buyers took in each scan with `FM.Buyers`' relist cap applied scan by
  scan (`FM.BoughtUnits`, never capped again), buyScans the scans with such units; two unchanged records stay one
  unchanged record, and an unchanged older record without a full record before it is not merged. So an item keeps
  usually at most two records an hour however often the AH is scanned (the maintainer's 15-minute scans: 77% of the records
  differed from the one before, about 0.35 MB of the saved file per scan, FRV-408), and scans further apart than the
  limit write their records as before. Readers count a merged record's state once per scan it holds (`FM.RecordScans`:
  `FM.FlipSignals`' records and the prices of its medians and swing, `FM.FairPrice`'s snapshots, `FM.PriceRange3d`'s
  scans, a daily rollup's n, nMin, nOth and their sums); `FM.Buyers`' intervals count its buyScans; a scan stamp it
  holds reads its state (the price history's scans with the item, the "Past 3 days" rebuild's view of that scan,
  "Cheapest now"'s scan before); the price history and the rebuild take those scans from the scan log, the own deep
  scans right before its stamp (`FM.HeldScans`), so a feed import just before its first scan changes nothing. Only the AddOn merges: the feed writes and
  imports hourly records, which are never within the limit. Records written before 1.137 are not rewritten
* `items[key].r` daily rollups `D<day>,n,nMin,minMin,sumMin,sumQty,sold,soldVal,amb,gap[,nOth,minOth,sumOth[,buyers[,answers]]]`
  (older than 72h, kept 60 days); nOth, minOth, sumOth (1.26) = others' cheapest per record (your auctions left out),
  written only on a day where yours made them differ from nMin, minMin, sumMin; without them (absent or empty) those count.
  buyers, answers (1.255, FRV-1020) = the units bought at the cheapest price (the records' soldLow) and the answers to a
  price over the day's gap (field 10): an answer = a record whose new auctions' cheapest (newMin) is at or under the
  cheapest price of the record before it, unless a post of yours of the time between them is at exactly that price. It is
  counted on the day of the record it answers, when that one is folded. No answers field = none. A line with a gap and
  without buyers was begun by an older version: the two are not known for that day, also not for what is folded into it
  later. No migration: nothing saved before is rewritten, and an older version drops the two from a day it goes on with
* `items[key].m` monthly rollups `M<month>,days,sumDay,low,scans,n,sumQty[,sold,soldVal,soldDays]` (1.26): the daily
  rollups older than 60 days of one month (month = months since January 2026, UTC): days with a price of others, the
  sum of those days' average price of others, their lowest, the records with a price of others, all records and their
  units; kept while the month's last day is within a year. sold, soldVal, soldDays (1.90, FRV-317: the demand older
  than 60 days, dropped before) = the folded days' units that left the AH and their listed value (the daily rollups'
  fields 7 and 8, summed over every folded day) and the folded days whose departures a deep diff measured (gap,
  field 10, above 0). A month line begun from 1.90 on always has them; a line begun before had days folded without
  them, so it never gets them, also for the days folded into it later. Without them, or with soldDays 0, the month's
  demand is not known (never 0): the price graph shows no bar for it, `tools/fm_analyze.py` (`Market.months`, the
  `item` command's Monthly lines) says "sold not known". No migration: nothing saved before is rewritten
* `items[key].s` searches `s<t>,kind,full,auctions,ladder,gap,sold,soldVal,reposted,new,othersMin` (the diff's
  fields empty without a diff; othersMin = the cheapest unit price of others, 1.26 on); kept `LIMITS.searchDays` (14)
* The sweep (1.137, FRV-435, `FM.SweepItems` in core/Store.lua): an item's records are pruned when it gets a new one,
  so the records of an item no later scan or search touched stayed for good (on the maintainer's file of 2026-12-07,
  FRV-408: 379 items that left the AH, 341 KB; the searches of 794 items, 1.03 MB; 795 depth flags, their records
  4.70 MB). Once per session, 20 seconds after login, it applies to every item and depth flag the limits the writes
  apply: deep and browse records older than `LIMITS.detailHours` folded into the daily rollups as `FM.PruneDetail`
  does, daily rollups older than `LIMITS.rollupDays` into the monthly ones and monthly ones past
  `LIMITS.monthlyDays` dropped, search records older than `LIMITS.searchDays` dropped and the last search's auctions
  `a` of that age with them, a `depth` flag `p` or `s` dropped when the item was neither posted (`R.posts`) nor
  searched within `LIMITS.searchDays`, is not in `watchlist`, not in the sniper's list, in no character's `owned`
  list and got no reason this session (`m` stays), and an item entry with nothing left removed. It marks nothing (the
  limits the writes apply, safe every session), works 200 keys per frame, waits while a scan is read or saved, the
  feed imports, Auctionator scans or a pass that reads the records runs, and leaves data a newer build saved alone
* `items[key].a` the auctions of the item's last search, `<t>|<full>|aid:qty:buyout:secondsLeft:owner,...`: buyout
  is all of the row's units. A row of an item search (kind `i`) groups `qty` auctions of one unit each and the AH
  gives the price of one of them (FRV-276, [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#auction-house));
  up to 1.76 that price was saved as the row's buyout, so its unit price was that divided by `qty` (Craftsman's Writ:
  Golden Rod "buy up to 6s 56c" with the AH at 59s). The one-time repair (`itemSearchRepair` = 1,
  `itemSearchRepaired` = { t, rows }, `FM.RepairItemSearches` in scan/Search.lua, from `FM.R` after the other
  repairs) multiplies the buyout of each such row by its `qty` where an item search wrote `a` (its record of the same
  minute has kind `i`). The search records of item searches before `itemSearchRepaired.t` keep the old unit (a
  ladder level sums rows of one auction and grouped rows alike, so they cannot be mended): the price graph, the
  tooltip's outlier check and `tools/fm_analyze.py` take from them only a level of one unit
* `last.fp[key]` fingerprints `owner:count:buyout:band` of the last deep scan
* `last.gear[key]` (1.53, FRV-200) a weapon's or armor's variants listed by others in the latest snapshot,
  `<variant>=<min>:<n>:<band>;...` sorted by variant: variant = `itemContext:numBonusIDs[:bonusID...]:numModifiers
  [:type:value...]` of the auction's link (trailing empty fields trimmed, `""` for none or a link that does not
  parse, `FM.GearVariant`), min = the cheapest buyout (base36), n = its auctions (base36), band = the time left of the
  cheapest (the longer one on a tie). A key whose only variant is `""` has no entry: its cheapest buyout is the
  cheapest fingerprint not marked `@`. `FM.GearListings(key)` (core/Store.lua) reads both as `{ variant, bonus,
  buyout, n, band }`. `last.gear` exists after a deep scan or Auctionator replicate scan of 1.53 or later that read
  gear, and (1.55, FRV-201) after a Battle.net feed import whose feed brings it (`FM.GearSnapshot()`, nil otherwise: a
  snapshot from before, a feed of an older feed program or server); no migration, `last` is replaced as a whole by
  the next snapshot. The feed builds it from the API's item auctions (`item.context`, `item.bonus_lists`,
  `item.modifiers`: the same numbers as the link's fields) and cannot tell your own auctions, so a variant you list
  yourself counts in it after a feed import (a deep scan leaves yours out); FM Auctions takes yours out when it judges a
  row (FRV-911)
* `gearDays[day][key]` (1.191, FRV-744, optional; `trade/Variants.lua`): what each "of the ..." variant cost that day,
  `<bonus IDs joined by ".">:<price>;...`, price = the cheapest auction of others (base36) in the day's first snapshot
  with `last.gear` (a deep scan or a feed import; none at logout), day = `FM.UsualDay`; about 175 KB a day on the
  maintainer's server, days older than 7 are dropped. `item.d` and `item.r` mix an item's variants, so no earlier day can
  be split by variant: the history starts with 1.191
* `lastReplicateT` (seconds, `time()`) when the server's 15 minutes of full scans last started; `lastReplicateBy`
  (1.41) whose list started them: `fm` the deep scan (also when its retries ran out: the last request), `rep` another
  AddOn's full scan, `aucr` Auctionator's
* `scanLog` (1.41, FRV-130) the last 50 deep scan attempts for `/ffm scanlog`, one table each: `t` the request
  (seconds), `how` (`auto`, `manual`, `retry`, `addon` another AddOn's call, `auc` Auctionator's, `list` a list nobody
  here asked for, `late` a late answer, then `req` = its request, `old` an update of the list read already after the
  15 minutes, 1.137.4), `try`, `q` seconds queued and `busy` why, `thr` the
  throttle at the request (`ready` / `busy` / `?`), `before` the requests of the 10 s before it, `during` / `tev` /
  `err` the requests, throttle events and AH errors while it waited, `first` seconds to the list, `n` auctions in it,
  `read` auctions read, `walk` seconds the walk took, `cpu` ms spent in its reads and `links` gear links read (1.53,
  FRV-200), `unread` gear auctions whose link could not be read in the walk, `nolink` / `noname` why (no link given,
  a link without a name), `bonus` the nameless links that carried bonus IDs, `rwait` seconds waited for their items'
  data, `again` links that had their name when read again, `same` of those the ones saying what their first link
  said, `still` auctions left under the empty variant unread (1.61, FRV-215), `cut` the list still changed after 25 s, `out` the outcome (`ok` saved, `none` no answer and
  a retry follows, `gave` no answer on the last try, `closed`, `qclosed` queued until the AH closed, `empty`, `part`
  not read completely, `one` one update only, `nolist`, `inwin` a call inside the 15 minutes, `auc`, `error`, `wait`
  not finished, `old` no new full scan), `next` the next try (seconds); since 1.137.4 (FRV-484) `was` the auctions of
  the list the client held before and `gap` the seconds since its last update, `old` (a number) the updates of that
  list a waiting request passed over, and for an `old` line `of` when that list was read or first seen (seconds)
* `posts` `t,char,key,qty,unit,duration(1=2h 2=8h 3=24h),kind[,auctionID[,paid,calc[,second]]]`: `paid` and `calc` (1.70,
  FRV-226) are the post's deposit, the gold that left you after it (empty when that could not be told) and what the
  client's calculator said (a commodity at least 1c; at least 1s in lines of 1.70 to 1.75, FRV-242). A line only
  grows at its end: the auction ID a moment after
  the post, then both deposit fields together once the post is settled; without an auction ID its field is empty.
  `second` (1.245.5, FRV-893, `scan/PostTimes.lua`) = the seconds into the stamp's minute, written at the logout behind
  the other fields, empty ones for what the line lacks: of the posts in a plan's own minute only those made after the
  plan count for its picks (`FM.PostedSince`), also after a `/reload`. A line without it (older, or of the session that
  runs, which keeps its seconds itself) does not count in that minute from the log.
  Every reader takes the fields by their place from the start (`tools/fm_analyze.py` too)
* `batches[key]` (1.124, FRV-442) `"t,n,s,q;..."`, `"t,n,s,q,h"` for a batch of 2h posts (h = 2, 1.220, FRV-829; every line
  without it is of 8h posts): your last closed batches of the item, oldest first, at most 10 per
  item (FM.Enc numbers; the share that sells, `FM.SellShare`, learns from them, FRV-444, Picks' until 1.257; no tooltip shows them since 1.234.5). A batch is your posts of the item for one length, 8h or 2h, on all
  characters within 60 minutes of the first of them: t = the minute of its first post, n = the units listed, s = the
  units sold, q = the share of an 8h listing like it `FM.SellShare` counted then in percent (FRV-441, also for a 2h batch; empty for a batch of the
  one-time fill or one recorded over a day after t). A post cancelled within 2 hours of its post is left out, also when only
  one of its pieces was, whatever the others did; with a piece cancelled later it counts whole, once the others are over (1.241.4, FRV-1170). A batch
  with an auction gone early whose sale mail can still come (1.236.3, FRV-1157) waits for the look into the mailbox that
  tells, at most a day after t. An
  item's line is dropped 60 days after its newest batch. The one-time fill from the logs marks the bucket
  `batchesFill` = 1; 2 since 1.215.3 (FRV-826): the batches the logs still cover were recorded once more from the mended
  cancels (`cancelsRepair`), older ones and each counted share kept. One with a post still running, or whose character
  has not looked at its auctions since, stays as recorded: the mark then stays, `batchesFrom` holds the minute
  that batch starts, and the next login reads again (never the log's first day), until none waits. 3 since
  1.236.3 (FRV-1157): the batches recorded then are read once more the same way, for the auctions cancelled while Forever
  Free Market was off, which had counted as sold; none is added, and one whose mail no look into the mailbox has told of
  yet waits, however old it is
* `heldRepair` (1.132, FRV-468) = 1: the one-time repair of the readings' marks (`worth`, `heldLog`) by the guard's
  rule of 1.132 has run
* `vendorRepair` (1.143, FRV-508) = 1: the one-time repair of the vendor log's sales logged twice has run;
  `vendorRepaired` = { t, lines, money } what it removed (absent when it found nothing)
* `cancelsRepair` (1.215.3, FRV-826) = 1: the one-time repair of the `ocancel` lines has run, `cancelsRepaired` = { t,
  sold, gone, dropped, kept } its counts. The client fires `AUCTION_CANCELED` for a sale and an expiry too, and 1.88 to
  1.215.0 logged each as a cancel. Each word of the AH (`nsold`, `nexpired`) takes one `ocancel` line of its auction of
  its own minute, else of the next one: it becomes the sale of an auction of one unit (`osold`) or the end of one that
  ran out (`ogone`), or goes (a stack's sale, whose units its reads and mails tell; one another line tells of already).
  A line without such a word is a cancel and stays. On the maintainer's file: 94 sales, 150 ends, 588 gone, 151 cancels
  kept for his 150 "Auction cancelled" mails. `tools/fm_analyze.py` mends an older file the same way when it reads it
* `targetsRepair` (1.226, FRV-890) = 1: the one-time repair of the frozen picks' targets has run
  (`FM.RepairFrozenTargets`): a frozen or accepted pick of `frozenPicks` whose `target` was over what its plan makes and
  what was crafted before (`made` + `base`) got that number; one whose plan makes none lost its make step. A number you
  set stays, and so does everything else of the pick
* `plans` (1.40, FRV-103) `t,char,key,kind,batch,invest,expected,conf,rank,x`: the picks of every plan (Picks, the
  order and the plan to be measured later against what sold, FRV-125), one line each: t = when it was planned, kind
  `craft` (Craft and sell) / `wait` (Craft and wait) / `stock` / `swait` (Stock, wait) / `learn` / `vendor` / `flip`,
  batch = the units of its listing, invest and expected in copper, conf in %, rank its
  place, x = `x` for a pick of "Also good, but out of scope"; the same plan as the one the character logged last
  is logged again only after an hour (`planLast` below; until 1.245.17 also after every `/reload`, so older lines hold
  the same plan twice within an hour), lines older than 14 days go (at most 6,000). Since 1.47 (FRV-154) a pick whose amount you set in the
  table gets a line with x = `e` (`xe` for one out of scope): its batch, invest and expected are those of your number,
  the plan's own line stays as it was. Since 1.57 (FRV-188) the plan made again around your amounts is logged whole:
  your set picks `e` / `xe`, the picks planned around them `r` / `xr` (also in a new plan that keeps set picks in the
  plan); `tools/fm_analyze.py` leaves both out of measuring the formula. Since 1.73 (FRV-135) a flip's line has an
  11th field, its strategy: `under` (Underpriced), `buyout` (Buy-out, 1.79, FRV-279) or `dip` (`fm_analyze.py flips`
  reads it, FRV-139). Since 1.103 (FRV-368) every line has 12 fields: the 11th is empty for a pick that is no flip, the
  12th the plan's Picks formula (`ppg`, `optimized`, `pph`); a line without it is of a plan of Maximize PPG, and the
  same plan with another formula is another plan to log. Since 1.220 (FRV-830) a pick listed for 2h has a 13th field, `2`; a
  line without it is of an 8h listing, and the same plan with another length is another plan to log. Since 1.259 (FRV-1022)
  every line has 15: the 13th empty for 8h, the 14th the price per unit in copper the pick was planned to list at, the 15th the
  Confidence of its listing there in % (conf is the same, a wait's or a Dip's times the chance that its price comes back). A
  line without them is of a plan before, or of a pick frozen then: its conf is how far its numbers could be trusted
* `planLast` (1.245.17, FRV-891) `{ [character] = { sig, at } }`: the plan each character logged last in `plans`: at = when
  (seconds), sig = its formula and picks as text, compared with the next plan's. An entry older than an hour goes with the
  next plan that is logged. The line of one pick made again for an amount of yours is no plan and changes nothing here
* `dipWaits` (1.76, FRV-248) `{ ["key@character"] = { k, c, t, z, p, h, s, b } }`: the Dip picks of your plans, one entry
  per item and character, so units bought for one wait at its target after the item leaves the Flip tab: k = the
  item's key, c = the character, t = the time of the plan (seconds; a
  plan with the Dip pick again keeps it while units were bought since, else starts it anew), z = the Dip's target
  price (95% of the usual price), p = the rule's chance, h = its hours, s = `true` for a commodity's shallow Dip (1.110,
  FRV-375: its units count by the shallow Dip's own pair; an entry without it by the commodity's), b = `true` once you
  bought out an auction of the item after t (scan/Search.lua: those buyouts are counted only for the session; a
  commodity's purchases are in `buys`). An entry goes 48 hours after t (with the next plan); one keyed by the item alone (1.76.0 to 1.76.3) is
  moved to its `key@character` with the next plan or buyout; none = no key
* `setPicks` (1.57, FRV-188) `{ [character] = { [key] = { key, n, from, pos, extra, since, at, held, held0, got, gotPlan, planAmount, hours, char, added, prices, addedAt } } }`: the
  picks whose amount you set, per character: your number, the candidate's kind (`craft`, `vendor`, `flip`; `learn`
  since 1.104, a recipe to learn first, FRV-381), its place
  in its section (in the plan, or out of scope with `extra`), the plan time a craft's crafts count from, when it was
  set (a flip's purchases count from then), the units of yours a craft listed with it, and for a vendor resell the
  units you held then, the most more of them seen since and how many of those it had when the last new plan kept it
  (`gotPlan`); since 1.178 (FRV-652) the plan's own total before your first number (`planAmount`, what Reset total
  amount gives back; none for an item you added); since 1.220 (FRV-830) the length its listing got with your number (`hours`,
  2 or 8; none until a plan read it); since 1.225.8 (FRV-892) the character whose recipe a craft is when it is another one
  (`char`: its crafts count toward your number; none for your own); since 1.104 (FRV-381) a pick added with Add item to Picks... has `added = true` and `prices`, your max
  price by AH material (`{ [key] = copper }`, a flip's its own item; older entries have neither), and since 1.110
  (FRV-386) `addedAt`, the time of its last Confirm, an Edit pick... too, which orders the added picks at one place
  (an added pick saved before has none: its `at` orders it). An entry goes when you empty its Amount, remove it, mark it
  as completed or ignore its item, when it is done (before the next plan), or for every entry of a character at a new plan with Keep edits
  off; the tables go once empty
* `frozenPicks` (1.111, FRV-404) `{ [character] = { [key] = { pick, pos, at } } }`; a pick whose amount fell has `pick.cut` (1.253,
  FRV-1211): `{ of = the number it was planned with, key = the material the AH has too few of, buys = { { key, left, now, top }, ... },
  over = { [material key] = units beyond its crafts left } }`, none for all others and those of earlier versions: the picks whose plan you froze, per
  character: `pick` a copy of the pick as it was shown (its numbers, steps, purchases and tooltip lines; plain values
  only, no row), with `frozen = true`, `frozenAt` (when), `frozenT` (the scan of its plan), since 1.167 (FRV-626) `accepted`
  (when you acted on it; nil: frozen by the menu alone), `goalStart` and `goalBase` (from when a flip's units count, and
  those done before that), `doneAt` (when it was first seen completed), and `frozenBought` (1.111.1:
  `{ [material key] = units }`, what its plan had given it of each AH purchase when you froze it; one frozen with
  1.111.0 has none and counts the purchases since its plan as its own first), since 1.167 also `frozenNo` (the order the frozen picks take
  purchases in), `boughtAt` (`frozenBought` is as of then, fixed again whenever a pick is accepted, leaves, is hidden,
  unfrozen or gets a new target; a hidden one's is when it comes back) and `boughtIn`, in which times those units were
  bought: `{ { at, to, n = { [material key] = units }, skip }, ..., skip = { at, n }, done }` (since the plan shown then,
  and since the start of a plan being made; `skip` = the units logged in that very second before it; `done`: it was
  completed), `boughtOut` `{ { key, t, n }, ... }` (the auctions bought out for it, of an item sold per auction: no log has
  them) and `ownPrices` (your max prices by material); `pos` its place in the plan and `at` when
  you froze it. An entry goes when you unfreeze it, mark it as completed or ignore its item, a completed one before the
  next plan (Hide completed plans automatically), a flip with nothing left to buy and nothing bought (1.167, FRV-625), a
  malformed one at the next plan; the tables go once empty. Older builds ignore it
* `savedPlans` (1.171, FRV-633) `{ [character] = { v, t, was, hidden, stock, recipes, moved, elsewhere, plan } }`: the Picks plan shown at
  the character's last logout, about 200 KB, written at each logout and dropped once a new plan is shown: `v` the AddOn's
  version, `t` the snapshot it was made of, `was` a digest of the saved data it depends on (`SavedState` in
  trade/PickState.lua), `hidden` the picks hidden then, `stock` and `recipes` whether your stock or your recipes had
  changed since the plan, `moved` (1.175) whether the data it reads had (`FM.DataUnread`), `elsewhere` (1.172) that other
  characters changed its data since; with either of these two the login's trigger makes a new one. `plan` its `pick*` fields
  (`FM.PICK_FIELDS`, the Picks settings it was made with among them) with each row by its key. Anything
  that does not fit any more only ends it (Picks then waits for Refresh). Older builds ignore it
* `events` `t,char,kind,...`: owned `osold|opart|ocancel|ogone,key,qty,buyout,auctionID,prev` (prev = the list
  before, 1.15.14 on; buyout is the unit price for commodities; an `osold` line written from a sold row before 1.38
  holds the sale's total there, since 1.38 it ends in `,s`: the list showed the sale; without it the auction was
  gone from the list; since 1.38.5 a line of a sold row ends in `,s,nth`: which of its auction's sold rows of those
  units and price it is; since 1.38.8 in `,s,nth,mail`: when the row's mail goes out, the list's time plus its
  seconds left; since 1.40.6, FRV-118, a row that took the place of one of the same units and price whose mail went
  out has that one's `nth`: the mail time tells them apart; an `ocancel` of `AUCTION_CANCELED`, 1.88, holds the units
  of the last list or of its post, and since 1.91.3, FRV-315, the first read after it takes the units of the auction's
  new sold rows off it, the line rewritten in place; since 1.215.3, FRV-826, none for a sale or an expiry, which fire the
  event too), chat `sold|expired|removed|won|outbid,item`, mail
  `mexpired|mcancelled,item`, `blocked,function`, the AH's word (1.88.1, FRV-51) `nsold|nexpired,item,auctionID,second`
  (`AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION`: one of your auctions sold or expired; the auction ID empty when the
  client gives none; `second`, since 1.88.2, the seconds into the stamp's minute, so the Auctions tab tells it from a
  read of your auctions in the same minute). The newest 4,000 lines (`FM.LIMITS.eventsMax`)
* `eventsKept` (1.245.16, FRV-926, `FM.CapEvents` in core/Logs.lua; made when `events` drops its first lines) the
  `mexpired`, `mcancelled` and `ocancel` lines `events` dropped, in their order and format, up to the post log's 10000
  (`FM.LIMITS.postsMax`). The Profit tab and the cost of your units read both (`FM.AllEvents`); every other reader needs
  the newest days and reads `events` alone. Older builds ignore it
* `mailVisit` (1.88.1, FRV-51) `{ [character] = t }`: when the character last opened a mailbox; the Auctions tab lists
  sold and expired auctions whose money or items came after it
* `ahev` (1.25 to 1.29) held the AH purchase events of the FRV-54 test (`t,char,event,arguments,ms`); the test is over,
  1.30 drops the list at load
* `invoices` `t,char,type,item,player,qty,bid,buyout,deposit,cut,read` (t = sent, read = when you read the mail,
  1.15.13 on): on Forever `bid` is the sale total
  (`buyout` holds the quantity for commodity sales). A commodity purchase of more than 16 stacks has several `buyer`
  lines, one per mail (FRV-113: a mail holds 16 stacks, 320 of an item that stacks to 20; the first ones full).
  A mail is logged once (1.38, FRV-106): `mailSeen` is keyed
  `char|kind|item||qty|bid|buyout` without the other player's name, which the client gives only a moment after the
  mail is first listed; until 1.37 the name was part of the key and the same mail, read again with its name, was
  logged a second time. An entry of `mailSeen` stands for a mail that is still in the mailbox: it goes when its mail
  leaves the inbox after you took it out (1.38.4: for 10 seconds after a call of `TakeInboxMoney`, `TakeInboxItem`,
  `AutoLootMailItem` or `DeleteInboxItem`, the calls of Blizzard's mail frame, the listed mails of that mail's key
  are watched; a mail that stays listed, emptied or because the call came to nothing, keeps its entry and is never
  logged again), and when the whole inbox was listed (the mailbox open, the client showing all the mail the server
  holds) without it. So a mail you collected cannot take a later sale of the same item, units and price for "logged
  already"; a mail matches an entry within 2 minutes of its sent time (10 until 1.38.3). The sent time comes from the
  days the mail has left, which are the server's from when it sent the list and stand still while the client keeps
  it: every read of the same list counts from the time that list was first read (1.38.4; before, a mailbox left
  open moved the sent times forward). Every call that takes a mail out reads the inbox before the mail leaves
  (1.39.1, FRV-108; 1.38.4 to 1.39.0 only within the second before the read that follows a change of the inbox): a
  mail taken out before that read, or one whose invoice that read did not find yet, is logged at the call. Mended once per
  bucket (`mailRepair` = 3 since 1.38.3, the counts in `mailRepaired` = { t, dropped, sales }, a chat line says
  them): of two lines of the same character, kind, item, units and money, one without the name and one with it, the
  nameless one logged first, the second goes and the first gets its name; lines sent in the same minute pair first,
  then lines a minute apart; `mailSeen` is made again from the mended log. A bucket that 1.38.0 to 1.38.2 mended
  keeps its log and only gets its `mailSeen` made again
* `owned[char]` = `{ t, list = "aid:key:qty:buyout:status:secondsLeft,...", v = 2, full, bonus, q, bids, starts, open }`: status `s` = sold, its
  mail not sent yet (a stack sold in parts: a sold row per part, all with the auction's ID, next to its running
  rest); `v = 2` (1.38): a sold row's buyout per unit, like a running row's (lists without `v` hold the sale's total
  there); `full` (1.38.5): what `C_AuctionHouse.HasFullOwnedAuctionResults()` said of the list, 1 complete, 0 taken
  incomplete (since 1.242 only while there was no complete one), missing when the client cannot tell; `part` (1.242,
  FRV-1040) = when a newer list last stayed incomplete, so this one was kept, missing since a complete one; `bonus` (1.88.1, FRV-51) = `aid=bonusKey,...`: the
  "of the ..." of each running auction whose link was loaded (its sorted bonus IDs, "" for none); `q` (1.132,
  FRV-470) = when the last query of the list went out before it was read (0: none this session, missing before
  1.132); `bids` (1.210.5, FRV-755) = `aid,...`: the running auctions without a buyout, whose row holds the bid (missing
  without any); `starts` (1.219, FRV-810) = `aid=bid,...`: the starting bid of each running auction with a buyout and no
  bidder yet (missing without any); `open` (1.240, FRV-1039) = `{ [auction ID] = the click's time in seconds }`, the cancels
  whose outcome is not known yet, carried on from list to list (missing without any; older builds drop it with their next
  list); secondsLeft 0 = the client did not tell
* `mailTakes` (1.39.1, FRV-108) `{ since, calls, ah, logged, gone }`: what the reads at the take-out calls saw since
  the first one, for checking in game that a call still finds its mail listed: the calls with the mailbox open, those
  on an AH mail, the AH mails first logged by the read at their own call, and the calls whose mail had already left the
  list when the read ran (the list got shorter within the call, or the call's index holds another mail than before it:
  Open All takes nearly every mail at index 1, where the next mail moves up; such a mail is not logged, so any number
  above 0 means the read comes too late); `/ffm status` prints it as its "AH mail" line
* `quality[itemID]` (1.77, FRV-275) an item's quality (0 poor to 5 legendary), kept with its name when the client
  knows it, so a name is drawn in its color before the client has loaded the item (it never changes)
* `mailSeen`, `gold`, `scans`, `names`; `inv` (the bag and bank counts of the items with full depth, written
  only for reading outside the game) is dropped at load since 1.32 (FRV-85)
* `depth[key]` = why an item keeps full depth in its records (fields 17 to 19): `p` posted by you, `s` searched, `m`
  added by hand with `/ffm watch` until 1.80. `R.watch` until 1.80 (FRV-144: "watch" is the price watch's word now): at
  the first load of 1.81 `FM.InitializeSavedData` moves every bucket's entries over, before stray buckets are folded,
  the stronger reason (m > p > s) where a bucket holds both, and `watch` goes; the old table is its own mark (a bucket
  without it is left alone, entries an older build writes there again join `depth` at the next load)
* `watchlist[key]` (1.81, FRV-145) a price watch: `d` Drops to and `u` Rises to (copper), `c` Changes by (percent)
  with `cd` ("both", "up", "down") and `cm` (and at least, copper), `n` min. units, `p` paused, `t` when it was saved
  (seconds), `ref` the price Changes by counts from, `m = { d, u, c }` when each condition was notified and is still
  met, `at` the last notification, `so` (1.82, FRV-149) Drops to switched on again by a Save over a snipe that
  bought its max. units, and its last check: `pr` the price that counted (`false` = fewer than n units of
  others listed), `un` the units of others at or under `d`, `ct` the time of the data checked, `cs` its source
  ("scan", "feed", "search"). The conditions without a price (FRV-150): `b` N % under the usual price (1 to 99), `y`
  cheapest of the last N days (1 to 60), `a` listed again (`true`), with `m.b`, `m.y`, `m.a`, and of the last check
  `us` the usual price (`false` = none yet), `dr` the ladder's robust price of the dip test, `dw` why the dip test says
  no dip (a new price, a flood, a swinging price), `lo` the low of those days (`false` = none), `ag` Listed again saw
  the item gone since its last notification. At most 100
* `chars[char]` = the class file (`true` before 1.23, which never read it); `charInfo[char]` = `{ guid, full, class,
  seen, since, bagsEmpty, upgradeScale, level, specs, mining }` the character behind a key (1.23; `since` = when a full-name key began; `bagsEmpty` =
  `login,<t>` / `logout,<t>`, the last read of its bags that found nothing and was not saved, 1.31; `upgradeScale` =
  Pawn's name of the scale chosen in the Upgrades tab's Spec dropdown, 1.54, FRV-205; `level` = its level at its last
  login and logout, for its recipes while another character plays, 1.99, FRV-12; `specs` = the spells of its
  specializations then, `{ 9787, 17039 }`, `{}` for none, 1.161, FRV-536; from 1.99 to 1.160 `lwSpec`, Leatherworking's
  alone by its short name, "" for none, still read for a character that has not logged in since; `mining` = its Mining
  skill, cap and smelts as last seen, `{ skill, max, known = { recipe spell IDs }, t }`, 1.150, FRV-537); `bags[char]` `t|id:all:free,...` the bags at logout and a few minutes
  after changes (1.23); `accountBank` `t|id:all:free,...` the account bank, once per realm bucket (1.23)
* `worth[char]` readings `t,gold,held,seen,all,saw[,mark]` (about one per hour, the first that saw something new kept
  apart; `seen` = `h` + `b` bank and / or `m` mailbox + the rule, `c4` = counted at cost (1.38: only readings of the
  current rule count for what you held; 1.38.0 wrote `c`, 1.38.1 to 1.38.3 `c2`, 1.38.4 to 1.57 `c3`); `all`, `saw` from 1.24 on, older lines end after `seen`: what all your characters held together and a
  hash of which readings that counted; `mark` (1.38) = `x` left out, it rose without a purchase to match, or `r` a new
  baseline), `bank[char]` `t|id:all:free,...` and `mailbox[char]` `t|money|id:count,...` as last seen;
  `mailboxFull[char]` (1.108, FRV-397) the second of that mailbox reading when it showed every mail the server holds
  and came while the mailbox was open, absent when it did not (the item cost pool trusts only such a reading);
  `mailboxLate[char]` `t|t:id:n,...` (1.188, FRV-739, optional, base 36) the second of that reading and your AH purchases
  of before it whose mail no list had shown by then (second, item ID, units): still on their way
* `gearBank[char]` (1.55, FRV-206, optional, made at the first close of the bank) `t|key/variant,key/variant,...`: the
  weapons and armor in the character's bank as last read while it was open (t = when, `FM.Stamp`; key the item ID,
  variant `FM.GearVariant` of its link as in `last.gear`, empty for an item without a suffix; sorted, each once), written
  as the bank closes; `accountGear` (1.55, optional) the same of the account bank, once per realm bucket, written at
  each read while the bank is open (next to `accountBank`); the Upgrades tab's set bundles read both, `/ffm forget` drops
  a character's `gearBank`
* `windowRecipes[char]` (1.55.1, FRV-208, optional, made at the first profession window that lists such a recipe)
  `{ [name] = recipeID }`: the recipes the character's profession window listed as learned that ForeverArtisan does
  not list as learned; a recipe built from its pattern (FRV-199) of that name is a learned craft with that recipe ID;
  only added to, `/ffm forget` drops a character's
* `windowCrafts[char]` (1.170, FRV-638, optional, made at the first profession window that lists such a recipe)
  `{ [name] = { id, item, makes, line, prof, reagents = { "key:n", ... }, listed } }`: of those recipes the ones in no list at
  all, as the window's schematic has them (`C_TradeSkillUI.GetRecipeSchematic`): the recipe and product IDs, what one
  craft makes, the profession's skill line and name, its materials; learned crafts like any other (`FM.WindowCrafts`).
  One that a list has later stays the list's; `listed` = the client's profession list named its skill line; once that
  list names it no longer (the profession unlearned) the craft is dropped at that character's next pass
  (`FM.DropWindowCrafts`); `/ffm forget` drops a character's
* `facts[key]` (1.58, FRV-216) `"sell:stack"`: what a vendor pays for one unit of the item and how many of it stack,
  as the client last told (either part empty while unknown); a deposit is worked out from it, so it does not change
  with what the client has loaded. One short text per item the tabs or a deposit ever asked for. `factsBuild` (1.248.3,
  FRV-1216): the client's build they are known from; with a new build each is asked for once more, and `factsOld[key]`
  marks those still to ask: the saved numbers stand until the answer
* `heldBase[char]` and `heldBase["*"]` (1.38) `t|key=units;...`: the units of the first reading at cost, of the
  character and of all of them (sold auctions' units with them), `heldRule` the rule they and `heldLog` were made by; `heldLog[char]` (1.38) the last 8 readings' parts
  for `/ffm held`: `t|mark|scope|total|deposits|sold|key:units:value:places:made;...[|list]` (places = a letter and the units
  per place, joined by `.`: `b` bags, `k` bank, `m` mail, `a` auctions, `o` other characters; `b9.k4t` = 9 in the
  bags, 173 in the bank; `list` (1.132, FRV-470) = `t:full:asked:rows:zero` of the list of your auctions read for it:
  its minute, `full` as saved, the seconds between its query and its read (`n` no query this session, empty before
  1.132), the running auctions and how many of them had no time left)
* `sent[char]` lines `t|id:count,...`: the items of the mails your other characters sent to `char`, until its
  mailbox shows all its mail (1.24)
* `pool[char]` (1.62, FRV-88, trade/Pool.lua) what the units a character holds cost it, the item tooltip's cost
  section: `t` when it started, `at` the last look, `post` the newest post line seen;
  `items[key]` = `"units|cost|kind:t:units:cost;..."` the units held (bags and bank) and their cost in copper, then
  where they came from, one part per origin (1.105, FRV-395): `b` bought on the AH (`t` = the purchase; the purchases
  of the last week apart, older ones and the oldest of more than 6 merged into one bought part), `c` crafted (its
  materials' cost), `v` from a vendor (a purchase the vendor log recorded, 1.140.2, FRV-492; before, any rise at an
  open merchant, and anywhere for an item a vendor sells without limit), `l` looted or the like (always at cost 0),
  `h` held when the pool started with
  no purchase or craft in the logs (an item a vendor sells without limit starts as `v` at the vendor's price instead;
  always at cost 0, read as `l` everywhere but the tooltip's label; 1.113, FRV-423:
  only pools that start from then on, older ones keep their start as `l`), `o` from earlier (only pools saved
  before 1.105 hold it: the start, returns from the AH and purchases older than a week were "older" then; nothing new
  enters as `o`); at most a handful of parts, and an item you no longer hold has no entry. One example per origin:
  `"120|50400|b:1796650000:120:50400"`, `"3|27588|c:1796077444:3:27588"`, `"16|11520|v:1796500000:16:11520"`,
  `"12|0|l:1796657503:12:0"`, `"40|0|h:0:40:0"`, `"13|119548.4|o:0:13:119548.4"`, and 9 bought with 2 looted
  `"11|30195|b:1796650000:9:30195;l:1796657503:2:0"`. `wait` = `"t,key,units,copper,kind"` purchases whose units
  have not reached your bags (`c` a commodity purchase, `w` a won auction), and since 1.108 (FRV-398)
  `"t,key,units,copper,m,kind:t:units:cost;..."` units another character of yours mailed (`t` when the server
  confirmed the mail, `copper` what they cost, then the origins they left that character with, e.g.
  `"1796800000,15059,8,98640,m,c:1796077444:8:98640"`); 30 days, 300 lines at most; `out[key]` =
  `"units|cost|t|kind:t:units:cost;..."` units posted on the AH at what they left with and the share of every origin
  they came from (less every sale's mail, which takes its share of each part; 30 days); a line saved before 1.105,
  `"units|cost|t"`, kept no origins and reads as one part from earlier; `crafts["t:key"]` = the units of a craft line
  that entered already (a day); `vbuys["t:key"]` (1.140.2, FRV-492) = the units of the character's vendor purchase
  lines (`vendor`, kind `b`) of that second a look has seen (they entered then, or had left before it), kept while
  those lines are not older than the last look. `/ffm forget <name>` drops a character's pools with its other records
* `poolRepair`: the one-time repairs of the pools, each step once per bucket, a new bucket marked at once. 1 (1.105,
  FRV-395): the saved pools of every character were mended, every `l` part's cost set to 0 and the pool's cost
  lowered by it (until 1.104 looted units entered at their AH price of that moment); `o` parts, the out book and `c`
  parts were left as they were. 2 (1.140.2, FRV-492): every `v` part of the pools and the out book whose `t` is not
  older than the bucket's first `vendor` line keeps as many units as the recorded purchases of the item cover (pools
  first, then the out book; the character's own purchases first, then what all characters' purchases leave, for units
  mailed between them; characters and items in name order) at its price; the rest join the `l` part at no cost. 3 (1.225,
  FRV-929): an `out` line of an item whose `posts` had all ended and sent their mail before the last complete mailbox
  reading (`mailboxFull`) keeps at most the units that reading held (`mailbox`), its parts and cost scaled to what stays,
  an empty line gone; every other line stays. A bucket marked 3 or higher is left alone
* `buys` `t,key,qty,total,char` commodity purchases (epoch seconds, a year; no `char` before 1.15.5: such a line is
  read as the line of the character whose own log line is nearest in time, `FM.BuyOwner`, FRV-230). `total` is the
  quote, or what the AH took when the purchase's won mail says less (1.245.13, FRV-914, `FM.BuysPaid`). Each read of the
  inbox that logs a won mail looks at that item's purchases and mails of the character around it: a purchase with a mail
  of its own units and total sent within 4 minutes, or with several mails that add up to them, has its mail and stays; of
  the others a line gets the only mail within 4 minutes of exactly its units for less, unless another purchase near that mail
  could have it: one of the same units, or one of more units without such a mail of its own (1.247.1, FRV-1214: two purchases
  of one item within minutes, both for less, until then stayed at their quotes). Then a line gets the sum of the mails within
  4 minutes that no purchase has when they hold exactly its units for
  less, and when no other purchase without its mail lies within 8 minutes. Otherwise it stays at its quote until another
  mail of the item is read, and a line never goes up. Lines whose mails were read before 1.245.13 stay as they are (on the
  maintainer's saved variables of 2026-12-22 two of 1,548 lines, 1g 57s 32c together). Mended once per
  bucket (FRV-102, `buysRepair` = 2 since 1.36.5, the counts in `buysRepaired` = { t, fixed, added, capped, crafts },
  a chat line says them): every commodity purchase sends a buyer mail with its units and real total (`invoices`;
  several for more than 16 stacks, FRV-113), so a line takes the total of its purchase's mail (the same character,
  item and units, sent within 15 minutes, the nearest one; a line without a character takes one of any character, as
  the Profit tab matches it; since 1.40.6 a line no such mail takes takes the several mails of its purchase); a mail of an
  item the log has lines of, sent after its first line, with no line is a purchase never logged and is added at its
  time; a line without a mail of an item the sniper buys, above its sniper price per unit, gets that price (an upper
  bound). Then the craft log (`crafts`, 1.36.4): every craft's material basis was worked out from the log as it was,
  so each character's crafts are replayed in time order with the old and the mended log (`FM.RepairCraftBasis`); a
  material's copper moves by what the mended purchases change, its unrecorded units keep the price recorded for them,
  a craft's product passes its new basis on, and a material the old replay does not reproduce stays as it was. On the
  maintainer's saved variables of 2026-11-22: 117 of 273 lines got their mail's total, 35 purchases were added, 4
  lines capped, 40 craft lines worked out again; today's sums then match the sniper's own records (Thick Leather 456
  units for 28g 60s 41c, Tender Crocolisk Meat 128 for 1g 19s 48c, Medium Leather 204 for about 96c a unit).
  A bucket at `buysRepair` = 1 was mended by the first version (1.36.3, a build of the same pull request that ran in
  the maintainer's game): it matched only lines with a character, so a line without one kept its total and its mail
  was added as a second line. 1.36.5 gives such a line its mail's total and drops that copy (the mail's exact minute,
  character and total; `buysRepaired` = { t, fixed, dropped, after = 1 }); the craft log stays as it was, because the
  totals it was worked out from are gone (a backup from before 1.36.3 gets the whole repair). On the maintainer's
  data both ways end in the same purchase log.
  `buysRepair` = 3 since 1.40.6 (FRV-113): the repair had left some purchases in the log twice. A mail logged twice
  until 1.37 got a line of its own next to its purchase's line, and a purchase of more than 16 stacks, which comes as
  several mails (`invoices`), got a line per mail next to its own line, which no mail of its units took. A bucket at 1
  or 2 loses those copies once: the lines the repair added sit on their mail's minute and are no newer than the repair
  (`buysRepaired.t`; a bucket the repair marked while its log was empty has none and keeps every line); the logged purchases take their mails first, then those lines (the nearest mail of the same
  character, item and units within 15 minutes); an added line without a mail left goes when another line of the same
  character, item, units and total lies within 15 minutes, and a line without a mail goes when two or more added
  lines of its item, each on its mail's minute within 2 minutes of it, add up to its units. `buysCopies` = { t,
  dropped, total (their copper), mails (how many were a purchase's several mails) }, a chat line says them. On the
  maintainer's saved variables of 2026-11-22 22:49 and of 2026-11-23: 6 lines, 6g 15s 30c (18 and 5 Heavy Leather and
  1 Medium Leather copied from mails logged twice; 480 Ruined Leather Scraps, 403 Medium Leather and 407 Light Leather
  that came as 320 + the rest). A bucket the repair has not mended yet gets it with the AH mail mended first (a mail
  logged twice counts once) and a line taking the several mails of its purchase, so neither copy comes about
* `gear` lines `t|wearer|id|units|value|ref|item|how` (1.31, FRV-93): AH purchases equipped as own gear, one line
  per mark, the newest 2000 to 2100: t = when it was marked, wearer = the character wearing it, id = the equipped
  item, value = what one unit counted for in the readings of what you hold then (0 where none counted it), ref = the
  purchase (`b<t>,<char>` a `buys` line, `i<sent>,<char>` a won auction's mail), item = its key or the mail's name,
  how = `e` seen equipped or `l` found worn by the login check (no step of what you held is taken back for it); a bag
  in a bag slot (1.65, FRV-222): `b` seen placed, `bl` found placed. A bag's mark stops counting once a unit of its
  item was sold on the AH after it (read that way, the line stays)
* `bankBagSlots[char]` (1.65, FRV-222, optional, made at the first look at the bank) `t|id:n,...`: the bags in the
  character's bank bag slots at the last look with the bank open; `/ffm forget` removes it
* `ForeverMarketDB.timings` (1.169, FRV-564; account-wide, next to `settings`, not in a realm) the records of
  `/ffm perf`, oldest first, about 100 to 230 characters each: since 1.213 (FRV-772) the last 200 light passes (`l` in the
  flags) and the last 50 of each other kind (new plans on the rows shown, `k`, with the old `plan`; whole passes; `save`;
  `items`; `upgrades`), at most 450 lines, until 1.212 the last 50 of all together:
  `kind,at,version,why,flags,frames,work,wall,longest,counts,steps[,again,took]`. `kind` = `pass`, `plan` (made again after an edit, until 1.174),
  `save` (a deep scan saved), `items` (the Items tab's pass), `upgrades` (a scoring run); `at` in seconds; `version` the
  AddOn's; `why` = what asked for it (the words of `FM.TIMING_WHY`, several joined by `+`); `flags` `w` the window was
  shown, `b` right behind another one, `q` asked for while another ran, `k` the rows were kept (a plan alone), `e`
  stopped by an error, since 1.184 `a` Auto-refresh was on, `p` a new Picks plan was made, since 1.210 `l` a light pass, `x`
  it ended in a new plan, right behind it the rule's letter (`c`, `g`, `r`, `n`, 1.211; none: the plan shown could not be
  read again, in records of before 1.213 also that it gave way, of 1.210 any reason; `/ffm perf` counts them all as "couldn't
  be read again") or `o` (1.213): it gave way to another pass, since 1.252 `z` you cancelled it; `work` and `longest` (one frame) in ms, `wall` in seconds; `counts` `name=value` separated by
  spaces (`plans`, `evals`; a scoring run `rows`, `inside`, `asked`, `loaded`, `varies` (1.176), `nodata`, `scored`,
  `info`, `infoms`, `pawn`, `pawnms`); `steps` `step:frames:ms:longest` separated by spaces (no `longest` when it is the step's `ms`, no
  step under 0.05 ms; 0 frames since 1.170: done in the frames of the steps around it), step 15 = the table drawn and what
  follows a pass; `again`, `took` (1.170, FRV-568, only on a record that has one) = the requests that came while it ran,
  words as in `why`: it started again for the first and took the second along. No migration: a file without it starts one, a line that does not read as a record is left out and
  goes with the next record
* `ForeverMarketDB.gearInfo` (1.176, FRV-571; account-wide, next to `timings`) `{ build = "<version>.<build>", items = {
  [itemID] = value } }`: what the client said of the gear it loaded, value = required level * 10 + rarity, or -1 when
  its variants differ in one of them. At load (`FM.GearInfoInit`) another client build, or a field that does not read as this,
  starts it empty, and the items no realm's `items` has any more go. Read by `FM.GearInfo(itemID)`, written by
  `FM.GearInfoLearn(itemID, minLevel, quality)`; losing it costs one long scoring, no data. No migration: a file without it
  starts one
* `settings[char]` (1.68, FRV-228; since 1.75 made at a character's first switch to This character, FRV-254)
  `{ [key] = value }`: the character's own settings, the keys of `FM.CHAR_SETTINGS` as `ForeverMarketDB.settings`
  holds them for the account (the Picks row, the tabs shown, the settings panel's plan inputs, `perfView`; until 1.174
  also the filters, below), used while its scope is This character and kept while it is All characters, which reads and writes
  `ForeverMarketDB.settings`. `/ffm forget` removes a character's, `/ffm wipe confirm` keeps them
* `charFilters[char]` (1.175, FRV-674) `{ m = 1, v = { [key] = value } }`: the character's own filters, the keys of
  `FM.CHAR_FILTERS` (what "Each character its own filters" under Filters lists), whatever its Settings scope. Made at
  its first load with 1.175 as a copy of the values it used until then (those of its scope, a later character's: the
  account's); `m` = the version of that copy, an entry at its number or above is left alone. A key without a value has
  its default. The same keys in `ForeverMarketDB.settings` stay as they were, for a character that comes later and an
  older release. `/ffm forget` removes it, `/ffm wipe confirm` keeps it
* `settingsScope[char]` (1.75, FRV-254) `{ s = "all" | "char", m = 1 }`: the character's Settings scope, All
  characters or This character; `m` = the version of the rule that chose it at the character's first login with 1.75
  (its own values of 1.68 to 1.74 differed from the account's: "char", else "all" and its table went), absent when you
  chose it. A character without an entry is on All characters. `/ffm forget` removes it, `/ffm wipe confirm` keeps it
* `craftsFor` (1.188, FRV-739, optional) `{ [key] = { ["t,char"] = { [pick's item] = crafts } } }`: of a batch of the craft
  log (`crafts`, its time and character) the crafts made for a pick that makes the item itself as a material, no progress of
  the item's own pick. A batch without an entry counts for the item's own pick, as all did before; an entry goes with its
  line of the log
* `crafts` `t,key,units,crafts,char,spell,mats` the craft log (1.21): one line per Create / Create All batch, t =
  its start (epoch seconds), key = the product, units made (until 1.224 with the units taken from the mail meanwhile,
  FRV-905), crafts done, char = the crafting character, spell =
  the recipe ID; `mats` = `key:units:copper:held` per material joined by `/`, copper = the used units' basis at the
  craft (empty when one of them had no price: lines written before 1.105, since then looted materials cost nothing), held = the units of it you held before the batch; newest last, a year
  and 5000 lines at most. Since 1.67 (FRV-225) the copper comes from your pool's average at the craft (the lots of
  the logs before, and while the pool has not started); `craftsPoolAt` (optional) = the time of the bucket's first
  such line, and the two repairs of the craft log (`FM.RepairCrafts`, `FM.RepairCraftBasis`), which replay the
  purchase log's lots, mend only lines before it. Worked out again once per bucket (1.40.6, FRV-112, `craftsRepair` = 1, the counts in
  `craftsRepaired` = { t, lines, mats }, a chat line says them): the maintainer's lines of before 2026-11-22 were
  worked out from the purchase log as it was then, before FRV-102 mended it, and that repair's replay
  (`FM.RepairCraftBasis`) never ran on his bucket (the first build, 1.36.3, marked it before the replay existed, and
  1.36.5 leaves the craft log of such a bucket); so 75 Heavy Leather of Hillman's Cloak x15 on 11/21 17:47 read
  5g 56s 84c, 7s 42c a unit, from sniper purchases logged at the quote before. Each character's crafts are replayed
  in time order with the purchase log as it is, and a material whose used units the log's lots cover in full gets
  the replay's copper (that cloak line 1g 61s 81c, 2s 16c a unit); one that used units no lot covers keeps its copper
  (those were priced at the vendor or AH price of that moment, which no log keeps). On his saved variables: 40 lines,
  all from before the repair of 2026-11-22 12:18 (every later line replays to what it recorded), 51g 65s 36c of
  materials became 34g 32s 98c
* `gather` `t,line,node,mark,map,x,y,char,skill,items,flag` the gather log (1.146, FRV-524, a realm table): one line
  per gather, newest last, 180 days and 3000 lines at most (`FM.LIMITS.gatherDays`, `gatherMax`). t = `FM.Now()`;
  line = the skill line (182 Herbalism, 186 Mining); node = the object ID of the loot source's GameObject GUID, or "i"
  and the main item's ID when no GUID came (the item of the most units, the lower ID on a tie); mark = the last 6
  characters of the GUID's spawn part ("" without one); map = `C_Map.GetBestMapForUnit("player")`; x, y = the
  player's place on it in tenths of a percent (`C_Map.GetPlayerMapPosition`); map, x and y "" when unknown; char =
  the character's name; skill = its rank in the skill line then (0 unknown); items = `key:units` joined by `/`, by
  item ID; flag = "" or `p`, which the seed log (FRV-526) sets on a plant's result: no world node. Example
  `1797000000,182,1618,ABCD01,1429,436,709,Name,40,2447:3/268415:1,`. A stray bucket's lines fold into the realm's,
  each at its time
* `seeds` `kind,t,tier,char,items` the seed log (1.147, FRV-526, a realm table): newest last, at most 1000 lines
  (`FM.LIMITS.seedMax`). kind = `p` a plant, booked when it closes, or `c` a combine; t = `FM.Now()` of the plant or
  the cast; tier = 1 Commonplace, 2 Uncommon, 3 Unusual, 4 Scarce; char = the character's name; items = `key:units`
  joined by `/`, by item ID: a plant's herbs ("" for one that gave nothing), what a combine gave out (seeds and
  Ruined Herb Seeds, 291874). Example `c,1797000000,1,Name,268416:1/291874:1`. A stray bucket's lines fold into the
  realm's, each at its time
* `seedPlants` `t,tier,map,x,y,char` (1.147, FRV-526, optional, made by the first plant): the open plants of the seed
  log, map and place as the gather log saves them ("" when unknown); each leaves when its result comes or after 16
  minutes as one that gave nothing
* `runs[char]` (1.197, FRV-704, optional, made by the first run) `{ open = { id, n, t, left, c, d }, done = { [instance ID] = {
  n = name, l = { { t, s, c, d } } } } }`: the run log, plain tables. `open` = the run you are on: instance ID, the
  dungeon's name, `t` its start (epoch seconds), `left` when you left it as a ghost (absent inside), `c` copper, `d` =
  `{ [itemKey] = units }`; absent without one. `done` = the finished runs per dungeon, `s` their seconds, newest last, 20 at
  most. `/ffm forget` removes a character's
* `answered` `t,key,unit,units,minutes,others,sign[,sold,end]` (1.255, FRV-1020, optional, made by the first line; scan/AnsweredLog.lua):
  your listings of items sold per auction whose price was answered within 30 minutes of the post, newest last, at most 500
  lines (`FM.LIMITS.answeredMax`) of 30 days (`answeredDays`); numbers in base 36. t = the minute it was noticed (since
  `FM.EPOCH`); unit = your price, units = the units posted; minutes = from the post to t; others = the units of others at that
  price or cheaper then ("" when no view of the last 90 minutes tells); sign = `o` a complete answer of a search shows more
  units of others at one of the prices up to yours than the one before it (from after the post, or at most 30 minutes before
  it), while yours still stands, or `c` you cancelled it. sold, end = once the listing is over and your auctions and mail
  told: the units sold and `s` all sold, `c` the rest cancelled, `e` the rest came back. One line a listing, its first sign; of
  several posts at one price a sign is of the one that made the auction, told by its number (they rise with time);
  a cancel that turns out a sale or an expiry takes its line back; an item with "of the ..." variants has only the `c`. No
  seller is in it, and nothing is asked for it. A stray bucket's lines fold into the realm's, each at its time
* `hiddenPicks[key] = { t, till }` (1.167, FRV-627, optional, made by the first Hide plan from Picks): a pick you hid,
  when and until when (epoch seconds); dropped once its time is over; a click on the Picks footer's "n hidden" drops them
  all, the Ignored list's "Show this pick again" one (FRV-218). An entry of 1.51 to 1.166 (FRV-193: `{ t, top, levels }`, a
  flip's, without `till`) counts as hidden for 2 hours from `t`, then it goes; an older build
  drops an entry of 1.167 at its next load
* `vendorSeen[key]` `<unit price>,<t>,<npc>,<char>,<reaction>` (1.33, FRV-48, optional; the last two fields 1.116,
  FRV-409): what a merchant was seen selling the item for without limit, for gold; the unit price is plain copper
  (decimals for a stack of several, the one number here that is not base36), t the visit, npc the merchant's name
  (empty when it was secret), char the visitor's key (`FM.PlayerName()`) and reaction the merchant's reaction to the
  visitor (1 Hated to 8 Exalted, empty when it could not be read); a later visit replaces the line. A line of three
  fields (before 1.116) is read at its saved price and stays as it is
* `vendorRep[char][npc]` (1.116, FRV-409, optional, made on the first merchant visit): a character's reaction to a
  merchant (1 to 8), written whenever that merchant's window opens; it converts vendor prices seen by another
  character (Legacy perks above). `/ffm wipe confirm` keeps it
* `legacy[char][perk]` (1.116, FRV-410, optional, made at the first read of the Legacy tree): `{ { t, rank }, ... }`
  oldest first (epoch seconds), one entry each time the character's rank of the perk (`bartering`, `masterChef`,
  `bountifulHarvest`, `diplomat` since 1.142, `workingOvertime` since 1.153) changed; `FM.LegacyRankAt(char, perk, t)` reads it. `/ffm wipe confirm`
  keeps it
* `cooldowns[char][key]` (1.145, FRV-520, optional, made at the first cast or read): when a recipe cooldown of the
  character ends (epoch seconds), key `c<spell category>` for a cooldown its recipes share (`c310` the transmutes),
  `s<spell>` for a recipe's own (`s18560` Mooncloth, since 1.160 `s19566` the Salt Shaker's use, FRV-544); written by the
  character's own cast and by each read of its profession window (the Salt Shaker's by each read of the item), an end
  in the past dropped at the next write. `/ffm forget` drops the character's, `/ffm wipe
  confirm` keeps it
* `stationPlaced[char][key]` (1.203, FRV-740, optional, made at the first one placed): when the character last placed a
  camp feature (epoch seconds), key = its item: a station stands 15 minutes from then, and the ones a pick bought before
  it are used up after them; the newest one also starts the camp features' cooldown of 1 hour where the client does not
  answer (1.226.4, FRV-952). One entry per item, written by the character's own cast. `/ffm forget` drops the character's,
  `/ffm wipe confirm` all
* `standings[char][factionID]` (1.142, FRV-509, optional, made at the first read): a character's reputation value with
  each faction of a reputation route (`FM.REP_ROUTES`: 576 Timbermaw Hold, 609 Cenarion Circle, 59 Thorium
  Brotherhood), the client's `currentStanding` (-42000 Hated to 42000 Exalted), written when a read differs (at
  login and a moment after each UPDATE_FACTION); another character's route counts from it. `/ffm forget` drops the
  character's, `/ffm wipe confirm` keeps it
* `snipe` sniper: `list` (sniped keys in order), `saved[key] = { p = copper, n, got, paid, paused, picks, tracedGot, tracedMax, traceId, dear, asked }` (kept after removal;
  `n` = "buy at most", 1.25 on; `got`, `paid` = units bought since the count was last reset and what they cost, only
  with a number until 1.42, with or without one since 1.43 (FRV-128: set to 0 when the item is added to the list or
  reset; a saved entry from before keeps its count, an item without a number starts at 0); `paused` =
  true while the item is paused, 1.39, FRV-101, optional; `pauseWhy` (1.102 to 1.138, FRV-373) = the reason
  when the sniper paused it after 3 failures of one offer; since 1.139 (FRV-482) the first read of the saved data
  clears it with the pause it marked, a pause without it is yours and stays; `picks[id] = { n, at, char, pick, sent, lost, p }` = the picks of the market
  table the item is sniped for (1.45, FRV-143, optional): `n` units still to buy for it as of `tracedGot` (the item's
  `got` then; what was bought since comes off the picks that pay its price, in proportion within one; 0 = nothing more to buy for it until a click),
  `at` the time of its plan (`FM.trade.pickAt`), `char` the character that sent it and `pick` its item key (1.46,
  FRV-169: `id` = the pick's key .. "@" .. the character, `FM.PlayerName()`; an entry saved by 1.45 is
  `picks[pickKey] = { n, at }`, the pick's key as its id without `char` and `pick`, and is read as before: it gets
  its `char` when a plan or a click of a character changes it, its id stays; no conversion; `sent`, 1.48, review round
  2 of PR 73: its units when `at` was set and what clicks of that plan added since (1.158, FRV-608), kept while the trace
  is written again within that plan, so `sent` less
  what it still has is what the sniper bought for it under that plan; an entry without it counts as nothing bought,
  no conversion; `lost`, 1.188, FRV-739, optional: of `n` the units that are only bought because what its plan had set aside
  of yours is gone, none = 0; `p`, 1.226, FRV-927: the most one of its units may cost in copper, an entry without it has the
  item's `p`, no conversion); `dear` and `asked` (1.226, FRV-927, optional, only while the picks have several prices)
  `{ [copper] = units }`: the units bought above the lowest price since `tracedGot`, and what clicks asked for at each
  price and was not bought by then; `tracedMax` the most the item's picks may still buy together as of
  `tracedGot` (what they were sent with less what was bought for them); `traceId` which trace a purchase was counted
  in (a failed one goes back to that trace only); a
  `pct` from before 1.25 is left unused), `budget[character] = { base, since, reset, total, day, spent[key], units[key] }`
  (`day` and `units` 1.34, FRV-94, FRV-40, optional: a budget saved before counts its `total` as the day's, no
  conversion), `log` (1.102, FRV-373, optional): the last 100 lines, oldest first, plain numbers (not base36) and
  epoch seconds: a failure `t,f,key,qty,expected,minUnit,unit,total,quoteMs,searchAge,hitRows,searchRows,why` (the
  units, what the search showed for them, the cheapest unit then, the quote's unit price and total, the milliseconds
  from the start to the quote, the seconds from the search to the quote, the offer's rows and the search's first 5 as
  `unit:units/unit:units`, the reason in words, which may hold commas: the rest of the line; a field without a value
  is empty), an AH error `t,e,browse` (`AUCTION_HOUSE_BROWSE_FAILURE`) or `t,e,error,<n>` (`AUCTION_HOUSE_SHOW_ERROR`,
  `Enum.AuctionHouseError`), and from 1.139 to 1.167 (FRV-482) a ghost
  listing found `t,g,key,unit,qty` or judged again `t,r,key,unit,qty,shown` (its unit price and units; shown = the units
  a search showed at that price, 0 for none). `ghosts` (1.139 to 1.167, FRV-482) is gone, dropped at the first read since
  1.168 (FRV-616). `times` (1.165, FRV-611,
  optional): the last 6000 lines (400 until 1.199), oldest first, plain numbers, an empty field = its step did not happen: an attempt
  `t,a,key,qty,price,expected,cap,unit,total,result,from,searchMs,hitMs,quoteMs,confirmMs,answerMs,quoteEvents,answerEvents,requests,sinceBought,between`
  (`t` epoch seconds when it ended; `price` your price, `expected` what the hit's rows cost, `cap` the most a quote may
  cost unless all its units cost one price, `unit` and `total` the quote; `result` `bought`, a reason's key (`dearer`,
  `gone`, `faster`, `noQuote`, `other`, ...: `WHY` in `scan/sniper/Base.lua`), `noAnswer`, `blocked`, `error` or `stopped`; `from` `s` = a search answer,
  `q` = the units a refused quote left (1.168, FRV-614), `p` = the units left after the last purchase (1.168, FRV-615);
  `searchMs` the sniper's own search until its answer (empty for `q` and `p`), `hitMs` that answer (for `q` and `p` the
  moment their hit was made) until the start, `quoteMs` start until quote,
  `confirmMs` quote until confirm, `answerMs` confirm until the server's answer; the two event fields `q0/s310/r880` =
  queued, sent, response with their milliseconds, also `d` dropped and `y` system ready; `requests` `search:1/buy:2` =
  every caller's requests by kind, the sniper's own start and confirm counted as buy, the cancel that ends an attempt not in
  it; `sinceBought` seconds since its last purchase of the item, empty beyond 60; `between` (1.200, FRV-716; a line before it
  ends with `sinceBought`) `requests;events` in the form of those fields, from the end of the attempt before, of any
  item, to this start, its cancel included, the milliseconds since that end: `search:1/cancelBuy:1;r101/q374`; `;` alone =
  nothing went on, empty = no attempt ended in the 10 s before), an AH error `t,e,browse,kind,ms` or
  `t,e,error,<n>,kind,ms` (the kind of the last request before it and the milliseconds since), a search answer (1.200,
  FRV-716) of an item within 60 s of the sniper's last purchase of it or the server's last refusal, whichever came later
  `t,l,key,what,ms,prices,listed,before,bought,shadow,note,own` (`what` `bought`, or the refusal: `dearer` = a refused quote,
  `gone`, `noValid`, `failed`, `faster`; `ms` since then; `prices` the unit prices of the units bought or asked for, cheapest first,
  `90/95`, and in the same order, one number per price, `listed` the units of others this answer lists there, `before`
  those the answer it was made from listed, `shadow` those taken off as just bought; `bought` all units bought,
  empty for a refusal; `note` 1 while the item's note of a refused quote holds, else 0; `own` 1 for the answer to the sniper's own
  search, 0 for another caller's), and the search pace (1.200, FRV-715) `t,p,searches,gapMs,answerMs,dropped,busy,slow`,
  written when sniping stops and, after every 200 searches, as the next one leaves (the sniper's `searches` since the
  last such line, watched items' too; `gapMs` the median from one leaving to the next, whatever came between them, `answerMs`
  from one leaving to its answer; `dropped` messages and `busy` errors of the AH meanwhile; `slow` 1 while searches keep the 0.65 s)
* `buyLog` (1.181, FRV-496, optional, per realm and faction; `trade/Purchase.lua`): the last 100 lines about your own clicks
  on Buy, oldest first, plain numbers, an empty field = its step did not happen; read by nothing in the AddOn. A
  commodity `t,c,key,units,shown,cap,quote,unit,result,quoteMs,confirmMs` (`t` epoch seconds when it ended; `shown` the total you
  clicked on, `cap` the most a quote may cost, empty without an Up to; `quote` and `unit` the server's total and unit
  price; `quoteMs` start until quote, `confirmMs` confirm until the end), an auction
  `t,i,key,auctionID,buyout,listed,result,error,ms` (`listed` the auctions its row grouped, `error` the
  `Enum.AuctionHouseError` of a refusal), a bid (1.194, FRV-735)
  `t,b,key,auctionID,bid,lowestBid,buyout,result,error,ms` (`buyout` empty without one, `placed` = taken), the results as `trade/Purchase.lua` lists them (`bought`, `dearer`, `gone`, ...), and
  the item's next search answer after an auction's purchase ended `t,l,key,auctionID:buyout:auctions/...` (the 12 cheapest of
  others: whether a refused auction stays listed, and which ID the rest of a row gets). Since 1.226.16 (FRV-1034) an auction
  or bid that ended `gone`, `refused`, `noanswer` or (since 1.229.17) `nottaken` gets a second line once it is decided: `bought`, `placed`, `again` (still
  listed) or `lost` (not listed any more), its `ms` from the click until then; `dropped` and `nottaken` are clicks the AH never got.
  Since 1.229.17 (FRV-1123) an `i` and a `b` line end with four more fields, `ownS,last,scanS,known`, all as they were at the
  click: seconds since the item's own last search, the item searched last (`itemID`, or `itemID:suffix` of one variant),
  seconds since the last deep scan, and whether the client knew the auction (`C_AuctionHouse.GetAuctionInfoByID`: 1, else 0)
* `searchLog` (1.182.2, FRV-726, optional, per realm and faction; `scan/SearchQueue.lua`): the last 100 searches the Buy
  tab, the Sell tab, Undercut scan, (since 1.186) the live check of flips and (since 1.201) the Upgrades buy window asked for, (since 1.206.1) the first check of a watched item by its variants per AH visit, and since 1.199 (FRV-762) the one a click sends to
  Blizzard's own window (`FM.SearchAH`, `ui/AHButton.lua`), oldest first, a line each when its answer was read or its time was up;
  not the sniper's, read by nothing in the AddOn: `minute,key,asker,kind,told,call,end,rows,ms,traffic,events,whole` (`minute` base36 as
  above; `asker` `buy`, `sell`, `undercut`, `flips`, `upgrade`, `watch` or `click`; `kind` `c` a stackable good, `i` sold per auction, `?` not known;
  `told` what told the kind: `ah`, `stack`, `gear`, `saved`, `key`, empty when nothing did; `call` `plain` =
  a stackable good's `SendSearchQuery`, `item` = `SendSellSearchQuery`, `key` (1.191) = the `SendSearchQuery` of the item's
  own key, `level` (1.196.5) = that of a key with the item's own item level, `variant` (1.201, FRV-759) = that of one "of the ..."
  variant's key, `browse` (1.201) = the browse search of the item's name that shows its variants' keys; `end` `rows`, `empty`, `unread` (an answer
  whose rows could not be read), `no answer` in 3 s, `late` (1.196.5: one that came after the request had ended, 30 s at
  most after it went out), or `refused` by the client; `call` is `other` (1.196.5) when the answer read was that of
  somebody else's search, under an item level ours did not ask for; `rows` the listings read, with `+` while the AH has more; `ms`
  from the call to the answer), and since 1.196.5 a tenth field, what went on at the AH since the search went out: the
  requests of anybody by kind (`search:2` = somebody else searched too), then the throttle events with their ms, as in
  the sniper's timing log. Since 1.257 (FRV-1223) two more: `events`, how many results events the search brought (one that
  comes after its line was written is added to it), and `whole`, `1` when the client called the answer complete at the first of them, `0`
  when not, empty when it did not say; both are empty without an answer, and in the line of a browse search. A `click`'s `kind` is `b` (a browse search), its `call` `name` (one item, by its name) or `keys`
  (several, or one without a known name, by item ID; `key` is the first one), its `end` also `dropped` (the AH's throttle
  refused it); two lines with one key in a row are the search and its one repeat

### The game's limit for the saved file (1.239, FRV-1174, core/SavedLimit.lua)

The client loads a saved file of at most 262,143 different strings and numbers and nothing at all of one with more, without
a word; the next logout then writes over it ([`docs/forever-api-notes.md`](../../docs/forever-api-notes.md), FRV-880). One realm
at the caps above stays below that (the maintainer's file of 2026-12-26: 98,503, 38%); each more realm like his adds about
81,000. The numbers are in `FM.SAVED_LIMITS`.

* **The count** (`FM.CountSaved`): every different string and number of `ForeverMarketDB` and `JimsForeverAddOnsDB`, keys
  included, a list's positions left out. It walks the tables a few ms a frame, waits while a scan is saved or a pass runs
  (`FM.DataBusy`, core/Store.lua) and never runs at a logout. On the maintainer's file it gives 98,503, `luac5.1 -l` 98,505
  constants. It runs a minute after login, and from 150,000 values on also after each saved deep scan and feed import
* **Making room** (`FM.CheckSaved`): above 235,000 values (90%) data goes until 225,000 are left, only as far as that needs, in
  this order (`FM.SAVED_STEPS`), the realm and faction unused for the longest first in each step:
  1. `expired`, the realms and factions you are not logged in on: snapshots (`last`) older than 48 hours, which no scan is
     compared with any more, and gear days older than the 7 a usual price reads; then the sweep's work there: per-scan
     records older than 72 hours folded into day lines, searches older than 14 days
  2. `details`, your realm and its neutral Auction House: the sniper's timing log (`snipe.times`), the plan log but for its
     newest 500 lines (`plans`; both are read only outside the game), gear days older than 3 days, then the per-scan
     records of items not at the AH for a day folded into day lines, the longest unseen first
  3. `others`, the rest of the other realms' market data: the same two logs, all snapshots and gear days, then all per-scan records
     folded and all searches
  4. `history`: whole items with their day and month lines, the one not at the AH for the longest first; the other realms',
     then yours
* Your realm's snapshot and everything that is yours (posts, AH mail, purchases, vendor sales, crafts, gold, events, Profit,
  characters, pools, lists, price watches, settings) is in no step, on no realm. When that alone is above the limit, the chat
  says so once a session
* An item's per-scan records are one string, so dropping only its oldest ones would free nothing: folding all of them does
* Data a newer build saved is counted, nothing of it goes
* After making room the values are counted again. Above the limit still (a scan was saved meanwhile) room is made again, until
  nothing is left that may go; a scan, an import or a wipe during a run starts its count over
* **The logout** right after a saved scan or a feed import has no time for a count. `FM.SavedLogout`, the last handler of `PLAYER_LOGOUT`, adds
  the most that scan can have written to the last count; above 260,000 the other realms' snapshots and gear days go whole,
  then your realm's older gear days
* **The warning** from 183,000 values (70%): one chat line at login, at most once a week, with the two realms that take the
  most and what helps (`/ffm wipe` on a realm you no longer play, which says what it deletes; after it the values are counted
  again). A realm saved without a name ("Server <id>") is named by its character seen last, only the one you are on is "this
  realm". `/ffm status` and the Saved data card of Settings > About show the size always
* `ForeverMarketDB.savedSize` `{ n, t, said, dropped, droppedAt }`: the values and time of the last count, when the login line
  came last, how many values went to make room last and when. No migration: a file without it is counted at the next login
* `ForeverMarketMark` `{ t, n }` (`## SavedVariablesPerCharacter`, so in the character's own file): when this character last saved,
  and the values of the last count then. **A login with the mark but without `ForeverMarketDB`** is a load that failed (or a
  file somebody deleted): the chat says when it was saved, to copy `ForeverFreeMarket.lua` and its `.bak` before the next logout
  or `/reload`, what that writes over, and that the `.bak` put back is the save before the last one; `/ffm status` says it again.
  Without a mark it is a first install; a character that never logged out with 1.239 or later has none and cannot tell.
  `/ffm wipe confirm` keeps `ForeverMarketDB` and so never looks like one

## Performance budgets

How much work the AddOn may do, by area (FRV-1228; the numbers come from FRV-1207, which measured 1.245.9 on the
maintainer's data). "Ours" is the AddOn's own work, without what the game or another AddOn does in the same frame.

**The rule:** a change that raises a count or a budget says why in its pull request. One that makes an area faster lowers
its ceiling in the same change.

Two things check them:

* **Counts**, in every run of `tests/run.sh`: how often the AddOn does something in a short scene on a small market, held
  against a ceiling each (`CEILINGS` in `tests/foreverfreemarket/counts_test.lua`, the names below). They need no clock, so
  they are the same on every machine. How a ceiling is changed: [`tests/README.md`](../../tests/README.md#test-files)
* **Scenes** of FRV-1207's harness for what needs a clock or a real amount of data: milliseconds, the length of a frame,
  memory. The harness is not in the repository, since it runs on a copy of the maintainer's saved data: it is on his
  machine, in the main checkout's `untracked/frv-1207/` (its `README.md` says how to run it; the scenes below are in its
  `h/`). Its times are measured outside the game and hold only on a quiet machine

| Area | Budget | Checked by |
| --- | --- | --- |
| A frame while a pass, a save or a scan works | 8 ms of ours with a loader shown, 4 ms without (FRV-567, `FM.FRAME_BUDGET`); no single frame over 50 ms | Scenes `s_pass` (`r.sh`), `pass` (`s_win_run.sh`) and `s_ah_scan` (`ah_run.sh`); counts `startRows`, `passRenders`, `parses` |
| What starts a pass | Nothing is computed again that did not change | Scene `s_late` (`r.sh`); counts `itemRequests`, `filterPasses`, `buyPasses`, `mailPasses`, `craftPasses` |
| A plan | Under 130 MB of garbage | Scene `s_dump` with `GC=1` (`r.sh`); count `trialTables` |
| The marketplace's window | A draw makes and places only what changed; an idle window draws nothing | Scenes `tabs`, `actions`, `idle` and `perf` (`s_win_run.sh`); counts `openRenders`, `cellsAgain`, `menus`, `providers`, `idleRenders`, `worthReads` |
| Away from the Auction House | No work without an event or a due timer; an event's handling under 0.1 ms; no frame of ours over 17 ms; nothing heavy during a fight | Scenes of `s_idle_run.sh`; counts `clocks`, `cooldownReads` |
| An item tooltip | A refresh under 0.05 ms, a first hover under 0.5 ms | Scenes of `s_tip_run.sh`; count `tooltipPrices` |
| Standing at the open Auction House | Under 1.5 ms of ours a second on any tab | Scene `s_ah_open` (`ah_run.sh`); counts `showHandlers`, `closeHandlers`, `showRequests`, `closeRequests`, `cancelRows`, `queueTicks` |
| From an answer of the Auction House to the screen | 2 frames for a complete answer | Scenes `s_ah_flows` and `s_snipe` (`ah_run.sh`); counts `clickSearches`, `clickAgain`, `buyStarts`, `buyConfirms`, `buySearches`, `posts`, `stepStarts`, `stepConfirms` (the requests behind a click) |
| Login | `PLAYER_LOGIN` and `ADDON_LOADED` under 60 ms of ours together; no pass at login | Scene `s_login` (`r.sh`) |
| Logout | Under 1 ms | Scene `s_login` (`r.sh`) |
| The shared channel | A message under 0.05 ms, never a pass or a redraw | Scene `channel` (`share_run.sh`); count `channelWork` |
| The feed's import | One pass per import, each record appended once | Scene `feed` (`share_run.sh`); counts `importPasses`, `importAppends` |

A budget is the aim, not always today's value: several are met only once the tickets of FRV-1207 are merged. For a count
the table `CEILINGS` says so: today's value stands there with the ticket that lowers it and to what.

## Analysis outside the game

`tools/fm_analyze.py` (Python 3.8+, standard library only) reads the saved variables and prints tables; it writes
nothing:

```
python3 tools/fm_analyze.py summary
python3 tools/fm_analyze.py item "Camp Tent" --history
python3 tools/fm_analyze.py price "Camp Tent" --hours 8 --conf 0.9 --qty 20 --cost 2s40c
python3 tools/fm_analyze.py movers
python3 tools/fm_analyze.py sales --days 14
python3 tools/fm_analyze.py craft --prof Leatherworking
python3 tools/fm_analyze.py flips [--top 30] [--no-sweeps] [--feed <Feed.lua>] [--older <ForeverFreeMarket.lua copy> ...]
                                  [--feed-dump <feed-dump.jsonl.gz>]   (its commodity Dips by depth and slide: below)
python3 tools/fm_analyze.py room ["Barbaric Bracers" ...] [--days 7] [--share 25]
python3 tools/fm_analyze.py listings [--rows 40] [--resamples 1000] [--plans 5] [--older <ForeverFreeMarket.lua copy> ...]
python3 tools/fm_analyze.py waits [--resamples 300] [--older <ForeverFreeMarket.lua copy> ...]
python3 tools/fm_analyze.py holds [--draws 2000] [--feed <Feed.lua>] [--older <ForeverFreeMarket.lua copy> ...]
python3 tools/fm_analyze.py levels --items <ItemSparse.csv> <Item.csv> [--older <ForeverFreeMarket.lua copy> ...]
python3 tools/fm_analyze.py weeks [--weights 100 50] [--share 0.8] [--min-profit 50s] [--rows 30]
                                  [--older <ForeverFreeMarket.lua copy> ...]
python3 tools/fm_analyze.py rises [<ForeverFreeMarket.lua> [<older copy> ...]]
python3 tools/fm_analyze.py confidence [<ForeverFreeMarket.lua> [<older copy> ...]]
```

The plan's settings (the shares of C/24h, the Profit rule) are saved per character since 1.68 (FRV-228): the tool reads
the own settings of the character named with `--char` (its key or full name), else of the character seen last, over the
account-wide ones (`character_settings`; 1.70.1).

`flips` has a section **Commodity Dips by depth and slide** (1.248.2, FRV-855) that measures FRV-832's tables, the ones
behind a commodity Dip's wait cells and its second batch, again on the full ladders of every copy given (`--older` takes
several paths; a ladder in several copies counts once). Each Dip is bought with one batch, as the cells were measured:
- the cells: per band of `FLIP.WAIT`, without and after a slide, and for a usual price over 1g, the Dips, the chance to
  be back within 8h, 24h and 48h (Kaplan-Meier) and the median hours next to the cell's own numbers, so a drift shows;
  Expected against the strict count, and the halves of the days
- the size: what the 2nd, the 3rd and the 4th and 5th batch brought on their own gold, for the Dips that buy two batches
  (no slide, up to 8h), the others up to 8h, and 8 to 24h
- the Dips of one moment: how many a ladder has, and Expected against the strict count for the ladders with the most
- the units others list under the target during the wait, over the depth

On FRV-832's own ladders with the rule of its day the section finds the same 1,055 Dips; the usual price changed since
(FRV-781, FRV-886), so a run today finds a few more on the same days.

`confidence` (1.259.3, FRV-1026) holds the Confidence (FRV-1020) against your closed listings: what it said at each post,
worked out again from the records, your other listings and the views of that moment, and the share of the units that sold
within the listing's hours. Its tables:
- said against sold in steps of 10%, for items and commodities and for 2h, 8h and 24h, with the mean gap of the steps
- "Conf." of the plan lines behind your listings, and "Sells", which no plan line holds, by its rule on the same listings
- the newest third of the listings apart, so a drift shows
- four bands of each term of the formula
- the order of picks: what the first quarter and the first half of the gold brought in the end, in the plan's order and by
  Confidence x profit (plan lines since 1.259)
- the listings after a sign that the item is answered within minutes (`R.answered`, FRV-1020)
- last, every number that is off by more than 5 points on 50 listings or more, a candidate for a new fit

What the saved data does not hold is said in its place. An item's records reach back 72 hours, so without older copies only
the newest listings can be measured, until the daily lines hold a week of buyers and answers (written since 1.255).

`listings` (1.40.3, FRV-125) measures the Picks formula of 1.40 (FRV-103) again on the days your saved variables
hold, the analysis behind its constants (FRV-111, FRV-115; the Confluence page
[ForeverFreeMarket Picks: the formula](https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24182786)):
- every post's outcome (sold, expired, cancelled, running) by the rules of `trade/Listings.lua` (`ListingsBook`, held
  to the same cases by `tests/tools/test_listings.py`), per item with what is proven now; commodity posts before
  2026-11-19 12:00 (logged by older versions without an auction ID, so their outcome cannot be read) stay out of it,
  and so do posts from before the first line of your auctions in the events log (it keeps its newest 4,000 lines,
  about two weeks: an older post can have lost its cancels, parts and sales)
- the episodes (your 8h posts of one item within 8h of the first) with the market at each post: a post needs 10h of
  an item's deep records before it, which the AddOn keeps 72h, so one file covers about the last 3 days; `--older`
  (repeatable) adds the deep records an older copy of `ForeverFreeMarket.lua` still had (the backups in `untracked/`, a
  copy saved days ago), and the output says which days the backtest covers. Then the cost of a unit
  (the craft log's material basis, a material over 2.5 times its usual basis set to it; else your purchases, the
  vendor price, the recipe at the cheaper of vendor and AH), the 8h deposit and the age curve of a listing
- the gold table: Picks' batch (its rule of 1.228, FRV-956; your settings' share of C/24h and first batch share) against what you listed,
  under four views of the demand a sold-out episode had (cut only, nothing more, middle, speed), the difference
  with the 90% range of resamples of the items, and the share of the listed units that sells (against Expected's share,
  FRV-441)
- the batch constants: the value that earns the most per resample (views nothing more and middle), and the measured
  shares that sell (your proven listings, days of stock of others); the wait table and the materials threshold rest
  on the price dips and are not part of it (`waits` measures them)
- your batches (1.125, FRV-445: your posts of one item and one length, 8h or 2h (2h since 1.220, FRV-829), within 60 minutes of the
  first, closed, without a cancel,
  as FRV-371 measured them for Picks' share that sells, FRV-441): the units sold by the load (the batch's units and
  yours of the item listed before it against its buyers of 8h) for items and commodities, and for items by the price
  against the usual price (the port of `FM.UsualPrice` at the first post), each band next to Picks' share then (the
  port of `FM.SellShare`, held to the same cases by `tests/tools/test_sell_share.py`; without the correction by the
  item's own listings, FRV-444; a 2h batch's times the 2h factor), the same per length with how many batches each number rests
  on and the 2h factor they measure, and the squared error per unit of that share against the flat 75% / 40% of until
  1.123; `--older` adds the batches whose market an older copy still holds
- the plan log (`plans`): per Picks formula (`ppg` for a plan of before 1.103), kind, length and part what you listed of each
  pick's item within 12h of its plan and what those listings sold within the pick's 2h or 8h, and the last plans pick by pick
  with their formula and length and, since 1.259, the price each was planned at and its Confidence there

`waits` (1.96.3, FRV-127) measures the price dips behind **Craft and wait** again (FRV-103's wait table and materials
threshold, first measured in FRV-111 and FRV-115) on the days your saved variables hold:
- the dips: of an item with 25+ deep records over 48h or more and 5+ units listed on average, a record at or under
  90% of the usual price (the median daily low of the 7 days before) right after one above it starts a
  dip, and the first record at 95% of usual or more ends it. Only a dip with a price on all 7 days before it counts, as
  Picks waits for no other (since 1.212, FRV-795; 3 of them were enough before): a day's price is its rollup, and of a day
  not rolled up yet (the newest 3 days exist only as deep records) the median of its records. A material's usual price
  is still one from 3 days on. A dip that is not back when its records end counts up to
  there (Kaplan-Meier). One file holds about 3 days of an item's deep records (the AddOn keeps them 72h): `--older`
  (repeatable) adds the deep records and daily lows of older copies of `ForeverFreeMarket.lua`, and the output says the
  days an item's records span
- the wait table: per kind (item or commodity), the share of the listed units at the dip price (within 5% of the
  cheapest: under 5%, 5 to 25%, 25%+) and a flood (1.5 times the mean units listed of the 12 records before), the
  chance to be back within 8h, 24h and 48h, the 48h chance's range (5th to 95th percentile of `--resamples`
  resamples of the items) and the median hours, next to the cell `WAIT_TABLE` in `trade/picks/Base.lua` holds (read from
  the file); then the same by the depth of the dip, what waiting 48h earned against selling at the dip, and the price
  48h on of the dips not back (against Picks' `MISS_LOSS`), both on the dips with 48h of records after them (a dip
  whose records end sooner counts only in the wait table, where it is censored)
- the materials threshold: the dips of 15% or more of a product with a recipe in ForeverArtisan's saved data and
  every material priced (the cheapest of others at the dip, its usual price when fewer than 5 crafts' units sit
  within 5% of it, the vendor's when cheaper; a record older than 6h gives no price): the materials' cost at the dip
  against their usual cost, what each way earned per unit on the dips with 48h of records after them (craft at the
  dip and wait, wait and craft when the price is back, craft and sell at the dip), and the threshold: crafting now
  only with materials at 80% to 150% of their usual cost, or at any cost, against always waiting, with its range and
  how often each value earns the most, Picks' `CHEAP_MATERIALS` marked

`holds` (1.99.4, FRV-314) measures holds longer than 24h again, FRV-285's backtest behind the planned Invest tab
([the analysis](../../docs/invest-holds.md)), on the days your saved variables hold:
- the records: the deep records and daily rollups of the file and of every `--older` copy (repeatable, several paths
  each, the same copy read once; a newer copy's record wins), random suffix items left out (`--feed`, as `flips`); the
  gate counts the days of the whole market, those with at least half the items of the fullest day (the records of the
  other days still count for the holds)
- the usual price of a day: the median of the 7 days before (a day's price: the median robust price of its 4+
  records, else its daily rollup; 4 of the 7 days needed), the trend its log-linear slope per day
- the dip hold: at a robust price at 87% of usual or under, the units at or under 95% of usual after the cut and a 10%
  margin (one 8h listing's units at most, the ladder estimated from the record as `flips` does), then from 8h after
  the buy one 8h listing every 8h while the price is back at 95% of usual, until a wait of 2, 3, 5 or 7 days ends; the
  trend hold: a price rising 2% a day or more at 95 to 120% of usual, held 3 or 5 days. Each by the strict count of
  `flips` (three 8h listings 1c under the robust price then, never above the one before, a unit not sold losing its
  deposit each time, the rest at half; since 1.101, FRV-355, on the hours the records cover, as `flips` counts below:
  a night without scans gives a listing no time and no buyers, and a dip hold's next listing waits for the one
  before; a hold whose strict sale has fewer than 24 covered hours of records after it is left out, and each table's
  header counts them, as `flips` leaves out its rows), on paper and at the price then, for commodities and items,
  liquid and thin, both halves of the entries, with the 5% to 95% range of the strict gold over `--draws` draws of the
  items (seed 7); the dip hold's liquid rows split by whether the Flip's Dip takes them at the same record (the rule of
  `flips`), the Dip's reason, the trend before, a new or an older dip, the cost and when the price was back
- stock you hold already (one listing's units of a liquid item sold by the strict count in 1, 2, 3 or 5 days against
  now; a sale without 24 covered hours of records after it left out and counted in the header), and the materials
  of the craft log bought on a cheap day against buying them as needed over the next 2, 3, 5 or 7 days, in gold on
  your use of the last 14 days
- the gate ([Measuring again](../../docs/invest-holds.md#measuring-again)): one line per hold, PASSES, NOT YET (the
  gold passes, the days do not) or FAILS: strict gold above zero in both halves of the entries and in 95% of the
  draws, on 45 days or more of hourly records of the whole market, counted on the liquid rows the Dip refuses (of a
  dip hold only those not back within 24h)

`levels` (1.99.4, FRV-316) measures the market's level mix by day, FRV-285's proxy of the players' level spread: per
day and bracket (1-19, 20-29, 30-39, 40-49, 50-60) the buyers' gold (FM.Buyers' units a day x the day's median robust
price), its share of the day, the units and a price index (the median, over the bracket's items priced on every day,
of the day's price against the item's own median), for every item with a level, gear a player wears, consumables and
trade goods, each with the last third of the days against the first. An item's level is its required level, else its
item level, from the client's item tables, which the tool does not ship: `ItemSparse.csv` and `Item.csv` of the
game's build from wago.tools (product `wowf`, `https://wago.tools/db2/ItemSparse/csv?build=<build>` and
`https://wago.tools/db2/Item/csv?build=<build>`), given with `--items`. Days with under half the items of the fullest
day are left out and named; `--older` and `--feed` as for `holds`.

`weeks` (1.208.5, FRV-753) measures the weighted week of a recipe (`FM.WEEK`, FRV-746) against today's price again,
FRV-724's analysis, on the file and its `--older` copies (joined by day and record time, a newer copy wins). It needs
the `ForeverArtisan_*.lua` files next to the file, as `craft` does:
- the rules: per recipe and day of the daily rollups with 3+ sales seen in the 7 days before, the verdict of today (the
  minimum profit at the day's price, no loss at the lower of it and the usual price) and of the week (the weights, the
  share of them in profit, the week's sale price over the day's cost), each with the share sold under cost at the prices
  of the next 3 days, the median result a piece, and both for a listing at the week's price for 5 days; split at a cost
  of 10g, and what the week adds by the day's price against the week's and by its share. A material is the cheapest of
  the vendor, the day's average cheapest listing and crafting it one level down. The product's price of a day is not
  held to the usual price here, nor a material's (the AddOn's `DAY_CLIP` and `COST_CLIP`)
- the falls: a crafted item that is no stack under 95% of its usual price after it stood there within a day: back at 95%
  within 8, 24 and 48 hours and the median hours, by the depth and the usual price. The usual price is the median of the
  daily average lows of the 7 days before; since 1.212 (FRV-795) a day not rolled up yet (the newest 3 days exist only as
  deep records) has the median of its records, as in `waits`, so falls on the newest days can differ from a run of an
  earlier version, which left those days out
- the pace: what your crafted items posted 3+ times over 3+ days sold against 0.375 x their buyers a day, with the share
  of the time they were listed (the posts of the file's own logs; the market at a post from every copy)
- `--weights`, `--share` and `--min-profit` try other values; without them the first two come from `trade/Week.lua`

`rises` (1.208.5, FRV-785) measures what a craft brings while its cheapest listing stands over its usual price again,
FRV-776's analysis behind `FM.JudgedPrice` (FRV-780). The first path is the file (default: the one found), the others
older copies of it, joined as above, the lines of the craft history (`track.h`) too; `ForeverArtisan_*.lua` lie next to
the file:
- the rises: how often a product's cheapest price is over 125% of its usual price, how long a rise lasts, the price 8, 24
  and 72 hours later, the share that held and that fell back, by the size of the rise
- the list prices: what 1, 3 and 10 units brought listed at the usual price, 25, 50, 75 and 90% of the way to the
  cheapest and 1c under it, by the cheapest against usual and by the buyers of 8 hours: the strict count of `flips` with
  the units already under the price in front (what is left at half), and marked (what is left at the market's price then)
- the rule: `FM.JudgedPrice` with the constants of `trade/Week.lua` against the cap at 125% it replaced: the picks of
  your Profit rule, their gold, the new and the dropped ones, and what a unit counts at against what it brought; the
  rule's picks also listed halfway to the cheapest whoever buys. The history and the buyers of 8 hours are the AddOn's
  (each day's average low, `FM.Buyers`' `last8`); FRV-776 took the last 3 days' median lows and a third of a day's
  buyers, so its table differs a little
- the usual price against the median cheapest price of the next 72 hours, by the days of history, also as the upper
  middle day it took until 1.206 (FRV-781)

`room` (1.22, FRV-56) puts Picks' room on the AH next to your real sales: per item you listed in the window, your
listings as Picks counts them (auction lists + posts since, and their age), C/24h, the cap and the room, your sales
by mail and how many you sold per day you had it listed (and that as a share of C/24h), the buyers/2 rate and the
own pace Picks planned with until 1.39 (since 1.40 its batch comes from your proven listings, FRV-103); at the end
the median share of C/24h you sold, for items sold per auction and for commodities.

`flips` (1.73, FRV-139) measures the Flip rule of FRV-135, FRV-279, FRV-310 and FRV-311 again on the days your saved
variables hold, the analysis behind its constants (FRV-137, FRV-274, FRV-308; the Confluence page [ForeverFreeMarket Flip: the strategies and the rule
(Underpriced, Buy-out, Dip), with the backtest](https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24641538)).
`flip_rule` is `FM.FlipRule` rule for rule, held to the same cases by `tests/tools/test_flip_rule.py`
(`tests/fixtures/flip_cases.txt`). It says which days the records cover and prints (since 1.85.7, FRV-281, as the
analysis FRV-274 measured the rule):
- per strategy (Underpriced, Buy-out, Dip) and kind (items, commodities), and all of them: the rows on the full
  ladders (the last scan of the file and of each `--older` copy), **one flip per item per 8 hours** (copies are often
  minutes apart: an item is busy 8 hours after its flip's listing, after a waiting Dip 8 hours after the price was
  back or its 48 hours ended), the gold they need, their Expected with its share of that gold (1.95, FRV-341: the
  rule's own estimate, `flip_outcome`, to hold against the strict count's share; a Dip's by `FLIP`'s `BACK`, the
  pairs FRV-357 measured since 1.110, FRV-375: an item's, a commodity's and a commodity's shallow Dip's own, so a
  strategy whose Expected stands far from its strict count asks for a new measurement), and the backtest:
  Underpriced and Buy-out listed at
  the ladder's moment and followed with 9 hours of records after it, a Dip listed when the robust price is back at
  its target within 48 hours (else at the price then) and followed with 56 hours after it. The units the sale
  simulator sells (the buyers of the records, undercuts in front of the listing) and its gold, the share of rows with
  a gain, the strict count (three 8h listings, each 1c under the robust price then, what is left at half its price),
  "by the clock (lower bound)", the second strict count "strict, new listings" (each relisting 1c under the cheapest
  new listing since: the units a flip bought are still listed in the records, so the first count takes a bought level
  for the price that undercut it; the fair count for a Buy-out), "no records" and the worst tenth.
  **The counts run on the hours the records cover** (1.101, FRV-355, measured in FRV-342): the AddOn counts a gone
  auction as sold only when the scan interval is shorter than its time left (`scan/Diff.lua`), so the record after a
  night without scans (an interval over 8 hours) shows about no sale, though players bought that night. A listing's
  clock runs only inside the record intervals of 8 hours or less: such a night gives it no time and no buyers, its
  8 hours go on after it, and a relisting comes at the first covered moment after the listing before ended (the
  simulator's own listing the same). A row with fewer than 24 covered hours of records after its listing is left out
  of both strict counts, whatever it sold, and the strict column names how many ("232 rows, 4 left out"). "by the
  clock (lower bound)" is the strict count of the same rows as it ran until 1.100, three 8h listings by the clock:
  no buyer at all in the hours without records, so it stays under the covered count where nights fall in a listing,
  kept to compare earlier analyses with. "no records" is the share of the 24 hours after the listings that lay in
  record intervals over 8 hours (on 20.8 days to 2026-12-05 28% of them: the nights without scans). Until 1.100 a
  flip listed in the evening "lost" by construction: Underpriced items +5% by the clock against +15% on covered
  hours, a Dip of items +6% against +16%
- the Dip on the hourly records too (their ladders estimated from the record stats: more rows, rows a day, no depth;
  one dip of an item at a time)
- the full ladders' Dips by the hours of buyers under their target (up to 8 hours, 8 to 24, and 24 to 48, what
  `DEPTH_MAX` refuses, measured with the gate at 48): back at 95% of usual within 8h / 24h / 48h, the median hours,
  the gold and both strict counts, against the rule's wait cells `FLIP.WAIT`; since 1.215.3 (FRV-831) the first 8 hours in
  two halves, each with the median of the hours the rule says for its Dips, since 1.246 (FRV-852) also with the average of
  the chances it says for them (a commodity's cells go by a slide and a dear price too)
- each constant (margin, buyers a day, days of stock, swing, cap, dip line, the Buy-out's listings `BUYOUT`, the
  Dip's depth `DEPTH_MAX`, the share of the list price beyond one listing `HALF`, and since 1.92 a dear item's three:
  from which usual price it is dear `DEAR`, its dip line `DIP_DEAR` and the slide guard `SLIDE`, and a commodity's
  shallow Dip's three: its line `SHALLOW`, its units' price `SHALLOW_BUY` and its lot's gold `SHALLOW_COST`, and
  since 1.136 the slide guard it had until 1.135, `SHALLOW_SLIDE`, the tool's alone: off in the rule, FRV-376) with one
  line per value: the rows on the full ladders, their gold, both strict counts, the Dip on the hourly records where it reads the
  constant, and the value that earns the most on the data at hand, so a change of the market shows
- the Dip's guards (1.92, FRV-310, FRV-311, FRV-319), on the full ladders and on the hourly records: the Dip of
  items by the rule, without the slide guard, without a dear item's dip line and without both (the rule until 1.91),
  and the Dip of commodities by the rule, without the **shallow Dip** (the rule until 1.91), with a shallow Dip not
  after a slide, with its lot up to 5g and with both (the shallow Dip from 1.92 to 1.135, FRV-376), with a shallow
  Dip's lot of any gold and with a shallow Dip bought only with the margin (up to 75% of usual); under a line with shallow
  Dips, those rows alone, and those of them with an Expected profit (the rows the Flip tab lists with its default
  minimum profit, and Picks takes). Each line is the rule run with those constants, so a refused row leaves its item
  free for the next one, and has the rows with the strict count, their gold in, the strict gold, its gain in the
  first and the second half of the days (split at the median time of the rule's rows) and a bootstrap over the items
  (4,000 draws, seed 7, an item drawn with all its rows): the share of the draws with a gain and the 5% and 95%
  points of the gain. A guard is worth keeping when it gains in both halves and in nearly every draw (`--no-sweeps`
  leaves the constants and the guards, the slow part, out). The two tables of rows above them have a line of the
  shallow Dips too: its numbers are the backtest line of a shallow Dip's tooltip (`FLIP.BACKTEST.shallow`), and one of
  the commodities' other Dips ("not shallow", 1.97, FRV-340), the line of an ordinary commodity Dip's tooltip
  (`FLIP.BACKTEST.dip.commodity`); the "Dip commodities" line counts both
- the plan log: the flip picks of the plans (their strategy is logged from 1.73) against what you bought of the item
  within 12h (`buys`), listed, and what those listings sold within 8h
- the newest full ladder's rows (the rule on it, no item busy from the ladders before)

A listing's 8h deposit is the AddOn's: a commodity listing made before 2026-11-18 06:11 CET paid at least 1s, one since
at least 1c (FRV-242; the backtest takes the cut by the listing's time since 1.85.7, FRV-272).
`--older` adds the deep records, rollups and last full ladder of older copies (the AddOn keeps 72 hours of records);
random suffix items are left out by the mark `items[key].v` where the data was repaired (FRV-138) and by the feed's
list (`--feed`, default the `ForeverFreeMarket_DataFeed` AddOn's `Feed.lua` next to the AddOn).

`--feed-dump` (1.179.3, FRV-247) adds the feed server's snapshot records, up to 90 days of one every hour, from a dump
of its database (a step on the host: the command is in
[the feed's README](../../services/forever-market-feed/README.md#a-dump-for-the-analysis)), so the Dip on the hourly
records and the constants' sweeps run on all of those days:
- A record of the saved variables (the file's and the `--older` copies') always stays. A record of the dump joins them
  when its interval overlaps none of theirs of 8 hours or less, so no buyer counts twice: the days before an item's
  first saved record, and the nights without scans between them. The report names the days that came from the dump,
  from the saved variables and from both, with the records of each
- The dump has no full ladders (the server keeps only the newest snapshot's auctions), so the tables on the full
  ladders still need the file's last scan and the `--older` copies
- The feed sees no seller: the fields for your own auctions (8, 20 and 21) are empty, so your auctions count as
  others'. The report says how many of the saved records with auctions of yours read another robust price that way. The
  buyers can read higher or lower:
  - Higher: an auction you took down and listed again in another quantity, or at a price over 30% away, can count as
    bought in the dump, while an in-game scan knows it as yours and counts a repost
  - Lower: an auction of yours that was bought while, in the same hour, another seller listed the same quantity at 70 to
    130% of its price counts as a repost in the dump (two unknown sellers), while an in-game scan counts the buyer
  - By how much, and which of the two weighs more, is not measured: where both have a snapshot, the saved
    record is the AddOn's import of the same feed record
- It needs about 5 GB of memory for 30 days

Sales rates (sold/day) appear once there are 2 hours of deep scans or searches at most 8 hours apart;
`price --rate <sold/day>` simulates with your own estimate before that.

The saved variables are found automatically (Windows layout `_forever_/WTF`, or a WTF folder mounted at
`~/mnt/WTF`); `--sv` overrides. Until 1.31 it could also write price notes into the AddOn's `data/` folder.

`tools/check_saved.lua` (1.225.10, FRV-930; `lua5.1`, from the repository's root) checks saved data against what must
always hold of it, whatever you did in the game: the logs in time order and no line twice, every sale mail with its post,
the AH's cut and the deposits, the stock, the auctions, the sniper's purchases and budget, the plan's totals, the prices,
the causes of the passes, loading and the login's clean-up. **Run it on a copy**: copy
`WTF/Account/<account>/SavedVariables/ForeverFreeMarket.lua` out of the game's folder first. It opens only the file it is
given, for reading, never looks for the game's folder itself and writes nothing:

```
lua5.1 addons/ForeverFreeMarket/tools/check_saved.lua <copy of ForeverFreeMarket.lua> [--examples 10]
TZ=Europe/Prague lua5.1 addons/ForeverFreeMarket/tools/check_saved.lua <copy>   # on a computer in another time zone than yours
```

It prints one line per invariant with how much it checked and how many problems it found, then the first examples (3, or
`--examples`):

- `ok`: no problem
- `KNOWN`: only problems with the trace of an open bug, named with its ticket (`Check.KNOWN` in the script; the bug's fix
  takes it out of there), or with the trace that a fixed bug left in the data from before its fix (FRV-924: the average
  prices of days before 2026-12-27)
- `PROBLEM`: at least one that is not known
- Any other line below an invariant is a note: what the saved data cannot tell and is therefore not judged, for
  example the cut and the deposits of a neutral Auction House (not verified in game yet), a plan with a pick unfrozen
  since, or passes of an Auto-refresh trigger that is not ticked any more
- `REPORT`: how many changes of your gold the logs explain. Repairs, quests and trades are not logged, so it is never a
  problem

Its exit code is 0 without a problem that is not known, 1 with one, 2 when the file cannot be read. The data runs through
this version of the AddOn, in memory: what a repair of it mends (the stock's out book) is checked as mended. Prices take
most of its time, about a minute for 8,000 items.

`tools/build_skillup.py` (1.80, FRV-291; Python 3.8+, standard library only) makes `trade/SkillUpData.lua`, where
each recipe of the eight professions (Mining's since 1.150, FRV-537) turns yellow and gray, from the client's
`SkillLineAbility` table on wago.tools
(product `wowf`), and since 1.99.6 (FRV-359) the skill each pattern asks for, from its `Item` and `ItemSparse`
tables; run it again after a client patch and bump the version:

```
python3 tools/build_skillup.py                        # the newest Forever build
python3 tools/build_skillup.py --build 1.60.1.71309   # one build
python3 tools/build_skillup.py --csv SkillLineAbility.csv --item Item.csv --item-sparse ItemSparse.csv --build 1.60.1.71309
```

`tools/build_patterns.py` (1.130, FRV-458; Python 3.8+, standard library only) makes `trade/PatternData.lua`: the
recipe each pattern of the eight professions teaches (Mining's two Blueprints since 1.150; `Item` class 9, `ItemXItemEffect` and `ItemEffect` with
trigger 6, `SkillLineAbility`), what that recipe makes and needs (`SpellEffect`, `SpellReagents`), the reputation the
pattern asks for and, since 1.161 (FRV-536), the specialization's spell it asks for (`ItemSparse`), from the client's tables on wago.tools (product `wowf`; build 1.60.1.71346:
1,835 patterns, 1,770 recipes, 168 reputations, 118 specializations), so patterns are matched to recipes by item ID in every client
language; run it again after a client patch and bump the version:

```
python3 tools/build_patterns.py                        # the newest Forever build
python3 tools/build_patterns.py --build 1.60.1.71346   # one build
python3 tools/build_patterns.py --dir <folder> --build 1.60.1.71346   # the seven tables' CSVs already downloaded
```

`tools/build_requirements.py` (1.144, FRV-522, FRV-523, FRV-532, FRV-545; Python 3.8+, standard library only) makes
`trade/RequirementData.lua`: a recipe's station, the camp feature with the name of its spell focus or the one of an
alias (`ALIASES`, with its evidence: focus 663 "Alchemy Lab" is the Alchemy Laboratory), the spell focuses the world
provides, which win over a camp feature of the same name (`FREE_FOCUSES`: the Anvil, the Forge and the Cooking Fire;
`PLACE_FOCUSES` with their place: the Black Anvil and Black Forge of Blackrock Depths, the Icebellow Anvil of
Naxxramas, and without one the Moonwell, the Crusader's Loom and the Crusader's Tanning Rack; each with its evidence),
every tool's items (crafted when every item is bound on pickup and made
by a recipe: the Philosopher's Stone), the vendor buy prices of the tools' items that are not bound, and the camp
features with their shared cooldown, from the client's tables on wago.tools (product `wowf`; `SkillLineAbility`,
`SpellCastingRequirements`, `SpellFocusObject`, `SpellTotems`, `TotemCategory`, `ItemSparse`, `SpellEffect`,
`ItemEffect`, `ItemXItemEffect`, `SpellName`; build 1.60.1.71346: 379 recipes with a station, 704 recipes of a world
focus, 699 recipes with tools, 36 camp features). Since 1.150 (FRV-537) it reads Mining too, its recipes only (the
spells that make an item, not its gathering spells). It stops when an alias no longer points to a camp feature, when a focus is on two of
the lists, when no item is a recipe's tool or when the camp cooldown is no longer 1 hour, since the texts say so; run
it again after a client patch and bump the version:

```
python3 tools/build_requirements.py                        # the newest Forever build
python3 tools/build_requirements.py --build 1.60.1.71346   # one build
python3 tools/build_requirements.py --dir <folder> --build 1.60.1.71346   # the ten tables' CSVs already downloaded
```

`tools/build_mining.py` (1.150, FRV-537; Python 3.8+, standard library only) makes `trade/MiningData.lua`: Mining's
recipes by spell (skill line 186 in `SkillLineAbility`, the spells that make an item from materials: `SpellEffect`,
`SpellReagents`), each with its English name (`SpellName`), cast time (`SpellMisc`, `SpellCastTimes`), spell focus by
name (`SpellCastingRequirements`, `SpellFocusObject`) and whether it makes a camp feature (`ItemEffect`,
`ItemXItemEffect`), from the client's tables on wago.tools (product `wowf`; build 1.60.1.71346: 18 recipes, 15 of them
with a focus, 3 camp features). Since 1.161 (FRV-538) also `FM.VEINS`, the Mining skill each ore vein asks for by its
object ID: the objects and their locks are the hand list `VEINS` (no client table names a world object), the skill is
read from the lock (`Lock`). The skill at which a trainer teaches each smelt is not in those tables: `TRAINER_SKILL`
in the generator is written by hand with its source (the Mining trainer of ForeverArtisan's contacts, FRV-531); a
trainer the contacts saw wins in the game. It stops when that list names a spell that is no Mining recipe, when a focus
has no name, when a vein's lock is no Mining lock or when an object is listed twice; run it again after a client patch and bump the version:

```
python3 tools/build_mining.py                        # the newest Forever build
python3 tools/build_mining.py --build 1.60.1.71346   # one build
python3 tools/build_mining.py --dir <folder> --build 1.60.1.71346   # the eleven tables' CSVs already downloaded
```

`tools/build_itemsets.py` (1.100, FRV-289; Python 3.8+, standard library only) makes `trade/ItemSetData.lua`: how
many pieces each item set's bonuses need, from the client's `ItemSetSpell` table on wago.tools (product `wowf`; the
names from `ItemSet`, as comments), for the Upgrades tab's Set when a bonus line carries no count; run it again after
a client patch and bump the version:

```
python3 tools/build_itemsets.py                        # the newest Forever build
python3 tools/build_itemsets.py --build 1.60.1.71309   # one build
python3 tools/build_itemsets.py --spells ItemSetSpell.csv --sets ItemSet.csv --build 1.60.1.71309
```
