local _, FM = ...

-- Sniper (/ffm snipe, the "FFM: snipe" button at the Auction House, Shift-click or the row menu in the market table).
--
-- While the snipe window is open at the AH, the sniped commodities are searched one after another
-- (C_AuctionHouse.SendSearchQuery, the next one as soon as the AH's own throttle is ready again, FRV-715). Units of other
-- sellers at or under an item's price that fit the budget (and its "buy at most") become a "hit"; a hit lives until
-- its item's next search result replaces or clears it, at most 30 s (FRV-40), one that came without a search (below) at
-- most 10 s. Every mouse wheel step anywhere on
-- screen buys the newest hit (FRV-82: an invisible full-screen frame above every window takes the wheel, so no
-- window scrolls; where the game does not take that as a hardware event, the override bindings that click a hidden
-- button do it, which only fire where no window takes the wheel); the Buy button of a row buys that row's hit
-- (FRV-40, FM.SnipeBuyRow; a call the game blocks from it turns the buttons off until /reload). With Shift held the
-- wheel never buys (FRV-374): the catcher hides, so the window under the cursor scrolls, the hidden button ignores
-- its click, and Shift + wheel without a keybinding of its own gets the plain wheel's action (camera zoom):
--   1. StartCommoditiesPurchase(itemID, qty)   HasRestrictions: only from that click, never in combat
--   2. COMMODITY_PRICE_UPDATED brings the server's quote. It is confirmed at once, at its own total, when that is at
--      most the hit's cap: what its units cost at the dearest prices at or under yours that the search showed
--      (FM.SnipeCap, FRV-612: the server may give any mix of those offers, not only the cheapest ones; until 1.164 its
--      total had to be at most the cheapest ones' and a cheaper quote was refused once, FRV-373), or when all its units
--      cost one price at or under yours (FRV-620: units the search did not show, its list lags at times), its unit price is
--      not above yours, it is the quote of this purchase (below), and it fits the units left, the budget and your
--      gold; everything else is cancelled. A hit's units are sized so that their cap fits the budget
--   3. COMMODITY_PURCHASE_SUCCEEDED / COMMODITY_PURCHASE_FAILED end it
-- For SHADOW_KEEP after a purchase the AH's answers may still list the units it took (FRV-613): while a price shows
-- exactly the units it showed before the purchase, those bought come off that row before a hit is sized (S.shadow).
-- Only a purchase whose quote was what the hit's rows cost says which rows it took; any other leaves no note.
-- A quote that got dearer than your price tells how many of the units are really there (FRV-614, scan/SniperQuote.lua):
-- the AH's search can show units the server no longer sells (just bought, or held by another buyer's purchase), and the
-- server fills a purchase with dearer units only when the ones at or under your price ran out. The item's note keeps the
-- rest out of its hits for 20 s, longer each time it is proven again, and a hit of the units that are there is ready for
-- the next wheel step without a search. After a purchase with units left in the item's last answer a hit of those is
-- ready the same way (FRV-615); both live READY_KEEP, or until the item's next answer.
-- A failure prints its line once per item, reason and offer (FRV-373). Nothing pauses an item by itself (FRV-482), and
-- no offer is left out for longer than its note lasts (FRV-616: the ghost listings of 1.139 to 1.167 are gone).
-- Every failure, and the AH's error events while sniping, go into R.snipe.log (the last 100) with the
-- quote's numbers; every purchase attempt, the ones that bought too, into R.snipe.times (FRV-611) with the time of each of
-- its steps, next to what the searches after it listed (FRV-716) and the pace of the searches (FRV-715)
-- The search pace (FRV-715): the AH takes the next message a fixed wait after its last answer, 0.32 to 0.52 s in the
-- measured bursts (FRV-617), so one message takes about 0.45 to 0.75 s. IsThrottledMessageSystemReady and
-- AUCTION_HOUSE_THROTTLED_SYSTEM_READY say when that is over, and the next search leaves then; SEARCH_GAP is only a floor
-- under the shortest wait. Blizzard's documentation restricts search queries to 100 calls a minute, so a row of fast ones
-- goes over to one every 0.63 s (FM.SearchAllowed, scan/SearchQueue.lua). When the AH objects (a message dropped, its
-- error IsBusy) searches are SLOW_GAP apart, as they were until 1.199, until the AH closes
-- Which item is searched next (FRV-615): purchases and searches share those messages. A hot item (a hit, a purchase or a refused quote of it within HOT_KEEP) gets every second search, several of
-- them in turn, and the one right after its purchase unless a hit of it is ready; the other sniped items share the rest.
-- Watched items and the Sell tab's search wait while an item is hot, as do the other sniped items while purchases follow
-- each other without a break, each at most HOT_HOLD at a time. And when a hit appeared less than HIT_YIELD ago while you
-- scroll, no search goes out, so the purchase is the next message
-- Only one purchase is in flight at a time and a hit is used once; the next search finds what is left.
-- While Blizzard shows the Buy page of a sniped commodity, only that item is searched (every search of another
-- item would empty the page's list), every 2 s; on the Sell page and another item's Buy page sniping pauses.
-- Setting a snipe looks at the results the client already holds for the item, so a hit needs no new search.
-- Watched items (FRV-151, trade/Watch.lua) join the round while "Check watched items while the sniper window is open"
-- (watchLiveCheck) is on and the marketplace is: one per round after the sniped items, the next in the following round
-- (the round grows by one search); with nothing to snipe one about every 2 s. Not a paused watch, not an item its snipe
-- searches anyway; an item sold per auction too (nothing is bought: SendSellSearchQuery, as the Sell tab's). They wait
-- while a hit waits for the wheel, on any Blizzard Buy or Sell page and on its Auctions tab (a search answer replaces
-- those lists), besides everything that holds the sniper's own searches; once they waited HOT_HOLD for a hot item one of
-- them goes also while a hit waits (FRV-615). scan/Search.lua reads their answers like any
-- search's (the watch's check, its notification), logged once per 10 minutes per item like a sniped item's.
-- The server's quotes and answers carry no item, so nothing new starts while an older one could still arrive:
-- after a purchase that got no quote, after a confirm that got no answer, and while Blizzard's buy window is open
-- (whose answers are never taken for ours). Whose quote it is (FRV-612): scan/AHTraffic.lua tells of every
-- StartCommoditiesPurchase of the client. One that is not the sniper's own (Blizzard's window, another AddOn) while its
-- purchase waits for the quote or a confirm ends that purchase, without a confirm and without a cancel (the pending
-- purchase is the other caller's now); and nothing of the sniper's starts until that start is answered, at most
-- QUOTE_TIMEOUT (S.foreign). A quote's unit price is its total divided by the units asked, rounded down (so in all 107
-- quotes of the maintainer's logs): one for which that does not hold is another purchase's and is never confirmed.
--
-- Budget, per character (R.snipe.budget[name]), one for all items together (FRV-42; until 1.25 an item could
-- have its own % of base instead, that mode is gone):
--   base   your gold when the budget was last refreshed: the first sniping after the daily reset, the window's
--          refresh button, and every opening of the window while "Automatically refresh budget" is on (FRV-94)
--   total  gold the sniper spent since then (what counts against the budget)
--   day    gold the sniper spent today, spent[key] and units[key] per item: a refresh keeps them, only the daily
--          reset zeroes them (FRV-94; until 1.34 Reset dropped them with the budget)
--   all items together may spend snipeUniversalPct % of base, or the manual amount (snipeManual, FRV-94), then
--   sniping stops; it also never takes your gold under base minus that (the floor), whatever the bookkeeping says
-- Buy at most N units of an item (FRV-43; optional until FRV-506): saved[key].n = N. saved[key].got = units bought since the count
-- was last reset, with or without a number (paid = what they cost; the window's "Bought now", FRV-128). A hit never
-- takes more than N - got; an item at N is done: not searched, never bought. Since 1.43 (FRV-128) a new number or
-- price keeps the count (190 of 200 bought, 300 set: 190 of 300); it starts again only on a reset (the window's
-- Refresh, FRV-153: 180/12 -> 0/12, the limit kept; until 1.45 the x by "max units", which also cleared the limit) or
-- when the item is added to the list (again). The market table's Shift+click adds a pick's units to the limit and
-- keeps the count, its Shift+right-click sets the limit and starts the count again (until 1.42 a new number, typed
-- or from the table, started it again). The daily reset doesn't touch it.
-- Require max units (FRV-506, Settings > Sniper, snipeRequireUnits, on by default; until then an item without a number
-- bought what the budget allowed: 10 Fel Hide for 70g each from one Shift+click): while it is on an item without a
-- number waits for one, like a paused item (not searched, no hit, never bought; its row says "set max units"), but it
-- is neither removed nor paused, and one chat line names such items at the first start of sniping in a session. No path
-- adds an item without one then: the window's Update with an empty max units refuses, and an item without a plan (the
-- table's Shift+click and Snipe entry of a row that sends no units, a watch's "Snipe at", a pick without AH purchases)
-- goes by "After adding an item without a plan to the sniper" (snipeNoPlan): the Amount dialog (ui/sniper/Amount.lua,
-- FM.SnipeAskAmount; Enter adds it with that number), added and the window opened with its max units focused, or, only
-- with the requirement off, added without a number as before. A pick's purchases always carry their units.
-- A purchase's total and units are counted the moment it is confirmed and only given back when the server
-- reports that it failed; when no answer comes at all, they stay counted (better too careful than too much spent).
-- Until its answer the purchase log has no line of it: FM.SnipeInFlight tells the plan (FM.PickBuysLeft, FRV-608), so a
-- click in that moment does not add its units a second time.
-- Paused (FRV-101, saved[key].paused, the window's pause button): the item stays in the list with its price, its
-- "buy at most" and what it bought, but it is not searched, has no hit and is never bought until it is resumed. The
-- pause is saved, so it outlasts closing the window, a /reload and a relog; an item added to the list starts unpaused.
-- Only you pause an item (FRV-482): the pause the sniper set itself from 1.102 to 1.138 (FRV-373, saved[key].pauseWhy =
-- its reason) is lifted at the first read of the saved data; a pause without pauseWhy is yours and stays.
--
-- Which picks an item is sniped for (FRV-143): a pick sent from the market table is traced by its item key and the time
-- of its plan (FM.trade.pickAt). saved[key].picks[pickKey] = { n = units still to buy for that pick, at = its plan }
-- and saved[key].tracedMax = the most its picks may still buy together (what they were sent with less what was bought
-- for them), both as of tracedGot (the item's got then); what was bought since is taken off the picks (TracedNow), within
-- one price in proportion. The rest of the limit is yours (a number set in the window, or units of an item sniped before a pick
-- came). Two things change a traced pick's units (FRV-608):
--   * a click on the pick (Shift+click, the menu's "Add plan to sniper") tops it up: the sniper then still buys for it
--     what the plan shown still has to buy of the item for it (the market table sends that number,
--     ui/table/Tooltips.lua ClickUnits; Topped in Targets.lua). Its entry, its sent, tracedMax and the limit grow by what was
--     short, and the chat says how many; nothing short = nothing added ("Already sniping"). Until 1.157 the plan's time
--     alone decided that, so a pick the follow below had left short could not be filled by any click
--   * a new plan, an amount you set or a purchase by hand (FM.SnipeFollowPlan): each traced pick that is in the plan
--     gets the units its plan buys now, but the picks of an item together never more than tracedMax (Capped), so no
--     gold is spent you did not click for. It may leave a pick short, also at 0 (a done row of an older plan whose pick
--     the new plan buys for again): the pick stays traced and the next click fills it. Only units of a pick's that are
--     gone from your bags raise it (FRV-739, entry.lost: those it was raised by already), and those an AH search gives a
--     flip pick (FRV-1124, FM.SnipeGrow in List.lua). The cap was the guard for
--     purchases in your mail, which no plan counted before FRV-309 (review rounds 1 to 3)
-- A pick in the plan that no longer buys the item needs none; one the plan does not show (another filter, a profession
-- you look at) stays as it was. The limit is Bought now + your part + the picks' units, and a done row that gets units
-- keeps its count (4 / 4 becomes 4 / 9); only Shift+right-click starts it again. A number set by hand, a reset or the
-- item added to the list again drops the trace. An item that is not in the list is a new one: the number it had when it
-- was removed is not its number (FRV-608: a cleared item sent without units came back with it and was bought twice);
-- only the window's form shows it again before you add.
-- A pick belongs to the character that sent it (FRV-169): the list is the realm's, a plan is one character's (its
-- bags, bank, gold and recipes), so FM.SnipeFollowPlan follows only the picks of the logged-in character, and the
-- same pick sent by another character is a pick of its own (its own entry, its units add up like two picks needing
-- one material). saved[key].picks[id] = { n, at, char, pick, sent, lost, p }: id = the pick's key .. "@" .. the character; an
-- entry saved before 1.46 has the pick's key as its id and no character: it is followed as before and becomes the
-- character's whose plan or click first changes it. sent (1.48, review round 2 of PR 73) = the units the pick was
-- given when its at was set (a click, a follow) and what clicks of that plan added since (FRV-608), kept while the trace
-- is written again within that plan, so sent less what it still has is what the sniper bought for it under that plan
-- (FM.PickBuysLeft hands those purchases out in plan order, ui/table/Tooltips.lua ClickUnits); an entry without it
-- (saved before 1.48) counts as nothing.
--
-- What a unit may cost (FRV-927; until 1.225 one price per item, the last click's, so a material two picks share was bought
-- for both at it): each pick's units at the price the pick was sent with (its entry's p; an entry saved before has the
-- item's), your part at the item's (saved.p; the last click's where nothing of the limit is yours). FM.SnipePrices lists them.
--   * a hit starts at the lowest price, whose offers are for everything the item still buys; only when nothing is there to
--     buy it goes to the next price, for the picks that pay it (MakeHit), so a purchase has one price
--   * units bought come off the picks that pay their price, the lowest such price first; those bought above the lowest one
--     are remembered with their price until the trace is written again (saved.dear)
--   * a new plan hands what you hold to its picks in its own order, whatever it cost: no price gets more units by that than
--     clicks asked for at it and are not bought yet (saved.asked, Priced.Follow); a click on the pick does
--   * a price typed in the window (another than the one it shows), or sent without units, is every unit's (Priced.One)
--
-- A purchase the server refuses gives its units back to the picks it was made for (UncountUnits, GiveBack), also when a new
-- plan came while it waited (FRV-928): that plan counted them as bought and asked nothing for the pick, which stays in the
-- trace at 0 until the answer; after it the plan shown says what the pick needs (FM.SnipeFollowShown).
--
-- R.snipe = {
--   list   = { key, ... }                              sniped items, in the order they were added
--   saved  = { [key] = { p = copper, n, got, paid, paused, picks, tracedGot, tracedMax, traceId, dear, asked } }  price,
--                                                      "buy at most", kept after removal (its count starts again when
--                                                      it is added again); paused = true while it is paused (FRV-101);
--                                                      picks and tracedGot, tracedMax: the picks it is sniped for
--                                                      (FRV-143), each with its character (FRV-169) and, since 1.226,
--                                                      its price p (FRV-927); then also dear and asked = { [copper] =
--                                                      units }, both only while the picks have several prices: what was
--                                                      bought above the lowest one since tracedGot, and what clicks
--                                                      asked for at each price and was not bought by then
--                                                      (the pct of an item from before 1.25 is left unused; pauseWhy,
--                                                      1.102 to 1.138, goes with the pause it marked: FRV-482)
--   budget = { [character] = { base, since, reset, total, day, spent = { [key] = copper }, units = { [key] = n } } }
--   log    = { line, ... }  the last LOG_MAX failures and AH errors while sniping (FRV-373), oldest first:
--            "t,f,key,qty,expected,minUnit,unit,total,quoteMs,searchAge,hitRows,searchRows,why" a failed purchase
--            (t epoch seconds; qty the units asked; expected what the hit's rows cost, minUnit its cheapest unit;
--            unit and total the server's quote, empty without one; quoteMs from the start to the quote; searchAge
--            seconds from the search answer the hit came from to the quote or the failure; hitRows and searchRows
--            "unit:qty/..." the hit's rows and the first 5 rows of others in that answer; why the reason, may hold
--            commas: the rest of the line), "t,e,browse" AUCTION_HOUSE_BROWSE_FAILURE, "t,e,error,<n>"
--            AUCTION_HOUSE_SHOW_ERROR (Enum.AuctionHouseError); "t,g,..." and "t,r,..." are ghost listings found and
--            judged again by 1.139 to 1.167 (FRV-482), nothing writes them any more (FRV-616)
--   times  = { line, ... }  the timing log (FRV-611), its last TIMES_MAX lines, oldest first: purchase attempts, successes
--            too, AH errors while sniping, the answers after a purchase or a refusal (FRV-716) and the search pace (FRV-715);
--            a field is empty when its step did not happen:
--            "t,a,key,qty,price,expected,cap,unit,total,result,from,searchMs,hitMs,quoteMs,confirmMs,answerMs,quoteEvents,
--            answerEvents,requests,sinceBought,between" an attempt, written when it ends (t epoch seconds then)
--              qty the units asked, price your price per unit, expected what the hit's rows cost, cap the most a quote
--              for them may cost unless all its units cost one price at or under yours (FRV-620: a "bought" line may have
--              a total above its cap), unit and total the server's quote
--              result "bought", a key of WHY (below: "dearer", "gone", "noQuote", ...), "noAnswer" (confirmed, no answer
--              within CONFIRM_TIMEOUT), "blocked" (the game blocked a call), "error" (a call failed) or "stopped" (a
--              change of yours, sniping stopped)
--              from what it started from: "s" a search answer, "q" the units a refused quote left (FRV-614), "p" the
--              units left after the last purchase (FRV-615)
--              searchMs the sniper's own search sent to its answer (empty for another caller's search, and for "q" and
--              "p", which have none), hitMs that answer, for "q" and "p" the moment their hit was made, to
--              StartCommoditiesPurchase, quoteMs start to quote, confirmMs quote to
--              ConfirmCommoditiesPurchase (the last one), answerMs confirm to the server's answer
--              quoteEvents and answerEvents the AH's throttle events from the start to the quote and from the confirm to
--              the answer (or to the attempt's end), "q0/s310/r880": q queued, s sent, d dropped, r response received,
--              y system ready, each with its milliseconds
--              requests every AH request that went out during the attempt, whoever sent it, by kind, "search:1/buy:2"
--              (KINDS in scan/AHTraffic.lua; the sniper's own start and confirm count as buy). The sniper's cancel that
--              ends an attempt comes after it: the next attempt's between has it
--              sinceBought seconds from the sniper's last purchase of the item to this start, empty beyond SINCE_MAX
--              between (1.200, FRV-716; a line before it ends with sinceBought) what went on from the end of the attempt
--              before, of any item, to this start, "requests;events" in the form of those two fields, the milliseconds since
--              that end: "search:1/cancelBuy:1;r101/q374"; ";" alone = nothing, empty = no attempt ended in the BETWEEN_MAX
--              before this start
--            "t,l,key,what,ms,prices,listed,before,bought,shadow,note,own" (1.200, FRV-716) a search answer of an item within
--            SINCE_MAX of the sniper's last purchase of it or the server's last refusal, whichever came later:
--              what "bought", or the refusal: "dearer" (a refused quote), "gone", "noValid", "failed", "faster" (WHY), ms the
--              milliseconds since
--              prices the unit prices of the units it bought or asked for, cheapest first ("90/95"); in the same order, one
--              number per price: listed the units of others this answer lists there, before those the answer it was made from
--              listed, shadow those StillListed took off as just bought (FRV-613)
--              bought all units bought, empty for a refusal; note 1 while the item's note of a refused quote holds (FRV-614),
--              else 0; own 1 for the answer to the sniper's own search, 0 for another caller's
--            "t,p,searches,gapMs,answerMs,dropped,busy,slow" (1.200, FRV-715) the sniper's searches since the last such line,
--            watched items' too, written when sniping stops and as the next search leaves after PACE_SEARCHES of them: how
--            many, the median milliseconds from one leaving to the next (whatever came between them) and from one leaving to
--            its answer, the messages the AH dropped and its IsBusy errors meanwhile, slow 1 while searches are SLOW_GAP apart
--            "t,e,browse,kind,ms" and "t,e,error,<n>,kind,ms" the two errors of log, with the kind of the last request
--            before it (empty for none) and the milliseconds since
-- }

-- Split by responsibility into scan/sniper/*.lua (FRV-1071; one scan/Sniper.lua until 1.229.6), loaded in the .toc's order:
-- Base (this file: this overview, constants, the state S, the saved list and an item's price, units and pause), Targets
-- (the picks an item is sniped for, what a unit may cost), Budget (gold and counted units), List (what changes the list),
-- Search (what is searched next, and when), Hits (what an answer offers), Buying (from the click to the server's answer,
-- the mouse wheel), Control (start and stop, what the window shows). The files share their top-level locals as fields of
-- FM.SniperScan (SN): each file takes what it needs from the files before it at its top and hands on what the files after
-- it use at its end. What changes while the sniper runs is in S, one table for all of them. Three functions are called by an
-- earlier file than the one that makes them, through a local function of the same name there: CancelBuy and Evaluate
-- (List.lua), FollowShift (Search.lua)

FM.SniperScan = {} -- the files of scan/sniper/ share their top-level locals here
local SN = FM.SniperScan

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_remove = table.remove

local DEFAULT_PCT = 50
local MAX_UNITS = 99999        -- the largest "buy at most" (the window's box takes 5 digits)
local TICK = 0.1               -- seconds between two looks at the search queue
local SEARCH_GAP = 0.3         -- at least this long between two searches: under the AH's shortest wait, which paces them up to FM.SearchAllowed (FRV-715)
local SLOW_GAP = 0.65          -- the same once the AH dropped a message or was busy, until it closes
local PACE_SEARCHES = 200      -- the timing log gets a line of the search pace after this many searches
local PAGE_SEARCH_GAP = 2      -- on Blizzard's Buy page of a sniped item: its list jumps to the top on every search
local RESULT_TIMEOUT = 3       -- a search without results in time is given up
local HIT_MAX_AGE = 30         -- an older hit is not bought (FRV-40, 8 s before): the next search of its item replaces it
local BOUGHT_SHOW = 3          -- the banner names a purchase this long
local QUOTE_TIMEOUT = 5        -- the server's quote has to arrive within this
local QUOTE_HOLD = 30          -- a purchase cancelled before its quote came: no new one until it comes or this passed
local CLICK_QUOTE_TIMEOUT = 10 -- click-confirm mode: how long a quote waits for the next wheel step
local CONFIRM_TIMEOUT = 15     -- no answer after confirming: the gold stays counted in the budget
local ORPHAN_HOLD = 60         -- no new purchase while a confirm without answer is younger than this
local ORPHAN_KEEP = 300        -- a confirm without answer still gets the next answer for this long
local MAX_UNANSWERED = 2       -- this many confirms in a row without answer stop sniping
local MAX_NO_QUOTE = 2         -- this many purchases in a row without a quote stop sniping
local SAVE_GAP = 600           -- the market log keeps one search record per sniped item per 10 minutes
local PAIR_GAP = 0.25          -- a binding can send down and up for one wheel step: the up is skipped
local WATCH_IDLE_GAP = 2       -- with nothing to snipe, a watched item about this often (FRV-151)
local SHADOW_KEEP = 10         -- this long after a purchase the AH's answers may still list its units (FRV-613)
local READY_KEEP = 10          -- a hit made from a refused quote or after a purchase lives this long (FRV-614, FRV-615)
local HIT_YIELD = 0.6          -- no search this long after a hit appeared while you scroll: the purchase goes first (FRV-615)
local WHEEL_RECENT = 1         -- you scroll: the last wheel step was at most this long ago
local HOT_KEEP = 10            -- an item is searched first this long after its last hit, purchase or refusal (FRV-615)
local HOT_HOLD = 30            -- what waits while an item is searched first gets a turn after this long
local LOG_MAX = 100            -- R.snipe.log keeps this many lines (FRV-373)
local LOG_SEARCH_ROWS = 5      -- the rows of the search answer a log line keeps
-- R.snipe.times keeps this many lines: about 400 attempts (FRV-611) with the answers after them (FRV-716; in the bursts of
-- FRV-617 at most 18 searches per attempt fell within SINCE_MAX of one, not all of them of its item)
local TIMES_MAX = 6000
local SINCE_MAX = 60           -- a line there names the item's last purchase or refusal when it is at most this old
local BETWEEN_MAX = 10         -- and what went on since the attempt before when that ended at most this long ago (FRV-716)
local BUTTON_NAME = "ForeverMarketSnipeBuyButton"

-- Why a purchase did not happen, as its chat line says it; its key is the attempt's result in R.snipe.times (FRV-611)
local WHY = {
    noValid = "no valid price from the server",
    dearer = "it got dearer than the offers at your price, someone was faster",
    gone = "the offer is gone",
    failed = "the purchase failed",
    faster = "someone was faster (gold not spent)",
    blizzard = "Blizzard's buy window is open",
    other = "another window started a purchase",
    stray = "the server's price is not for these units",
    noQuote = "no price from the server",
    noStep = "no wheel step to confirm it",
    expired = "the server's price offer ran out",
    combat = "combat",
    paused = "you paused it",
    noUnits = "it has no max units",
    price = "above your price",
    left = "more units than it still has to buy",
    refreshed = "the budget was refreshed",
    budget = "over the budget",
}
local RESULT = {} -- [a reason's text] = its key
for result, text in pairs(WHY) do RESULT[text] = result end
-- The reasons that are the server refusing the offers shown: the item is searched again first (FRV-615). Your own state is
-- not one (a pause, the budget, another window's purchase, a missed wheel step, combat), nor a quote that is not the
-- purchase's or "no price from the server" (which has MAX_NO_QUOTE)
local REFUSED = { [WHY.noValid] = true, [WHY.dearer] = true, [WHY.gone] = true, [WHY.failed] = true,
    [WHY.faster] = true }
-- The AH's error for too many messages (FRV-715)
local IS_BUSY = Enum and Enum.AuctionHouseError and Enum.AuctionHouseError.IsBusy or 7

-- The sniper's searches since the last line of their pace (FRV-715): n sent, last = when the last one left, gaps and
-- answers in seconds, the AH's dropped messages and IsBusy errors
local function NewPace()
    return { n = 0, gaps = {}, answers = {}, dropped = 0, busy = 0 }
end

local S = {
    active = false,  -- the window is open at the AH
    halted = nil,    -- why sniping stopped by itself (the game blocks it, the server does not answer)
    next = 1,        -- round robin position in the list
    waiting = nil,   -- search in flight: { itemID, key, sent }
    lastSent = 0,
    hits = {},       -- [key] = { key, itemID, qty, total, cap, top, reach, rows = { { unit, qty, listed } }, shown, t,
                     -- keep, from, possible, ... } (rows the units it takes, shown every offer at the price, for the cap;
                     -- reach the dearest price the cap counts; see MakeHit)
    seen = {},       -- [key] = { min = cheapest unit of others, units = units at or under the price, short, t }
    answer = {},     -- [itemID] = GetTime() the sniper sent the search whose answer the client holds for it, false
                     -- for an answer to someone else's search (R.snipe.times)
    answeredAt = {}, -- [itemID] = GetTime() that answer came (R.snipe.times)
    answerNo = {},   -- [itemID] = how many answers came for it: whether the results the client holds are the picture's
    picture = {},    -- [key] = the item's last answer (FRV-614): { rows = every row of others, one per price, t, no, itemID,
                     -- sent, answeredAt, bought = units bought since of which the rows are not known, boughtAt }
    shadow = {},     -- [key] = { [unit] = { n = units bought there, shown = units listed there before, t } }: what the AH's
                     -- answers may still list (FRV-613)
    boughtAt = {},   -- [key] = GetTime() of the sniper's last purchase of it (R.snipe.times)
    deal = {},       -- [key] = { t, what, rows, qty } its last purchase or refusal, for the answers after it (R.snipe.times)
    ended = nil,     -- { at, mark } when the last attempt ended, for what went on until the next (R.snipe.times)
    pace = NewPace(), -- the searches for the pace line (R.snipe.times)
    slow = nil,      -- true once the AH objected to the pace: searches SLOW_GAP apart until it closes (FRV-715)
    hot = {},        -- [key] = GetTime() of its last hit, purchase or refusal: searched first for HOT_KEEP (FRV-615)
    first = nil,     -- the item whose purchase just ended: the next search is its own
    lastKey = nil,   -- the sniped item searched last: while it is hot one other search goes now
    searchedAt = {}, -- [key] = GetTime() of its last search (several hot items take turns)
    held = {},       -- [what] = GetTime() since when "other" snipes, "watch"ed items or a "request" wait for hot ones
    stale = {},      -- [key] = true after a purchase the server refused, until the next answer for the item: the results
                     -- the client holds still show the units it did not have (EvaluateHeld, FRV-608)
    kind = {},       -- [key] = "item" when the AH sells it per auction (not a commodity)
    buy = nil,       -- the purchase in flight, see SnipeBuyClick
    buyId = 0,
    orphans = {},    -- confirmed purchases whose answer did not come in time, oldest first
    unanswered = 0,  -- confirms in a row without answer
    noQuote = 0,     -- purchases in a row without a quote
    quoteHold = 0,   -- GetTime() until which a late quote of a cancelled purchase may still arrive
    foreign = nil,   -- { n, at } the purchases other callers started (the last one then) and the server has not answered
    calling = nil,   -- "start" / "confirm" while that purchase call runs (blocked calls report during it)
    lastSave = {},   -- [key] = GetTime() of the last market log record while sniping
    countSet = {},   -- [key] = how often its count started again this session (a purchase counted before is not taken back)
    wheelAt = nil,   -- GetTime() of the last wheel step that reached the sniper (the window's light, FRV-128)
    bindWanted = nil, -- binding change waiting for the end of combat
    wheel = nil,     -- true while a wheel step on the catcher runs (a purchase call the game blocks then turns it off)
    button = nil,    -- true while a row's Buy button runs (FRV-40; a blocked purchase call turns the buttons off)
    buttonOff = nil, -- the game blocked a purchase call of a Buy button: only the wheel buys until /reload
    bought = nil,    -- { text, t } of the last purchase, for the banner (FRV-40)
    roundStart = nil, -- GetTime() of the first search of the round running now, and its searches so far
    roundDone = 0,    -- the items searched in it, each counted once (roundSeen)
    roundSeen = {},
    roundTime = nil,  -- seconds the last full round over the searchable items took (the banner's "a round takes")
    watchNext = 1,    -- round robin position in the watched items (FRV-151)
    watchSent = 0,    -- GetTime() of the last search of a watched item
    watchAgain = nil, -- the watched item whose turn sent nothing: it gets the next one, in the middle of a round (FRV-1267)
    watchAsked = {},  -- [itemID] = GetTime() of the sniper's last search of it as a watched item (its log, below)
    fails = {},       -- [key] = { qty, expected, said } its last failure, whose chat line was said (FRV-373)
    soundAt = { Offer = {}, Purchase = {} }, -- [kind][key] = GetTime() of its last sound of that kind (FRV-560)
    shift = nil       -- Shift was held at the last look (FRV-374): the sniper window's list follows a change
}
FM.snipeState = S

local function Refresh()
    if FM.RefreshSnipe then FM.RefreshSnipe() end
    if FM.UpdateAHButton then FM.UpdateAHButton() end
end

local function Name(key)
    return FM.GetName(key)
end

-- A purchase's and a plan change's chat line: "Chat lines for purchases and plan changes" (Settings > Sniper > Purchases,
-- FRV-595) off, the banner and the sound alone tell them. Errors, stops and failed purchases never come through here
local function ChatLine(msg, value)
    if FM.GetSettings().snipeChat then FM.Print(msg, value) end
end

-- The offer and purchase sounds (FRV-560, Settings > Sniper > Purchases; one switch for both until 1.154, FRV-45):
-- kind "Offer" (a new offer of an item) or "Purchase" (a purchase of it went through), each with its own switch (off
-- by default), sound (a missing key plays its default), sound channel and time between two sounds of the same item
-- (seconds, 0 = no limit; an offer and a purchase counted apart)
local SOUND_DEFAULT = { Offer = "MAP_PING", Purchase = "LOOT_WINDOW_COIN_SOUND" }

-- "Flash the taskbar icon on an offer" (FRV-599, the same group): the game's icon flashes while its window is in the
-- background, as a met price watch's (ui/WatchAlert.lua); with the sound or without it
local function OfferFlash()
    if FM.GetSettings().snipeOfferFlash == true and FlashClientIcon then pcall(FlashClientIcon) end
end

local function SniperSound(kind, key)
    local s = FM.GetSettings()
    local prefix = "snipe" .. kind
    if s[prefix .. "Sound"] ~= true or not FM.PlaySoundKey then return end
    local gap, now = tonumber(s[prefix .. "Gap"]) or 1, GetTime()
    local at = S.soundAt[kind]
    if gap > 0 and at[key] and now - at[key] < gap then return end
    at[key] = now
    FM.PlaySoundKey(s[prefix .. "SoundKit"], SOUND_DEFAULT[kind], s[prefix .. "Channel"])
end

local function IsNumber(value)
    return type(value) == "number" and not FM.IsSecret(value) and value == value
end

---------------------------------------------------------------- stored data

local checked = false
local function Data()
    local r = FM.R()
    if not r then return nil end
    local s = r.snipe
    if type(s) ~= "table" then
        s = {}
        r.snipe = s
    end
    if type(s.list) ~= "table" then s.list = {} end
    if type(s.saved) ~= "table" then s.saved = {} end
    if type(s.budget) ~= "table" then s.budget = {} end
    if not checked then
        -- once per session: drop list entries that are not item keys (a damaged saved file)
        for i = #s.list, 1, -1 do
            if type(s.list[i]) ~= "string" or not FM.ItemIDFromKey(s.list[i]) then table_remove(s.list, i) end
        end
        -- the pause the sniper set itself from 1.102 to 1.138 (FRV-373, saved.pauseWhy) goes: nothing pauses an item by
        -- itself any more (FRV-482), a pause without pauseWhy is yours and stays. Lifted at every load, not once under a
        -- mark: only those builds write pauseWhy, so a pause one of them sets again is lifted at the next load as well.
        -- Data a newer build saved is left alone (FM.SavedDataNewer)
        if not (FM.SavedDataNewer and FM.SavedDataNewer()) then
            for _, saved in pairs(s.saved) do
                if type(saved) == "table" and saved.pauseWhy ~= nil then saved.paused, saved.pauseWhy = nil, nil end
            end
            s.ghosts = nil -- the ghost listings of 1.139 to 1.167, dropped the same way (FRV-616)
        end
        checked = true
    end
    return s
end
FM.SnipeData = Data

-- One line into R.snipe.<list>, the oldest going beyond max
local function AddLine(list, max, line)
    local s = Data()
    if not s then return end
    if type(s[list]) ~= "table" then s[list] = {} end
    local lines = s[list]
    lines[#lines + 1] = line
    while #lines > max do table_remove(lines, 1) end
end

-- One line into R.snipe.log (FRV-373)
local function LogLine(line)
    AddLine("log", LOG_MAX, line)
end

-- A number of the log, empty when there is none ("%.1f" for seconds)
local function LogNumber(value, format)
    if not IsNumber(value) then return "" end
    return format and string_format(format, value) or tostring(math_floor(value))
end

-- Whole percent between 1 and 100 (anything unreadable falls back to 50)
local function ClampPct(pct)
    pct = tonumber(pct)
    if not pct or pct ~= pct then return DEFAULT_PCT end
    pct = math_floor(pct + 0.5)
    if pct < 1 then return 1 end
    if pct > 100 then return 100 end
    return pct
end
FM.SnipeClampPct = ClampPct

local function IndexOf(list, key)
    for i, k in ipairs(list) do
        if k == key then return i end
    end
    return nil
end

function FM.SnipeList()
    local s = Data()
    return s and s.list or {}
end

function FM.SnipeSaved(key)
    local s = Data()
    local saved = s and s.saved[key]
    return type(saved) == "table" and saved or nil
end

function FM.IsSniped(key)
    local s = Data()
    return s ~= nil and IndexOf(s.list, key) ~= nil
end

-- A price in whole copper, nil for anything that is none
local function Copper(p)
    p = tonumber(p)
    if not p or p ~= p or p < 1 then return nil end
    return math_floor(p)
end

-- The item's own price in copper, nil when it has none: the one of every unit no pick has a price for (FRV-927)
local function ItemPrice(key)
    local saved = FM.SnipeSaved(key)
    return saved and Copper(saved.p)
end

-- "Buy at most" of a sniped item: units still to buy and the number (both nil when it has no number)
local function Left(key)
    local saved = FM.SnipeSaved(key)
    local n = saved and tonumber(saved.n)
    if not n or n ~= n or n < 1 then return nil, nil end
    n = math_floor(n)
    local got = tonumber(saved.got) or 0
    return math_max(0, n - got), n
end

-- A sniped item paused in the window (FRV-101): not searched, no hit, never bought
local function Paused(key)
    local saved = FM.SnipeSaved(key)
    return saved ~= nil and saved.paused == true
end
FM.SnipePaused = Paused

-- "Every sniped item needs max units" (FRV-506, Settings > Sniper, on by default; core/Enable.lua)
local function UnitsRequired()
    return FM.SnipeUnitsRequired()
end

-- An item that waits for its max units (FRV-506): the requirement is on and it has no number. It is held like a paused
-- item (not searched, no hit, never bought), but it is neither removed nor paused
local function NeedsUnits(key)
    return UnitsRequired() and (Left(key)) == nil
end
FM.SnipeNeedsUnits = NeedsUnits

-- How the sniper holds an item for its price watch (FRV-149, trade/Watch.lua silences Drops to): "done" and the units
-- it bought once its "buy at most" is reached (in the list, not paused), "sniped" while it snipes it (in the list, not
-- paused, not done, the sniper switched on), "paused" while it is paused in the window, nil when it is not in the list
-- or waits for its max units (FRV-506: it buys nothing, so its watch's Drops to speaks)
function FM.SnipeHold(key)
    if not FM.IsSniped(key) then return nil end
    if Paused(key) then return "paused" end
    if NeedsUnits(key) then return nil end
    local left = Left(key)
    if left ~= nil and left <= 0 then
        local saved = FM.SnipeSaved(key)
        return "done", saved and math_max(0, math_floor(tonumber(saved.got) or 0)) or 0
    end
    if FM.SniperEnabled and not FM.SniperEnabled() then return nil end
    return "sniped"
end

-- A watched item's snipe started, changed (its price or number, Set), paused, resumed or left the list, or a purchase
-- of it was answered: its price watch shows its state at once (FRV-149, FRV-306)
local function WatchFollows(key)
    if FM.WatchChanged and FM.Watched and FM.Watched(key) then FM.WatchChanged() end
end

-- Handed on to the files after this one
SN.MAX_UNITS, SN.TICK, SN.SEARCH_GAP, SN.SLOW_GAP = MAX_UNITS, TICK, SEARCH_GAP, SLOW_GAP
SN.PACE_SEARCHES, SN.PAGE_SEARCH_GAP, SN.RESULT_TIMEOUT = PACE_SEARCHES, PAGE_SEARCH_GAP, RESULT_TIMEOUT
SN.HIT_MAX_AGE, SN.BOUGHT_SHOW, SN.QUOTE_TIMEOUT = HIT_MAX_AGE, BOUGHT_SHOW, QUOTE_TIMEOUT
SN.QUOTE_HOLD, SN.CLICK_QUOTE_TIMEOUT, SN.CONFIRM_TIMEOUT = QUOTE_HOLD, CLICK_QUOTE_TIMEOUT, CONFIRM_TIMEOUT
SN.ORPHAN_HOLD, SN.ORPHAN_KEEP, SN.MAX_UNANSWERED = ORPHAN_HOLD, ORPHAN_KEEP, MAX_UNANSWERED
SN.MAX_NO_QUOTE, SN.SAVE_GAP, SN.PAIR_GAP, SN.WATCH_IDLE_GAP = MAX_NO_QUOTE, SAVE_GAP, PAIR_GAP, WATCH_IDLE_GAP
SN.SHADOW_KEEP, SN.READY_KEEP, SN.HIT_YIELD, SN.WHEEL_RECENT = SHADOW_KEEP, READY_KEEP, HIT_YIELD, WHEEL_RECENT
SN.HOT_KEEP, SN.HOT_HOLD, SN.LOG_SEARCH_ROWS, SN.TIMES_MAX = HOT_KEEP, HOT_HOLD, LOG_SEARCH_ROWS, TIMES_MAX
SN.SINCE_MAX, SN.BETWEEN_MAX, SN.BUTTON_NAME, SN.WHY = SINCE_MAX, BETWEEN_MAX, BUTTON_NAME, WHY
SN.RESULT, SN.REFUSED, SN.IS_BUSY, SN.NewPace, SN.S, SN.Refresh = RESULT, REFUSED, IS_BUSY, NewPace, S, Refresh
SN.Name, SN.ChatLine, SN.OfferFlash, SN.SniperSound = Name, ChatLine, OfferFlash, SniperSound
SN.IsNumber, SN.Data, SN.AddLine, SN.LogLine, SN.LogNumber = IsNumber, Data, AddLine, LogLine, LogNumber
SN.ClampPct, SN.IndexOf, SN.Copper, SN.ItemPrice, SN.Left = ClampPct, IndexOf, Copper, ItemPrice, Left
SN.Paused, SN.UnitsRequired, SN.NeedsUnits, SN.WatchFollows = Paused, UnitsRequired, NeedsUnits, WatchFollows
