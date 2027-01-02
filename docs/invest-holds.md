# Invest: holds longer than 24h

> **Authority:** whether buying (or crafting) and holding for more than 24h earns on the maintainer's realm, what the saved data can and cannot say about it, how the players' level spread can be measured, and the design of ForeverFreeMarket's Invest tab with the gate a rule has to pass before the tab shows it (analysis FRV-285, 2026-12-03).
>
> **Maintenance:** update when a later measurement (FRV-321) or a decision (FRV-320) changes the verdict, and when an Invest ticket changes the design. Prices, buyers and shares are a snapshot of 2026-12-03 from the maintainer's saved data; say so when quoting them later.

The question behind it: Picks and the Flip tab cover what sells within a day (Underpriced, Buy-out, a Dip behind at most 24h of buyers). Is there gold in what takes longer: "buy Thick Leather up to X (no more), craft N, wait until it sells at Z, about 3 days", from the item's long-term price trend and the players' level spread?

---

## Answer

- **Not on the data that exists.** No hold of more than 24h for resale earned by the strict count on the 20 days of prices the saved data holds. A dip that pays is back within a day, and the Flip tab's Dip takes it already (+20% strict); a dip the Dip refuses, held until it is back, ends at -7%; a rising price bought and held 3 days at -14%; every liquid item bought once and sold after 7 or 10 days at -38% and -31%
- **Waiting longer does not help.** The same 1,426 liquid dip buys (entered up to 27.11., the Dip's rows among them) end at -4%, -1% and -3% with a wait of 2, 3 or 5 days. A price that is not back within 48h is mostly not back within five days, and such a row loses about 30% whatever the wait
- **Why:** prices on this realm snap back within hours or stay down for a week; between the paper profit and the strict count lie 15 to 30 points (the 5% cut, the deposit of every 8h listing that fails, undercutting, the units that do not sell at all); and the data is short: no 30 day trend exists yet and a weekday was seen two or three times
- **The level spread is measurable as a proxy and it moves fast:** goods of level 50 to 60 took 50% of the buyers' gold on 2026-11-19 and 60% two weeks later, with 91% more units bought. It cannot be traded yet: the supply grew faster than the demand (level 50 to 60 gear got 27% cheaper), and the bracket baskets lost. A census through the who list would count players; its API is not verified in game (FRV-318)
- **What the backtest keeps** is one rule for the Flip tab, not for Invest: a shallower Dip for commodities (FRV-319, in the flip rule since ForeverFreeMarket 1.92: `fm_analyze.py flips` confirmed it with the rule's own usual price). For more than 24h only two small things hold: materials for your own crafts are cheaper in a dip without a slide, and stock you already hold is worth waiting on only in a new dip, which Picks' "Stock, wait" does already
- **So the tab is designed below but not built yet:** FRV-320 decided on 2026-12-03 that it is not built now and not dropped; its tickets wait in To Do at Low priority. The tools that repeat this measurement exist since ForeverFreeMarket 1.99.4 (`fm_analyze.py holds` and `levels`, FRV-314, FRV-316); next comes the measurement again on 60+ days of market history (FRV-321); the demand older than 60 days is kept since ForeverFreeMarket 1.90 (FRV-317)

---

## Data and how far it can be trusted

| Source | Holds | Trust |
| ------ | ----- | ----- |
| Hourly deep records (`items[key].d`), every copy of the saved data merged | 2026-11-15 to 12-03, 7,695 items, 1.75 million records; the **whole market only from 2026-11-19** (15 days; before it 14 to 119 items a day). The game keeps 72h; the rest comes from the copies in the git-ignored `untracked/` | Good, and the only source the strict count can use: price, units listed, buyers (`FM.Buyers`), new units per interval |
| Daily rollups (`items[key].r`) | 2026-11-14 to 11-30 for 6,500 to 7,400 items; kept 60 days, 30 since ForeverFreeMarket 1.290 (FRV-882; older copies of the saved data hold the days before) | Price good (a rollup's average against the day's median robust price: median ratio 1.00, 0.97 to 1.035 for four days in five). With the records: a **daily price panel of 20 days, 5,794 items**. Keeps the day's sold units |
| Monthly rollups (`items[key].m`) | none yet (a day folded at 60 days, at 30 since 1.290); kept a year | Price and listed units; the demand only on a month line begun from ForeverFreeMarket 1.90 on (FRV-317: the sold units, their value and the measured days; dropped before), so the rollups of 2026-11-14 on, folded from 2027-01-02, keep it |
| Full ladders (`last.fp`) | 47, from 2026-11-22 | Exact depth, too few for holds: the backtest estimates the ladder as `fm_analyze.py flips` does |
| The maintainer's own logs (posts, sales, purchases, crafts, plans, `dipWaits`) | crafts: 292 lines from 2026-11-19, 53 materials | What he used and earned; small |
| Auctionator's database | 2026-11-13 to 12-03 (its setting keeps 21 days) | A daily minimum only; adds no earlier day |
| Feed server | Battle.net snapshots about hourly since 2026-11-17, kept 30 days (FRV-1081; 90 until January 2027) | Not read here: a dump needs a step on the host (FRV-247). No day before 11-17; older days than its 30 only from the saved data and its copies |
| Battle.net Game Data API | the auctions of now | No history |
| The client's item tables (wago.tools, product `wowf`, build 1.60.1.71037) | required level, item level and class of 4,353 of the 5,994 items seen | Random suffix gear has no row and stays out (1,613 items) |
| The who list | players online by level | Not verified in game (FRV-318) |

- **Liquid goods** in every table below: 10+ buyers a day (commodities 100+, the Flip's minimum until ForeverFreeMarket 1.264; `fm_analyze.py holds` keeps it) and a price of 20c+: 2,105 items, 913 of them commodities. The 100 biggest carry 44% of the buyers' gold
- **What the data cannot show:** a trend over 30 days, a weekday effect (two or three samples each), more than one slide and one recovery. The verdict is for these 20 days

---

## What predicts a price days ahead

A screen at day medians: the price in h days x 0.95 (the cut) against the price today, liquid goods. It overstates what a player gets (see the backtest) and is used only to rank signals.

- **A hold of anything loses the cut:** the median row is at -5% after 1, 2 and 3 days
- **The price against its usual price** (the median of the 7 days before) is the strongest signal, and it is done after two days:

| Price today against usual | under 60% | 60 to 75% | 75 to 85% | 85 to 95% | 95 to 105% | 105 to 120% | over 120% |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Median return after 2 days | +12% | +11% | +9% | +1% | -5% | -7% | -26% |

- **How soon a dip of 75 to 85% is back at 95% of usual:**

| Within | 1 day | 2 days | 3 days | 5 days | 7 days |
| --- | --- | --- | --- | --- | --- |
| Commodities | 34% | 52% | 61% | 70% | 74% |
| Items | 43% | 67% | 76% | 82% | 84% |

- **A slide is not a dip:** a dip after the price fell over 2% a day for a week returns +4% in two days, against +16% after a flat week and +21% after a rising one. A new dip (yesterday still at 85%+ of usual) +15%, one already under usual yesterday +4%
- **Trend:** a price that rose over 5% a day returns +7% after the cut a week later at the median (the price about 13% higher), one that fell over 5% a day -6% (the price about 1% lower). Momentum exists on paper; it does not survive the costs (backtest)
- **Stock:** under a day of buyers listed: +10% after a week (weighted by gold); over 7 days listed: -19%
- **Volatility:** a price that moves under 5% from day to day returns -5% at every horizon (12 to 21% of the rows gain); one that moves over 20% a day -7% to -1% (35 to 49% gain)
- **Weekday** (two samples each): prices are highest on Tuesday and Wednesday (30 to 33% of the rows 5%+ over the median of the 7 days around, against 21 to 24% on Sunday and Monday), about 4 points between the best and the worst day: less than the cut
- **Time of day** is the larger cycle, and it is under 24h: between the cheapest and the dearest 4h block of a day lie 25% of the day's price at the median (over 10% on three of four item days). The evening is cheap (20:00 to 24:00: a quarter of the records 8 to 14% under the day's median, when most new units are listed), the night and the late morning dear (from 04:00 to 08:00 buyers take 0.35 to 0.7 of the gold newly listed, against 0.1 to 0.25 by day). That is the Dip's and Picks' ground, not Invest's
- **Materials do not lead products:** a recipe's material cost against its 7 days says nothing about the product's price days later (median move 0)

---

## The players' level spread

Nothing saved counts players. The proxy the data holds: what buyers spend on goods of each level bracket (an item's required level, else its item level).

| Day | Buyers' gold, goods with a level | 1-19 | 20-29 | 30-39 | 40-49 | 50-60 |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-11-19 | 239,836g | 13% | 9% | 10% | 19% | 50% |
| 2026-11-23 | 237,237g | 11% | 9% | 9% | 19% | 53% |
| 2026-11-27 | 357,210g | 9% | 7% | 8% | 17% | 59% |
| 2026-12-01 | 548,667g | 8% | 6% | 6% | 17% | 63% |
| 2026-12-03 | 449,875g | 9% | 7% | 6% | 18% | 60% |

| Bracket | Items | Buyers' gold, last third of the days against the first | Units | Price index |
| --- | --- | --- | --- | --- |
| 1-19 | 2,024 | +51% | +10% | 0% |
| 20-29 | 550 | +47% | +5% | +2% |
| 30-39 | 501 | +38% | +2% | 0% |
| 40-49 | 510 | +78% | +48% | 0% |
| 50-60 | 716 | +117% | +91% | -9% |

- **The realm is moving up fast:** twice the level 50 to 60 goods are bought as two weeks before, while the lower brackets stand still in units. In gear a player wears the bracket went from 56% to about 75% of the gold
- **More demand did not mean higher prices:** level 50 to 60 gear got 27% cheaper in the same days (index 1.28 to 0.94), because more players at 60 also farm and craft more of it. Consumables of 50 to 60 were 18 to 37% dearer on the last three days; the index of trade goods of 20 to 29 went from 0.94 to 1.14
- **A bet on a bracket lost:** every liquid item bought once on 2026-11-20 (one listing's units) and sold by the strict count:

| Kind | Bracket | After 7 days: price / strict | After 10 days: price / strict |
| --- | --- | --- | --- |
| Trade goods | 1-19 (89 items) | +7% / -8% | +12% / 0% |
| Trade goods | 20-29 (61) | +5% / -6% | +15% / **+5%** |
| Trade goods | 50-60 (70) | -10% / -21% | -4% / -13% |
| Consumables | 50-60 (22) | -4% / -15% | +2% / -3% |
| Gear | 50-60 (18) | 0% / -61% | -13% / -27% |
| Every liquid item | (2,053) | 0% / -38% | +1% / -31% |

- **A census** would separate players from goods: `C_FriendList.SendWho("55-60")` and `C_FriendList.GetNumWhoResults()`, whose second return is the total behind the 50 rows the server sends ([API notes](forever-api-notes.md#who-list)). It runs only from a press, six presses for one reading, and what the total holds in game is not known (FRV-318)

---

## The backtest

The house standard of the flip backtests: a buy at the listed prices, a sale through the sale simulator of `fm_analyze.py` (`FlipSeries.simulate`), and at the end the **strict count**: three 8h listings 1c under the robust price then (never above the one before), a unit not sold loses its deposit, what is left counts at half its last price. A hold's usual price is the median of the 7 days before; its units are one 8h listing's (the Flip's batch). Entries 2026-11-20 to 11-29; "range" is the 90% range of gold / cost over 2,000 bootstrap draws of the items.

The numbers below ran the listings by the clock. FRV-342 found that this count gives a listing no buyer in the hours after which the next scan came over 8 hours later (a night without scans: the AddOn counts a gone auction as sold only within its time left, so such a record shows about no sale), and those were about a fifth of the hours; the strict count of the flips understated Underpriced items and the Dip of items by about 10 points. Since ForeverFreeMarket 1.101 (FRV-355) `fm_analyze.py holds` counts on the hours the records cover (a listing's clock runs only inside the record intervals of 8 hours or less, and a hold whose sale has fewer than 24 such hours of records after it is left out and counted), so a rerun gives other numbers. The verdict is not measured again here: the holds that lost lost by 7 to 38%, and FRV-321 measures them again on covered hours.

| Strategy (wait up to 3 days) | Rows | Gold put in | On paper | Strict | Range |
| --- | --- | --- | --- | --- | --- |
| A dip the Flip's Dip takes at the same record | 148 | 341.0g | +42% | **+20%** | +6% to +34% |
| A dip of a liquid good the Dip refuses, listed when the price is back | 2,547 | 6,982.3g | +24% | **-7%** | -11% to -4% |
| - commodities | 1,149 | 2,174.6g | +22% | +3% | 0% to +6% |
| - items | 1,398 | 4,807.7g | +24% | -12% | -16% to -8% |
| The same dip of a thin good (a fifth of the Flip's buyers and up) | 3,394 | 25,026.1g | +33% | **-27%** | -30% to -23% |
| A rising price (2%+ a day), at most 2 days of stock, held 3 days | 1,977 | 7,428.1g | +8% | **-14%** | -17% to -12% |

- **What decides a refused dip is when the price comes back:** within 24h +1% (1,728 rows), 24 to 48h -11% (471), later within the wait -18% (131), not within it -34% (217). Of the Dip's own rows 91% are back within 24h, of the refused ones 68%
- **Patience:** the same 1,426 liquid buys (entered up to 27.11. and measured under all three waits, the Dip's 90 rows among them) with a wait of 2 / 3 / 5 days: -4% / -1% / -3%; the rows the Dip refuses alone -6% / -3% / -5%; the Dip's rows +29% / +27% / +30%; rows not back within 48h -32% / -29% / -34%. The table's -7% is every refused liquid row entered up to 29.11., a wider set
- **Size:** three listings' units in place of one are worse everywhere (the refused liquid rows -17% / -17% / -13% with a wait of 2 / 3 / 5 days, against -9% / -7% / -7% with one)
- **Other splits of the refused rows:** after a slide -13%, flat -7%, rising before +5%; under usual since yesterday -19%; more than 24h of buyers ahead -18% to -28%; without a slide a cost up to 5g +8%, over 5g -8%
- **Craft and hold:** the margin of a craft sold today is +11 to +14% of its materials; sold after 2 / 3 / 5 / 7 days it is +7% / +6% / +2% / -3% (425 recipes with every price), and the hold beats the sale of today in 44 to 49% of the rows. With materials bought at 90% of usual or less: +12% today, +2% after 3 days, -11% after 7

### What the backtest keeps

- **One group earned, and it is a Dip:** commodity dips the Dip refuses, no slide before (the robust price at or under 87% of usual, every unit bought at or under 82%, at any depth): 644 rows, 988.8g put in, **+90.8g (+9%)**, +5% to +14%, both halves above zero (+11%, +8%). 78% of them were back within 24h and carry +106.2g; the rows held longer lost 15.4g, and with a wait of 5 days the group ends at +3%. The same rows of items: -6%
- **What a shallower dip line would add** is the 75 to 87% band of that group: 400 rows, 815.1g put in, +54.0g (+7%, +3% to +12%; a wait of 2 days +5%, of 5 days +1%); with lots up to 5g 374 rows, 367.6g put in, **+43.4g (+12%)**, +9% to +14% (2 days +13%, 5 days +12%). The other 244 rows are under 75% of usual and refused for another gate (a wall, a swinging price, a flood, stock): 173.7g put in, +36.8g (+21%). The band went to the Flip rule as a shallower Dip for commodities (FRV-319, ForeverFreeMarket 1.92), measured again there with the rule's own usual price: with lots up to 5g it earned 11% by the strict count on the full ladders and on the hourly records, in both halves of the days
- **Stock you already hold** (no buy, so no spread: the strict sale in h days against the strict sale now, commodities): in a new dip without a slide waiting 1 / 2 / 3 days brings +8% / +14% / +13% (2 days: +9% to +21%); in a dip older than a day -1% (-12% to +12%); after a slide -2% to +5%, inside its noise. Items show no gain from waiting at all. A new dip is what Picks' "Stock, wait" holds already; nothing longer is supported
- **Materials for your own crafts** (no sale, so no cut and no deposit): a material of the craft log bought at 75 to 85% of usual was cheaper than the mean of the next 3 to 7 days in 84 to 86% of the cases (median 11%); at 85 to 92% without a slide in 71 to 76% (median 4 to 6%); at 85 to 92% after a slide it was dearer (saves in 29 to 33%). In gold on the use of the last 14 days it is small: 25 buys, 86.1g put in, 3.0g saved
- **Seen, on samples too small to act on:** rows the Dip refuses for a flood (75 rows, +28%) or a swinging price (177 rows, +9%); noted on FRV-319

---

## The tab

Designed so that it can be built once a rule passes the gate (FRV-322, FRV-323); FRV-320 decided on 2026-12-03 that nothing of it is built before.

- **Rows:** one plan that runs longer than 24h
  - **Hold:** buy up to N at X or less, hold, list at Z once the price is back, sell what is left on day D
  - **Craft and hold:** the materials at X or less, craft N, hold the product
  - **Stock up:** a material of your own crafts in a dip without a slide, up to N days of your use; no sale
  - A **level mix** line above the table (the brackets' shares today and 14 days ago, the census when it exists): to read, not to act on
- **Columns:** Item, Plan, Buy up to (per unit), Units (at most), Gold in, Sell at, Days (the median wait and the share back within it: "3d, 61%"), Profit (after the cut and the deposits expected), Worst case (the worst tenth of the rule's backtest rows in gold: three failed 8h listings' deposits and the rest at half), Confidence (the share of the rule's backtest rows with a gain), Status (bought, day 2 of 3, listed, sold)
- **The steps line:** "Buy up to 40 at 5s 40c or less (no more) · hold · list them at 6s 60c for 8h once the price is back (about 2 days) · from Mon 7.12. sell what is left". The buy is one 8h listing's units, and "no more" is part of the plan: more units than one listing's lost everywhere
- **The tooltip (why):** the price against usual and the trend per day; the units listed in days of buyers; how often such a dip was back within 1 / 2 / 3 / 5 days (the item's own history with 5+ such dips, else the table above); the level bracket's trend; the costs (the 5% cut, each listing's deposit); why the Flip tab refuses it
- **Limits of a row** until a later measurement changes them: liquid goods, one 8h listing's units, at most 5g, never after a slide, a wait of 3 days
- **Not a Dip:** a row the Flip's rule accepts never shows here. The Dip buys a price that is back within a day and waits 48h at most (`R.dipWaits`); an Invest row starts where that ends, with a wait counted in days
- **Budget:** a setting of its own ("Invest budget"), not a share of Picks' budget: Picks discounts tied-up gold by 8 / (8 + hours), which ranks a hold of days last, and its budget turns over within a day. Gold in running holds counts against the Invest budget
- **Following a hold** (FRV-323): `R.holds`, like `R.dipWaits`: started by a purchase of the row's item at or under its limit (the purchase log), moved to the product by the craft log for a Craft and hold, emptied by the sales log; while it runs Picks leaves its units alone; on its last day the units return to Picks as stock. Each ended hold keeps a result line, so the rule is checked against what happened

---

## Measuring again

- **The gate** for every row kind: strict gold above zero in both halves of the days and in 95% of the bootstrap draws, on liquid rows the Flip's Dip refuses and whose price was not back within 24h, on 45+ days of hourly records of the whole market
- **When:** 60 days of market history exist from 2027-01-18 (the daily rollups of the whole market; the file itself keeps 30 days of them since 1.290, FRV-882, so those before come from its older copies, `--older`), the hourly records of those days come from the saved data and its older copies; the feed server keeps only the last 30 days (FRV-1081; `flips --feed-dump` reads its dump since FRV-247, `holds` does not yet). FRV-321 is that measurement
- **How long a hold:** an investment is meant for about a week (the maintainer's words, FRV-320). The dip backtest measured waits of 2, 3 and 5 days; FRV-321 and the `holds` command (FRV-314) add a wait of 7. The 60 days are the market history the measurement needs, not a hold
- **How:** `fm_analyze.py holds` (FRV-314) prints the tables of [the backtest](#the-backtest) and one gate line per hold (PASSES, NOT YET when only the days are missing, or FAILS); `fm_analyze.py levels --items <ItemSparse.csv> <Item.csv>` (FRV-316) prints [the level spread](#the-players-level-spread) by day. Both read the saved data and every older copy given with `--older` ([ForeverFreeMarket's REFERENCE.md, Analysis outside the game](../addons/ForeverFreeMarket/REFERENCE.md#analysis-outside-the-game))
- **Traps met here:** a screen at day medians overstates a hold by 15 to 30 points against the strict count; a hold's result depends on its size (one listing's units, not a day's); split every result by when the price came back, or a Dip is mistaken for a hold

---

## Tickets

| Ticket | What | Order |
| ------ | ---- | ----- |
| FRV-320 | Decision: wait for the measurement on 60+ days of market history (recommended), a first tab without buy rows, or no Invest tab | Decided 2026-12-03: the tab is not built now and not dropped; FRV-321, FRV-322, FRV-323 and the tools FRV-314 and FRV-316 wait in To Do at Low priority |
| FRV-314 | `fm_analyze.py holds`: this backtest as a command, with the gate's pass / fail line | Done (ForeverFreeMarket 1.99.4) |
| FRV-316 | `fm_analyze.py levels`: the level mix by day | Done (ForeverFreeMarket 1.99.4) |
| FRV-317 | The monthly rollup keeps the month's sold units and their value | Done (ForeverFreeMarket 1.90) |
| FRV-318 | Decision: a level census through the who list (verify the API in game, then build) | His decision |
| FRV-319 | Flip rule: a shallow Dip for commodities (75 to 87% of usual, no slide, up to 5g) | Done in 1.92: measured with `flips`, passed, built |
| FRV-321 | Analysis: holds of 2 to 7 days measured again on 60+ days of market history; which row kinds pass | After FRV-314, FRV-316, FRV-247; not before 2027-01-18 |
| FRV-322 | The Invest tab: rows, columns, the rule, its budget, the level mix line | After FRV-320, FRV-321 |
| FRV-323 | A hold followed from the buy to the sale (`R.holds`) | After FRV-322 |

The hold backtest and the level brackets are commands since ForeverFreeMarket 1.99.4 (`holds`, `levels`). The scripts behind the numbers of this page (the daily panel, the screens, the hold backtest and its tables, the level brackets, the craft and materials tests, and `h5_checks.py`: the matched buys, the share back within 24h, the biggest items' share, the earning group split at the Dip's line) and the copies of the saved data are kept outside the repository, in the maintainer's git-ignored `untracked/frv-285/` (run order in its `README.txt`; the figures corrected after the review of pull request 126 are in its `out_h5.txt`). The findings are also on the Confluence page "Invest: holds longer than 24h", next to the Picks formula and the flip rule.
