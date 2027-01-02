# ForeverFreeMarket: the introduction for a new player

> **Authority:** what a player who installs ForeverFreeMarket for the first time meets, as an inventory of the AddOn (every window and tab, every key, modified click and slash command, the settings a beginner needs), what of it a help page, a first-run tour and the tooltips should each carry, the design of both, and the one source with its tests that keeps them complete (analysis FRV-307, 2026-12-08).
>
> **Maintenance:** the inventory is a snapshot of ForeverFreeMarket 1.114.0 (`origin/master` at `b6647cb`); line numbers are those of that commit. The help source exists in the AddOn since 1.120 (FRV-448, `addons/ForeverFreeMarket/core/Guide.lua`), the help page since 1.121 (FRV-449, `addons/ForeverFreeMarket/ui/Help.lua`): that file is the living list and its tests keep it complete, this document keeps the reasoning and the design, and its inventory is not kept in step. Update the design sections (3 to 6) when a ticket of the Epic FRV-156 changes them; section 4's steps were last compared with `core/Tour.lua` for 1.156 (FRV-495, the pass before the CurseForge release), step 14 for 1.181 (FRV-496).

The question behind it: someone who downloads ForeverFreeMarket from CurseForge should roughly know what is going on: every tab, every keyboard shortcut and every modified click. A first-run tour was designed on 2026-11-24 for ForeverFreeMarket 1.44 (FRV-157, the Epic FRV-156) and never built; the AddOn has more than doubled since. The maintainer decided on 2026-12-08 that the AddOn is nearly done and that a help page and the tour go into the CurseForge release.

Paths are relative to `addons/ForeverFreeMarket/` unless they start with `tests/` or `docs/`.

---

## Answer

- **What there is to explain:** one marketplace window with 8 tabs in three groups and three more lists inside Items, three tabs in the Auction House window, a sniper window, three buttons at the Auction House, eight further windows and dialogs, a settings page of seven tabs, 2 key bindings, a `/ffm` command list of 25 lines and 49 clicks, keys and mouse gestures (section 1)
- **What explains it today:** tooltips (good ones, on almost everything), the sniper's `?` with five lines, the footer's Shift hint, `/ffm help` and a README. There is no help page, no tour and no list of the clicks: 13 of the 49 gestures have no hint anywhere, and the hint texts are string literals in five places
- **The one thing a new player must be told before anything else:** while the sniper window is open at the Auction House, every mouse wheel step anywhere on the screen buys. Nothing else in the AddOn spends gold on an input made without thinking
- **Build three things on one table** (sections 3 to 5):
  1. **A help source**, `core/Guide.lua`: every tab, key binding, click and command as plain Lua data. `/ffm` is dispatched from it, and tests fail when a tab, a binding, a command or a modified click exists without an entry
  2. **A help page**, a window read from that table: First steps (a checklist that marks what is done), Tabs, Clicks and keys, Sniper, Commands, Words. Opened by a `?` in the marketplace's title bar and by `/ffm help`. It can ship first, without the tour
  3. **The tour of FRV-157, shortened** from 21 steps to 16: it shows the path a new player cannot find alone (the first scan, the window, the plan, the sniper's wheel) and hands over to the help page. Its design stays: an own bubble on Blizzard's GlowBox art, a step table, anchors by id, a saved state per account, "it only points"
- **Tickets** (section 6): three new ones (the source, the page, the click test) and FRV-156's eight tour tickets revised, one of them closed into another. The release needs the source, the page and the tour; the two tests that only guard later changes may follow it

---

## How it was done

- **The code** was read at `27183ad` (ForeverFreeMarket 1.112.1) in five read-only passes over all 74 Lua files of the `.toc`: the marketplace window and its tabs, every click and key, the sniper and the Auction House, the settings, tooltip and saved state, and the test harness. Each pass's findings were checked against the code before they went in here. `master` moved twice while this was written, to `971743a` (1.113.0: FRV-421 to FRV-423, three texts) and to `b6647cb` (1.114.0: FRV-402, FRV-417, FRV-418, Picks says why a plan has no pick); the inventory has both, and the lines cited in files those merges changed were read again at `b6647cb`
- **The first tour design:** FRV-157's result and the tickets FRV-159 to FRV-168, read in full
- **What a new player gets stuck on:** FRV-408's analysis (2026-12-07) and its tickets FRV-414 to FRV-439. The introduction leans on them and repeats none
- **Blizzard's help tips** were checked again in wow-ui-source `forever` at build 1.60.1.71309: FRV-157's findings still hold (section 4)
- **The test harness:** an experiment loaded the whole AddOn under `tests/lib/wow_stubs.lua` (section 5)
- **Nothing was tried in the game.** What only the client can show is named as such in the tickets

---

## 1. Inventory

### Ways in

| Way | Opens | Notes |
| --- | ----- | ----- |
| Key `U` | The marketplace window | Given once per keybinding set, 2 s after the first login (`GiveDefaultKey`, `ForeverFreeMarket.lua:57`), also when `U` had another action; FRV-414 makes the chat name the action that lost it |
| Key `Y` | The sniper window | Given only while `Y` is free; FRV-414 takes it like `U` |
| `/ffm`, `/ffm snipe`, `/ffm upgrades`, `/ffm watchlist`, `/ffm options` | The marketplace (on a tab), the sniper, the settings | Section "Slash commands" |
| `FFM: table`, `FFM: scan`, `FFM: snipe` | The marketplace, a deep scan, the sniper | In the Auction House's title bar |
| The gear in the marketplace's title bar | The settings page | Not in combat |
| The minimap button "Jim's Forever AddOns" | Click: the overview page; right-click: a menu with "Free Market" (its settings) | The shared file `JimsForeverAddOns.lua` |
| Ctrl+Alt+click on any item | The marketplace on Items with that item found | Bags, bank, a chat link, the Auction House, the profession window |
| A click in a price watch's chat line | The item's price history, or Items > Watchlist | |

- The login line under the shared `[JFA]` line names the keys as they are bound: "[FFM] Forever Free Market: press U to open the marketplace, Y to open the sniper window" (`FM.KeyLine`, `ForeverFreeMarket.lua:126`)
- "Enable marketplace" and "Enable sniper" (settings, `/ffm market`, `/ffm sniper`) switch the two parts off separately; an off part answers every way in with one chat line that names `/ffm options`

### The marketplace window

`ForeverMarketTable` (`ui/table/*.lua`), created at its first open, on the tab shown last (the first time: Picks). 960 px wide, movable (not in combat), position saved, closed by its X, Esc, the key or `/ffm`.

| Part | What it holds |
| ---- | ------------- |
| Title bar | "Forever Free Market", the version, the status "Latest snapshot <age> ago" (white, yellow from 2 hours, red from 8 hours; "No snapshot yet"; "computing..."), the gear, the X. **No help button** |
| Filter row | The search box (each tab keeps its own text), then what the tab has: "Filters" (Picks, Craft, Learn, Farm: the tab's own dialog), "Rarities" (Picks, Craft, Flip, Learn, Items), the tab's main filters, the Picks formula, the profession and the character dropdown (Picks, Craft, Learn; the character since 1.164, FRV-622, which took Continent and Zone away), the round Refresh button |
| Column headers | A click sorts, a second click flips, Shift+click adds a sort level; each header's tooltip says what the column is and how it is worked out |
| List | Rows with a hover tooltip that ends in the row's click hints; the mouse wheel scrolls it |
| Busy overlay | After 0.2 s of computing the header and rows are dimmed under a progress bar ("Computing... NN%"); the filter row and the tabs stay usable (FRV-406) |
| Footer | Before any scan: "No deep scan yet: open the Auction House and click "FFM: scan"." (since 1.115, FRV-415: the first scan's state in short, "No deep scan yet: it starts by itself when you open the Auction House."); else "1-22 of 310", the tab's notes and the Shift hint ("hold Shift over a button, box or dropdown for its tip") |
| Tab strip | Blizzard's tabs below the bottom edge, in colored groups (three since 1.218: Buy, Sell and Auctions are tabs of the Auction House window, FRV-806, FRV-808); a hover shows what the tab is and how its numbers are worked out |

**The Shift rule** (`FM.TableTip`, `ui/Filters.lua:243`): rows, headers and the summary line show their tooltip on hover; buttons, tabs, inputs, dropdowns and checkboxes only while Shift is held (since 1.224, FRV-937), with the setting "Tooltips only while Shift is held" off all of them on hover; nothing shows while a box of the window has the keyboard focus. The sniper window, the settings page and the Auction House buttons always show on hover.

#### Tabs

`TABS` in `ui/table/Tabs.lua:25`, exported as `FM.TableTabs`; the groups in `TAB_STRIP.groups` (`:60`). Each tab and each whole group can be hidden in Settings > Tabs; the last tab outside the Auction House group stays on.

| Group | Tab (id) | For | Needs | Columns | Its own controls |
| ----- | -------- | --- | ----- | ------- | ---------------- |
| Market (gold) | Picks (`picks`) | The plan: what to buy, craft and list now with your gold | Scans over about two hours for sales rates; recipes read | #, Pick, Type, Amount, Invest, Expected, a status icon, On AH, C/8h, C/24h, Conf. | The budget row, the summary line, the Picks formula, "Keep edits", "Auto-refresh", an Amount box per pick (below) |
| | Craft (`latest`) | Every recipe of your professions with what its craft earns | Recipes read | Item, PPD, PPG, Max mat buy, Min. price, On AH, C/8h, C/24h, Character | "Is profitable", "Skill up" |
| | Flip (`flips`) | Items to buy and list again: Underpriced, Buy-out, Dip, and the Vendor flip rows | About a day of prices; vendors seen | Item, Strategy, Buy, List at, Conf., Profit, Worst, Gold | "Exclude dip flips", "Exclude vendor flips", "Exclude AH flips"; no Filters dialog |
| Auction House (blue) | Sell (`sell`) | What your bags hold that can be posted, posted from the table | The Auction House open | Item, Units, List at, Length, Deposit, You get, Profit | The post bar under the list: Units, Price, Length, Post |
| | Auctions (`auctions`) | Your auctions: running, sold (green), expired (red); cancelled from here | The Auction House open; the mailbox for sold and expired ones | Item, Time left, Price, Units, Total, Undercut, Ahead, Lowest, Profit, Cancel | "Undercut scan", "Cancel undercut", a ban icon per row |
| Character (green) | Learn (`learn`) | Recipes you can still learn, their cost and payback | Recipes read; trainers and vendors seen | Recipe, Skill, Cost, Pays back, PPD, PPG, Where to get, Profession, Character | "Is profitable" |
| | Farm (`farm`) | Farming areas ranked by gold per hour | Questie (TomTom for the arrow) | Area, Mobs, Lvl, Per kill, Kills/h, Gold/h, Luck, Spots, Conf. | Its Filters dialog: Mob level, Elites, Dungeons, Nodes, Session; in the row Zone, By zone |
| | Upgrades (`upgrades`) | Gear on the Auction House that beats what you wear | Pawn | Item, Slot, Lvl, Price, Upgrade, Cost-Benefit | Level, Rarities, Slots, Spec, "Upgrade", "BIS", "BCS", "Set" |
| Overview (purple) | Profit (`perf`) | A graph of your Auction House result | Sales and purchases through the AddOn's logs | none (a graph) | Daily, Weekly, Monthly; the character dropdown |
| | Items (`database`) | Every item with prices; its dropdown shows the Watchlist, Favorites or Ignored instead | One scan | Item, Lvl, Type / Slot, Price, Usual, Trend 7d, On AH, C/8h, C/24h, Vendor, You have, Last seen | The list dropdown, Level; on Favorites "Search all at the AH"; on Favorites and Ignored the view "Marketplace" or "Gear" |

- The lists of Items have no tab button: `watch` "Watchlist", `favs` "Favorites", `ignored` "Ignored" and the gear views `favsGear`, `ignoredGear` are entries of `TAB_BY_ID` only (`ui/table/Tabs.lua:87`)
- There is no Vendor tab (its rows are Flip's "Vendor flip" rows since 1.88) and no Invest tab (FRV-322, not built)
- Why a tab is empty is said in its list (`EmptyText`, `ui/table/Render.lua:81`); FRV-415 to FRV-425 complete those texts

#### Picks

| Control | What it is |
| ------- | ---------- |
| Summary line | "Gold: ...  ·  Budget: ...  ·  Profit: ...:   3 picks (why)  ·  needs ...  ·  expected ..."; its hover explains the budget |
| "Picks" count | The most picks of a plan; grey while "Let the plan choose the number of picks" (Settings > Picks, on by default) is on |
| "Invest" | The budget: a share of your gold (90%) or an amount |
| "Profit" | The least a pick must earn: a share of each unit's cost (10%) or an amount for the whole pick |
| "Keep edits" | On: amounts you typed survive a new plan |
| "Auto-refresh" | On (the default since 1.236): the triggers ticked in Settings > General make a new plan, as Refresh does (at first a deep scan, a feed import, a changed filter, your recipes, and item data loaded late for the rows alone; your mail, purchases, crafts and bags, once ticked, keep the plan and update its steps). Off: the plan stays as it is until Refresh; a changed Picks setting waits for it too (Refresh glows) |
| Picks formula | "Optimized profit", "Maximize PPG", "Maximize PPH": how the plan weighs gold against time |
| The list | Two sections, "Plan, fitting parameters" ("Plan, over your budget" when your own picks need more than it) and "Also good, but out of scope"; each pick is a row and a second line with its steps ("Buy 144 Heavy Leather up to 2s 75c  >  make 12  >  list at 1g 09s for 24h") |
| Amount box in a row | Click the number, type yours, Enter: that pick changes, the others stay until the next plan. White = the plan's number, light blue = yours, red = unmet |
| Status icon | A warning sign (under your minimum profit) or a red cross (loses money now) |
| "N hidden" in the footer | Hidden flip picks; a click shows them again |
| Crafting stations (FRV-407) | A recipe that needs a crafting station you lack (a Sewing Machine, a Tanning Rack, ...) can still be a pick while one is on the AH: the plan buys it out of the pick's profit (an orange line in the pick's tooltip; since 1.203, FRV-740, also a step of its own, "buy a Sewing Machine up to 4g 69s 0c and use it" or "use your Sewing Machine", and a purchase for the sniper, `trade/Stations.lua`), and picks that need the same one share its price. A pick that needs a station an earlier pick buys, and would not pay for it alone, starts its steps line with an orange "Only do with Pick #2." (`FM.PickOnlyWithText`, `trade/picks/Progress.lua`). For a station none is on the AH for, the filter "Include not learned crafting stations" decides |

#### The row menu

Right-click on a row of every tab but Farm (`ShowRowMenu`, `ui/table/Actions.lua:130`), in this order; an entry shows only where it applies:

- "Buy this listing" (Upgrades at the Auction House), "Show this pick again" (Ignored)
- "Add item to Picks...", "Snipe materials..." (a flip: "Snipe this item...") (the other tabs)
- "Snipe at <price>" (an item with a "Drops to" price watch)
- "Watch item price..." / "Edit price watch...", "Add to Favorites" / "Remove from Favorites" ("Favorize this item" / "Unfavorize this item" until 1.122, FRV-427), "Ignore this item" / "Stop ignoring this item"
- "Track <NPC>" (a vendor or trainer; needs TomTom), or the title "Recipe on AH"
- "Show price history", "Link item to chat" (always last)
- A pick on Picks has its own (1.167, FRV-627): "Mark as completed", "Hide plan from Picks", "Show on Buying tab"; "Freeze this plan" / "Unfreeze this plan", "Add plan to queue" (only with Forever Craft Queue, 1.178, FRV-651), "Add plan to sniper", "Change amount", "Reset amount" (with "total amount" while the row shows "8/15", FRV-652), "Edit pick...", "Remove from Picks", "Track <NPC>", "Snipe at <price>", "Watch item price..."; "Add to Favorites", "Ignore this item", "Show price history", "Link item to chat"
- A set bundle on Upgrades has its own: "Buy <piece>" per piece, "Try them on"

### At the Auction House

Three buttons in the Auction House's title bar, left of its close button, created at the first `AUCTION_HOUSE_SHOW` of a session (`ui/AHButton.lua:161-223`):

| Button | Frame | A click | What its hover tooltip says |
| ------ | ----- | ------- | --------------------------- |
| `FFM: table` | `ForeverMarketAHTableButton` | Opens or closes the marketplace | What the window holds, and the two row clicks at the Auction House: click a row to search what it buys, Shift-click to snipe it |
| `FFM: scan` | `ForeverMarketAHScanButton` | Starts a deep scan by hand | What a deep scan is, "Latest snapshot: ... ago", and in orange why it cannot start now. The button is disabled while a scan runs or waits; its label never changes |
| `FFM: snipe` (`FFM: sniping` while the sniper runs) | `ForeverMarketAHButton` | Opens or closes the sniper window | That every mouse wheel step buys while the window is open here, and that Shift + wheel never buys |

The deep scan, as a new player meets it (`scan/DeepScan.lua`):

- **It starts by itself** about 4 s after the Auction House opens ("Deep scan when the AH opens", on by default), and again every 15 minutes while the Auction House stays open ("Repeat every 15 min while it stays open", on by default). The server allows one full scan per 15 minutes, and Auctionator's or another AddOn's full scan uses the same 15 minutes
- **What he sees:** one chat line when it is saved, "Deep scan saved: N auctions, M items." (until 1.172 also "Deep scan started, it takes a few seconds.", which since 1.173, FRV-595, only a scan he starts himself says). There is no progress bar: the only progress is in the `FFM: scan` tooltip ("A deep scan is already running: reading the list, 40%.")
- **Closing the Auction House while it reads** stops it ("Deep scan stopped: the Auction House was closed") and the 15 minutes run all the same; FRV-416 adds the wait to that line (1.115, with "Nothing was saved yet" before the first snapshot, and a fuller start line for the first automatic scan)
- **After it:** the price watches are checked and the marketplace's tables are worked out again; `FFM: scan` stays disabled for 15 minutes with the time left in its tooltip
- **With Auctionator:** a row click at the Auction House searches in Auctionator's Shopping tab instead of Blizzard's Buy list (`ui/AHButton.lua:48-118`), and Auctionator's price database is written after each scan ("Feed Auctionator from Forever Free Market", on by default; FRV-434 says so to the player). Without it nothing is printed and nothing is missing

What each window has to be opened for, once (no chat line announces any of it; only the empty-state texts of FRV-415 to FRV-425 do):

| Open once | So that | Read at |
| --------- | ------- | ------- |
| The Auction House | Prices (the deep scan), your own auctions (1.5 s after it opens) | `scan/DeepScan.lua:825-829`, `scan/OwnedList.lua`, `scan/OpenCancels.lua` |
| Each profession window, per character | Craft, Learn and crafting picks have recipes (ForeverArtisan reads the window) | `trade/Sources.lua:1617-1630` |
| The vendors of your materials | Vendor prices and Vendor flips | `trade/Sources.lua:929` |
| The mailbox, after sales and purchases | Sold, won, expired and cancelled auctions reach Profit and the Auctions tab | `scan/Ledger.lua:1464-1489` |
| The bank, per character | Its contents count as yours | `scan/Characters.lua:231-243` |
| Each other character, logged in once | Its gold, bags and recipes count ("Count my other characters") | `scan/Characters.lua` |

### The sniper window

`ForeverMarketSnipe` (`ui/SniperPanel.lua`, `scan/Sniper.lua`): key `Y`, `FFM: snipe` at the Auction House, `/ffm snipe`, "Open sniper" in the settings. It opens anywhere; **sniping runs exactly while the window is shown, the Auction House is open and the sniper is enabled** (`FM.SnipeStart`, `scan/Sniper.lua:2172`). It comes back by itself with the Auction House unless it was closed by hand (its X, Esc or the key).

| Part | Controls | What a new player has to know |
| ---- | -------- | ----------------------------- |
| Title bar | `?` (hover: five help lines), close | The `?` is the only help the AddOn has today besides tooltips (`HELP`, `ui/SniperPanel.lua:129`) |
| Banner | The status line in a colored box, the wheel light `ON` / `OFF`, `Try again` | Green and large = an offer waits ("Scroll or click Buy: ..."); the light says whether a wheel step reaches the sniper now |
| Add row | Item box ("Add an item", suggestions, takes a Shift+clicked link or a dragged item), the buyout per unit, "max units", `Add` / `Update`, `Refresh` | Only stackable items (commodities) can be sniped. Buyout = the most paid per unit |
| List | Item, Buyout, Cheapest now, Bought now, Bought today, a state word; per row `Buy` (only with an offer), pause / resume, remove | A row click loads the item into the add row; right-click: "Watch price instead" |
| Under the list | "Automatically refresh budget", `Clear done`, `Clear paused`, `Clear all` | |
| Budget | "Budget" [1 to 100] %, the bar "spent of budget", a refresh icon; "Set budget manually" with an amount | **The budget is set here, not in the settings.** Default: 50% of the gold you had when the budget was last refreshed, per character. "Automatically refresh budget" (on by default) refreshes it at every opening of the window; unchecked, it is one budget until the daily reset |

How a purchase happens (`scan/Sniper.lua:1372-1419`, `:1488-1505`, `:1750-1816`):

1. While sniping runs, the listed items are searched in turn
2. An offer at or under your buyout, cut to the budget and the units left: a sound, the banner turns green, the row shows `Buy`
3. **One mouse wheel step, up or down, anywhere on the screen without Shift**, or a click on the row's `Buy`, buys it. With the default settings there is no second step and no dialog: one wheel step is one purchase ("Confirm every purchase with a second wheel step" in the settings asks for a second one)
4. The server's price is checked first: never above your buyout or the budget, and never above what the offers shown at your buyout can cost, unless all its units cost one price at or under your buyout; your own auctions never count

The wheel, exactly (`scan/Sniper.lua:2002-2120`): override bindings on `MOUSEWHEELUP` and `MOUSEWHEELDOWN`, and above every window the invisible full-screen frame `ForeverMarketSnipeWheelCatcher` (strata `TOOLTIP`, level 10000), both only while sniping runs. **So while the sniper window is open at the Auction House the plain wheel scrolls and zooms nothing anywhere on the screen, also with an empty list: lists and the camera need Shift.** Shift + wheel never buys. No keyboard key buys.

Every route onto the snipe list:

| Route | Adds | Needs the AH open |
| ----- | ---- | ----------------- |
| The window's add row | The item at your buyout | No |
| Shift+click a marketplace row | A pick: every AH purchase of its plan; a Craft or Learn row: its main material; a Flip row: the item | Yes (away from it Shift+click links the item in the chat) |
| Shift+right-click a marketplace row | The same, with "Bought now" from 0 | Yes |
| Row menu "Add plan to sniper" (Picks), "Snipe materials..." (other rows; "Snipe this item..." on Flip) | The plan's purchases; or a dialog with an amount and a max price per material | No |
| A price watch: "Snipe at <price>" | The item at its "Drops to" price | No |
| A new plan on Picks | The entries sniped for picks follow the plan by themselves | No |

### Other windows and dialogs

| Window (frame) | Opened by | Holds | Esc closes it |
| -------------- | --------- | ----- | ------------- |
| Filters dialog (`ForeverMarketFilters`) | "Filters" on Picks, Craft, Learn, Farm | The tab's own options; a change applies at once, no OK button | Yes; also closes with the marketplace |
| Add to Picks / Edit pick / Snipe materials (`ForeverMarketAddPick`) | The row menu | An amount, a max price per material, what it needs, Cancel and Confirm | Yes |
| Price watch (`ForeverMarketWatch`) | The row menu, the price history's button, `/ffm watch <item>` | "Drops to", "Rises to", "Changes by", "Under usual", "Cheapest of", "Listed again", "Min. units"; Save, Remove watch, Pause, "Snipe at <price>" | Yes |
| Price history (`ForeverMarketPriceGraph`) | "Show price history", `/ffm item <item>`, a price in a watch's chat line | A chart per day, week or month with your posts, sales and purchases, the usual price, the break-even and the watch levels; your last 10 trades | Yes |
| Sticky tooltip (`ForeverMarketSticky<N>`) | Alt+click a row | The row's tooltip as a window that stays, with its own refresh | Yes, all at once; they stay when the marketplace closes |
| Upgrades buy window (`ForeverMarketUpgradeBuy`) | Shift+click an Upgrades row at the Auction House, "Buy this listing" | The listing found again, its buyout, Buy (one auction per click), Cancel | Yes; closes with the Auction House |
| Watch alert (`ForeverMarketWatchAlert`) | A met price watch | A text in the middle of the screen for about 6 s, a sound, optionally a taskbar flash; takes no clicks | - |
| Settings page "Free Market" | The gear, `/ffm options`, the minimap button's menu, Options > AddOns | Seven tabs (below) | Blizzard's |

### Keys

- **Key bindings:** two, both in `Bindings.xml` under "Jim's Forever AddOns": `FOREVERMARKET_TABLE` ("Forever Free Market: toggle marketplace window", default `U`) and `FOREVERMARKET_SNIPE` ("Forever Free Market: toggle sniper window", default `Y`). Changed in Options > Keybindings
- **No other keyboard key does anything:** no window captures keys (no `OnKeyDown`, no `EnableKeyboard` in the AddOn's own files), and the only override bindings are the sniper's mouse wheel
- **Esc** closes each window through `UISpecialFrames`
- **In a box:** Enter or a click elsewhere applies the value, Esc puts the saved one back (the marketplace's and the filters' boxes, the settings); in the two dialogs with a button (price watch, Add to Picks) Esc closes the dialog and only the button saves
- **The sniper's add row:** Up and Down mark a suggestion, Enter takes it and then adds, Tab and Shift+Tab walk item > gold > silver > copper > max units

### Clicks and gestures

Every click, modified click and mouse gesture the AddOn reads, with the hint the player gets today. The first column is the id proposed for the help source (section 5).

| Id | Where | Gesture | What it does | Hint today |
| -- | ----- | ------- | ------------ | ---------- |
| `key.table` | Anywhere | Key `U` | Opens or closes the marketplace | Login line, `FFM: table` tooltip |
| `key.snipe` | Anywhere | Key `Y` | Opens or closes the sniper window | Login line, `FFM: snipe` tooltip |
| `item.find` | Any item: bags, bank, a chat link, the character window, loot, the Auction House's lists and Buy page, the profession window's product and reagents | Ctrl+Alt+click (not with Shift) | The marketplace opens on Items with the item found | Items' tab tooltip, its setting |
| `item.shift` | Any item tooltip | Shift held | The grey detail lines of the cost section, the materials of "Disenchant" while "Show what it can give" is off | **None** |
| `chat.history` | A price watch's chat line | Click a price | The item's price history | A setting's tooltip only |
| `chat.watchlist` | A price watch's chat line | Click "Watchlist" | Items > Watchlist | **None** |
| `chat.undo` | The chat line after Defaults in the settings (1.178, FRV-601) | Click "[Undo]" | Every setting it changed as it was, until the next `/reload` | The line itself |
| `chat.versions` | The `[JFA]` login line | Click "[versions]" | The loaded AddOns with their versions | **None** (shared file) |
| `minimap.click` | Minimap button | Click | The overview page | Its tooltip (shared file) |
| `minimap.menu` | Minimap button | Right-click | A menu of the AddOns' settings | Its tooltip (shared file) |
| `minimap.drag` | Minimap button | Drag | Moves it around the minimap | **None** (shared file) |
| `window.esc` | Every window of the AddOn | Esc | Closes it (sticky tooltips all at once) | **None** |
| `window.drag` | Every window of the AddOn | Left-drag | Moves it; not in combat | **None** |
| `table.wheel` | Marketplace | Mouse wheel | Scrolls the list | **None** |
| `header.sort` | Column header | Click | Sorts by the column; again flips the direction | Header tooltip (the flip is not said) |
| `header.sortNext` | Column header | Shift+click | Adds the column as the next sort level | Header tooltip |
| `tip.shift` | Marketplace buttons, tabs, inputs, dropdowns, checkboxes | Shift held | Their tooltips, with "Tooltips only while Shift is held" on (the default since 1.224) | Footer |
| `hidden.show` | "N hidden" in Picks' footer | Click | Shows the hidden flip picks again | Its tooltip |
| `row.search` | Rows: Picks, Craft, Learn, Flip, Items and its lists, Upgrades, Auctions | Click | Searches what the row buys at the Auction House (Auctionator's Shopping tab when it is loaded); away from it one chat line | Row tooltip |
| `row.snipe` | Rows: Picks, Craft, Learn, Flip, Items and its lists | Shift+click at the Auction House | Snipes what the row buys (a pick: its plan's purchases) | Row tooltip, sniper `?`, `FFM: table` tooltip |
| `row.link` | Rows of every tab | Shift+click away from the Auction House, or with nothing to snipe; Sell and Auctions always; Farm: the best drop | The item's link in the chat box | Row tooltip |
| `row.snipeRestart` | Rows as `row.snipe` | Shift+right-click at the Auction House | Snipes with "Bought now" from 0 | Row tooltip, only while there is something to snipe |
| `pick.recipe` | A craft pick on Picks, the Auction House closed | Click | Opens the profession window on the recipe, the count box set to the plan's crafts | Row tooltip |
| `pick.queue` | A craft pick on Picks | Ctrl+click | Adds the crafts the plan has left to Forever Craft Queue, its crafted materials first | Row tooltip |
| `row.recipe` | Rows whose item this character can craft, not on Sell and Auctions (a Ctrl+click there is a plain click) and not on Picks | Ctrl+click | Opens the profession window on the recipe | Row tooltip where it works; elsewhere the click prints why not |
| `row.sticky` | Rows of every tab | Alt+click | The row's tooltip as a window of its own | Row tooltip |
| `row.menu` | Rows of every tab but Farm | Right-click | The row menu | Row tooltip ("RMB for more options"; Sell, Auctions: "RMB: menu") |
| `farm.waypoint` | Farm rows | Click | A TomTom arrow to the spawns or the dungeon's entrance; without TomTom the place in the chat | Row tooltip |
| `upgrade.buy` | Upgrades rows | Shift+click at the Auction House | The buy window on that listing (a set bundle: its next piece) | Row tooltip |
| `upgrade.tryOn` | Upgrades rows | Ctrl+click | The Dressing Room | Row tooltip |
| `upgrade.compare` | Upgrades rows | Shift held over the row | The worn item beside the tooltip | **None** |
| `sell.select` | Sell rows | Click | Selects the row for the post bar; its price is checked | Row tooltip |
| `sell.post` | Sell's post bar | "Post" (a price under half the cheapest listing: a second click; "Confirm" when the Auction House asks) | Posts the auction | Its tooltip, the line under it |
| `auctions.cancel` | Auctions rows | The ban icon (a bid on it: a second click within 10 s) | Cancels the auction | Row tooltip, icon tooltip |
| `auctions.cancelNext` | Auctions | "Cancel undercut" | Cancels the next undercut auction, one per click | Its tooltip |
| `auctions.scan` | Auctions | "Undercut scan" (again while it runs: stops) | Searches each of your items once | Its tooltip |
| `pick.amount` | Picks rows | Click the Amount, type, Enter (empty and Enter: the plan's number; Esc: the old one) | Your own amount for the pick (a Cooking recipe with Master Chef: what its crafts make for sure, the extra on top) | Its tooltip (Shift), the header |
| `chart.dot` | Profit, price history | Hover a dot; Shift held on Profit | The period's numbers; with Shift every entry of its lists | Footer ("hover a dot"), "+N more (hold Shift)" |
| `snipe.wheel` | Anywhere on the screen while sniping runs | A mouse wheel step, up or down, without Shift | **Buys** the newest offer at or under your price | Sniper `?`, wheel light, banner, `FFM: snipe` tooltip |
| `snipe.confirm` | The same | A second wheel step, with the setting on | Confirms the purchase | The setting, the banner |
| `snipe.shiftWheel` | The same | Shift + mouse wheel | Never buys: scrolls and zooms as usual | Sniper `?`, wheel light |
| `snipe.buy` | Sniper row | "Buy" / "Confirm" | Buys that row's offer | Banner, row tooltip |
| `snipe.edit` | Sniper row | Click | Loads the item into the add row | **None** |
| `snipe.rowMenu` | Sniper row | Right-click | "Watch price instead" | **None** |
| `snipe.drop` | Sniper window | Drag an item from the bags onto it | The item goes into the add row | Only an error text ("... or drag it here") |
| `snipe.shiftClick` | Bags, a chat link, an Auction House row | Shift+click while the sniper's item box has the focus | The item goes into the add row | Only that error text |
| `snipe.keys` | Sniper add row | Up, Down, Enter, Tab, Shift+Tab | Section "Keys" | **None** |
| `snipe.clearAll` | Sniper | "Clear all", then again within 3 s | Empties the list | Its tooltip |
| `snipe.close` | Sniper window | Its X, Esc or the key | Closed by hand: it does not come back when the Auction House opens | **None** |
| `ah.buttons` | Auction House title bar | `FFM: table`, `FFM: scan`, `FFM: snipe` | Section "At the Auction House" | Their tooltips |
| `box.enter` | Number and money boxes | Enter or a click elsewhere; Esc | Applies; puts the saved value back | Their tooltips |
| `watch.type` | Price watch dialog | Typing into a condition's box | Checks that condition | **None** |

- The row clicks are one function, `OnRowClick` (`ui/table/Actions.lua:346`, exported as `FM.TableRowClick`), with 7 of the AddOn's 18 lines that check a modifier; the other 11 sit in nine more files
- The AddOn checks only Shift, Ctrl and Alt (`IsShiftKeyDown`, `IsControlKeyDown`, `IsAltKeyDown`); it has no double click, no middle button and no `IsModifiedClick`
- Some gestures arrive through a hook, without a modifier check of their own: `HandleModifiedItemClick` and the Auction House and profession window hooks (`item.find`, `ui/Database.lua:499-602`), `ChatFrameUtil.InsertLink` (`snipe.shiftClick`, `ui/SniperPanel.lua:1474`), `OnReceiveDrag` (`snipe.drop`), `SetItemRef` (the chat links)

### Slash commands

`/ffm` (also `/foreverfreemarket`), an `if` / `elseif` chain in `HandleSlash` (`core/SlashCommands.lua:194`); `/ffm help` prints `FM.HELP_LINES` (`:21`, 25 lines), which the settings page's About tab lists too. The chain knows 28 words: `/ffm table` and `/ffm config` work and are not listed.

| Command | Does | For a beginner |
| ------- | ---- | -------------- |
| `/ffm` | Opens or closes the marketplace | Yes |
| `/ffm on`, `/ffm off`, `/ffm market <on\|off>`, `/ffm sniper <on\|off>` | Switches the marketplace and the sniper (scans, logs and tooltips go on) | Yes |
| `/ffm snipe` | Opens or closes the sniper window | Yes |
| `/ffm scan` | Deep scan now (AH open, once per 15 minutes) | Yes |
| `/ffm options` | The settings page | Yes |
| `/ffm help` | The command list | Yes |
| `/ffm upgrades`, `/ffm watchlist` | The marketplace on Upgrades, on the Watchlist | Later |
| `/ffm watch <item>`, `/ffm item <item>` | An item's price watch; its market summary and history window | Later |
| `/ffm exclude <items>`, `/ffm include <items>`, `/ffm excluded` | The Ignored list | Later (the row menu does the same) |
| `/ffm chars`, `/ffm forget <name>` | Your characters on this realm; forget a deleted one | Later |
| `/ffm tooltip`, `/ffm autoscan`, `/ffm rescan`, `/ffm auctionator` `<on\|off>` | Four settings of the General tab | Later (the settings page does the same) |
| `/ffm status`, `/ffm scanlog [n]`, `/ffm held` | What is stored; the last scan attempts; what "Held from the AH" is made of | Diagnosis |
| `/ffm perf [on\|off]` | How long the last computing took, step by step, and the last ones by kind and by what started them | Diagnosis |
| `/ffm debug layout`, `/ffm debug market` | Every text that reaches past the edge of an open window; whether the Market Data AddOn's prices are used, or why not | Diagnosis |
| `/ffm share`, `/ffm share probe` | Shared market data: whether sharing is on, the channel's state, what was sent and received; a test of how many messages the game lets through | Diagnosis |
| `/ffm wipe confirm` | Deletes all market data of this realm and faction | Dangerous; its help line is one of FRV-427's texts |

`/jfa` (the shared file) lists the loaded first-party AddOns with their versions.

### Settings a beginner needs

The page "Free Market" under Options > AddOns > Jim's Forever AddOns (`ui/SettingsPanel.lua`): the gear in the marketplace's title bar, `/ffm options`, the minimap button's right-click menu. Eight tabs: General, Marketplace, Tabs, Tooltips, Picks, Sniper, Watchlist, About; above them on every tab "Defaults" (asks: this tab or all tabs, and whether what is set in the windows goes too; undone from its chat line, 1.178, FRV-601) and "Settings scope" (All characters / This character). Its tooltips show on plain hover.

| Tab | Setting (default) | Why a beginner meets it |
| --- | ----------------- | ----------------------- |
| General | "Enable marketplace", "Enable sniper" (both on) | The two parts can be switched off separately |
| General | "Deep scan when the AH opens", "Repeat every 15 min while it stays open" (both on) | Why a scan starts without a click |
| General | "Feed Auctionator from Forever Free Market" (on) | Auctionator's prices are written by this AddOn |
| General | "Marketplace window priority", "Sniper window priority" (Standard) | A window hidden under or over another AddOn's |
| Marketplace | "Ctrl+Alt+click an item: find it in the Items tab" (on) | The one click that works on every item in the game |
| Marketplace | "Count my other characters" (on) | Stock and professions of alts count |
| Tabs | One checkbox per tab, "Tab size", "Font size" | Hides the tabs he does not use; each checkbox's tooltip is a one-sentence description of its tab (`TAB_TIPS`, `ui/SettingsPanel.lua:201-212`) |
| Tooltips | "Enable row tooltips" (on), a checkbox per section of each tab's row tooltip | A row tooltip that shows less (or nothing) than another player's |
| Tooltips | "Show Forever Free Market's lines on item tooltips" (on) | The lines on every item tooltip |
| Tooltips | "Tooltips only while Shift is held" (on) | The Shift rule |
| Picks | "Let the plan choose the number of picks" (on) | Why the Picks row's number box is grey |
| Sniper | "Confirm every purchase with a second wheel step" (off), "Sounds for an offer and a purchase" (on) | The safety switch of the wheel |
| header | "Settings scope" | Filters, the Picks row and the tabs shown can be kept per character (`FM.CHAR_SETTINGS`, `core/Core.lua:421`) |

Not on the page: the sniper's budget (in its window), each tab's filters (the "Filters" dialog and the filter row), and everything else that sits in the marketplace window itself.

### The item tooltip

On every item tooltip of `GameTooltip` and of clicked chat links (`ui/Tooltip.lua:231`), unless "Show Forever Free Market's lines on item tooltips" is off; bind on pickup and quest items get only the last one:

- "Auction" with the price (only where Auctionator left no line of its own)
- "You have N" with one line per origin: "bought", "crafted (materials)", "from a vendor", each with its price; "looted or gathered" at "no cost"; "held before Forever Free Market" at "cost not known" (FRV-423)
- "Sell at least (your cost + AH cut)", red when the Auction House price is under it
- "You last bought it at", "A vendor sells it for", "Sold in the last 30 days", "Crafting one now costs (materials)", "Also on" (your other characters)
- **Shift held** adds the grey detail lines: the total, the cost after the 5% cut, what a listing that does not sell costs in deposit (`CostLines`, `ui/Tooltip.lua:153`)
- "Disenchant: ~4s 36c" in green, white or red with a line per material on green, blue and epic gear, soulbound pieces included, on a character with Enchanting (FRV-550, FRV-1299, FRV-1325)

### What explains the AddOn today

| Help that exists | Where | Reach |
| ---------------- | ----- | ----- |
| Hover tooltips of tabs, headers, rows, buttons, the summary line and the status | Marketplace | What a thing is and how its numbers are worked out; the Shift ones are found only by who reads the footer |
| The row tooltip's click hints | `RowHints` (`ui/table/Tooltips.lua:654`), `FM.UpgradeHints`, `FM.SellHints`, `FM.AuctionsHints`, `FM.CraftHint` | The clicks of that row, as string literals: "Alt+click: make this tooltip sticky" and "Shift+click: link to chat" are written in several of them. No table of gestures exists |
| The sniper's `?` | Five lines on hover | The wheel, Shift + wheel, the budget, the routes from the marketplace |
| The three Auction House buttons' tooltips | `ui/AHButton.lua` | What each opens; the wheel |
| Empty-state texts and the footer before the first scan | `EmptyText`, `FooterText` | Why a tab is empty now (FRV-415 to FRV-425) |
| `/ffm help`, the settings' About tab | `FM.HELP_LINES` | The commands |
| The login line, the one-time key lines | Chat | The two keys |
| `README.md` in the AddOn's folder | Outside the game | Everything, at length (since 1.131, FRV-430, the player README of the release; everything at length is `REFERENCE.md`) |

What is missing: a place that lists the tabs, the clicks and the keys together; a first-run path; a `?` in the marketplace.

---

## 2. What a new player needs, and when

### The order

FRV-408 measured the first-run path and listed what a stranger does not understand. Sorted by the moment he needs it:

| Moment | What he has to know then | Carried by |
| ------ | ------------------------ | ---------- |
| First login | The two keys; that the AddOn knows nothing before a scan; where the help is; whether to share market data | The login line (exists), the tour's welcome, the help page's First steps, the dialog about shared market data once the tour is over (FRV-1171) |
| On the way to the Auction House | Open each profession window once: recipes are read only then (seven professions are read; FRV-420). Trainers and recipe vendors likewise (FRV-424) | The tour's first waiting step, First steps, the empty-state texts |
| First Auction House visit | The three buttons; the scan starts by itself, takes seconds and is allowed once per 15 minutes; closing the Auction House stops it | The tour's Auction House chapter, FRV-416's chat lines |
| First open of the marketplace | What the window is and how old its data is; the four tab groups; a row is a button (click, right-click, hover); Shift for the inputs' tips; where the help is | The tour's Marketplace chapter, the footer, the `?` |
| First Picks plan (after about two hours of scans) | Why the plan may be empty (FRV-417, FRV-418); the budget row; a pick's steps line; the plan is held until Refresh or a ticked trigger, a deep scan at first | The tour's Picks steps, the list's own empty text, the tab's tooltip |
| First time at the sniper | **The wheel buys**; Shift + wheel; only stackable goods; the budget; how an item gets onto the list | The tour's Sniper chapter, the sniper's `?`, the help page's Sniper section |
| Later, on his own | Flip (fills once an item has 24 scans within 72 hours, its Vendor flips with prices on 3 of the 7 days before today), Sell and Auctions (only at the Auction House; the mailbox), Learn, Farm (Questie, TomTom), Upgrades (Pawn), Profit (the Auction House only), Items and its lists, price watches, his other characters, the Settings scope, `/ffm wipe` | The help page (Tabs, Clicks and keys, Words), the tabs' tooltips, the empty-state texts |

### What goes where

- **The tour:** only the path a new player cannot find alone, and the one danger. A step exists only where he would otherwise be stuck (nothing works before the scan, the plan is empty at first) or could lose gold (the wheel). It visits the Auction House buttons, the marketplace, Picks, Buy (since FRV-495: the plan says what to buy, Buy is where he buys it, and the strip hides the tab away from the Auction House) and the sniper, and no other tab
- **The help page:** everything that can be listed: the first steps as a checklist, every tab with what it needs, every click and key, the sniper's rules, every command, the words. It is where the tour ends and where a player who closed the tour looks
- **Tooltips only:** what a column means and how a number is worked out, each filter option, each setting, the detail lines behind Shift. The help page repeats none of it; its Words section holds only the terms that stand in several places
- **Empty-state texts** (FRV-415 to FRV-425): why a tab is empty right now. Neither the tour nor the help page says it again; the tour's Picks step points at the list's own text
- **The player README** (FRV-430): before the install: what the AddOn is, what it needs, how to install it. It names the help page

### Without the optional AddOns

- **ForeverArtisan** is a required dependency (`## Dependencies: ForeverArtisan_Core`, FRV-175; the decision of FRV-164): the client does not load ForeverFreeMarket without it. So the introduction has no "no profession data" branch, only "open each profession window once"
- **Auctionator:** nothing changes for the introduction: since 1.181 (FRV-503) a row click opens the Buy tab, with and without it (since 1.217, FRV-807, Auctionator's Shopping tab when "Use Auctionator tabs on the auction house" is on)
- **Pawn, Questie, TomTom:** the help page's Tabs section names what Upgrades and Farm need; the tour visits neither tab

---

## 3. The help page

A window of its own, read from the help source (section 5). No text is written into it by hand except its headings.

- **Frame:** `ForeverMarketHelp` in a new `ui/Help.lua`: movable, an X, Esc (`UISpecialFrames`), position saved, registered with `FM.LayerRegister(frame, "market")` like the marketplace's dialogs, about 620 x 560. Left: one button per section; right: the section's lines in a scroll frame
- **Ways in:**
  - a `?` button in the marketplace's title bar, left of the gear and of its size (the sniper window has one by its X already); tooltip "Help" / "Every tab, click, key and command."
  - a click on the sniper window's `?` (its hover keeps its lines and gets the hint "LMB: open the help page")
  - `/ffm help`: it still prints the command list, as every first-party AddOn's `help` does, and opens the page
  - a button "Open help" on the settings page's About tab
  - the tour's last step
- **It works with either part switched off** and in combat: it is help, and it calls nothing protected

| Section | Content, in short | From |
| ------- | ----------------- | ---- |
| First steps | Eight numbered steps (the eighth since FRV-161), each with a mark where the saved data can tell that it is done: 1. Open each of your profession windows once: their recipes are read then (mark: recipes read on this character). 2. Go to an Auction House and keep it open for a few seconds: the first scan runs by itself (mark: a snapshot). 3. Press U: the marketplace. Items works at once. 4. Visit your trainers and recipe vendors, open your mailbox and your bank once and log in your other characters: Learn, the Vendor flips and what you hold come from them. 5. Come back after about two hours of scans, one per 15 minutes while the Auction House is open: the sales columns and the first plan need them, Picks makes its plan after a scan by itself (with Auto-refresh unchecked: press Refresh); a scan counts only when it comes at most 8 hours after the one before (mark: the plan has a pick). 6. Flip fills once an item has 24 scans within 72 hours (6 hours at the Auction House), its Vendor flips once there are prices on 3 of the 7 days before today. 7. Before you use the sniper, read its section: the mouse wheel buys. 8. `/ffm tour` shows you around | `FM.GUIDE.steps`; the marks from what the empty-state texts read (`FM.R().last`, `FM.RecipesMissing()`, `FM.trade`) |
| Tabs | The marketplace's three groups and the group of the three tabs in the Auction House window, in their colors, one line per tab with what it needs ("Needs Pawn", "Needs the Auction House open"), then the three lists of Items | `FM.GUIDE.tabs`, `FM.GUIDE.groups`; the labels from `FM.TableTabs` |
| Clicks and keys | The table of section 1 in the player's words, grouped: anywhere in the game, the marketplace, its rows (with the tabs that differ), the sniper, item tooltips and chat. The keys as they are bound now | `FM.GUIDE.clicks`, `FM.GUIDE.keys`, `GetBindingKey` |
| Sniper | The lines of the sniper's `?` (five then, seven since FRV-560), moved into the source so both show the same | `FM.GUIDE.sniper` |
| Commands | The beginner's commands first, then the rest; the diagnosis ones last | `FM.GUIDE.commands` |
| Words | Snapshot and deep scan, C/8h and C/24h, Conf., PPG, PPD, PPH (the Picks formula's), Expected, List at, the usual price, On AH and "yours", Min. price, Max mat buy, "sold per auction", Undercut and Ahead, Held from the AH, the four Flip strategies. Each line is the first sentence of the header tooltip that defines the word today (`ui/table/Columns.lua`), not new wording | `FM.GUIDE.words` |

---

## 4. The tour

### What stays from FRV-157

The design of 2026-11-24 holds; its Blizzard facts were checked again in wow-ui-source `forever` at build 1.60.1.71309:

- **An own bubble on Blizzard's art, not Blizzard's help tips.** `GlowBoxTemplate` and `GlowBoxArrowTemplate` (`Blizzard_HelpPlate/Blizzard_HelpPlate.xml:126`, `:105`) are textures only, and `SetClampedTextureRotation` (`Blizzard_SharedXMLBase/TextureUtil.lua:60`) turns the arrow. `HelpTip` (`Blizzard_SharedXML/HelpTip.lua`) is still one shared frame pool that Blizzard's own frames walk (the Auction House's Sell page shows a tip at `Blizzard_AuctionHouseSellFrame.lua:517`), so a tip shown by an AddOn taints those paths, and it shows nothing while the player's `hideHelptips` is set. `HelpPlate`'s button is still hidden on Camelot (`Camelot/HelpPlateOverrides.lua`)
- **It never acts for the player.** The tour never opens the sniper window, never starts a scan, never searches, buys, posts or cancels. By itself it selects a tab and, since FRV-1169, covers the window a step explains but for the part explained, holds that window in front, pauses the sniper during its chapter and shows an example row in an empty list; all of it goes with the bubble ([`REFERENCE.md`](../addons/ForeverFreeMarket/REFERENCE.md), Tutorial)
- **The bubble never takes the wheel or a key:** strata `FULLSCREEN_DIALOG` (above the sniper window, the settings and the marketplace at its highest priority, below the sniper's wheel catcher), never `EnableMouseWheel` or `EnableKeyboard`, not in `UISpecialFrames`; the cover of FRV-1169 takes the wheel over the window it covers, never a key, and never dims the rest of the screen. It is hidden in combat, while the sniper holds an offer or buys, and while a Blizzard popup is up (`StaticPopup_IsAnyDialogShown`, `Blizzard_StaticPopup/StaticPopup.lua:1051`)
- **One step table as plain Lua** (`core/Tour.lua`: steps, rules, placement, tested without the client), widgets named by anchor id and registered where they are created (`FM.TourAnchor`), the bubble in `ui/Tour.lua`
- **The state is saved per account** at the root of `ForeverMarketDB` (`tour`), so `/ffm wipe confirm` and the settings' Defaults leave it. A new install is offered the tour 6 s after its first loading screen; an account that already has saved data gets one chat line; the X closes it; `/ffm tutorial` continues it there (`restart` from the beginning, FRV-1283), `/ffm tutorial stop` ends it, a `/reload` goes on at the same step. Since FRV-1283 every text the player sees says "tutorial"; "tour" is the code's name
- **The two debug commands** `/ffm tutorial show <step>` and `/ffm tutorial check`, and the two tests: every anchor a step names is registered, and (FRV-168) it is on screen when its step shows

### What changes

1. **16 steps in place of 21** (19 since FRV-495, item 11). Gone: `scan-done` (said by `open-table`), `shift-tips` as a step and as a one-time tip for everyone (the footer says it on every tab now, so the `standalone` rule leaves the engine), `filters` and `picks-amount` (their own tooltips, the help page), `settings` (the gear is in the title bar; the last step names it). `sniper-what` becomes `sniper-wheel`: the danger first, pointing at the wheel light
2. **The texts read the help source.** A text names a key, a click or a tab through a placeholder (`{key:FOREVERMARKET_TABLE}`, `{click:row.menu}`, `{tab:picks}`), and the tabs step is built from the four group lines; a test fails on a placeholder without an entry. A renamed tab or a moved key changes the tour with it
3. **It ends at the help page:** the last step points at the marketplace's `?`
4. **Names and places of today:** "Forever Free Market" and "the marketplace"; the keys `U` and `Y`; the anchors register in `ui/table/Frame.lua`; the first row needs an accessor in `ui/table/List.lua` (rows are pooled scroll box frames with no stable name); the tabs hang below the window's bottom edge; there are no global filters; "Auto-refresh" in the title bar stands for "Lock plan after refresh" (1.175), and the number of picks is dynamic
5. **The busy overlay** (FRV-406): a step that points at the list waits while it shows
6. **Empty tabs explain themselves** (FRV-415 to FRV-425): the Picks step's variant for an empty plan points at the list's text and gives no reasons of its own
7. **ForeverArtisan is required:** the orange "no profession data" line is gone; the first waiting step says to open the profession windows
8. **Crafting stations** (FRV-407): no step names them. A pick that buys one, or that rides on the one another pick buys, says so in its steps line ("Only do with Pick #2.") and its tooltip, which is where a new player learns of them
9. **In-game QA:** by today's rule ([In-Game QA](../AGENTS.md#in-game-qa)) every tour ticket is the optional kind: the tour spends no gold and moves no item. Each ticket gives its scene; the scenes at the sniper are the ones worth his look
10. **The tickets:** the help page comes first, and the Picks steps move into the Marketplace chapter's ticket (the same window and file)
11. **The Buy chapter** (FRV-495, 1.156): the Buy tab (FRV-97) came after this design and is the window a new player opens right after the plan, so it has three steps between Picks and the sniper, as the sniper has its own. Since 1.217 (FRV-806) Buy is the tab "Buying" of the Auction House window, so its steps need that page (`page:buy`), not the marketplace. It shows only at the Auction House: away from it `buy-go` says so and waits with Skip, at it that step is passed unseen. On a first visit the plan has no pick yet, so both Buy steps have a variant that fills the list by a search. Sell, Auctions and the other tabs stay with the help page

### The steps

Seven chapters: Welcome, Auction House, Marketplace, Picks, Buy, Sniper, Help. The texts are those of `core/Tour.lua` with their placeholders; `{press:<binding>}` reads "press U", or "type /ffm" without a key. "Floats" = a bubble at the top center without an arrow.

| # | Id | Shows when; points at | Title | Text | Moves on |
| - | -- | --------------------- | ----- | ---- | -------- |
| 1 | `welcome` | A new install, 6 s after the first loading screen; floats | Welcome to Forever Free Market | Forever Free Market records the Auction House and works out from it what to craft, buy and resell, and what your items are worth. A short tutorial shows you around: about three minutes, and you can close it at any time. Everything it says is also on the help page. | "Begin tutorial"; the X closes it |
| 2 | `go-to-ah` | No snapshot, Auction House closed; floats | First stop: an Auction House | Forever Free Market knows nothing about your realm yet: it learns by scanning the Auction House. On your way, open each of your profession windows once, so their recipes are read. The tutorial goes on by itself when the Auction House opens. | By itself when the Auction House opens; "OK" hides it while it waits |
| 3 | `ah-buttons` | Auction House open; `FFM: scan` | Three new buttons | Forever Free Market adds these to the Auction House. FFM: table opens the marketplace. FFM: scan reads every auction at once. FFM: snipe opens the sniper, your bargain hunter. The Auction House window also has three new tabs: {tab:buy}, {tab:sell} and {tab:auctions}. Variant with one of the three hidden: without the last sentence (FRV-902). | Next |
| 4 | `first-scan` | Auction House open, no snapshot; `FFM: scan`, with the scan's state in a status line | The first scan | A scan starts by itself a few seconds after the Auction House opens, at most every 15 minutes, and takes a few seconds. Nothing to click. Keep the Auction House open until it is saved: closing it stops the scan. Variant with automatic scans off: click FFM: scan now. | By itself when a scan is saved; Skip |
| 5 | `open-table` | Marketplace closed; `FFM: table` at the Auction House, else floats | Open the marketplace | Scanned: item tooltips show an Auction House price from now on. Now open the marketplace: click FFM: table, or {press:FOREVERMARKET_TABLE} anywhere in the game. Variant away from the Auction House: only the key. | By itself when the marketplace opens; Skip |
| 6 | `table-intro` | Marketplace shown; the status in the title bar | The marketplace | Everything Forever Free Market worked out from its scans. Up here: how old the prices are, yellow from 2 hours, red from 8. Refresh brings the numbers up to date with the newest scan; with Auto-refresh, above it, they follow each deep scan by themselves. | Next |
| 7 | `tabs` | Marketplace shown; the tab strip | Four groups of tabs | The line of each group from the help source (`{groups}`; a group whose tabs are all hidden is left out, the title then "Groups of tabs"): what it is for, then: Hover a tab for what it shows. | Next |
| 8 | `rows` | Marketplace shown, not computing; the first row, floats on an empty list | Rows are buttons | {click:row.search} a row at the Auction House to search what it needs. {click:row.menu} it for everything else: watch its price, make it a favorite, ignore it, see its price history. Hover it for how its numbers were worked out; buttons, boxes and dropdowns show their tips while you hold Shift. Variants: "show their tips on hover" with "Tooltips only while Shift is held" off; "{click:row.sticky} it for how its numbers were worked out" in place of "Hover it" with "Enable row tooltips" off (FRV-495). | Next |
| 9 | `picks-plan` | Picks selected by the tour; the summary line | Picks: your plan | Picks is the plan: the best ways to turn your gold into more, crafts, vendor goods and flips together. This line sums it up: what it needs and what it should earn. Each pick has its steps on a second line: what to buy, make and list. Variant for a plan without a pick: Picks is the plan: the best ways to turn your gold into more. It is empty for now, and the text in the list says why: Refresh makes it, and mostly it needs scans over about two hours, each 15 minutes to 8 hours after the one before (a longer gap does not count), to see what really sells. | Next |
| 10 | `picks-budget` | Picks; the budget row | The budget row | Invest: how much of your gold the plan may use, as a share or an amount. Profit: the least a pick must earn, as a share on each item or an amount for the whole pick. The number of picks is chosen for you. Change a value and press Enter: with Auto-refresh the new plan comes by itself, else click Refresh. Variant with "Let the plan choose the number of picks" off: "Picks: how many picks the plan may have." in place of the count chosen for you. | Next |
| 11 | `picks-refresh` | Picks; the Refresh button | When a new plan comes | Refresh makes a new plan. With Auto-refresh, the checkbox above it, new Auction House data, a changed filter and a new recipe make one by themselves. What you buy, craft or collect from the mail shows in the steps with the next plan, so click Refresh after it. Settings > General has each of them, also to have your mail, purchases, crafts and bags update the steps by themselves. | Next |
| 12 | `buy-go` | The marketplace shown, the Auction House closed; floats. Passed unseen at the Auction House, and while Buy is hidden in Settings > Tabs | Buy, at the Auction House | The marketplace's {tab:buy} tab is your shopping list, with prices checked live, so it shows only while the Auction House is open. Open the Auction House and, there, the marketplace ({key:FOREVERMARKET_TABLE}): the tutorial goes on by itself. Skip goes on to the sniper. | By itself when the Auction House opens; Skip passes the chapter |
| 13 | `buy-list` | Auction House open, Buy selected by the tour, not computing; the List dropdown | Buy: your shopping list | What to buy now: at first what the plan's picks need, each with the units still to buy and the most to pay. Choose another list here (Flips, Favorites, Watchlist), or type an item's name in the search box. Select a row to check its price live, or check all of them with Check all; the list stays while you buy. Variant for a plan without a pick, as on a first visit: What to buy now. The first list is the plan's: what its picks need, empty until Picks has one. Until then type an item's name in the search box and press Enter: the list shows what it finds. Select a row to check its price live, or check all of them with Check all; the list stays while you buy. | Next |
| 14 | `buy-listings` | Buy; the listings panel right of the list | Its listings, and the bar | {click:buy.select} a row: its listings show here, the cheapest first. In the bar below, set how many units you want and the most to pay for one: the listings they come from are marked, and the bar shows the total. {click:buy.buy} buys them: stackable goods all at once, gear one auction per click. Variant for a plan without a pick: it starts "{click:buy.select} a row once the list has one, for example from a search". | Next |
| 15 | `sniper-open` | Sniper window closed; `FFM: snipe` at the Auction House, else floats | The sniper | The sniper watches stackable goods you name (cloth, leather, herbs, ore) and lets you buy them the moment they are listed at or under your price. It spends gold, so read the next step before you scroll. Open it: click FFM: snipe, or {press:FOREVERMARKET_SNIPE}. | By itself when the window opens; Skip passes the chapter |
| 16 | `sniper-wheel` | Sniper window shown; the wheel light, the bubble beside the window | The mouse wheel buys | While this window is open at the Auction House, every step of your mouse wheel, anywhere on the screen, buys the newest offer at or under your price. This light says when. Hold Shift to scroll or zoom: Shift + wheel never buys. Close the window and the wheel is yours again. | Next |
| 17 | `sniper-add` | Sniper window shown; the add row | Add an item | Type an item's name or drag it here from your bags. Set the most you pay for one and how many at most (an item without that number buys nothing), then click Add. The sniper never pays more than your price. In the marketplace, {click:row.snipe} on a row of {tab:picks}, {tab:latest} or {tab:flips} adds what it buys. (The tabs by name: the tour comes here from Buy, where that click only links the item.) Variant with "Every sniped item needs max units" off: "and, if you like, how many at most" (FRV-506, FRV-495). | Next |
| 18 | `sniper-budget` | Sniper window shown; the budget row | The budget | Budget is the most the sniper may spend before it stops: half of the gold you have when this window opens, unless you set another share or an amount here. It starts again each time you open the window; uncheck "Automatically refresh budget" to make it one budget for the day. | Next |
| 19 | `done` | The marketplace's `?` while it is shown, else floats | That's the tutorial | The help page (the ? in the marketplace's title bar, or /ffm help) lists every tab, click, key and command; the gear next to it opens the settings. On any item in the game, {click:item.find} opens it in the marketplace and {click:item.history} shows its price history: Settings > General > Keybinds changes both. /ffm tutorial shows this tutorial again. Good luck at the Auction House! Variant with one of the two clicks not bound: without that sentence (FRV-902). | "Done"; a second button "Open help" |

- A step that needs a window waits silently while it is closed and never asks twice on screen; with a snapshot saved, the steps that need the Auction House are passed, so `/ffm tutorial` in the wild goes on at `open-table`
- **Skip** on a step that waits for a window passes every step right after it that needs that window: on `open-table` the Marketplace, Picks and Buy chapters, on `buy-go` the Buy chapter, on `sniper-open` the sniper's
- The three steps in the sniper window sit beside it, never on its banner, its list or a `Buy` button

---

## 5. One source, and the tests that keep it complete

### The source

A new file `core/Guide.lua`, right after `core/Core.lua` in the `.toc`: tables only, no frame and no client call, so the tests load it alone.

| Table | One entry per | Fields |
| ----- | ------------- | ------ |
| `FM.GUIDE.tabs` | Tab id of `FM.TableTabs` and list of Items | `text` (one line: what it is for), `needs` (optional: "Pawn", "the Auction House open") |
| `FM.GUIDE.groups` | Group of the tab strip | `text` |
| `FM.GUIDE.keys` | `<Binding>` of `Bindings.xml` | `key` (the default), `text` |
| `FM.GUIDE.clicks` | Click, modified click, mouse gesture or key the AddOn reads (the ids of section 1) | `where`, `keys` ("Shift+click"), `hint` (the short text of a tooltip's hint line), `text` (the help page's sentence), `tabs` for a row click |
| `FM.GUIDE.commands` | Word `/ffm` takes | `word`, `args`, `text`, `level` ("first", "more", "debug"), `alias` for a second word of the same command |
| `FM.GUIDE.sniper`, `.words`, `.steps` | Line | The help page's other sections |

### Who reads it

| Reader | Reads | In place of |
| ------ | ----- | ----------- |
| The help page | Everything | - |
| `/ffm` | `commands`: the dispatch looks the word up, `FM.HELP_LINES` is built from the entries | The `if` / `elseif` chain and the hand-written help list. It brings `/ffm` in line with the `SUBCOMMANDS` rule of [`addons/AGENTS.md`](../addons/AGENTS.md), which it predates |
| The row tooltips and the header tooltip | `FM.GuideHint(id, text)` builds a hint line as the entry's `keys`, a colon and its `hint` (or the caller's text where the line depends on the row) | The string literals in `RowHints`, `FM.UpgradeHints`, `FM.SellHints`, `FM.AuctionsHints`, `FM.CraftHint` and `ui/table/Frame.lua` |
| Settings > Tabs | `tabs[id].text` as each checkbox's tooltip | The ten sentences of `TAB_TIPS` in `ui/SettingsPanel.lua:201-212` |
| The default keys | `keys[binding].key` | The letters in `DEFAULT_KEYS` (`ForeverFreeMarket.lua:49`) |
| The sniper's `?` | `sniper` | Its local `HELP` |
| The tour | The placeholders of its texts, the group lines | - |

### The tests

`tests/foreverfreemarket/guide_test.lua`. The harness can do all of it today: tests already read Lua, XML-like text and the `.toc` as text (`shifttips_test.lua` lists every `FM.TableTip` call site with its kind; `picksrow_test.lua` takes the file list from the `.toc` and strips comments; `charsettings_test.lua` fails on a setting that is in neither of two lists).

| What exists | Fails when | How |
| ----------- | ---------- | --- |
| A tab or a list of Items | It has no entry in `tabs`, or an entry names a tab that is gone; a group has no line | The ids of `FM.TableTabs` and the `listOf` entries of `FM.TableUI.TAB_BY_ID` without `gearView` against the table, both ways (`tablelist_test.lua:355` walks the tabs the same way for their tooltips) |
| A key binding | `Bindings.xml` has a `<Binding>` without an entry, or the other way round; its `BINDING_NAME_` global is missing; the default key given is not the entry's | `Bindings.xml` read as text; `ForeverFreeMarket.lua` loaded as `keyline_test.lua` loads it |
| A slash command | A word has a handler and no entry, or an entry and no handler; `on` and `off` do not follow the bare entry or `help` is not last | The handler table's keys against `commands`, both ways |
| A hint line | It is written by hand: a string literal outside `core/Guide.lua` that starts with "Click:", "Shift+click:", "Shift+right-click:", "Ctrl+click:", "Alt+click:", "Right-click:" or "Right-click for", or with "LMB:", "RMB:" or "RMB for" since 1.199; or `FM.GuideHint` is called with an id that has no entry | A scan of the `.toc`'s Lua files as text |
| A modified click or mouse gesture in the code | A line that reads one carries no marker: `IsShiftKeyDown(`, `IsControlKeyDown(`, `IsAltKeyDown(`, `IsModifiedClick(`, `IsModifierKeyDown(`, `"RightButton"`, `"MiddleButton"`, `"OnMouseWheel"`, `"OnReceiveDrag"`, `"OnDoubleClick"`, `"OnKeyDown"`, `SetOverrideBinding`, `HandleModifiedItemClick`, `"SetItemRef"`, `"InsertLink"`, `UISpecialFrames`. The marker is a comment on that line, `-- guide: row.sticky` (several ids with commas) or `-- guide: none, <why>` for a check that is no gesture (a redraw when Shift changes) | The same scan, without `Libs/` and the shared `JimsForeverAddOns.lua` (its entries are marked `shared`); an unknown id fails too |
| An entry of `clicks` | No marker and no `FM.GuideHint` call names it (an orphan, unless it is `shared`), or a tab with rows is named by no plain-click entry | The same scan; `FM.TableTabs` |
| A tour text | It names a key, click or tab that has no entry | The placeholders of `FM.TOUR_STEPS` (in the tour's own test) |

- **What the scan cannot see:** a new meaning added under a check that is already marked (a new branch of `OnRowClick` for one tab). The marker's ids on that line are what a reviewer reads; the rule below asks for the entry
- **The tests pin today's texts:** `upgradestab_test.lua`, `snipeoffer_test.lua`, `openrecipe_test.lua` and `auctionscancel_test.lua` compare exact hint strings, so the move into the source keeps every text as it is
- **A test that builds the marketplace window is not needed for any of this.** When this was written the stubs could not build it; since FRV-168 they can: [`tests/lib/ui_stubs.lua`](../tests/lib/ui_stubs.lua) gives the frames, templates and globals the files of `ui/table/` read, and [`tests/foreverfreemarket/touranchors_test.lua`](../tests/foreverfreemarket/touranchors_test.lua) builds the marketplace, the Auction House's buttons and the sniper window with them to prove every tour step's anchor on screen

### The rule

A ticket that adds, renames or removes a tab, a key binding, a modified click, a mouse gesture or a slash command of ForeverFreeMarket updates `core/Guide.lua` in the same change; `tests/run.sh` fails while an entry is missing. The line goes into three places with the ticket that creates the file (a rule cannot name a file that does not exist, and a change of the root `AGENTS.md` or the flow document is a change of the rules, with its full review):

- the root [`AGENTS.md`](../AGENTS.md#tests-and-documentation), Tests and Documentation: the help source next to the tests, the README and the inventory as the fourth thing a change can owe
- [`ai-development-flow.md`](ai-development-flow.md#issues), Issues: the same in what a ticket's acceptance criteria ask for
- [`addons/ForeverFreeMarket/AGENTS.md`](../addons/ForeverFreeMarket/AGENTS.md): the file in the inventory, with the marker's form

---

## 6. Tickets

All under the Epic FRV-156, label `forever-marketplace`, for Opus. The order is the `Blocks` links; the help page ships first and the tour after it.

| # | Ticket | What | Release |
| - | ------ | ---- | ------- |
| 1 | FRV-448 (new) | The help source `core/Guide.lua` with every entry of section 1, `/ffm` dispatched from it, the tests for tabs, key bindings and commands, the rule in the three guides | Needed |
| 2 | FRV-449 (new) | The help page, its `?` in the marketplace's and the sniper's title bar, `/ffm help`, First steps with marks | Needed |
| 3 | FRV-450 (new) | The hint lines read the source; the scan test for hand-written hints and for modified clicks without a marker | May follow the release |
| 4 | FRV-159 (revised) | The tour's step table, rules and saved state (`core/Tour.lua`), texts with placeholders | Needed |
| 5 | FRV-160 (revised) | The bubble (`ui/Tour.lua`), placement, `/ffm tour show`, `/ffm tour check` | Needed |
| 6 | FRV-161 (revised) | The tour runs: start, stop, wait, resume; `/ffm tour`; the settings button; `welcome` and `done` | Needed |
| 7 | FRV-162 (revised) | Chapter Auction House: `go-to-ah`, `ah-buttons`, `first-scan`, `open-table` | Needed |
| 8 | FRV-163 (revised) | Chapters Marketplace and Picks: `table-intro`, `tabs`, `rows`, `picks-plan`, `picks-budget`, `picks-refresh` | Needed |
| 9 | FRV-167 (revised) | Chapter Sniper: `sniper-open`, `sniper-wheel`, `sniper-add`, `sniper-budget` | Needed |
| 10 | FRV-168 (revised) | The test that builds the windows under the stubs and proves each step's anchor is on screen | May follow the release |
| 11 | FRV-495 (new, 2026-12-11) | The final pass before the release: every step and help entry against the AddOn as it then is, the Buy chapter (`buy-go`, `buy-list`, `buy-listings`) | Needed |
| - | FRV-165 (closed) | The Picks chapter: its three steps are in FRV-163 | - |

- **Links:** FRV-448 blocks FRV-449, FRV-450 and FRV-159; FRV-449 blocks FRV-161 (the last step points at the `?`); FRV-159 > FRV-160 > FRV-161 > FRV-162, FRV-163, FRV-167 > FRV-168 as before
- **If the release cannot wait for the tour:** FRV-448 and FRV-449 alone give a new player the first steps, every tab, click and command, and the sniper's warning one click away. The tour then follows in an update
- **Not filed again:** the empty-state and first-run texts of FRV-408 (FRV-414 to FRV-427), the player README (FRV-430), the Auctionator texts (FRV-432, FRV-434), the release scenes in the game (FRV-439)

---

## Not determined

- **Nothing here was seen in the game.** The bubble on `GlowBoxTemplate`, its strata against the sniper's wheel catcher and the window priorities, and the help page's layer are read from source; the tickets' scenes are their proof
- **Whether an item tooltip redraws when Shift is pressed while it is open** (`ui/Tooltip.lua` has no `MODIFIER_STATE_CHANGED` handler): the help page's line for `item.shift` says "hold Shift, then point at the item" until that is known
- **The order in which one Esc closes several open windows** is Blizzard's (`CloseSpecialWindows`), not the AddOn's
- **Which further stubs a test needs to build the marketplace window** beyond the first failure at `ui/table/Frame.lua:75`: only that failure and the 28 missing globals were measured
- **The words' definitions** are not written here: the ticket of the help page takes each from the header tooltip that defines it today
