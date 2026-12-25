# Farm: gold per hour

> **Authority:** what ForeverFreeMarket's Farm tab measures and what it misses, what a level 55 to 60 character earns per hour from each source on the maintainer's realm, and the design the Farm tickets build (analysis FRV-294, 2026-12-02).
>
> **Maintenance:** update when a Farm ticket changes the model. Prices, buyers and drop counts are a snapshot of 2026-12-02 from the maintainer's saved data; say so when quoting them later.

The question behind it: the tab's best row for a level 55 hunter with skinning 300 was 14g 36s per hour (ForeverFreeMarket 1.79.6). Can farming at 60 reach about 100g per hour, and how complete is the tab?

---

## Answer

- **Not as a steady rate from anything the data shows.** Killing mobs of your level pays 9 to 14g per hour, the best mob circuits 25 to 45g, and one farm reaches 90 to 100g on paper for about two hours a day before its market is full
- **The tab showed 14g because it had lost almost every mob**, not because 14g is the best there is: one defect (below) left only the beasts of the skinning log; a second would show false skins once the first is fixed. Replayed with both fixed, 327 mobs qualify at level 55 (289 once dungeon mobs and NPCs without a spawn point are left out, as FRV-296 does; the tab lists the best 60), the best at 91g per hour
- **Raw goods are cheap on this realm**, which is why farms known from Classic pay a fraction: Rugged Leather 17s, Thorium Ore 15s, Runecloth 5s, Dreamfoil 35s, Devilsaur Leather 81s, Black Lotus 11g. The dear goods are made with cooldowns (Arcanite Bar 34g, Mooncloth 60g, Cured Rugged Hide 23g)
- **What comes closest to 100g per hour:** Librams of Voracity at 90 to 100g for about two hours a day, until the market has its six, then a mob circuit at 25 to 45g; quest turn-ins at 60 would add 30 to 40g per hour, once per quest, if Forever pays for them (not verified); beyond that luck (Formula: Enchant Weapon - Crusader 336g, an epic)

---

## Data and how far it can be trusted

| Source | Holds | Trust |
| ------ | ----- | ----- |
| Farm log (`ForeverMarketDB`, `R.farm`) | 503 mobs, 2,592 looted corpses, 4,557 kills by the experience message, 37.2 hours of farming time: 70 looted corpses per hour. Levelling from 35 to 55 with group dungeons, not farming for gold | Kills, coins and first loots: good. Skins: 54% false (FRV-295) |
| ForeverArtisan's skinning log | 1,926 skins with time, mob, level, place and items | Good: a skin is told by the Skinning cast |
| QuestieDB (Forever build) | 15,571 NPCs with level, rank, spawn points per zone and the factions they are friendly to; 7,492 objects (herb and ore nodes, chests) with spawn points; quests with their experience | Good for where and what level. No creature type, no drop rates |
| Questie's drop table (Wowhead's Classic data) | Rates for 2,032 items that quests use, on every mob that drops them: cloth, librams, essences, the Blasted Lands' buff items | Checked against his kills: 115 mob and item pairs, 499 units expected, 416 looted (0.83). Items that always drop match (Vulture Gizzard 34% by Wowhead, 4 of his 12; Basilisk Brain 38%, 11 of 22; Scorpok Pincer 37%, 6 of 14). Items that drop only on their quest gave 0; the tab values such drops for everyone until 20 own kills of the mob say otherwise. Named mobs with few kills on Wowhead are noisy ("Runecloth 100%"), and the table holds Season of Discovery mobs that are not in Forever's world |
| Deep scans (`R.items`, `R.last`) | Price, listed units and buyers per day of 7,674 items since 2026-11-15 | Good; prices move |
| The client's tables (wago.tools, build 1.60.1.71037) | `Creature` has 189 rows (pets), `ItemSparse` 19,400 without most world drops | No use for mobs or loot: the server keeps levels, kinds and loot |

Not on disk: drop rates of items no quest uses (Crusader formula, epics, recipes), what a Devilsaur's skin gives, the yield of a herb or ore node, anything from a level 60 character.

---

## What the tab showed: two defects

The pass is [`trade/Farm.lua`](../addons/ForeverFreeMarket/trade/Farm.lua), the log [`scan/FarmLog.lua`](../addons/ForeverFreeMarket/scan/FarmLog.lua).

1. **Every mob Questie knows is dropped (FRV-296).** The pass skips a mob when Questie's `npc.friendly` is set, and Questie sets it to true for a mob that is hostile to both factions (`friendlyToFaction` is `nil` there, and `QuestieDB.IsFriendlyToPlayer(nil)` returns true). That is 7,913 of the 15,571 NPCs, every ordinary mob. Replayed on his data, the check as written leaves 5 rows (NPCs friendly to the Horde only); the screenshot's 35 rows are the fallback built by name from ForeverArtisan's skinning log, all beasts
2. **A corpse opened again counts as a skin (FRV-295).** The farm log books every later loot window of a known corpse as a skin with its leftover items: 1,039 of its 1,933 skins are on mobs he never skinned, 1,163 of 1,994 units of "skin loot" are not leather, hides or scales. Once defect 1 is fixed, 79 mobs would show a false skin value (a bird at 1g 10s per kill), so this one goes first

---

## What a kill gives (measured)

Per looted corpse at level 48 and above (872 corpses):

| Part | Per corpse | Note |
| ---- | ---------- | ---- |
| Coins | 2s 69c | Humanoids 3 to 5s, beasts none |
| Grey items | 3s 18c | Vendor price |
| White items | 4s 50c | Cloth, potions, tradeable quest goods at the AH |
| Green gear | 2s 78c | 37 pieces, 4.2% of corpses, 65s each at the cheapest AH price |
| Blue gear and recipes | 27c | 7 pieces |
| **Sum** | **13s 42c** | 9g at 70 kills per hour, 13g at 100 |

- **A skin gives one item.** 1.14 items per skin over all 1,926, and 1.0 to 1.2 on level 48+ beasts: Thick Leather (7s) or Rugged Leather (17s), 6 to 16s a skin. That is the whole of the screenshot's rows
- **Pace.** 70 looted corpses per hour over the farm log. Skinning sessions of 15 minutes and more (19 of them, 8 hours): 87 skins per hour, 66 on level 44+ beasts, between 39 and 159 from spread out birds to a yeti cave. The tab's default of 60 and his own 70 are fair; 100 is a dense spot

---

## Gold per hour by source

At 70 kills per hour unless said, prices after the 5% cut. "Sure" says how much is measured.

| Source | Gold per hour | From | Sure |
| ------ | ------------- | ---- | ---- |
| Mobs of your level, no special drop | 9 to 14 | 13s 42c a corpse, measured | High |
| Skinning ordinary beasts | 6 to 14 | One leather a skin, measured; the screenshot | High |
| Blasted Lands' buff items, level 46 to 53: Black Slayer (Vulture Gizzard 2g 08s, 34%), Redstone Basilisk and Crystalhide (Basilisk Brain 83s, 38%), Scorpok Stinger (Pincer 60s, 37%), Helboar (Lung 48s, 39%) | 22 to 49, vultures the top; 25 to 45 over a real circuit | Wowhead's rates, confirmed by his 50 kills there; 650 to 840 buyers a day each | Medium to high |
| Water elementals: Toxic Horror in Felwood (Essence of Water 6g 50s at 5.6%, 12 spawn points), the Plaguelands' plague elementals (2.3 to 3.1%) | 13 to 27 | Wowhead's rates, none of his kills; 1,192 buyers a day | Medium |
| Mount Hyjal's beasts: Fel Leather 14s, Fel Hide 3g 85s | 25 to 30 at 90 skins | One item a skin as elsewhere; a hide in 4.5% of skins is read off the AH's flow (810 hides to 18,146 leathers a day). He has skinned none | Low |
| Librams: Scarlet Medic (Libram of Voracity 32g 67s at 3.8%, 10 spawn points) and Jabbering Ghoul (2%) in the Western Plaguelands | 46 to 91 on paper | Wowhead's rate, none of his kills. 23 buyers a day and 54 listed: about six a day sell at that price, 180g a day | Low to medium |
| Open-world elites: Frostmaul Giant and Preserver (Frostmaul E'ko 3g at 40%, 27 spawn points) | 29 to 35 at 25 to 30 kills | Wowhead's rate; the kill time of an elite is a guess. E'ko needs the Cache of Mau'ari from its quest (vanilla's rule; his 50 Winterspring corpses gave none where 3.3 were due) | Low |
| Devilsaurs (6 spawn points in Un'Goro, Devilsaur Leather 81s, 3,312 buyers a day) | About 20 alone in the crater at 25 to 30 kills, twice that if a skin gives two | No kill and no skin of his; one leather a skin assumed; respawn unknown | Low |
| Herbs and ore | 20 to 50 | A guess from vanilla habits: no character gathers, so no yield and no pace. The extras decide: Black Lotus 11g 29s, Death Lotus 7g 88s, Arcane Crystal 10g 19s, Fel Crystal 11g 99s | Lowest |
| Fishing | Under 10 | Fish sell for 2 to 17s; 18 casts in his log | Low |
| Dungeon mobs: Scholomance (Dark Rune 2g 14s at 34 to 39%), Stratholme (Righteous Orb 7g 10s at 8 to 9%) | 60 to 80s a kill; per hour unknown | Wowhead's rates. What he can solo and how a group shares is not in any data | Low |
| Rare gear | 2 to 3 measured (greens and blues above), 3 to 5 more on paper for epics | No epic in 2,592 corpses; at vanilla's odds as recalled (about one in 6,000 kills) 0.4 were due. Epics sell for 140 to 750g | Low |
| Quest turn-ins at 60 | 30 to 40 at 10 to 14 quests, once per quest | 476 world quests of level 48 to 60 with 2.27 million experience: 1,363g at vanilla's 6c per point as recalled. Whether Forever pays it is not verified | Unverified |

Herbs and ore are no longer only a guess: since ForeverFreeMarket 1.146 Farm lists herb nodes (and since 1.161 ore veins) from the gather log, each with your own yield and pace once you gathered it 20 times in one zone. The table's line stays as the estimate of this analysis's date.

Rare elites pay per kill, not per hour: Teremus the Devourer (Flawless Draenethyst Sphere 24g 50s at 96%, 17 buyers a day), Princess Tempestria (about 5g in water goods).

---

## The market's depth

A row counts every unit at the cheapest price. That holds where many buy: Vulture Gizzard 836 a day, Essence of Water 1,192, Devilsaur Leather 3,312. It fails on thin goods: 70 kills per hour of Scarlet Medics bring 5 Librams of Voracity in two hours to a market of 23 buyers a day with 54 already listed.

The rule for the tab (FRV-297): what one session farms (2 hours) sells at the AH price for at most a quarter of the item's buyers per day (`FM.Buyers`), the rest at the vendor price. Scarlet Medic at 100 kills per hour then reads 100g, not 130g; no deep market changes.

---

## The tab

- **A row** is a farming area since ForeverFreeMarket 1.192 (FRV-700, FRV-701, analysis FRV-665): a circle of 150 yards with 8 or more spawns, the mobs worth killing in it, its pace slowed by the walk and by the elites beside it, areas of a zone with the same mobs one row ([`REFERENCE.md`](../addons/ForeverFreeMarket/REFERENCE.md), Farm). What follows was the design of one row per mob in one zone, whose values a mob of an area still has. Elites show behind a filter with their own pace; rare spawns never
- **Columns** (until 1.191; now Area, Mobs, Lvl, Per kill, Kills/h, Gold/h, Luck, Spots, Conf.): Mob, Zone, Level, Gold/h, Per kill, **Kills/h** (new), Best drop, **Sure** (new: "yours" from 20+ own kills, "rates" from Wowhead with your average coins and loot, "guess" when any part is an estimate)
- **Filters** (since ForeverFreeMarket 1.86, FRV-298): Mob level from / to, by default your level -15 to +2, so a 60 sees the Blasted Lands; Elites, off by default; later Quests (FRV-302) and Dungeons (FRV-303) next to it
- **Rows:** every area; of the other rows the best 60 by gold per hour (`MAX_ROWS`)
- **Tooltip:** one line per part with its source (coins, your average of other loot at that level, each drop as rate times value, the skin), the sum per kill, kills per hour and why (your pace, the default, an elite, limited by spawn points), and for a thin good what the AH buys in a day
- **Pace by level** (since ForeverFreeMarket 1.190, FRV-696, FRV-698): the farm log books each kill of yours with its place and the seconds since the one before, and a row counts your kills per hour on mobs of its 5 levels (else the nearest with 30 minutes of them), not one pace over every level; the cap of 12 per spawn point reads the row's zone and no longer holds for Forever's new mobs, whose points are sightings
- **Your average** (FRV-299) leaves out every item Questie's drop table rates, not only the row's own rated drops: the table rates those items on every mob that drops them, so a mob it does not list for an item does not get it from the average either (a basilisk row would otherwise take a share of the vultures' gizzards killed at the same level)
- **Level and professions:** the level sets the default range; skinning skill gates skins as today; a beast you have not skinned gets what your skins of the mobs within 2 levels gave (since 1.190, FRV-695); the special leather it is known for (Devilsaurs, Hyjal's beasts) is named, not counted, until its skins were (since 1.198.4, FRV-761; before, one a skin as a guess); herb and ore rows only for a character that gathers, if at all

---

## Tickets

| Ticket | What | Order |
| ------ | ---- | ----- |
| FRV-295 | Farm log: a reopened corpse is no skin; the false skins are cleared | First; done in ForeverFreeMarket 1.85.10 |
| FRV-296 | Farm: hostile mobs are listed again; no mob without a spawn point, no dungeon mob | After FRV-295; done in ForeverFreeMarket 1.85.10 |
| FRV-297 | Market depth | After FRV-296; done in ForeverFreeMarket 1.86.3 |
| FRV-298 | Level range and Elites in a filters dialog, an elite's pace | After FRV-296; done in ForeverFreeMarket 1.86.3 |
| FRV-299 | Kills/h and Sure columns, the average of all loot, the tooltip | After FRV-296; done in ForeverFreeMarket 1.86.3 |
| FRV-300 | Skins of beasts not yet skinned: Devilsaurs, Hyjal | After FRV-295, FRV-298 |
| FRV-301 | Herb and ore rows | Decided: not now, closed; built later from your own gathers (the next two rows) |
| FRV-524, FRV-525 | Gather log; herb node rows from your own gathers | done in ForeverFreeMarket 1.146 |
| FRV-538 | Ore vein rows from your own veins | done in ForeverFreeMarket 1.161 |
| FRV-696, FRV-698 | The kill event with its place; the pace by level, the spawn cap per zone | done in ForeverFreeMarket 1.190 |
| FRV-695 | The skin of its level for a beast not yet skinned | done in ForeverFreeMarket 1.190 |
| FRV-700, FRV-701 | Farming areas instead of single mobs; the tab that shows them | done in ForeverFreeMarket 1.192 |
| FRV-302 | Quest gold at 60, one row per zone | Decided; waits for the rate read at 60 |
| FRV-303 | Dungeon mobs with their value per kill, no gold per hour | After FRV-298 |

The scripts behind the numbers (the pass replayed outside the game, the market table, the comparisons) and the copies of the saved data are kept outside the repository, in the maintainer's git-ignored `untracked/frv-294/`.
