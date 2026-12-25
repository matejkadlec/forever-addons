local addonName, FM = ...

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
-- goes by "After adding an item without a plan to the sniper" (snipeNoPlan): the Amount dialog (ui/SniperPanel.lua,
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
--     ui/table/Tooltips.lua ClickUnits; Topped below). Its entry, its sent, tracedMax and the limit grow by what was
--     short, and the chat says how many; nothing short = nothing added ("Already sniping"). Until 1.157 the plan's time
--     alone decided that, so a pick the follow below had left short could not be filled by any click
--   * a new plan, an amount you set or a purchase by hand (FM.SnipeFollowPlan): each traced pick that is in the plan
--     gets the units its plan buys now, but the picks of an item together never more than tracedMax (Capped), so no
--     gold is spent you did not click for. It may leave a pick short, also at 0 (a done row of an older plan whose pick
--     the new plan buys for again): the pick stays traced and the next click fills it. Only units of a pick's that are
--     gone from your bags raise it (FRV-739, entry.lost: those it was raised by already). The cap was the guard for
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

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local string_find = string.find
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort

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

-- "Every sniped item needs max units" (FRV-506, Settings > Sniper, on by default; core/Core.lua)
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

---------------------------------------------------------------- the picks an item is sniped for (FRV-143)

-- The id of a traced pick in saved.picks (FRV-169): the pick's key and the character that sent it (item keys start
-- with digits and no character name holds an "@")
local function TraceId(pick, char)
    return char and (pick .. "@" .. char) or pick
end

-- A traced pick as it is stored: n = units still to buy for it, at = its plan, char = the character it belongs to,
-- pick = its item key where the id is not the key itself, sent = its units when at was set (review round 2 of PR 73),
-- lost = the units among what it needed then that it buys again, as they are gone from your bags (FRV-739; nil: none),
-- p = the most one of its units may cost (FRV-927)
local function TraceEntry(id, pick, n, at, char, sent, lost, p)
    return { n = n, at = at, char = char, pick = id ~= pick and pick or nil, sent = sent, lost = (lost or 0) > 0 and lost or nil, p = p }
end

-- The traced picks of an item in a fixed order (by pick, then character), each { id, pick, char, n, at, p } as stored
-- (n as of tracedGot); an entry saved before 1.46 has no character and its pick's key as its id, one saved before 1.226
-- no price: the item's
local function TraceList(saved)
    local list = {}
    if type(saved) ~= "table" or type(saved.picks) ~= "table" then return list end
    local price = Copper(saved.p) or 1
    for id, t in pairs(saved.picks) do
        if type(id) == "string" and type(t) == "table" and tonumber(t.n) then
            list[#list + 1] = { id = id, pick = type(t.pick) == "string" and t.pick or id,
                char = type(t.char) == "string" and t.char or nil,
                n = math_max(0, math_floor(tonumber(t.n))), at = tonumber(t.at),
                sent = tonumber(t.sent) and math_max(0, math_floor(tonumber(t.sent))) or nil,
                lost = math_max(0, math_floor(tonumber(t.lost) or 0)), p = Copper(t.p) or price }
        end
    end
    table_sort(list, function(a, b)
        if a.pick ~= b.pick then return a.pick < b.pick end
        return (a.char or "") < (b.char or "")
    end)
    return list
end

-- This character's entry of a pick in a TraceList (FRV-169): its own, else one saved without a character
local function MyTrace(list, pick, me)
    local legacy
    for _, t in ipairs(list) do
        if t.pick == pick then
            if t.char ~= nil and t.char == me then return t end
            if t.char == nil then legacy = t end
        end
    end
    return legacy
end

-- What the trace does with the prices of its picks (FRV-927), by name in one table: this file is at Lua's 200 locals
local Priced = {}

-- Units bought at `price` or less come off the picks that pay that much: the ones with the lowest such price first (what
-- they need is found less often), within one price in proportion to their units (the remainder one by one in the list's
-- order). Returns the units no pick took
function Priced.TakeOff(list, units, price)
    while units > 0 do
        local at, sum = nil, 0
        for _, t in ipairs(list) do
            if t.left > 0 and t.p >= price and (not at or t.p < at) then at = t.p end
        end
        if not at then break end
        for _, t in ipairs(list) do
            if t.p == at then sum = sum + t.left end
        end
        local take, taken = math_min(sum, units), 0
        for _, t in ipairs(list) do
            if t.p == at then
                local share = math_floor(take * t.left / sum)
                t.left = t.left - share
                taken = taken + share
            end
        end
        for _, t in ipairs(list) do
            if taken >= take then break end
            if t.p == at and t.left > 0 then
                t.left = t.left - 1
                taken = taken + 1
            end
        end
        units, price = units - take, at + 1
    end
    return units
end

-- What clicks asked for at each price of an item's picks and is not bought yet: { [price] = units }, from saved.asked (as of
-- tracedGot, kept while the picks have several prices), never under what the picks of that price still have. One price: the
-- item's ceiling (pool, TracedNow)
function Priced.Rights(saved, list, pool)
    local rights, left, base = {}, {}, {}
    local asked = type(saved) == "table" and type(saved.asked) == "table" and saved.asked or {}
    for _, t in ipairs(list) do
        base[t.p], left[t.p] = (base[t.p] or 0) + t.n, (left[t.p] or 0) + t.left
    end
    for price, n in pairs(base) do
        rights[price] = math_max(left[price], math_floor(tonumber(asked[price]) or n) - (n - left[price]))
    end
    local price = next(left)
    if price and next(left, price) == nil then rights[price] = pool end
    return rights
end

-- What each traced pick still has to buy now: the units bought since tracedGot come off them (Priced.TakeOff), first the ones
-- bought above the lowest price (saved.dear, FRV-927: they were for the picks that pay that much; purchases beyond the
-- picks' units are your own part's). Returns the list with .left per pick, their sum, and the most the item's picks may
-- still buy together: tracedMax (what they were sent with less what was bought for them, as of tracedGot; review round 3:
-- one ceiling for the item, so a cut between picks never lets it grow) less what was bought for them since, never under
-- what they still have; last the same per price (Priced.Rights)
local function TracedNow(saved)
    local list = TraceList(saved)
    local sum = 0
    for _, t in ipairs(list) do
        sum = sum + t.n
        t.left = t.n
    end
    local got = math_max(0, math_floor(tonumber(saved and saved.got) or 0))
    local pool = math_max(sum, math_floor(tonumber(saved and saved.tracedMax) or sum))
    local units = math_max(0, got - math_floor(tonumber(saved and saved.tracedGot) or got))
    local dear = {}
    for price, n in pairs(list[1] and type(saved.dear) == "table" and saved.dear or {}) do dear[#dear + 1] = { price, n } end
    table_sort(dear, function(a, b) return a[1] > b[1] end)
    for _, d in ipairs(dear) do
        local n = math_min(units, d[2])
        Priced.TakeOff(list, n, d[1])
        units = units - n
    end
    Priced.TakeOff(list, units, 1)
    local left = 0
    for _, t in ipairs(list) do left = left + t.left end
    pool = pool - (sum - left)
    return list, left, pool, Priced.Rights(saved, list, pool)
end

local function ClearTrace(saved)
    if type(saved) ~= "table" then return end
    saved.picks, saved.tracedGot, saved.tracedMax, saved.traceId, saved.dear, saved.asked = nil, nil, nil, nil, nil, nil
end

-- The trace written again, as of the units bought until now: max = the item's ceiling, rights = the same per price
function Priced.Write(saved, picks, max, rights)
    local asked, first, several = {}, nil, false
    for _, t in pairs(picks) do
        asked[t.p] = rights[t.p]
        first = first or t.p
        several = several or t.p ~= first
    end
    saved.picks, saved.tracedMax, saved.asked, saved.dear = picks, max, several and asked or nil, nil
    saved.tracedGot = math_max(0, math_floor(tonumber(saved.got) or 0))
end

-- A traced pick as it is now (TracedNow's), to be stored again
function Priced.Kept(t)
    return TraceEntry(t.id, t.pick, t.left, t.at, t.char, t.sent, t.lost, t.p)
end

---------------------------------------------------------------- what a unit may cost (FRV-927)

-- What an item still buys, by price: { { p = price, n = units still to buy at up to it }, ... }, the lowest price first:
-- each pick's units at its own price, what is left of the limit (your part, or no number at all: n = nil) at the item's
-- price. Nothing left to buy: the item's price with 0. nil without a price
function FM.SnipePrices(key)
    local own = ItemPrice(key)
    if not own then return nil end
    local saved = FM.SnipeSaved(key)
    local left = Left(key)
    if type(saved.picks) ~= "table" or not left then return { { p = own, n = left } } end
    local list, traced = TracedNow(saved)
    local at, out = {}, {}
    if left > traced then at[own] = left - traced end
    for _, t in ipairs(list) do
        if t.left > 0 then at[t.p] = (at[t.p] or 0) + t.left end
    end
    for p, n in pairs(at) do out[#out + 1] = { p = p, n = n } end
    table_sort(out, function(a, b) return a.p < b.p end)
    return out[1] and out or { { p = own, n = 0 } }
end

-- The most a unit of a sniped item may cost now: the highest price it still buys at; nil without a price
function FM.SnipePrice(key)
    local list = FM.SnipePrices(key)
    return list and list[#list].p
end

-- The units of an item that may still cost `price` each: what is still to buy for the picks that pay that much, and your
-- part when the item's price is that high; nil = no limit
function Priced.LeftAt(key, price)
    local units = 0
    for _, e in ipairs(FM.SnipePrices(key) or {}) do
        if e.p >= price then
            if not e.n then return nil end
            units = units + e.n
        end
    end
    return units
end

-- "2s 75c", with several prices "2s 75c for 5 and 3s for 3": what the units still to buy may cost
function FM.SnipePriceText(key)
    local list, parts = FM.SnipePrices(key), {}
    if not list or not list[2] then return FM.FormatMoney(list and list[1].p) end
    for i, e in ipairs(list) do parts[i] = FM.FormatMoney(e.p) .. " for " .. FM.FormatCount(e.n) end
    return table_concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- One price for every unit of the item from now on: typed in the window, or sent without units (FRV-927)
function Priced.One(saved, price)
    for _, t in pairs(type(saved) == "table" and type(saved.picks) == "table" and saved.picks or {}) do
        if type(t) == "table" then t.p = price end
    end
    if type(saved) == "table" then saved.asked, saved.dear = nil, nil end
end

-- A trace started anew (a new item, a restart, the first pick of an item) gets its own id: a purchase counted while
-- it ran can give its units back to it alone (GiveBack)
local traceSeq = 0
local function NewTraceId()
    traceSeq = traceSeq + 1
    return tostring(FM.Now()) .. ":" .. traceSeq
end

-- A purchase failed after the trace was written again (tracedGot above got now): tracedGot comes down by its units
-- (shift), so later purchases come off the picks first again, and the d of them the trace took off its picks go back to
-- them and to the item's ceiling (review rounds 4 and 5: else they became your own part, which no plan lowers; what it
-- took off your own part stays there): to each pick those it had (took[id], FRV-927: a purchase at the lowest price is for
-- the picks of every price), the ones of a pick that left the trace meanwhile in proportion to the picks of the lowest
-- price that is as high as `price`, the most a unit of the purchase might cost (none: of the highest one)
local function GiveBack(saved, d, shift, price, took)
    saved.tracedGot = math_max(0, math_floor(tonumber(saved.tracedGot) or 0) - shift)
    local all, at = TraceList(saved), nil
    if not all[1] or d <= 0 then return end
    local total, list, sum, given = 0, {}, 0, 0
    for _, t in ipairs(all) do total = total + t.n end
    saved.tracedMax = math_max(total, math_floor(tonumber(saved.tracedMax) or total)) + d
    local asked = type(saved.asked) == "table" and saved.asked or {}
    for _, t in ipairs(all) do
        local own = math_min(d, took and took[t.id] or 0)
        if own > 0 then
            t.n, d = t.n + own, d - own
            saved.picks[t.id].n = t.n
            if asked[t.p] then asked[t.p] = asked[t.p] + own end
        end
    end
    if d <= 0 then return end
    for _, t in ipairs(all) do
        local fits, best = t.p >= price, at and at >= price
        if not at or fits and (not best or t.p < at) or not fits and not best and t.p > at then at = t.p end
    end
    for _, t in ipairs(all) do
        if t.p == at then list[#list + 1], sum = t, sum + t.n end
    end
    for _, t in ipairs(list) do
        local share = sum > 0 and math_floor(d * t.n / sum) or 0
        saved.picks[t.id].n = t.n + share
        given = given + share
    end
    -- the remainder one by one in pick order (all to the first pick when every pick is at 0)
    local rest = d - given
    for _, t in ipairs(list) do
        if rest <= 0 then break end
        if sum <= 0 or t.n > 0 then
            local add = sum <= 0 and rest or 1
            saved.picks[t.id].n = saved.picks[t.id].n + add
            rest = rest - add
        end
    end
    if asked[at] then asked[at] = asked[at] + d end
end

-- The picks of a sniped item with what each still has to buy: { { pick = key, left, at, char, mine, price }, ... }, or nil
-- without any (the market table's and the sniper window's tooltips). price = the most a unit for it may cost (FRV-927), char = the character
-- it was sent by (nil for one saved before 1.46), mine = false for a pick of another character (FRV-169: the tooltips name it)
function FM.SnipeTrace(key)
    local saved = FM.SnipeSaved(key)
    local list = TracedNow(saved)
    if not list[1] then return nil end
    local me = FM.PlayerName()
    local out = {}
    for i, t in ipairs(list) do
        out[i] = { pick = t.pick, left = t.left, at = t.at, char = t.char, mine = t.char == nil or t.char == me, sent = t.sent,
            price = t.p }
    end
    return out
end

-- Whether an item is sniped for a pick of the logged-in character
function FM.SnipeTracing()
    local s, me = Data(), FM.PlayerName()
    for _, key in ipairs(s and s.list or {}) do
        for _, t in ipairs(TraceList(s.saved[key])) do
            if t.char == nil or t.char == me then return true end
        end
    end
    return false
end

-- The units a newer plan gives traced picks (wanted[pick], the plan's AH units), so that the item's picks together never
-- ask for more than they were sent with less what was bought for them (`ceil` = TracedNow's third value, less what the
-- picks the plan does not change still have): what no click asked for is not bought (FRV-608: the next click on a pick it
-- leaves short adds the rest). One pick may get more than before where another needs less. Over that cap each pick keeps
-- what it has left, up to what it needs now (FRV-608: cut in proportion, a pick you sent lost units to one you had not
-- clicked), and the rest goes in proportion to what each lacks (whole units, the remainder one by one in pick order).
-- list = TracedNow's, wanted and the result by the picks' ids
local function Capped(list, wanted, ceil)
    local cap, sum = ceil, 0
    local want = {}
    for _, t in ipairs(list) do
        if wanted[t.id] ~= nil then
            want[t.id] = math_max(0, math_floor(tonumber(wanted[t.id]) or 0))
            sum = sum + want[t.id]
        else
            cap = cap - t.left
        end
    end
    cap = math_max(0, cap)
    if sum <= cap then return wanted end
    local out, rest = {}, cap
    for _, t in ipairs(list) do
        if want[t.id] then
            out[t.id] = math_min(want[t.id], t.left, rest)
            rest = rest - out[t.id]
        end
    end
    local lack, share = sum - cap + rest, rest
    for _, t in ipairs(list) do
        if want[t.id] and share > 0 then
            local more = math_floor((want[t.id] - out[t.id]) * share / lack)
            out[t.id] = out[t.id] + more
            rest = rest - more
        end
    end
    for _, t in ipairs(list) do
        if rest <= 0 then break end
        if want[t.id] and out[t.id] < want[t.id] then
            out[t.id] = out[t.id] + 1
            rest = rest - 1
        end
    end
    return out
end

-- The units a follow gives the picks of an item (shares, by id), with their prices (FRV-927): a plan hands what you bought
-- to its picks in its own order, whatever it cost, so the units bought for the pick with the higher price would be the
-- other one's, and the sniper would buy the dear ones again. So the picks of a price get no more than clicks asked for at
-- that price or a higher one, less what was bought there (rights, Priced.Rights, which follow: what a lower price takes
-- over is gone at the higher one) and the units of theirs that are gone (gone, FRV-739); what they lack the picks with a
-- lower price keep, up to what they had. free = the pick you clicked: it gets what the plan says. The dearest price first;
-- over = the units that go to a lower price
function Priced.Follow(list, shares, rights, gone, free)
    local order = {}
    for _, t in ipairs(list) do
        if shares[t.id] ~= nil then order[#order + 1] = t end
    end
    table_sort(order, function(a, b)
        if a.p ~= b.p then return a.p > b.p end
        return a.id < b.id
    end)
    local out, prices, used, over, i = {}, {}, {}, 0, 1
    while order[i] do
        local price, last, want = order[i].p, i, 0
        while order[last + 1] and order[last + 1].p == price do last = last + 1 end
        for j = i, last do
            local t = order[j]
            local units = math_max(0, math_floor(tonumber(shares[t.id]) or 0))
            out[t.id], want = units, want + units
            rights[price] = rights[price] + math_max(0, t.pick == free and units - t.left or gone[t.id] or 0)
        end
        local room = rights[price]
        for _, p in ipairs(prices) do room = room + rights[p] - used[p] end
        -- too many at this price: each keeps what it had first (the last in the order gives up first)
        local cut = math_max(0, want - room)
        for _, floor in ipairs({ true, false }) do
            for j = last, i, -1 do
                local t = order[j]
                local less = math_min(cut, math_max(0, out[t.id] - (floor and t.left or 0)))
                out[t.id], cut, over, want = out[t.id] - less, cut - less, over + less, want - less
            end
        end
        -- what the dearer picks lack: these buy it at their own price instead, up to what they had
        for j = i, last do
            local t = order[j]
            local more = math_max(0, math_min(over, room - want, t.left - out[t.id]))
            out[t.id], over, want = out[t.id] + more, over - more, want + more
        end
        for j = #prices, 1, -1 do
            local p = prices[j]
            local take = math_max(0, math_min(want - rights[price], rights[p] - used[p]))
            rights[p], rights[price] = rights[p] - take, rights[price] + take
        end
        prices[#prices + 1], used[price] = price, want
        i = last + 1
    end
    return out
end

-- New units for the traced picks of an item from a newer plan: wanted[id] = what the plan asks of the pick with that
-- id (TraceList's), Capped (above). A pick the plan still asks for stays traced also at 0 (review round 2: the cap left
-- it nothing; a click on it fills it, Topped); one the plan no longer asks for (0) leaves the trace and takes what it
-- still had off the item's ceiling. Your part of the limit and the picks not in wanted stay. A pick in wanted is the
-- logged-in character's from now on (FRV-169: the plan is that character's; only one saved without a character changes
-- hands so). keep[id] = true: a pick whose amount you set in the table stays traced, at 0 when it has nothing to buy of
-- the item now (FRV-154, review rounds 5 and 6): an amount can be taken back within the same plan, so its entry must be
-- there for its number put back to give the rest back. Returns the new limit, or 0 when nothing is left to buy and
-- nothing was bought (the item then leaves the list, with a kept entry too: review round 7).
-- lost[id] = the units of it the pick buys again now because they are gone from your bags (FRV-739, FM.PickLost): those gone
-- since its entry was written are needed on top of what it was sent with, so the item's ceiling grows by them; within a
-- plan (within) it comes down again by those that are back, not by the ones bought meanwhile (TracedNow took them off).
-- The prices stay, and what each pick gets follows them (Priced.Follow; free: the pick you clicked). waits: a confirmed purchase
-- of the item waits for the server's answer (FRV-928): a pick the plan asks nothing for stays traced at 0 until then, so
-- that a refusal gives it its units back (UncountUnits); the next follow drops it
local function Retrace(saved, wanted, at, keep, lost, within, free, waits)
    local list, traced, ceil, rights = TracedNow(saved)
    local got = math_max(0, math_floor(tonumber(saved.got) or 0))
    local gone, goneOf = 0, {}
    for _, t in ipairs(list) do
        if wanted[t.id] ~= nil then
            goneOf[t.id] = (lost[t.id] or 0) - t.lost
            gone = gone + goneOf[t.id]
        end
    end
    if gone < 0 then gone = within and math_min(0, gone + math_max(0, got - math_floor(tonumber(saved.tracedGot) or 0))) or 0 end
    ceil = math_max(0, ceil + gone)
    local shares = Capped(list, wanted, ceil)
    if next(rights) and next(rights, (next(rights))) then shares = Priced.Follow(list, shares, rights, goneOf, free) end
    local n = tonumber(saved.n)
    local own = n and math_max(0, math_floor(n) - got - traced) or 0
    local me = FM.PlayerName()
    local picks = {}
    for _, t in ipairs(list) do
        local asked = wanted[t.id]
        if asked == nil then
            picks[t.id] = Priced.Kept(t)
        else
            local units = math_max(0, math_floor(tonumber(shares[t.id]) or 0))
            local needs = units >= 1 or math_floor(tonumber(asked) or 0) >= 1 or (keep and keep[t.id])
            if not needs then ceil, rights[t.p] = ceil - t.left, rights[t.p] - t.left end
            if needs or waits then
                -- within the plan it was sent for (an amount you set, a purchase by hand: FRV-188, FRV-189), what the
                -- sniper bought for it stays in its sent (review round 1 of PR 90: the table's ClickUnits reads it)
                local sent = units
                if t.at == at and t.sent then sent = units + math_max(0, t.sent - t.left) end
                picks[t.id] = TraceEntry(t.id, t.pick, units, at, me or t.char, sent, lost[t.id], t.p)
            end
        end
    end
    local sum = 0
    for _, t in pairs(picks) do sum = sum + t.n end
    if next(picks) then Priced.Write(saved, picks, math_max(sum, ceil), rights) else ClearTrace(saved) end
    return math_min(MAX_UNITS, got + own + sum)
end

-- A click on a pick the item is traced for already (FRV-608): its entry (id, TraceList's) has `units` still to buy from
-- now on, of the plan made at `at`, and what clicks asked for (its sent, the item's ceiling) follows; within the plan it
-- was sent for, what the sniper bought for it stays in its sent. The other picks and your part of the limit stay, and so
-- does the count: 4 / 4 becomes 4 / 9. Returns the new limit and the units added (negative: an older plan's number was
-- higher). lost = the units among them it buys again (FRV-739, TraceEntry), price = the click's for them (FRV-927)
local function Topped(saved, id, units, at, lost, price)
    local list, sum, ceil, rights = TracedNow(saved)
    local got = math_max(0, math_floor(tonumber(saved.got) or 0))
    local n = tonumber(saved.n)
    local own = n and math_max(0, math_floor(n) - got - sum) or 0
    local me = FM.PlayerName()
    local picks, left = {}, 0
    for _, t in ipairs(list) do
        if t.id == id then
            left = t.left
            local bought = t.at == at and t.sent and math_max(0, t.sent - t.left) or 0
            picks[id] = TraceEntry(id, t.pick, units, at, me or t.char, units + bought, lost, price)
            rights[t.p] = rights[t.p] - t.left
            rights[price] = (rights[price] or 0) + units
        else
            picks[t.id] = Priced.Kept(t)
        end
    end
    local more = units - left
    Priced.Write(saved, picks, math_max(sum + more, ceil + math_max(0, more)), rights)
    return math_min(MAX_UNITS, got + own + sum + more), more
end

---------------------------------------------------------------- gold

local function Money()
    local money = GetMoney and GetMoney()
    if not IsNumber(money) or money < 0 then return nil end
    return money
end

-- Seconds until the daily reset (Blizzard's when known, else local midnight)
local function SecondsToReset()
    local api = C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset
    local ok, seconds = false, nil
    if api then ok, seconds = pcall(api) end
    if ok and IsNumber(seconds) and seconds > 0 and seconds <= 2 * 86400 then
        return seconds
    end
    local t = date("*t")
    return math_max(60, (24 - t.hour) * 3600 - t.min * 60 - t.sec)
end

-- This character's budget; create = true starts a new one (baseline = gold now) when none is running
local function Budget(create)
    local s = Data()
    if not s then return nil end
    local name = FM.PlayerName()
    local b = s.budget[name]
    local now = FM.Now()
    if type(b) == "table" and (type(b.reset) ~= "number" or now >= b.reset) then
        b = nil -- the daily reset passed
        s.budget[name] = nil
    end
    if type(b) ~= "table" then
        if not create then return nil end
        local money = Money()
        if not money then return nil end
        b = { base = money, since = now, reset = now + SecondsToReset(), total = 0, day = 0, spent = {}, units = {} }
        s.budget[name] = b
    end
    if type(b.spent) ~= "table" then b.spent = {} end
    if type(b.units) ~= "table" then b.units = {} end
    b.base = tonumber(b.base) or 0
    b.total = tonumber(b.total) or 0
    -- saved before 1.34 (FRV-94): one count only, since the budget started, which was the day's as far as it knew
    b.day = tonumber(b.day) or b.total
    return b
end

-- The budget's cap: the manual amount (FRV-94), or the % of base (pct nil with the manual amount)
local function Cap(b)
    local settings = FM.GetSettings()
    if settings.snipeManual then
        local amount = tonumber(settings.snipeManualAmount)
        return (amount and amount == amount and amount > 0) and math_floor(amount) or 0, nil
    end
    local pct = ClampPct(settings.snipeUniversalPct)
    return math_floor(b.base * pct / 100), pct
end

-- Gold all items may still spend by the bookkeeping: remaining, cap, pct (one budget for all, FRV-42)
local function Allowance(b)
    local cap, pct = Cap(b)
    return math_max(0, cap - b.total), cap, pct
end

-- Gold a purchase may cost right now: the bookkeeping, your gold, and the floor (base minus the cap) that
-- sniping never takes your gold under
local function Room(b)
    local money = Money()
    if not money then return 0 end
    local remaining, cap = Allowance(b)
    return math_max(0, math_min(remaining, money, money - (b.base - cap)))
end

-- Budget numbers for the window (nil before the budget first started today). total = spent since the last refresh,
-- day = spent by the sniper today, remaining = cap - total, room = what a purchase may cost right now; pct is nil
-- with the manual amount (manual = true)
function FM.SnipeBudgetInfo()
    local b = Budget(false)
    if not b then return nil end
    local remaining, cap, pct = Allowance(b)
    return { base = b.base, since = b.since, total = b.total, day = b.day, remaining = remaining, cap = cap, pct = pct,
        manual = pct == nil, floor = b.base - cap, room = Room(b), spent = b.spent, units = b.units }
end

-- What the sniper may still spend today (FRV-382, the row menu's "Snipe materials..."): the budget's remaining, or before
-- it started today the cap it starts with (your gold now; the manual amount). nil when your gold is not known
function FM.SnipeBudgetLeft()
    local b = Budget(false)
    if b then return (Allowance(b)) end
    local money = Money()
    if not money then return nil end
    return (Cap({ base = money }))
end

-- Start the budget again from your gold now (with the manual amount: that amount from now on); what the sniper
-- spent and bought today stays (FRV-94: only the daily reset zeroes it). Not while a purchase waits for the server's
-- answer, whose gold belongs to the budget it was confirmed in. quiet: no chat line when it can't (the window's
-- automatic refresh). Returns true when the budget was refreshed
function FM.SnipeRefreshBudget(quiet)
    if (S.buy and S.buy.stage == "confirm") or S.orphans[1] then
        if not quiet then FM.PrintError("Failed to refresh the budget: a purchase is still waiting for the server's answer.") end
        return false
    end
    local s = Data()
    local money = Money()
    if not (s and money) then return false end
    local old = Budget(false)
    local now = FM.Now()
    s.budget[FM.PlayerName()] = { base = money, since = now, reset = old and old.reset or now + SecondsToReset(),
        total = 0, day = old and old.day or 0, spent = old and old.spent or {}, units = old and old.units or {} }
    wipe(S.hits) -- sized for the budget before: the next search of each item sizes them again
    Refresh()
    return true
end

-- A confirmed purchase counts against the budget and into the day's gold and units
local function Reserve(b, key, amount, qty)
    b.total = (tonumber(b.total) or 0) + amount
    b.day = (tonumber(b.day) or 0) + amount
    b.spent[key] = (tonumber(b.spent[key]) or 0) + amount
    b.units[key] = (tonumber(b.units[key]) or 0) + (qty or 0)
end

-- The server says a confirmed purchase failed: its gold and units are given back
local function Release(b, key, amount, qty)
    if type(b) ~= "table" or type(amount) ~= "number" or amount <= 0 then return end
    b.total = math_max(0, (tonumber(b.total) or 0) - amount)
    b.day = math_max(0, (tonumber(b.day) or 0) - amount)
    local left = (tonumber(b.spent[key]) or 0) - amount
    b.spent[key] = left > 0 and left or nil
    if type(b.units) == "table" then
        local units = (tonumber(b.units[key]) or 0) - (qty or 0)
        b.units[key] = units > 0 and units or nil
    end
end

-- A confirmed purchase counts its units as bought (and their gold as paid), with or without a number (FRV-128: the
-- window's "Bought now")
local function CountUnits(buy)
    local saved = FM.SnipeSaved(buy.key)
    if not saved then return end
    -- the trace it may be taken off (FRV-143), and how many of its units: the picks' still to buy come first. Bought above
    -- the lowest price of the picks it is for the ones that pay that much (saved.dear, FRV-927)
    local list, left = TracedNow(saved)
    buy.traceId = type(saved.picks) == "table" and saved.traceId or nil
    buy.dear = nil
    for _, t in ipairs(list) do buy.dear = buy.dear or t.p < buy.price and buy.price or nil end
    if buy.dear then
        if type(saved.dear) ~= "table" then saved.dear = {} end
        saved.dear[buy.dear] = (tonumber(saved.dear[buy.dear]) or 0) + buy.qty
    end
    saved.got = (tonumber(saved.got) or 0) + buy.qty
    local rest, after = TracedNow(saved)
    buy.traceQty, buy.took = left - after, {} -- (the units of each pick among them, for a refusal: the list's order is fixed)
    for i, t in ipairs(rest) do buy.took[t.id] = list[i].left - t.left end
    saved.paid = (tonumber(saved.paid) or 0) + (buy.reserved or 0)
    buy.counted = S.countSet[buy.key] or 0 -- the count it went into
end

-- The server says it failed: its units are not bought (unless the item's count started again since)
local function UncountUnits(buy)
    if buy.counted == nil then return end
    local counted = buy.counted
    buy.counted = nil
    if counted ~= (S.countSet[buy.key] or 0) then return end
    local saved = FM.SnipeSaved(buy.key)
    if not saved then return end
    saved.got = math_max(0, (tonumber(saved.got) or 0) - buy.qty)
    saved.paid = math_max(0, (tonumber(saved.paid) or 0) - (buy.reserved or 0))
    -- a trace written since counted these units as bought: they come off its tracedGot, and the ones it took off its
    -- picks (the trace they were counted in) go back to them (review rounds 4 and 5)
    local tracedGot = tonumber(saved.tracedGot)
    if type(saved.picks) == "table" and tracedGot and tracedGot > saved.got then
        local shift = math_min(buy.qty, tracedGot - saved.got)
        local same = buy.traceId and saved.traceId == buy.traceId
        GiveBack(saved, same and math_min(buy.traceQty or 0, shift) or 0, shift, buy.price, buy.took)
    elseif buy.dear and type(saved.dear) == "table" and saved.traceId == buy.traceId then
        local n = (tonumber(saved.dear[buy.dear]) or 0) - buy.qty
        saved.dear[buy.dear] = n > 0 and n or nil
        if next(saved.dear) == nil then saved.dear = nil end
    end
end

-- The units of an item in purchases the sniper confirmed and the server has not answered yet (FRV-608): bought as far as
-- the sniper knows (CountUnits), not in the purchase log until the answer. One without an answer counts as long as its
-- late answer may still come
function FM.SnipeInFlight(key)
    local n = 0
    if S.buy and S.buy.stage == "confirm" and S.buy.key == key then n = S.buy.qty end
    local now = GetTime()
    for _, buy in ipairs(S.orphans) do
        if buy.key == key and now - buy.orphanedAt <= ORPHAN_KEEP then n = n + buy.qty end
    end
    return n
end

---------------------------------------------------------------- list

-- "item" = sold per auction (cannot be sniped), "commodity", or "unknown" until the client knows the item
local function Kind(key)
    if S.kind[key] then return S.kind[key] end
    local itemID = FM.ItemIDFromKey(key)
    local api = C_Item and C_Item.GetItemMaxStackSizeByID
    if not (itemID and api) then return "unknown" end
    local ok, stack = pcall(api, itemID)
    if not ok or not IsNumber(stack) then
        if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
        return "unknown"
    end
    if stack <= 1 then return "item" end -- the AH sells unstackable items per auction
    return "commodity"
end
FM.SnipeKind = Kind

local CancelBuy -- defined below
local Evaluate -- defined below
local CatcherBlocked -- defined below
local ButtonBlocked -- defined below
local FollowShift -- defined below

-- Results of an item the client already holds (Blizzard's Buy page, an earlier search): evaluated right away.
-- An old result is safe: the server's quote is checked against it before any gold leaves.
-- Not after a purchase the server refused (S.stale): they still show the units it did not have, the next answer decides
local function EvaluateHeld(key)
    local itemID = FM.ItemIDFromKey(key)
    local ah = C_AuctionHouse
    if not (S.active and itemID and not S.stale[key] and ah and ah.GetNumCommoditySearchResults) then return end
    local ok, n = pcall(ah.GetNumCommoditySearchResults, itemID)
    if ok and IsNumber(n) and n > 0 then Evaluate(itemID) end
end

-- What was learned of an item's offers besides its answer goes (a new price, a pause, the item out of the list): the
-- units just bought (FRV-613), the note of a refused quote (FRV-614) and the picture both belong to
local function Forget(key)
    S.shadow[key], S.picture[key] = nil, nil
    FM.SnipeNoteForget(key)
end

-- Add or update a snipe. units: nil keeps the item's "buy at most" (a new price only), false or 0 removes it (no
-- limit but the budget), a number N sets "buy at most N". What it bought stays counted (FRV-128: 190 of 200 bought,
-- 300 set = 190 of 300), unless reset (the window's Refresh, FRV-153: the count from 0 with the number kept) or the
-- item is added to the list (again): then the count starts at 0, and the picks it was sniped for are forgotten
-- (FRV-143)
local function Set(key, price, units, reset)
    price = tonumber(price)
    if type(key) ~= "string" or not FM.ItemIDFromKey(key) or not price or price ~= price or price < 1 then return false end
    local s = Data()
    if not s then return false end
    local saved = s.saved[key]
    if type(saved) ~= "table" then saved = {} end
    if saved.p ~= math_floor(price) then
        Forget(key) -- another price takes the answers as they are
        for _, t in ipairs(TraceList(saved)) do saved.picks[t.id].p = t.p end -- a pick saved without a price keeps this one
    end
    saved.p = math_floor(price)
    if units ~= nil then
        units = tonumber(units)
        if units and units == units and units >= 1 then
            saved.n = math_min(MAX_UNITS, math_floor(units))
        else
            saved.n = nil
        end
    end
    s.saved[key] = saved
    local added = not IndexOf(s.list, key)
    if added then
        s.list[#s.list + 1] = key
        saved.paused = nil -- an item added to the list snipes; one already in it keeps its pause
    end
    S.fails[key] = nil -- a changed snipe tries again: its last failure is said again (FRV-373)
    if reset or added then
        saved.got, saved.paid = 0, 0
        S.countSet[key] = (S.countSet[key] or 0) + 1
        ClearTrace(saved)
    end
    S.hits[key] = nil -- an old hit was sized for the old price
    if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
    EvaluateHeld(key) -- the new price may already have offers in the results the client holds
    Refresh()
    WatchFollows(key) -- the add row, the table and a pick's several buys all come here (FRV-306)
    return true
end

-- The same from the window or /ffm: a number set by hand is yours, the picks the item was sniped for are forgotten
-- (FRV-143); a new price with the same number keeps them, and is the price of all their units; the price the window shows
-- (the highest one) is no new one, each pick keeps its own (FRV-927; an item added again has no picks, all its units are
-- bought at the price given). While max units are required (FRV-506) an item is
-- never left without a number: false and "units" for an empty number (units false or 0, or nil for an item without one)
function FM.SnipeSet(key, price, units, reset)
    local saved, shown = FM.SnipeSaved(key), FM.SnipePrice(key)
    if UnitsRequired() then
        local n = tonumber(units)
        if units == nil then n = saved and tonumber(saved.n) end
        if not (n and n == n and n >= 1) then return false, "units" end
    end
    if saved and units ~= nil then
        local n = tonumber(units)
        n = (n and n == n and n >= 1) and math_min(MAX_UNITS, math_floor(n)) or nil
        if n ~= tonumber(saved.n) then ClearTrace(saved) end
    end
    if saved and type(saved.picks) == "table" and Copper(price) and not reset and FM.IsSniped(key) then
        if Copper(price) == shown then price = saved.p else Priced.One(saved, Copper(price)) end
    end
    return Set(key, price, units, reset)
end

-- One item out of the list: its hit and what was seen of it go, a purchase of it that is not confirmed yet is
-- cancelled (a confirmed one only the server's answer ends). Its saved price, number and count stay for next time (the
-- count and the picks it was sniped for start again when it is added again). Returns whether it was in the list
local function Remove(s, key)
    local i = IndexOf(s.list, key)
    if i then table_remove(s.list, i) end
    S.hits[key] = nil
    S.seen[key] = nil
    Forget(key)
    if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
    return i ~= nil
end

function FM.SnipeRemove(key)
    local s = Data()
    if not s then return end
    Remove(s, key)
    Refresh()
    WatchFollows(key)
end

-- Whether a listed item goes with the window's Clear done / Clear paused / Clear all (FRV-223): "done" = its Bought now
-- reached its limit, "paused" = paused, nil = every item; an item both done and paused goes with either
local function Clears(key, which)
    if which == "done" then
        local left = Left(key)
        return left ~= nil and left <= 0
    end
    if which == "paused" then return Paused(key) end
    return true
end

-- How many listed items Clear done / Clear paused / Clear all would remove (FRV-223)
function FM.SnipeClearCount(which)
    local n = 0
    for _, key in ipairs(FM.SnipeList()) do
        if Clears(key, which) then n = n + 1 end
    end
    return n
end

-- The window's Clear buttons (FRV-171, FRV-223): the items they take leave the list as with their row's x (which = nil:
-- every item, paused ones too; "done"; "paused"). The day's gold and units (Bought today) stay, and so do each item's
-- buyout and number for when it is added again. Returns how many items it stopped sniping
function FM.SnipeClear(which)
    local s = Data()
    if not s then return 0 end
    local n = 0
    for i = #s.list, 1, -1 do
        local key = s.list[i]
        if Clears(key, which) and Remove(s, key) then
            n = n + 1
            WatchFollows(key)
        end
    end
    Refresh()
    return n
end

-- Pause (on) or resume a sniped item (FRV-101, the window's pause button). Pausing takes its hit and stops a purchase
-- of it that is not confirmed yet (a confirmed one only the server's answer ends); resuming looks at the results the
-- client already holds, so an offer at its price shows without waiting for its next search. Returns true when done
function FM.SnipeSetPaused(key, on)
    local saved = FM.IsSniped(key) and FM.SnipeSaved(key)
    if not saved then return false end
    saved.paused = on and true or nil
    S.fails[key] = nil -- the item's last failure (FRV-373) is said again
    Forget(key)
    if on then
        S.hits[key] = nil
        if S.seen[key] then S.seen[key].short = nil end
        if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
    else
        EvaluateHeld(key)
    end
    Refresh()
    WatchFollows(key)
    return true
end

-- "Every sniped item needs max units" switched (FRV-506, the settings page and its Defaults): an item that now waits for its
-- number loses its hit and a purchase of it that is not confirmed yet; one that no longer waits looks at the results the
-- client holds. Switched on, a saved "Add it without max units" stays saved (FRV-586; it was rewritten until 1.163):
-- FM.SnipeNoPlanMode reads it as the Amount dialog while the requirement is on, and switched off it is back
function FM.SnipeUnitsRuleChanged()
    for _, key in ipairs(FM.SnipeList()) do
        if (Left(key)) == nil then
            if NeedsUnits(key) then
                S.hits[key] = nil
                if S.seen[key] then S.seen[key].short = nil end
                if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
            else
                EvaluateHeld(key)
            end
            WatchFollows(key)
        end
    end
    Refresh()
end

-- One snipe from the market table (FRV-128, the maintainer's rule after review round 2): true and the units added to
-- the item's limit, or false and why ("price", "auction"). mode "add" (Shift+click, the row menu's Snipe) adds the
-- units to the limit the item has and keeps what was bought (two picks needing one material sum up); an item in the
-- list without a limit gets its Bought now plus the units (review round 3: left unlimited it would buy far more than
-- the pick at the pick's price); mode "restart" (Shift+right-click) sets the limit to the units and starts the count
-- at 0. An item added to the list (again) gets the units and starts at 0 either way. units nil keeps the limit of an
-- item in the list; one that is not has none, also when it was sniped before (FRV-608). restarted[key] = true once a
-- restart in this call reset it: the same material again adds to it.
-- trace = { pick = the pick's item key, at = its plan's time } (FRV-143): the pick is remembered with its units and
-- the logged-in character (FRV-169). For a pick the item is traced for already, units = what the sniper shall still buy
-- for it (FRV-608, ui/table/Tooltips.lua ClickUnits; 0 = nothing more): what its entry has less is added (Topped; its
-- units of an older plan are replaced, "updated"), and nothing when it has them (true, nil, 0, "again", or "price" when
-- only the price is new). The same pick of another character is left alone and this one adds as a pick of its own. While
-- max units are required (FRV-506) an item that would be left without a number is refused (false, "units"), unless
-- bare: added for its number to be typed in the window.
-- price (FRV-927): a pick's is for its own units, the other picks and your part keep theirs; units without a pick are your
-- part, theirs is the item's; a price without units is for every unit of the item, as one typed in the window
local function AddFromTable(key, price, units, mode, restarted, trace, bare)
    price = tonumber(price)
    if type(key) ~= "string" or not price or price < 1 then return false, "price" end
    if Kind(key) == "item" then return false, "auction" end
    units = tonumber(units)
    if units and units ~= units then units = nil end
    units = units and math_floor(units)
    local sniped = FM.IsSniped(key)
    local n -- the limit it has: only an item in the list has one (FRV-608)
    if sniped then _, n = Left(key) end
    local reset = mode == "restart" and not (restarted and restarted[key])
    local saved = FM.SnipeSaved(key)
    -- this character's entry of the pick (FRV-169): the same pick sent by another character is a pick of its own
    local me = FM.PlayerName()
    local traced = trace and units and sniped and not reset and saved and MyTrace((TracedNow(saved)), trace.pick, me) or nil
    local lost = trace and type(trace.lost) == "table" and trace.lost[key] or nil -- (of the units: those it buys again, FRV-739)
    -- the item's price beside a pick: your part's, the pick's where nothing of the limit is yours
    local ofItem = price
    if trace and n and not reset and saved then
        local _, sum = TracedNow(saved)
        if n - math_max(0, math_floor(tonumber(saved.got) or 0)) > sum then ofItem = ItemPrice(key) or price end
    end
    if traced and traced.at == trace.at and units <= traced.left then
        -- nothing short (FRV-608): nothing is added; a new "up to" price of the plan is set, the limit, the count and
        -- the picks stay (review round 4)
        saved.picks[traced.id].lost = (lost or 0) > 0 and lost or nil
        if math_floor(price) ~= traced.p then
            Forget(key)
            Topped(saved, traced.id, traced.left, trace.at, lost, math_floor(price))
            if not Set(key, ofItem, nil) then return false, "price" end
            return true, nil, 0, "price"
        end
        return true, nil, 0, "again"
    end
    if units and units < 1 then units = nil end
    if trace and not units then trace, ofItem = nil, price end -- a pick without units: nothing to trace
    local limit, added, how = units, nil, nil
    if units and traced then
        if traced.p ~= math_floor(price) then Forget(key) end
        limit, added = Topped(saved, traced.id, units, trace.at, lost, math_floor(price))
        if traced.at ~= trace.at then how = "updated" end
    elseif units and sniped and not reset then
        limit, added = (n or (saved and math_max(0, math_floor(tonumber(saved.got) or 0)) or 0)) + units, units
    end
    -- no units and no number of its own: it would buy what the budget allows (FRV-506)
    if not limit and not n and not bare and UnitsRequired() then return false, "units" end
    -- an item added to the list without units does not get the number it had before (FRV-608)
    if limit == nil and not sniped then limit = false end
    if not trace and not units and sniped and not reset then Priced.One(saved, math_floor(price)) end
    if not Set(key, ofItem, limit, reset) then return false, "price" end
    if reset and restarted then restarted[key] = true end
    saved = FM.SnipeSaved(key)
    if trace and saved and not traced then
        local id = TraceId(trace.pick, me)
        if sniped and not reset then
            -- one more pick: its units are still to buy from now, the picks traced before keep what is left of theirs
            local list, _, ceil, rights = TracedNow(saved)
            local picks, p = {}, math_floor(price)
            for _, t in ipairs(list) do picks[t.id] = Priced.Kept(t) end
            picks[id] = TraceEntry(id, trace.pick, units, trace.at, me, units, lost, p)
            rights[p] = (rights[p] or 0) + units
            Priced.Write(saved, picks, (list[1] and ceil or 0) + units, rights) -- the ceiling grows by what this pick is sent with
            if not list[1] then saved.traceId = NewTraceId() end
            -- Set looked at what the client holds before this pick was there: again with its units and price (the hit it may
            -- have made stays until then, so an offer sounds once); a price the item did not have takes the answers as they are
            local known = saved.p == p
            for _, t in ipairs(list) do known = known or t.p == p end
            if not known then Forget(key) end
            EvaluateHeld(key)
        else
            -- a new item, or its count started again: this pick alone (FM.SnipeFromPlan sends a traced pick's
            -- material once, a material listed twice summed up)
            Priced.Write(saved, { [id] = TraceEntry(id, trace.pick, units, trace.at, me, units, lost, math_floor(price)) }, units, {})
            saved.traceId = NewTraceId()
        end
    end
    return true, nil, added, how
end

-- "144 Heavy Leather up to 2s 75c", "Heavy Leather up to 2s 75c (37 / 144 bought)" for the chat, "8 Rune Thread up to 44s
-- for 5 and 60s for 3" with picks of several prices (FM.SnipePriceText, FRV-927), the real count also
-- when it is above the number ("(150 / 60 bought, done)"); added: "40 added" to the limit (FRV-128), restarted:
-- "count started again", how: "already sniped for this plan" ("again") or "updated to the new plan" (FRV-143);
-- "(paused)" after it while the item is paused in the window (FRV-101), and a note while it waits for its max units
-- (FRV-506)
local HOW_TEXT = { again = "already sniped for this plan", updated = "updated to the new plan",
    price = "this plan's price, no units added" }
local function Describe(key, added, restarted, how)
    local text = Name(key) .. " up to " .. FM.SnipePriceText(key)
    local left, n = Left(key)
    local saved = FM.SnipeSaved(key)
    local got = saved and math_max(0, math_floor(tonumber(saved.got) or 0)) or 0
    local notes = {}
    if n and got > 0 then
        notes[#notes + 1] = string_format("%s / %s bought%s", FM.FormatCount(got), FM.FormatCount(n), left <= 0 and ", done" or "")
    elseif n then
        text = FM.FormatCount(n) .. " " .. text
    end
    if added and added > 0 then notes[#notes + 1] = FM.FormatCount(added) .. " added" end
    if restarted then notes[#notes + 1] = "count started again" end
    if how and HOW_TEXT[how] then notes[#notes + 1] = HOW_TEXT[how] end
    if notes[1] then text = text .. " (" .. table_concat(notes, ", ") .. ")" end
    if Paused(key) then text = text .. " (paused)" end
    if NeedsUnits(key) then text = text .. " (no max units yet: it buys nothing until you set them in the sniper window)" end
    return text
end

-- The window opens with the item loaded when the AH is open; away from it the snipes wait for the window there
local function OpenAt(key)
    if FM.ahOpen and FM.ShowSnipe then FM.ShowSnipe(key) end
    EvaluateHeld(key) -- the window may have started sniping only now, after SnipeSet
end

-- The end of a pick's chat line (FRV-608): its AH purchases the click left out, bought in full since the plan (trace.bought
-- = { { key, units }, ... }, ui/table/Tooltips.lua SnipeTargets): "; bought since the plan: 64 Turtle Scale, 8 Heavy
-- Silken Thread". Without it a click named only the rest, as if the bought ones had never been sent. Then the crafting
-- stations it left out because the sniper has one (trace.shared, FRV-740)
local function BoughtText(trace)
    local list = trace and type(trace.bought) == "table" and trace.bought or {}
    local parts, text = {}, ""
    for i, b in ipairs(list) do parts[i] = FM.FormatCount(b.units) .. " " .. Name(b.key) end
    if parts[1] then text = "; bought since the plan: " .. table_concat(parts, ", ") end
    for _, s in ipairs(trace and type(trace.shared) == "table" and trace.shared or {}) do
        text = text .. "; " .. Name(s.key) .. " not added: " .. (s.paused and "in the sniper already, paused" or "the sniper already buys one")
    end
    return text
end

-- An item sent without a plan (FRV-506): no units, no number of its own (an item that is not in the list has none, also
-- when it was sniped before: FRV-608), and a key and a price the sniper takes (else AddFromTable says why it cannot)
local function WithoutPlan(key, price, units)
    local u = tonumber(units)
    if u and u == u and u >= 1 then return false end
    price = tonumber(price)
    if type(key) ~= "string" or not FM.ItemIDFromKey(key) or not price or price < 1 or Kind(key) == "item" then return false end
    return not FM.IsSniped(key) or (Left(key)) == nil
end

-- " (Shift+RMB starts the count again)" after a click that added nothing: that click as it is bound now, nothing
-- while it is not (FRV-709)
local function RestartNote(text)
    local keys = FM.GuideKeys("row.snipeRestart")
    return keys and (" (" .. keys .. " " .. text .. ")") or ""
end

-- The market table (Shift-click, the row menu): snipe this item at the table's price. units = the plan's number
-- ("buy at most"), nil keeps the number of an item in the list; mode "add" (default: adds the units to the item's limit,
-- what was bought stays counted) or "restart" (the limit is the units, the count starts at 0), FRV-128; trace as
-- AddFromTable's (FRV-143: a pick, its units what the sniper shall still buy for it: FRV-608), with .name for the chat
-- and .bought (BoughtText); resume: a snipe of the item paused in the window snipes again once it is added (a
-- watch's "Snipe at", FRV-149). An item without a plan (FRV-506: no units, no number) goes by FM.SnipeNoPlanMode: the
-- Amount dialog asks for its number (nothing is added now: false, "ask"; its Enter comes back here with the number),
-- or it is added and the sniper window opens with its max units focused, or (requirement off) it is added as it is
function FM.SnipeFromTable(key, price, units, mode, trace, resume)
    -- the sniper off (FRV-253): the table's Shift+click and its row menu say so, nothing is added
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper")
        return false
    end
    local bare = false
    if WithoutPlan(key, price, units) then
        local noPlan = FM.SnipeNoPlanMode()
        if noPlan == "dialog" and FM.SnipeAskAmount then
            FM.SnipeAskAmount(key, math_floor(tonumber(price)), mode, resume)
            return false, "ask"
        end
        bare = noPlan == "focus"
    end
    local restarted = {}
    local ok, why, added, how = AddFromTable(key, price, units, mode, restarted, trace, bare)
    if not ok then
        if why == "auction" then
            FM.PrintError("Failed to snipe " .. Name(key) .. ": only stackable items (commodities) can be sniped.")
        elseif why == "units" then
            FM.PrintError("Failed to snipe " .. Name(key) .. ": it has no max units (Settings > Sniper: Every sniped item needs max units).")
        else
            FM.PrintError("Failed to snipe: the table has no buy price for it.")
        end
        return false
    end
    if resume and Paused(key) then FM.SnipeSetPaused(key, false) end
    if how == "again" then
        FM.Print("Already sniping " .. Describe(key) .. (trace.name and (" for " .. trace.name) or "")
            .. " with this plan: nothing added" .. RestartNote("starts the count again") .. BoughtText(trace))
    else
        FM.Print("Sniping " .. Describe(key, added, restarted[key], how) .. (trace and trace.name and (" for " .. trace.name) or "")
            .. BoughtText(trace))
    end
    if bare and FM.ShowSnipe then
        -- its number is typed in the window (FRV-506), also away from the AH
        FM.ShowSnipe(key, "units")
        EvaluateHeld(key)
    else
        OpenAt(key)
    end
    WatchFollows(key)
    return true
end

-- A pick of the market table (FRV-44): snipe every AH purchase of its plan, each at its "up to" price with its units.
-- buys = { { key, price, units }, ... }, the biggest spend first; mode as FM.SnipeFromTable (a material listed twice
-- sums up, also after a restart); one chat line names each item once, the window opens with mainKey loaded (the AH
-- open). trace = { pick = the pick's item key, at = its plan's time, bought } (FRV-143): the picks each item is sniped
-- for are remembered; a pick sent again adds what it is short of (AddFromTable, FRV-608), and when that is nothing for
-- every item its chat line says so. bought: the purchases the line names as bought since the plan (BoughtText)
function FM.SnipeFromPlan(name, buys, mainKey, mode, trace)
    -- the sniper off (FRV-253): a pick of several materials is refused too, nothing is added (review round 1 of PR 108)
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper")
        return false
    end
    if trace then
        -- a traced pick sends each material once: one listed twice sums up, at the dearer price
        local merged, byKey = {}, {}
        for _, b in ipairs(type(buys) == "table" and buys or {}) do
            local m = byKey[b.key]
            if m then
                m.units = (m.units or 0) + (b.units or 0)
                if (b.price or 0) > (m.price or 0) then m.price = b.price end
            else
                m = { key = b.key, price = b.price, units = b.units }
                byKey[b.key] = m
                merged[#merged + 1] = m
            end
        end
        buys = merged
        trace = { pick = trace.pick, at = trace.at, name = name, bought = trace.bought, lost = trace.lost,
            shared = trace.shared }
    end
    if type(buys) ~= "table" or #buys <= 1 then
        local b = type(buys) == "table" and buys[1]
        return b and FM.SnipeFromTable(b.key, b.price, b.units, mode, trace) or false
    end
    local order, addedOf, before, skipped, first, restarted, hows, bare = {}, {}, {}, {}, nil, {}, {}, {}
    for _, b in ipairs(buys) do
        if before[b.key] == nil then before[b.key] = FM.IsSniped(b.key) end
        local ok, why, more, how = AddFromTable(b.key, b.price, b.units, mode, restarted, trace)
        if ok then
            if addedOf[b.key] == nil then order[#order + 1] = b.key end
            addedOf[b.key] = (addedOf[b.key] or 0) + (more or 0)
            hows[b.key] = how
            first = first or b.key
        elseif why == "auction" then
            skipped[#skipped + 1] = Name(b.key)
        elseif why == "units" then
            bare[#bare + 1] = Name(b.key) -- a purchase without units while max units are required (FRV-506)
        end
    end
    -- "40 added" only for an item that was in the list before this click and kept its count
    local added = {}
    for i, key in ipairs(order) do
        added[i] = Describe(key, before[key] and not restarted[key] and addedOf[key] or nil, restarted[key], hows[key])
    end
    local sold = #skipped > 0 and ("sold per auction, can't be sniped: " .. table_concat(skipped, ", ")) or nil
    if bare[1] then
        local none = "no max units, not added: " .. table_concat(bare, ", ")
        sold = sold and (sold .. "; " .. none) or none
    end
    if not first then
        FM.PrintError("Failed to snipe for " .. tostring(name) .. ": " .. (sold or "the plan buys nothing at the AH") .. ".")
        return false
    end
    -- the pick is in the sniper already with all it still has to buy: nothing was added (FRV-143, FRV-608)
    local again = true
    for _, key in ipairs(order) do
        if hows[key] ~= "again" then again = false end
    end
    if again then
        local list = {}
        for i, key in ipairs(order) do list[i] = Describe(key) end
        FM.Print(string_format("Already sniping %d item%s for %s with this plan, nothing added: %s%s%s", #list, #list == 1 and "" or "s",
            tostring(name), table_concat(list, ", "), RestartNote("starts the counts again"), BoughtText(trace)))
    else
        FM.Print(string_format("Sniping %d item%s for %s: %s", #added, #added == 1 and "" or "s", tostring(name),
            table_concat(added, ", ")) .. BoughtText(trace) .. (sold and ("; " .. sold) or ""))
    end
    OpenAt(FM.IsSniped(mainKey) and mainKey or first)
    for _, b in ipairs(buys) do
        if b.key ~= mainKey and FM.IsSniped(b.key) then EvaluateHeld(b.key) end
    end
    return true
end

-- A new Picks plan (trade/calc/, after Refresh or an automatic plan with the lock off; FRV-143): every sniped item
-- traced for a pick of an older plan follows the new one. A pick in it gets the units its plan still has to buy of the
-- item at the AH (FM.PickBuysLeft: less what was bought while the plan was made, FRV-608), the item's picks together
-- never more than they still had to buy (Capped: the follow buys nothing you did not click for, so it may leave a pick
-- short; a Shift+click on the pick adds the rest, FRV-608); a pick in it that no longer buys the item at the AH none. A
-- pick the plan does not show stays as it was, and so does your part of the limit. Only the units follow: each pick's
-- price stays the one you sniped it at (a Shift+click on the pick sets the new plan's), and its units are bought at no more
-- (Priced.Follow, FRV-927; free: a pick you clicked whose units another pick of a lower price has gets them at its own).
-- picks = the plan's picks (also those out of scope), at = its time.
-- One chat line names the items whose limit changed; an item nothing is left to buy for and nothing was bought of
-- leaves the list (its saved price and number stay, as after the window's X). Only the picks of the logged-in character
-- follow (FRV-169: the plan counts its bags, bank, gold and recipes; a pick another character sent keeps its units and
-- keeps its item in the list); a pick saved before 1.46 without a character follows as before. changed = the key of a
-- pick whose amount you set in the table (FRV-154), or true for every pick of the plan shown (FRV-188: the plan made
-- again around your amounts keeps its time; FRV-189: a purchase by hand), each given what it still has to buy
-- (FM.PickBuysLeft): it follows within the plan it was sent for too, and it stays traced for every item it was sniped
-- for, at 0 where it has nothing to buy now: bought in full, or covered by your stock at the lower number (review rounds
-- 5 and 6 of PR 69; a new plan drops a pick that no longer buys an item, but an amount can be taken back within the
-- same plan). That holds while
-- the item stays in the list. An item nothing was bought of, which no other pick and no number of yours needs, has
-- no limit left (0 is no limit, Left), so it leaves the list here too and the chat names it; only the items in the
-- list are followed, so its number put back does not bring it back: a Shift+click on the pick sends it again (review
-- round 7). A frozen pick in a new plan (FRV-404: its units are still its own older plan's) gives what it still has to
-- buy (FM.PickBuysLeft), never its plan's units again.
-- Units of a pick's that are gone from your bags (sold, used by another craft; FRV-739: b.lost of its purchases) are bought
-- again on top of what you clicked for, and no more once they are back (Retrace): FM.SnipeFollowStock, after your bags changed.
-- reread = true: the plan shown was read again from what you hold (a light pass, FRV-768): units bought again are among a
-- pick's purchases from then on and no longer named lost, which does not mean that they are back
function FM.SnipeFollowPlan(picks, at, changed, reread, free)
    local s = Data()
    if not s or type(at) ~= "number" then return end
    local plan, lostOf = {}, {}
    for _, p in ipairs(type(picks) == "table" and picks or {}) do
        if type(p) == "table" and type(p.key) == "string" then
            local units, lost = {}, {}
            -- a pick of the plan knows when it was planned; the lists of an edit (trade/calc/Light.lua ShownBuysLeft) hold
            -- what is still to buy already
            local planned = p.frozen or type(p.planAt) == "number" or type(p.buysAt) == "number"
            local buys = planned and FM.PickBuysLeft and FM.PickBuysLeft(p) or p.buys
            for _, b in ipairs(type(buys) == "table" and buys or {}) do
                if type(b.key) == "string" and IsNumber(b.ah) and b.ah > 0 then units[b.key] = (units[b.key] or 0) + b.ah end
                if type(b.key) == "string" and IsNumber(b.lost) then lost[b.key] = (lost[b.key] or 0) + b.lost end
            end
            plan[p.key], lostOf[p.key] = units, lost
        end
    end
    local keys = {}
    for i, key in ipairs(s.list) do keys[i] = key end -- a copy: an item may leave the list on the way
    local me = FM.PlayerName()
    local changes, removed = {}, {}
    for _, key in ipairs(keys) do
        local saved = s.saved[key]
        local shares, keep, lost, follow = {}, {}, {}, false
        for _, t in ipairs(TraceList(saved)) do
            -- only a pick this plan has (review round 1: a filter or profession you only look at keeps the others),
            -- and only one this character sent (FRV-169)
            local within = changed == true or t.pick == changed
            if (t.char == nil or t.char == me) and (t.at ~= at or within) and plan[t.pick] then
                follow = true
                shares[t.id], lost[t.id] = plan[t.pick][key] or 0, lostOf[t.pick][key]
                if within then keep[t.id] = true end
            end
        end
        if follow then
            local before, was = Left(key), FM.SnipePriceText(key)
            local limit = Retrace(saved, shares, at, keep, lost, changed ~= nil and not reread, free, FM.SnipeInFlight(key) > 0)
            if limit < 1 then
                FM.SnipeRemove(key) -- no pick needs it and nothing was bought: it leaves the list
                removed[#removed + 1] = Name(key)
            else
                saved.n = limit
                local after = Left(key)
                if after ~= before or FM.SnipePriceText(key) ~= was then
                    S.hits[key] = nil -- it was sized for the old limit (a purchase on its way is checked again at its quote)
                    EvaluateHeld(key)
                end
                if after ~= before then
                    changes[#changes + 1] = string_format("%s %s left (was %s)", Name(key), FM.FormatCount(after or 0),
                        FM.FormatCount(before or 0))
                end
            end
        end
    end
    if changes[1] or removed[1] then
        -- (within the plan shown: an amount you set, a purchase by hand, FRV-154, FRV-188, FRV-189)
        ChatLine((changed ~= nil and "The sniper follows the plan: " or "The sniper follows the new plan: ") .. table_concat(changes, ", ")
            .. (removed[1] and ((changes[1] and "; " or "") .. "no pick needs " .. table_concat(removed, ", ") .. " any more, removed") or ""))
        Refresh()
    end
end

---------------------------------------------------------------- Blizzard's AH window

local function Shown(frame)
    return type(frame) == "table" and frame.IsShown and frame:IsShown() or false
end

-- Blizzard's buy window is open: its quotes and answers would look like ours
local function BlizzardBuying()
    local ah = _G.AuctionHouseFrame
    return type(ah) == "table" and Shown(ah.BuyDialog)
end

FM.BlizzardBuying = BlizzardBuying -- the Buy tab's purchases (trade/Purchase.lua, FRV-496)

-- The item Blizzard's commodity Buy page shows, nil while it is closed (only reads the page)
local function BuyPageItem()
    local ah = _G.AuctionHouseFrame
    local page = type(ah) == "table" and ah.CommoditiesBuyFrame
    if not Shown(page) then return nil end
    local ok, itemID = false, nil
    if type(page.GetItemID) == "function" then ok, itemID = pcall(page.GetItemID, page) end
    if not (ok and IsNumber(itemID)) then
        -- its item link is not cached yet: the price list's own item
        local list = page.ItemList
        itemID = type(list) == "table" and list.itemID or nil
    end
    if IsNumber(itemID) then return itemID end
    return nil
end

-- Blizzard shows a commodity's Sell page, or the Buy page of an item that is not sniped: its list reads the
-- results of its own item and resets on every new result, so our searches would empty it ("sell" / "buy"). Our Selling page
-- shows ("selling", FRV-933): every search keeps the AH busy for about half a second, and Post would go grey each time
local function BlizzardPageInTheWay()
    if FM.AHPageShown and FM.AHPageShown() == "sell" then return "selling" end
    local ah = _G.AuctionHouseFrame
    if type(ah) ~= "table" then return nil end
    if Shown(ah.CommoditiesSellFrame) then return "sell" end
    if not Shown(ah.CommoditiesBuyFrame) then return nil end
    local itemID = BuyPageItem()
    if itemID and FM.IsSniped(tostring(itemID)) then return nil end -- sniped there, see Tick
    return "buy"
end
FM.SnipePageInTheWay = BlizzardPageInTheWay -- the shared search queue pauses the same way (scan/SearchQueue.lua, FRV-50)

-- Why no purchase may start now (nil = it may)
local function HoldReason()
    local now = GetTime()
    while S.orphans[1] and now - S.orphans[1].orphanedAt > ORPHAN_KEEP do
        table_remove(S.orphans, 1) -- given up; its gold stays counted
    end
    local newest = S.orphans[#S.orphans]
    if newest and now - newest.orphanedAt <= ORPHAN_HOLD then
        return "waiting for the server's answer to an earlier purchase"
    end
    if now < S.quoteHold then return "waiting for a late price of a cancelled purchase" end
    if S.foreign and now - S.foreign.at >= QUOTE_TIMEOUT then S.foreign = nil end
    if S.foreign then return "another window's purchase waits for its price" end
    if BlizzardBuying() then return "Blizzard's buy window is open" end
    -- one purchase at a time with the Buy tab (FRV-496, trade/Purchase.lua)
    return FM.PurchaseHoldsSniper and FM.PurchaseHoldsSniper() or nil
end

-- A purchase of the sniper waits for its answer: no search goes out meanwhile (scan/SearchQueue.lua, FRV-728)
function FM.SnipeBuying()
    return S.buy ~= nil
end

-- Why the Buy tab may start no purchase now (nil = it may, FRV-496): the sniper's waits, or what holds the sniper back
function FM.SnipeBusyReason()
    if S.buy then return "the sniper's purchase waits for its answer" end
    return HoldReason()
end

---------------------------------------------------------------- searching

-- The searches go out through the queue the Sell tab shares (scan/SearchQueue.lua, FRV-50): its send, its pause for a
-- deep scan (FRV-130), and the Sell tab's request in the sniper's slot
local DeepScanBusy = FM.SearchDeepScanBusy

local function Searchable(key, b)
    if Kind(key) == "item" or not ItemPrice(key) or Paused(key) or NeedsUnits(key) then return false end
    local left = Left(key)
    if left and left <= 0 then return false end -- done: its number is bought
    return Room(b) > 0
end

-- The next item of the round robin, leaving out the ones in skip (the hot ones, FRV-615)
local function NextKey(b, skip)
    local list = FM.SnipeList()
    local n = #list
    if n == 0 then return nil end
    if S.next > n then S.next = 1 end
    for step = 0, n - 1 do
        local i = ((S.next - 1 + step) % n) + 1
        local key = list[i]
        if not (skip and skip[key]) and Searchable(key, b) then
            S.next = (i % n) + 1
            return key
        end
    end
    return nil
end

-- The hot items (FRV-615): searched now and bought, refused or offered within HOT_KEEP, as a set; nil without any
local function HotItems(b)
    local now, hot = GetTime(), nil
    for _, key in ipairs(FM.SnipeList()) do
        local at = S.hot[key]
        if at and now - at <= HOT_KEEP and Searchable(key, b) then
            hot = hot or {}
            hot[key] = true
        end
    end
    return hot
end

-- Whether what waits for the hot items may go now: always without one, else once it waited HOT_HOLD in a row
local function MayGo(what, hot)
    if not hot then
        S.held[what] = nil
        return true
    end
    local now = GetTime()
    S.held[what] = S.held[what] or now
    return now - S.held[what] >= HOT_HOLD
end

-- The sniped item to search (FRV-615). Without a hot item the round robin. With one: first the item whose purchase just
-- ended (the server's list of it changed), unless a hit of it is ready; then a hot item and one of the others in turn,
-- several hot ones each in its turn. Purchases that follow each other without a break would keep the others out: one
-- of them goes after HOT_HOLD all the same
local function NextSniped(b, hot)
    if not hot then
        S.first, S.held.other = nil, nil
        return NextKey(b)
    end
    local first = S.first
    if first and (not hot[first] or S.hits[first]) then first = nil end
    local waited = MayGo("other", hot)
    if waited or (hot[S.lastKey or ""] and not first) then
        local key = NextKey(b, hot)
        if key then
            S.held.other = nil
            return key
        end
    end
    S.first = nil
    if first then return first end
    local best
    for _, key in ipairs(FM.SnipeList()) do
        if hot[key] and (not best or (S.searchedAt[key] or 0) < (S.searchedAt[best] or 0)) then best = key end
    end
    return best
end

-- The median of a list of numbers (sorted by it) in whole milliseconds, for the log
local function MedianMs(list)
    local n = #list
    if n == 0 then return "" end
    table_sort(list)
    local mid = math_floor(n / 2)
    return LogNumber((n % 2 == 1 and list[mid + 1] or (list[mid] + list[mid + 1]) / 2) * 1000 + 0.5)
end

-- The line of the search pace (FRV-715), none when there is nothing to tell; the count starts again
local function WritePace()
    local p = S.pace
    S.pace = NewPace()
    if p.n == 0 and p.dropped == 0 and p.busy == 0 then return end
    AddLine("times", TIMES_MAX, table_concat({ LogNumber(time()), "p", p.n, MedianMs(p.gaps), MedianMs(p.answers), p.dropped,
        p.busy, S.slow and 1 or 0 }, ","))
end

-- A search of the sniper left (sent = when)
local function PaceSent(sent)
    if S.pace.last then S.pace.gaps[#S.pace.gaps + 1] = sent - S.pace.last end
    if S.pace.n >= PACE_SEARCHES then WritePace() end -- with the last one's answer
    S.pace.n, S.pace.last = S.pace.n + 1, sent
end

-- The answer to the search the sniper waits for came
local function PaceAnswered(waiting)
    S.pace.answers[#S.pace.answers + 1] = GetTime() - waiting.sent
end

-- The AH objects while sniping (FRV-715): what = "dropped" (a message) or "busy" (its error IsBusy). Searches keep SLOW_GAP
-- until it closes, said once
local function AHObjects(what)
    if not S.active then return end
    S.pace[what] = S.pace[what] + 1
    if S.slow then return end
    S.slow = true
    FM.Print("The AH could not keep up with the sniper's searches. Until you close it they go out at most every", SLOW_GAP .. " s")
end

local function SendSearch(key)
    if not FM.ItemIDFromKey(key) then return end
    S.lastSent = GetTime()
    S.searchedAt[key] = S.lastSent
    local itemID, sent = FM.SearchSend(key, "sniper")
    if itemID then
        S.waiting = { itemID = itemID, key = key, sent = sent }
        PaceSent(sent)
    end
end

-- Items sniping searches now (not sold per auction, with a price, not paused, not waiting for its max units, not done,
-- budget left)
local function CountSearchable(b)
    local n = 0
    for _, key in ipairs(FM.SnipeList()) do
        if Searchable(key, b) then n = n + 1 end
    end
    return n
end

-- One more search of the round over n items, of the one named id (an item's key, "watch" for the watched item's turn):
-- the first search after all n were searched starts the next round, and the round before took from its first search to
-- this one (the banner's "a round takes about ...", FRV-40). An item searched again before its round ended (a hot one,
-- FRV-615) makes the round longer, it does not count as another item
local function CountRound(n, id)
    local now = GetTime()
    if not S.roundStart or S.roundDone >= n then
        if S.roundStart then S.roundTime = now - S.roundStart end
        S.roundStart, S.roundDone = now, 0
        wipe(S.roundSeen)
    end
    if not S.roundSeen[id] then
        S.roundSeen[id] = true
        S.roundDone = S.roundDone + 1
    end
end

---------------------------------------------------------------- watched items (FRV-151)

-- The watched items join the round: the setting on and the marketplace on (its watches say nothing while it is off)
local function WatchChecksOn()
    return FM.WatchKeys ~= nil and FM.GetSettings().watchLiveCheck ~= false and (not FM.MarketEnabled or FM.MarketEnabled())
end

-- A watched item the round checks: its watch not paused, and not an item its snipe searches anyway (b: the budget, nil
-- when there is none yet)
local function WatchCheckable(key, b)
    local w = FM.WatchOf and FM.WatchOf(key)
    if type(w) ~= "table" or w.p then return false end
    return not (b and FM.IsSniped(key) and Searchable(key, b))
end

-- How many watched items the round checks (the banner's "also checking 12 watched items"), 0 with the setting off
local function CountWatches(b)
    if not WatchChecksOn() then return 0 end
    local n = 0
    for _, key in ipairs(FM.WatchKeys()) do
        if WatchCheckable(key, b) then n = n + 1 end
    end
    return n
end

-- A Blizzard page whose list a search of another item would replace: any Buy or Sell page, its Auctions tab (the
-- sniper's own pause lets the Buy page of a sniped item be, where it searches that item only); and our Selling page
local function WatchPageShown()
    if FM.AHPageShown and FM.AHPageShown() == "sell" then return true end
    local ah = _G.AuctionHouseFrame
    if type(ah) ~= "table" then return false end
    return Shown(ah.CommoditiesBuyFrame) or Shown(ah.ItemBuyFrame) or Shown(ah.CommoditiesSellFrame)
        or Shown(ah.ItemSellFrame) or Shown(ah.AuctionsFrame)
end

-- The next watched item to search (round robin), nil when none may go now: a hit waits for the wheel (a search of
-- another item must never delay or replace it; waited = they waited HOT_HOLD for hot items, FRV-615: one goes), a
-- Blizzard page is in the way, or none is left. An item the client does not know yet waits for a later turn (Kind asks
-- for its data), and so does gear with "of the ..." variants whose check may not start now (FM.SearchWatchVaried). Such a
-- check takes a turn per search (FRV-778): the item keeps the turns until it is over, and no other goes while one is read
local function NextWatch(b, waited)
    if not WatchChecksOn() or (next(S.hits) ~= nil and not waited) or WatchPageShown() then return nil end
    local going, ready = FM.SearchWatchGoing()
    if going and WatchCheckable(going, b) then return ready and going or nil end
    local keys = FM.WatchKeys()
    local n = #keys
    if n == 0 then return nil end
    if S.watchNext > n then S.watchNext = 1 end
    for step = 0, n - 1 do
        local i = ((S.watchNext - 1 + step) % n) + 1
        local key = keys[i]
        local kind = WatchCheckable(key, b) and FM.ItemIDFromKey(key) and Kind(key) or "unknown"
        local varied, may
        if kind == "item" then varied, may = FM.SearchWatchVaried(key) end
        if kind ~= "unknown" and (may or not varied) then
            S.watchNext = (i % n) + 1
            return key
        end
    end
    return nil
end

-- The search of a watched item: a commodity's as the sniper's own, an item sold per auction's as the Sell tab's (its
-- answer is an item search, which scan/Search.lua reads; the sniper only ends its wait). The AH leaves that one unanswered
-- for gear with "of the ..." variants: the search queue checks those by their variants' own keys and waits for each answer
-- itself (FRV-778, FM.SearchBusy holds the sniper's next search meanwhile)
local function SendWatchSearch(key)
    local now = GetTime()
    S.lastSent, S.watchSent = now, now
    if Kind(key) == "item" and FM.SearchWatchVaried(key) then
        local itemID, sent = FM.SearchWatchSend(key)
        if itemID then
            PaceSent(sent)
            S.watchAsked[itemID] = now
        end
        return
    end
    local itemID, sent = FM.SearchSend(key, "sniper", Kind(key) == "item" and "i" or nil)
    if itemID then
        S.waiting = { itemID = itemID, key = key, sent = sent, watch = true }
        PaceSent(sent)
        S.watchAsked[itemID] = now
    end
end

-- The answer to the sniper's own search of a watched item is coming: its log is kept once per 10 minutes, as a sniped
-- item's (an item keeps 40 search records)
local function AskedAsWatch(key)
    local itemID = FM.ItemIDFromKey(key)
    local t = itemID and S.watchAsked[itemID]
    return t ~= nil and GetTime() - t <= RESULT_TIMEOUT + 1
end

-- "12 watched items" / "1 watched item"
local function WatchedText(n)
    return string_format("%d watched item%s", n, n == 1 and "" or "s")
end

-- Whether a hit is still bought: one made from a refused quote or after a purchase lives shorter (keep, MakeHit)
local function Fresh(hit)
    return GetTime() - hit.t <= (hit.keep or HIT_MAX_AGE)
end

local function ExpireHits()
    local changed = false
    for key, hit in pairs(S.hits) do
        if not Fresh(hit) then
            S.hits[key] = nil
            changed = true
        end
    end
    if changed then Refresh() end
end

-- A hit just appeared and you scroll (FRV-615): the search waits HIT_YIELD, so that the wheel step's purchase is the next
-- message to the AH (behind a search it waits that one out: its answer and the AH's wait after it, about 0.45 to 0.75 s,
-- FRV-617)
local function Yields()
    local now = GetTime()
    if not S.wheelAt or now - S.wheelAt > WHEEL_RECENT or HoldReason() then return false end
    for _, hit in pairs(S.hits) do
        if now - hit.t < HIT_YIELD then return true end
    end
    return false
end

local function Tick()
    if not S.active then return end
    if not FM.ahOpen then
        FM.SnipeStop()
        return
    end
    FollowShift() -- a Shift release the client did not report (FRV-374)
    ExpireHits()
    if S.buy or InCombatLockdown() or DeepScanBusy() or BlizzardBuying() or BlizzardPageInTheWay() then return end
    if FM.PurchaseWaits and FM.PurchaseWaits() then return end -- the Buy tab's purchase goes first (FRV-496)
    local now = GetTime()
    if S.waiting and now - S.waiting.sent < RESULT_TIMEOUT then return end
    S.waiting = nil
    if Yields() then return end
    -- the Buy page of a sniped item: only that item (the page keeps it), and less often
    local pageItem = BuyPageItem()
    if now - S.lastSent < (pageItem and PAGE_SEARCH_GAP or S.slow and SLOW_GAP or SEARCH_GAP) then return end
    if not FM.SearchAllowed() then return end -- 100 searches a minute is the documented limit (FRV-715)
    if FM.SearchBusy("sniper") then return end -- the Sell tab's search is on its way, or went out just now
    local ah = C_AuctionHouse
    if not (ah and ah.SendSearchQuery and ah.MakeItemKey) then return end
    if ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then return end
    local b = Budget(true)
    if not b then return end
    local n = not pageItem and CountSearchable(b) or 0
    local hot = n > 0 and HotItems(b) or nil -- a hot item is searched first, what else waits (FRV-615)
    -- the Sell tab's search takes this slot when the sniper has nothing to search, or once it waited its turn (FRV-50)
    if not FM.SearchRequestWaiting() then
        S.held.request = nil
    elseif MayGo("request", hot) and FM.SearchRequestTurn(not pageItem and n == 0) then
        S.held.request, S.lastKey = nil, nil
        return
    end
    local key, watch
    if pageItem then
        -- the Buy page keeps its item's results: no watched item is searched there (FRV-151)
        local pageKey = tostring(pageItem)
        if Searchable(pageKey, b) then key = pageKey end
        S.roundStart, S.roundTime = nil, nil -- one item only: no round of the list
    elseif n == 0 then
        -- nothing to snipe: a watched item about every 2 s (FRV-151)
        S.roundStart, S.roundTime = nil, nil
        if now - S.watchSent >= WATCH_IDLE_GAP then watch = NextWatch(b) end
    else
        -- one watched item per round, once the round's sniped items are searched: the round grows by one search, the
        -- snipes keep their pace (FRV-151); a turn no watched item may take goes to the next snipe, and so does the one
        -- of a round that had its watched item already (it went in the middle, held back for a hot item, FRV-615)
        local watches = CountWatches(b) > 0
        local may = watches and MayGo("watch", hot)
        if not watches then S.held.watch = nil end
        if may and (hot or (S.roundStart and S.roundDone == n and not S.roundSeen.watch)) then watch = NextWatch(b, hot ~= nil) end
        if watch then S.held.watch = nil else key = NextSniped(b, hot) end
        S.lastKey = key
        if watch or key then CountRound(n + ((watch or S.roundSeen.watch) and 1 or 0), watch and "watch" or key) end
    end
    if watch then
        SendWatchSearch(watch)
    elseif key then
        SendSearch(key)
    end
end

local function SafeTick()
    local ok, err = pcall(Tick)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- Rows ({ unit, qty }, cheapest first) as the log keeps them, "49:38/50:2", at most max of them (FRV-373)
local function RowsText(rows, max)
    local parts = {}
    for i, row in ipairs(rows or {}) do
        if max and i > max then break end
        parts[i] = tostring(row[1]) .. ":" .. tostring(row[2])
    end
    return table_concat(parts, "/")
end

-- Take units from rows (cheapest first, each { unit, qty }), at most maxQty: qty, total, top, taken (each { unit, units
-- taken, units listed at that unit }: the offer, FRV-482)
local function TakeUnits(rows, maxQty)
    local qty, total, top, taken = 0, 0, 0, {}
    for _, row in ipairs(rows) do
        local take = math_min(row[2], maxQty - qty)
        if take <= 0 then break end
        qty = qty + take
        total = total + take * row[1]
        top = row[1]
        taken[#taken + 1] = { row[1], take, row[3] or row[2] }
    end
    return qty, total, top, taken
end

-- The cap (FRV-612): the most qty units may cost while the server takes them from the offers at your price (rows
-- { unit, qty }, cheapest first), whichever of them it takes: the dearest units of the rows; units the rows do not have
-- count at their dearest price
function FM.SnipeCap(rows, qty)
    local dearest = rows[#rows]
    if not dearest then return 0 end
    local cost = 0
    for i = #rows, 1, -1 do
        local take = math_min(rows[i][2], qty)
        cost = cost + take * rows[i][1]
        qty = qty - take
        if qty <= 0 then break end
    end
    return cost + qty * dearest[1]
end

-- The most units of the rows whose cap fits room copper: their dearest units first, as the cap counts them
local function CapUnits(rows, room)
    local qty = 0
    for i = #rows, 1, -1 do
        local unit, listed = rows[i][1], rows[i][2]
        local take = math_min(listed, math_floor(room / unit))
        qty = qty + take
        room = room - take * unit
        if take < listed then break end
    end
    return qty
end

-- The rows whose units cost at most room copper each
local function Payable(rows, room)
    local out = {}
    for _, row in ipairs(rows) do
        if row[1] > room then break end
        out[#out + 1] = row
    end
    return out
end

-- A hit's units: the cheapest of the offers it takes, at most left (nil = no limit), as many as fit the budget's room
-- at their cap, so a quote inside the cap is never over the budget (FRV-612): qty, total, top, taken, cap and reach, the
-- dearest price the cap counts. An offer of which the room does not pay one unit is out of reach like one above your
-- price: it neither counts in the cap nor keeps the cheaper ones from being bought
local function SizeHit(offers, shown, room, left)
    offers, shown = Payable(offers, room), Payable(shown, room)
    local most = CapUnits(shown, room)
    if left then most = math_min(most, left) end
    local qty, total, top, taken = TakeUnits(offers, most)
    return qty, total, top, taken, FM.SnipeCap(shown, qty), shown[1] and shown[#shown][1] or 0
end

-- A purchase went through (FRV-613): the units it took of each row, next to what the AH showed there before it. A price
-- it bought from before, still shown with the same units, adds up, also later when the AH gave no answer since
local function NoteBought(buy)
    local now, pic = GetTime(), S.picture[buy.key]
    local notes = S.shadow[buy.key] or {}
    S.shadow[buy.key] = notes
    for _, row in ipairs(buy.rows or {}) do
        local unit, n, shown = row[1], row[2], row[3] or row[2]
        local before = notes[unit]
        if before and before.shown == shown and (now - before.t <= SHADOW_KEEP or (pic and before.t >= pic.t)) then
            n = n + before.n
        end
        notes[unit] = { n = n, shown = shown, t = now }
    end
end

-- The notes an answer's rows (every row of others, one per price) have not caught up with, nil without any (FRV-613).
-- A price with another number of units, or none, shows the AH after the purchase: its note goes, as an old one does
-- (at = when the answer came: one that is older than the purchase cannot know of it, however long ago that was)
local function StillListed(key, rows, at)
    local notes = S.shadow[key]
    if not notes then return nil end
    local now, listed = GetTime(), {}
    for _, row in ipairs(rows) do listed[row[1]] = row[2] end
    for unit, note in pairs(notes) do
        if (now - note.t > SHADOW_KEEP and note.t < at) or listed[unit] ~= note.shown then notes[unit] = nil end
    end
    if next(notes) == nil then
        S.shadow[key] = nil
        return nil
    end
    return notes
end

-- The rows at or under the price, less the units just bought that they still list: { unit, units, units listed }
local function AtPrice(rows, limit, bought)
    local out = {}
    for _, row in ipairs(rows) do
        if row[1] > limit then break end
        local left = row[2] - (bought and bought[row[1]] and bought[row[1]].n or 0)
        if left > 0 then out[#out + 1] = { row[1], left, row[2] } end
    end
    return out
end

-- The units of rows ({ unit, units }, cheapest first) at or under the price
local function UnitsAt(rows, limit)
    local n = 0
    for _, row in ipairs(rows) do
        if row[1] > limit then break end
        n = n + row[2]
    end
    return n
end

-- The item's picture at a price (FRV-614): the rows less the units just bought (AtPrice), and how many units that are,
-- those bought since of which the rows are not known left out too (not at a price under the one they were bought at)
local function Offered(key, pic, limit)
    local rows = AtPrice(pic.rows, limit, StillListed(key, pic.rows, pic.t))
    return rows, math_max(0, UnitsAt(rows, limit) - ((pic.boughtTo or 0) <= limit and pic.bought or 0))
end

-- The item's hit from its picture: units of others at or under the price, cheapest first, as many as the note of a
-- refused quote says are there (FRV-614, scan/SniperQuote.lua; every one without a note), the item's units still to buy
-- and the budget (at their cap) allow. from = what it starts from: "s" a search answer, "q" a refused quote, "p" the
-- picture after a purchase (FRV-615); the last two need no search in between and live READY_KEEP, or until the next
-- answer. An item whose picks have several prices (FRV-927) starts at the lowest one, whose offers are for everything it
-- still buys; only when none is there to buy, the next price, for what the picks that pay it still buy (Priced.LeftAt): so a
-- purchase never mixes units of which some would be too dear for a pick, and its quote is held to one price. limit = that
-- price. Returns the hit (nil for none, and for an item that is paused, FRV-101, waits for its max units, FRV-506, or
-- is being bought right now) and whether only the budget is short for a unit
local function MakeHit(key, from)
    local prices, pic = FM.SnipePrices(key), S.picture[key]
    if not (prices and pic) then return nil, false end
    local b = Budget(true)
    local room = b and Room(b) or 0
    local limit, rows, possible, short = nil, nil, nil, false
    local qty, total, top, taken, cap, reach = 0, nil, nil, nil, nil, nil
    for _, e in ipairs(prices) do
        local most, there
        limit = e.p
        rows, most = Offered(key, pic, limit)
        there, possible = FM.SnipeNoteUnits(key, most, limit)
        most = math_min(there or most, Priced.LeftAt(key, limit) or most)
        -- the cap goes by every offer shown at the price: the server may give any of them
        qty, total, top, taken, cap, reach = SizeHit(rows, rows, room, most)
        if qty > 0 then break end
        short = short or most > 0
    end
    local held = Paused(key) or NeedsUnits(key)
    if qty <= 0 or held or (S.buy and S.buy.key == key) then return nil, short and qty <= 0 and not held end
    local now, answer = GetTime(), from == "s"
    S.hot[key] = now
    -- possible = units that only may be there (FRV-614); search = the first rows of others in the answer, foundAt = when it
    -- came, for the log of a purchase that fails (FRV-373); sent = when the sniper sent that answer's search, nil for
    -- another's, answeredAt = when it came, or when this hit was made without one (FRV-611)
    return { key = key, itemID = pic.itemID, limit = limit, qty = qty, total = total, cap = cap, top = top, reach = reach, rows = taken,
        shown = rows, t = now, keep = not answer and READY_KEEP or nil, from = from, possible = possible or nil,
        search = RowsText(pic.rows, LOG_SEARCH_ROWS), foundAt = pic.t, sent = answer and pic.sent or nil,
        answeredAt = answer and pic.answeredAt or now }, false
end

-- A hit ready for the next wheel step without a search in between, after a refused quote (FRV-614) or a purchase
-- (FRV-615): "q" while the item has a note, else "p"
local function ReadyHit(key)
    local hit = S.active and MakeHit(key, FM.SnipeNoteLives(key) and "q" or "p") or nil
    S.hits[key] = hit
    return hit
end

-- A search answer, or the results the client holds looked at again: the item's picture, and its hit from it (MakeHit)
Evaluate = function(itemID)
    local key = tostring(itemID)
    if not FM.IsSniped(key) then return end
    local limit = FM.SnipePrice(key)
    if not limit then return end
    local ah = C_AuctionHouse
    local n = ah.GetNumCommoditySearchResults(itemID)
    if not IsNumber(n) then return end
    local rows = {}
    for i = 1, n do
        local r = ah.GetCommoditySearchResultInfo(itemID, i)
        if type(r) == "table" then
            local unit, qty, own = r.unitPrice, r.quantity, r.numOwnerItems
            if IsNumber(unit) and IsNumber(qty) then
                if not IsNumber(own) then
                    -- unknown share of your own units: count the whole row as yours (you cannot buy those)
                    own = (r.containsOwnerItem == false) and 0 or qty
                end
                local others = qty - own
                if unit > 0 and others > 0 then rows[#rows + 1] = { unit, others } end
            end
        end
    end
    table_sort(rows, function(a, b) return a[1] < b[1] end)
    -- one row per price
    local merged = {}
    for _, row in ipairs(rows) do
        local last = merged[#merged]
        if last and last[1] == row[1] then last[2] = last[2] + row[2] else merged[#merged + 1] = row end
    end
    rows = merged
    local now, no, old = GetTime(), S.answerNo[itemID], S.picture[key]
    local pic = { rows = rows, itemID = itemID, no = no, t = now, sent = S.answer[itemID] or nil,
        answeredAt = S.answeredAt[itemID], bought = 0 }
    if old and old.no == no then
        -- the same answer looked at again: what was bought since stays off it
        pic.t, pic.bought, pic.boughtAt, pic.boughtTo = old.t, old.bought, old.boughtAt, old.boughtTo
    elseif old and old.bought > 0 and now - old.boughtAt <= SHADOW_KEEP and FM.SnipeNoteLives(key)
        and UnitsAt(rows, limit) == UnitsAt(old.rows, limit) then
        -- units bought while it has a note, the AH still shows as many as before: they are no new ones (FRV-613's lag,
        -- for a purchase of which the rows are not known)
        pic.bought, pic.boughtAt, pic.boughtTo = old.bought, old.boughtAt, old.boughtTo
    end
    S.picture[key] = pic
    local had = S.hits[key] ~= nil
    local hit, short = MakeHit(key, "s")
    S.hits[key] = hit
    -- the cheapest price and the units at your price as the AH shows them; short: the budget left pays for none of them
    S.seen[key] = { min = rows[1] and rows[1][1] or nil, units = UnitsAt(rows, limit), t = now, short = short }
    if hit and not had and not S.buy then
        SniperSound("Offer", key)
        OfferFlash()
    end
    Refresh()
end

-- Search.lua asks before it logs a search: while sniping, a sniped item is logged once per 10 minutes, and so is the
-- answer to the sniper's own search of a watched item (FRV-151)
function FM.SnipeSkipCapture(key)
    if not S.active or not (FM.IsSniped(key) or AskedAsWatch(key)) then return false end
    local last = S.lastSave[key]
    return last ~= nil and GetTime() - last < SAVE_GAP
end

-- Search.lua logged a search of this item
function FM.SnipeCaptured(key)
    if S.active and (FM.IsSniped(key) or AskedAsWatch(key)) then S.lastSave[key] = GetTime() end
end

-- An answer (just evaluated) of an item the sniper bought, or the server refused, at most SINCE_MAX ago: its line in
-- R.snipe.times (FRV-716), what it lists at the prices that purchase took or asked for. Only reads
local function LogListed(itemID)
    local key = tostring(itemID)
    local deal, pic = S.deal[key], S.picture[key]
    if not deal then return end
    local ago = GetTime() - deal.t
    if ago > SINCE_MAX then
        S.deal[key] = nil
        return
    end
    if not pic or pic.no ~= S.answerNo[itemID] then return end -- not evaluated: no longer sniped
    local at, shadow = {}, S.shadow[key] or {} -- the notes this answer left (StillListed)
    for _, row in ipairs(pic.rows) do at[row[1]] = row[2] end
    local prices, listed, before, off = {}, {}, {}, {}
    for i, row in ipairs(deal.rows) do
        local unit = row[1]
        local n, note = at[unit] or 0, shadow[unit]
        prices[i], listed[i], before[i] = LogNumber(unit), LogNumber(n), LogNumber(row[3] or row[2])
        off[i] = LogNumber(note and math_min(note.n, n) or 0)
    end
    AddLine("times", TIMES_MAX, table_concat({ LogNumber(time()), "l", key, deal.what, LogNumber(ago * 1000 + 0.5),
        table_concat(prices, "/"), table_concat(listed, "/"), table_concat(before, "/"), LogNumber(deal.qty),
        table_concat(off, "/"), FM.SnipeNoteLives(key) and 1 or 0, S.answer[itemID] and 1 or 0 }, ","))
end

FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
    if not IsNumber(itemID) then return end
    local waiting = S.waiting
    -- the answer the client holds for the item now: to the sniper's own search, sent then, or to another's (Blizzard's
    -- pages, another AddOn: its time of sending is not known)
    S.answer[itemID] = waiting ~= nil and waiting.itemID == itemID and waiting.sent or false
    S.answeredAt[itemID] = GetTime()
    S.answerNo[itemID] = (S.answerNo[itemID] or 0) + 1
    S.stale[tostring(itemID)] = nil
    if waiting and waiting.itemID == itemID then
        S.waiting = nil
        PaceAnswered(waiting)
    end
    if S.active then
        Evaluate(itemID)
        LogListed(itemID)
    end
end)

-- A sniped item that comes back as per-auction results is not a commodity
FM.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    local waiting = S.waiting
    if not (waiting and type(itemKey) == "table") then return end
    local itemID = itemKey.itemID
    if not IsNumber(itemID) or itemID ~= waiting.itemID then return end
    S.waiting = nil
    PaceAnswered(waiting)
    if waiting.watch then return end -- a watched item sold per auction (FRV-151): scan/Search.lua reads its answer
    if S.kind[waiting.key] ~= "item" then
        S.kind[waiting.key] = "item"
        FM.PrintError("Failed to snipe " .. Name(waiting.key) .. ": the AH sells it per auction, only stackable items (commodities) can be sniped.")
        Refresh()
    end
end)

FM.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
    if S.active then SafeTick() end
end)

FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    AHObjects("dropped")
end)

---------------------------------------------------------------- buying

-- The newest hit that is still fresh (not of an item that waits for its max units, FRV-506)
local function NewestHit()
    local best
    for _, hit in pairs(S.hits) do
        if Fresh(hit) and not NeedsUnits(hit.key) and (not best or hit.t > best.t) then best = hit end
    end
    return best
end

-- The hit of one item while it is still fresh (a row's Buy button); none while the item waits for its max units (FRV-506:
-- the requirement switched on after its hit was found)
local function FreshHit(key)
    local hit = S.hits[key]
    if hit and Fresh(hit) and not NeedsUnits(key) then return hit end
    return nil
end

-- Every check before gold leaves: a real quote, this purchase's (its unit price is its total divided by the units asked,
-- rounded down), not above the cap of these units (FRV-612: any mix of the offers shown at your price, a cheaper one
-- too) unless all its units cost one price at or under yours (FRV-620: the AH's list can lag behind what the server
-- sells; a total that is no multiple of the units mixes prices, and a unit of it may cost more than yours), unit price
-- and average not above your price (the one the hit was made at, FRV-927), not more units than the item still has to buy at
-- that price, the same budget as when the hit was found, inside it and inside your gold. No side effects: Confirm asks again
local function QuoteOK(buy, total, unit)
    if not IsNumber(total) or total <= 0 or not IsNumber(unit) or unit <= 0 then
        return false, WHY.noValid
    end
    if math_floor(total / buy.qty) ~= math_floor(unit) then return false, WHY.stray end
    local limit = buy.price
    if total > buy.cap and not (unit <= limit and total == unit * buy.qty) then return false, WHY.dearer end
    if BlizzardBuying() then return false, WHY.blizzard end
    if Paused(buy.key) then return false, WHY.paused end
    if NeedsUnits(buy.key) then return false, WHY.noUnits end
    if unit > limit or total > limit * buy.qty then return false, WHY.price end
    local left = Priced.LeftAt(buy.key, limit)
    if left and buy.qty > left then return false, WHY.left end
    if Budget(false) ~= buy.budget then return false, WHY.refreshed end
    if total > Room(buy.budget) then return false, WHY.budget end
    return true
end

-- Stop sniping until "Try again" in the window's banner (FRV-40), or the window or the AH is opened again (the game
-- blocks it, the server does not answer)
local function Halt(reason)
    S.halted = reason
    FM.PrintError("Failed to keep sniping: " .. reason .. ". Sniping stopped.")
    FM.SnipeStop()
end

-- A confirm of the sniper is running (the purchase log leaves it to the sniper, trade/Cost.lua, FRV-102)
function FM.SnipeConfirming()
    return S.calling == "confirm"
end

-- Run a purchase call; a blocked call reports while it runs (OnBlocked reads S.calling)
local function Call(which, fn, ...)
    S.calling = which
    local ok, err = pcall(fn, ...)
    S.calling = nil
    return ok, err
end

-- A quote that got dearer than the offers at your price (FRV-614): its total tells how many of the units asked are there
-- (FM.SnipeUnitsThere), the item's note keeps it, and a hit of those units is ready for the next wheel step. An answer
-- that came since the purchase started is the one it is read against; when every unit asked fits its rows, none is
-- proven gone: no note, the next wheel step asks for that answer's hit. Returns what the chat says of it, nil without
-- the item's answer
local function TooDear(buy)
    local key = buy.key
    local limit, pic = buy.price, S.picture[key]
    if not pic then return nil end
    local rows, shown = Offered(key, pic, limit)
    -- below: what the purchase could take; a row at your price the budget did not reach is one above, as for its cap
    -- (the reach is the one of the answer the purchase was made from, a newer one is split at your price)
    local reach = pic.t == buy.foundAt and buy.reach or limit
    local below, above = {}, {}
    for _, row in ipairs(rows) do
        local list = row[1] <= reach and below or above
        list[#list + 1] = row
    end
    for _, row in ipairs(pic.rows) do
        if row[1] > limit then above[#above + 1] = row end
    end
    local sure, maybe = FM.SnipeUnitsThere(buy.qty, buy.quote, below, above)
    local changed = sure + maybe >= buy.qty
    if not changed then FM.SnipeNoteQuote(key, shown, sure, maybe, limit) end
    local hit = ReadyHit(key)
    if changed then return "the offers changed meanwhile" .. (hit and ", the next wheel step asks again" or "") end
    local n = sure > 0 and sure or maybe
    if n <= 0 then return "the units at your price are gone" end
    local said
    if sure > 0 then
        said = string_format("only %s of the %s units %s%s still there at your price", FM.FormatCount(n),
            FM.FormatCount(buy.qty), n == 1 and "is" or "are", maybe > 0 and " surely" or "")
    else
        said = string_format("at most %s of the %s units may still be there at your price", FM.FormatCount(n), FM.FormatCount(buy.qty))
    end
    if not hit then return said end
    return said .. ", the next wheel step " .. (sure > 0 and "buys " or "tries ")
        .. (hit.qty < n and (FM.FormatCount(hit.qty) .. " of them") or n == 1 and "it" or "them")
end

-- The item's last purchase (what = "bought") or refusal (a key of WHY), for the answers after it (LogListed, FRV-716)
local function NoteDeal(buy, what)
    S.deal[buy.key] = { t = GetTime(), what = what, rows = buy.rows or {}, qty = what == "bought" and buy.qty or nil }
end

-- A purchase failed (FRV-373). The log gets a line every time; the chat only when the item's reason or offer (the units
-- and what the search showed for them) changed since its last failure, so a wheel step that meets the same refusal
-- says nothing new; a purchase that succeeds forgets it. Nothing pauses the item. A quote that got dearer tells what is
-- really there (TooDear); after a refusal of the server's (REFUSED) the item is searched first (FRV-615).
-- verb = "cancelled" (default) or "failed"
local function Failed(buy, why, verb)
    local key = buy.key
    local at = buy.quoteAt or GetTime()
    LogLine(table_concat({ LogNumber(time()), "f", key, LogNumber(buy.qty), LogNumber(buy.expected), LogNumber(buy.minUnit),
        LogNumber(buy.unit), LogNumber(buy.quote), buy.quoteAt and LogNumber((buy.quoteAt - buy.startAt) * 1000) or "",
        buy.foundAt and LogNumber(at - buy.foundAt, "%.1f") or "", RowsText(buy.rows), buy.search or "", why }, ","))
    local said = why == WHY.dearer and TooDear(buy) or why
    local f = S.fails[key]
    local same = f ~= nil and f.qty == buy.qty and f.expected == buy.expected and f.said == said
    if not same then
        S.fails[key] = { qty = buy.qty, expected = buy.expected, said = said }
        FM.Print("Snipe of " .. Name(key) .. " " .. (verb or "cancelled") .. ":", said)
    end
    if REFUSED[why] then
        S.hot[key], S.first = GetTime(), key
        NoteDeal(buy, RESULT[why])
    end
end

-- The milliseconds between two GetTime()s of a timing line, empty when one of them is missing
local function Ms(from, to)
    return from and to and LogNumber((to - from) * 1000 + 0.5) or ""
end

-- What the AH was asked and said until now (scan/AHTraffic.lua), for the timing log
local function Mark()
    return FM.AHTrafficMark and FM.AHTrafficMark() or nil
end

-- What went on at the AH between two marks (FRV-716): "requests;events"
local function Between(from, to)
    if not (FM.AHTrafficRequests and FM.AHTrafficEvents) then return nil end
    return FM.AHTrafficRequests(from, to) .. ";" .. FM.AHTrafficEvents(from, to)
end

-- An attempt ended (FRV-611): its line in R.snipe.times, once. result: a key of WHY, "bought", "noAnswer", "blocked",
-- "error" or "stopped"; answered: the server answered its confirm. Only reads, nothing is decided by it
local function Ended(buy, result, answered)
    if buy.ended then return end
    buy.ended = true
    local Events = FM.AHTrafficEvents
    -- a cancel ends it before its own call: what that sends and gets is the next attempt's between (FRV-716)
    local mark = buy.endMark or Mark()
    S.ended = { at = GetTime(), mark = mark }
    AddLine("times", TIMES_MAX, table_concat({ LogNumber(time()), "a", buy.key, LogNumber(buy.qty), LogNumber(buy.price),
        LogNumber(buy.expected), LogNumber(buy.cap), LogNumber(buy.unit), LogNumber(buy.quote), result, buy.from,
        Ms(buy.sent, buy.answeredAt), Ms(buy.answeredAt, buy.startAt), Ms(buy.startAt, buy.quoteAt),
        Ms(buy.quoteAt, buy.confirmAt), answered and Ms(buy.confirmAt, GetTime()) or "",
        Events and Events(buy.startMark, buy.quoteMark) or "", Events and Events(buy.confirmMark, mark) or "",
        FM.AHTrafficRequests and FM.AHTrafficRequests(buy.startMark, mark) or "", LogNumber(buy.sinceBought, "%.1f"),
        buy.between or "" }, ","))
end

-- The AH's own errors while sniping go into the logs next to the failures (FRV-373: "Internal auction error." on
-- Blizzard's browse list is AUCTION_HOUSE_BROWSE_FAILURE), into the timing log with the request before them (FRV-611)
local function LogAHError(what)
    if not S.active then return end
    local line = LogNumber(time()) .. ",e," .. what
    LogLine(line)
    local kind, age
    if FM.AHTrafficLast then kind, age = FM.AHTrafficLast() end
    AddLine("times", TIMES_MAX, line .. "," .. (kind or "") .. "," .. Ms(age and 0, age))
end

FM.On("AUCTION_HOUSE_BROWSE_FAILURE", function()
    LogAHError("browse")
end)

FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    LogAHError("error," .. LogNumber(err))
    if IsNumber(err) and err == IS_BUSY then AHObjects("busy") end
end)

-- reason: why, for the chat (once per item, reason and offer) and the log (Failed); nil cancels quietly (a change of
-- yours, sniping stopped; result then names it in the timing log, "stopped" when nil)
CancelBuy = function(reason, result)
    local buy = S.buy
    if not buy or buy.stage == "confirm" then return end -- once confirmed, only the server's answer ends it
    S.buy = nil
    -- its quote may still be on the way and would look like the quote of the next purchase (stray: the one that came was
    -- another purchase's)
    if not buy.quote or buy.stray then S.quoteHold = GetTime() + QUOTE_HOLD end
    local ah = C_AuctionHouse
    buy.endMark = Mark()
    if ah and ah.CancelCommoditiesPurchase then pcall(ah.CancelCommoditiesPurchase) end
    Ended(buy, result or RESULT[reason] or "stopped")
    if reason then Failed(buy, reason) end
    Refresh()
end

-- The purchase pending at the server is another caller's now (Blizzard's window, another AddOn): the sniper's own ends
-- without a confirm and without a cancel, which would be the other one's
local function LetGo(why)
    local buy = S.buy
    S.buy = nil
    if not buy.quote then S.quoteHold = GetTime() + QUOTE_HOLD end
    Ended(buy, RESULT[why])
    Failed(buy, why)
    Refresh()
end

-- Another caller started a commodity purchase (FRV-612): the sniper's own that waits for its quote or its confirm step
-- is over, and no new one starts until the server answered that start (HoldReason). A confirmed one waits for its answer
local function ForeignStart()
    local now = GetTime()
    if S.buy and S.buy.stage ~= "confirm" then LetGo(BlizzardBuying() and WHY.blizzard or WHY.other) end
    local f = S.foreign
    S.foreign = { n = (f and now - f.at < QUOTE_TIMEOUT and f.n or 0) + 1, at = now }
end

if FM.OnAHRequest then
    FM.OnAHRequest(function(_, call)
        if call == "StartCommoditiesPurchase" and S.calling ~= "start" then ForeignStart() end
    end)
end

-- A quote (or "no price") came that is not the answer to the sniper's purchase: answers come in order, so it is the late
-- one of a cancelled purchase of its own first, then another caller's
local function StrayAnswer()
    if GetTime() < S.quoteHold then
        S.quoteHold = 0
        return
    end
    local f = S.foreign
    if not f then return end
    f.n = f.n - 1
    if f.n <= 0 then S.foreign = nil end
end

-- Click-confirm mode: the next wheel step confirms the quote
local function EnterClick(buy)
    buy.stage = "click"
    buy.t = GetTime()
    buy.confirmAt, buy.confirmMark = nil, nil -- a confirm the game blocked was none
    local id = buy.id
    C_Timer.After(CLICK_QUOTE_TIMEOUT, function()
        if S.buy and S.buy.id == id and S.buy.stage == "click" then CancelBuy(WHY.noStep) end
    end)
    Refresh()
end

local function Confirm(fromClick)
    local buy = S.buy
    if not buy then return end
    local ok, why = QuoteOK(buy, buy.quote, buy.unit)
    if not ok then
        CancelBuy(why)
        return
    end
    Reserve(buy.budget, buy.key, buy.quote, buy.qty)
    buy.reserved = buy.quote
    CountUnits(buy)
    buy.stage = "confirm"
    buy.clicked = fromClick
    buy.t = GetTime()
    buy.attempt = (buy.attempt or 0) + 1 -- a blocked confirm is tried again from a wheel step
    buy.confirmAt, buy.confirmMark = buy.t, Mark()
    local attempt = buy.attempt
    local called, err = Call("confirm", C_AuctionHouse.ConfirmCommoditiesPurchase, buy.itemID, buy.qty)
    if not called then
        UncountUnits(buy)
        Release(buy.budget, buy.key, buy.reserved, buy.qty)
        buy.stage = "quote"
        CancelBuy(nil, "error")
        FM.PrintError("Failed to buy " .. Name(buy.key) .. ": " .. tostring(err))
        return
    end
    local id = buy.id
    C_Timer.After(CONFIRM_TIMEOUT, function()
        local current = S.buy
        if current and current.id == id and current.stage == "confirm" and current.attempt == attempt then
            -- no answer: its gold stays counted, and its late answer must not be taken for the next purchase
            S.buy = nil
            current.orphanedAt = GetTime()
            S.orphans[#S.orphans + 1] = current
            Ended(current, "noAnswer")
            S.unanswered = S.unanswered + 1
            FM.PrintError(string_format("Failed to get the server's answer for %dx %s. Its %s stay counted in today's budget%s.",
                current.qty, Name(current.key), FM.FormatMoney(current.reserved or 0),
                current.counted ~= nil and ", its units as bought" or ""))
            if S.unanswered >= MAX_UNANSWERED then
                Halt("the server did not answer " .. S.unanswered .. " purchases in a row")
            end
            Refresh()
        end
    end)
    Refresh()
end

-- One wheel step or a row's Buy button (hardware events): confirm a waiting quote in click mode, else start buying
-- the newest hit; key (the Buy button, FRV-40): that item's hit only, and only its own waiting quote
function FM.SnipeBuyClick(key)
    if not S.active or S.halted or not FM.ahOpen or InCombatLockdown() then return end
    local ah = C_AuctionHouse
    if not (ah and ah.StartCommoditiesPurchase and ah.ConfirmCommoditiesPurchase) then return end
    local buy = S.buy
    if buy then
        if buy.stage == "click" and (key == nil or key == buy.key) then
            local left = ah.GetQuoteDurationRemaining and ah.GetQuoteDurationRemaining()
            if BlizzardBuying() then
                -- the pending purchase may be Blizzard's now: leave it alone
                LetGo(WHY.blizzard)
            elseif IsNumber(left) and left <= 0 then
                CancelBuy(WHY.expired)
            else
                Confirm(true)
            end
        end
        return
    end
    if HoldReason() then
        Refresh()
        return
    end
    local hit
    if key ~= nil then hit = FreshHit(key) else hit = NewestHit() end
    if not hit then return end
    local b = Budget(true)
    if not b then return end
    local room = Room(b)
    local left = Priced.LeftAt(hit.key, hit.limit)
    if hit.cap > room or (left and hit.qty > left) then
        -- found while more budget or units were left (another purchase came since): buy what still fits
        local qty, total, top, taken, cap, reach = SizeHit(hit.rows, hit.shown, room, left)
        if qty <= 0 then
            S.hits[hit.key] = nil
            Refresh()
            return
        end
        hit.qty, hit.total, hit.top, hit.rows, hit.cap, hit.reach = qty, total, top, taken, cap, reach
    end
    S.hits[hit.key] = nil -- a hit is used once
    S.buyId = S.buyId + 1
    local now = GetTime()
    -- cap = the most the quote may cost (FRV-612) unless all its units cost one price at or under yours (FRV-620), reach
    -- the dearest price it counts and possible for the note of a refused quote (FRV-614); rows, search, foundAt and
    -- startAt are for the log of a purchase that fails (FRV-373), rows for the units it took (FRV-613); price, from,
    -- sent, answeredAt, startMark, sinceBought and between for the timing log (FRV-611, FRV-716)
    buy = { id = S.buyId, key = hit.key, itemID = hit.itemID, qty = hit.qty, expected = hit.total, cap = hit.cap,
        reach = hit.reach, possible = hit.possible, stage = "quote", minUnit = hit.rows[1][1], t = now, budget = b,
        rows = hit.rows, search = hit.search, foundAt = hit.foundAt, startAt = now, sent = hit.sent, price = hit.limit,
        from = hit.from, answeredAt = hit.answeredAt, startMark = Mark() }
    local boughtAt = S.boughtAt[hit.key]
    if boughtAt and now - boughtAt <= SINCE_MAX then buy.sinceBought = now - boughtAt end
    local ended = S.ended
    if ended and now - ended.at <= BETWEEN_MAX then buy.between = Between(ended.mark, buy.startMark) end
    S.buy = buy
    local ok, err = Call("start", ah.StartCommoditiesPurchase, hit.itemID, hit.qty)
    if not ok then
        if S.buy == buy then S.buy = nil end
        Ended(buy, "error")
        FM.PrintError("Failed to buy " .. Name(hit.key) .. ": " .. tostring(err))
        Refresh()
        return
    end
    local id = buy.id
    C_Timer.After(QUOTE_TIMEOUT, function()
        if S.buy and S.buy.id == id and S.buy.stage == "quote" then
            CancelBuy(WHY.noQuote)
            S.noQuote = S.noQuote + 1
            if S.noQuote >= MAX_NO_QUOTE then Halt("the server sent no price for " .. S.noQuote .. " purchases in a row") end
        end
    end)
    Refresh()
end

-- A row's Buy (or Confirm) button (FRV-40): that row's hit through the same checks as a wheel step. A purchase call
-- the game blocks from it turns the buttons off (ButtonBlocked)
function FM.SnipeBuyRow(key)
    if S.buttonOff or type(key) ~= "string" then return end
    S.button = true
    local ok, err = pcall(FM.SnipeBuyClick, key)
    S.button = nil
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- The Buy buttons are off: the game blocked a purchase call from one this session
function FM.SnipeButtonsOff()
    return S.buttonOff == true
end

FM.On("COMMODITY_PRICE_UPDATED", function(unitPrice, totalPrice)
    local buy = S.buy
    if not buy or (buy.stage ~= "quote" and buy.stage ~= "click") then
        StrayAnswer() -- the late quote of a cancelled purchase or another caller's: the next purchase is safe
        return
    end
    if BlizzardBuying() then
        -- Blizzard's buy window opened meanwhile: this quote may be its own, leave it alone
        LetGo(WHY.blizzard)
        return
    end
    S.noQuote = 0
    local waited = not buy.quote
    buy.quote = totalPrice
    buy.unit = unitPrice
    buy.quoteAt = GetTime()
    buy.quoteMark = Mark()
    local ok, why = QuoteOK(buy, totalPrice, unitPrice)
    if not ok then
        buy.stray = waited and why == WHY.stray -- its own quote may still come (CancelBuy)
        CancelBuy(why)
        return
    end
    if buy.stage == "click" then
        Refresh() -- a newer quote that is still fine: the next wheel step confirms it
        return
    end
    if FM.GetSettings().snipeConfirmClick then
        -- the game wanted a click for confirming before: the next wheel step confirms
        EnterClick(buy)
        return
    end
    Confirm(false)
end)

FM.On("COMMODITY_PRICE_UNAVAILABLE", function()
    local buy = S.buy
    if not buy or buy.stage == "confirm" then
        StrayAnswer() -- the late answer of a cancelled purchase or another caller's
        return
    end
    buy.quote = buy.quote or 0 -- answered: nothing late can follow
    CancelBuy(WHY.gone)
end)

FM.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    if BlizzardBuying() then return end -- Blizzard's own purchase
    if FM.PurchaseAnswers and FM.PurchaseAnswers() then return end -- the Buy tab's (FRV-496)
    -- answers come in order: an earlier confirm that timed out gets this one first
    local orphan = table_remove(S.orphans, 1)
    local buy = orphan
    if not buy then
        buy = S.buy
        if not buy or buy.stage ~= "confirm" then return end
        S.buy = nil
    end
    S.unanswered = 0
    Ended(buy, "bought", true)
    local now = GetTime()
    S.boughtAt[buy.key] = now
    NoteDeal(buy, "bought")
    S.hits[buy.key] = nil -- found before the purchase, the next search sizes it again
    -- the AH's next answers may still list its units; which rows it took is known when it paid what they cost (FRV-613)
    local placed = buy.reserved == buy.expected
    if placed then NoteBought(buy) end
    S.fails[buy.key] = nil -- bought: its last failure is said again (FRV-373)
    S.lastSent = 0 -- look again right away
    S.hot[buy.key], S.first = now, buy.key
    if not orphan then
        -- what its picture still shows at your price is the next wheel step's, with no search in between (FRV-615)
        local pic = S.picture[buy.key]
        if pic and not placed then
            pic.boughtTo = pic.bought > 0 and math_min(pic.boughtTo or buy.price, buy.price) or buy.price
            pic.bought, pic.boughtAt = pic.bought + buy.qty, now
        end
        FM.SnipeNoteBought(buy.key, buy.qty, buy.possible, buy.price)
        ReadyHit(buy.key)
    end
    -- the purchase log (trade/Cost.lua) gets it with the quote this purchase confirmed (FRV-102: its confirm comes
    -- inside this file's handler of the quote, before the log's own handler has seen that quote)
    if FM.LogPurchase and type(buy.reserved) == "number" then FM.LogPurchase(buy.key, buy.qty, buy.reserved) end
    SniperSound("Purchase", buy.key)
    local info = FM.SnipeBudgetInfo()
    local left, n = Left(buy.key)
    ChatLine(string_format("Bought %dx %s for", buy.qty, Name(buy.key)), FM.FormatMoney(buy.reserved or 0)
        .. (n and string_format(" (%s / %s%s)", FM.FormatCount(n - left), FM.FormatCount(n), left <= 0 and " done" or "") or "")
        .. (info and (" (budget " .. FM.FormatMoney(info.total) .. " of " .. FM.FormatMoney(info.cap) .. ")") or ""))
    -- the banner names it for a moment (FRV-40)
    S.bought = { text = string_format("Bought %s %s for %s", FM.FormatCount(buy.qty), Name(buy.key),
        FM.FormatMoney(buy.reserved or 0)), t = GetTime() }
    C_Timer.After(BOUGHT_SHOW, Refresh)
    Refresh()
    WatchFollows(buy.key) -- its units counted: "done" once it reached its number (FRV-306)
end)

FM.On("COMMODITY_PURCHASE_FAILED", function()
    if BlizzardBuying() then return end -- Blizzard's own purchase (its window stays open after a failure)
    if FM.PurchaseAnswers and FM.PurchaseAnswers() then return end -- the Buy tab's (FRV-496)
    local orphan = table_remove(S.orphans, 1)
    if orphan then
        -- late answer of a confirm that timed out: it can't be told apart from another purchase's answer, so
        -- its gold stays counted (too careful rather than too much spent)
        S.unanswered = 0
        FM.Print("Snipe of " .. Name(orphan.key) .. " failed late:", "its gold stays counted until the daily reset"
            .. (orphan.counted ~= nil and ", its units as bought" or ""))
        Refresh()
        return
    end
    local buy = S.buy
    if not buy then return end
    if buy.stage ~= "confirm" then
        CancelBuy(WHY.failed)
        return
    end
    S.buy = nil
    S.unanswered = 0
    Ended(buy, RESULT[WHY.faster], true)
    S.hits[buy.key] = nil
    S.stale[buy.key] = true -- no hit from the results that show the offer it just refused (FRV-608)
    UncountUnits(buy) -- the server says nothing was bought: give its units and its gold back
    Release(buy.budget, buy.key, buy.reserved, buy.qty)
    S.lastSent = 0
    Failed(buy, WHY.faster, "failed") -- once per offer (FRV-373)
    Refresh()
    WatchFollows(buy.key) -- its units given back: no longer "done" (FRV-306)
    -- a click while it waited counted its units as bought (FRV-608): the item's picks follow the plan shown again
    if FM.SnipeFollowShown then FM.SnipeFollowShown(buy.key) end
end)

-- The game blocked a purchase call of this AddOn. A blocked automatic confirm switches to confirming with
-- the next wheel step (a click); anything else (a blocked start, a blocked click confirm, a forbidden call)
-- means sniping cannot work here, so it stops instead of failing on every wheel step.
local function OnBlocked(forbidden, blockedAddon, functionName)
    if blockedAddon ~= addonName then return end
    local which = S.calling
    if not which and FM.PurchaseCalling and FM.PurchaseCalling() then return end -- the Buy tab's call (trade/Purchase.lua)
    if not which and type(functionName) == "string" then
        if string_find(functionName, "ConfirmCommoditiesPurchase", 1, true) then
            which = "confirm"
        elseif string_find(functionName, "StartCommoditiesPurchase", 1, true) then
            which = "start"
        end
    end
    if not which then return end
    if S.wheel then
        -- a wheel step on the catcher is not a hardware event for this call: the bindings buy from now on
        CatcherBlocked(which)
        return
    end
    if S.button then
        -- a row's Buy button is not accepted for this call: only the wheel buys from now on
        ButtonBlocked(which)
        return
    end
    local buy = S.buy
    if which == "confirm" and buy and buy.stage == "confirm" and not forbidden and not buy.clicked then
        UncountUnits(buy)
        Release(buy.budget, buy.key, buy.reserved, buy.qty)
        buy.reserved = nil
        FM.GetSettings().snipeConfirmClick = true
        -- the settings page's option shows it, and switches it off again (FRV-45; its Sniper tab since FRV-255)
        FM.Print("The game wants a click to confirm purchases: the next wheel step confirms. Options -> AddOns -> Free Market -> Sniper:",
            "Confirm every purchase with a second wheel step")
        EnterClick(buy)
        return
    end
    if buy then
        if buy.stage == "confirm" then
            UncountUnits(buy)
            Release(buy.budget, buy.key, buy.reserved, buy.qty)
        end
        S.buy = nil
        Ended(buy, "blocked")
    end
    Halt("the game " .. (forbidden and "forbids" or "blocked") .. " the purchase call " .. tostring(functionName))
end
FM.On("ADDON_ACTION_BLOCKED", function(...) OnBlocked(false, ...) end)
FM.On("ADDON_ACTION_FORBIDDEN", function(...) OnBlocked(true, ...) end)

---------------------------------------------------------------- mouse wheel

-- The wheel clicks this hidden button while sniping (a click = a hardware event for the purchase calls)
local bindingOwner = CreateFrame("Frame")
local buyButton = CreateFrame("Button", BUTTON_NAME, UIParent)
buyButton:SetSize(1, 1)
buyButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
buyButton:EnableMouse(false)
buyButton:RegisterForClicks("AnyDown", "AnyUp")
-- A wheel step reached the sniper, through the catcher or the bindings: the window's light shows it (FRV-128)
local function WheelStep()
    S.wheelAt = GetTime()
    if FM.SnipeWheelSeen then pcall(FM.SnipeWheelSeen) end -- the light never stops the step's purchase
end

-- When the last wheel step reached the sniper (GetTime()), nil before the first one
function FM.SnipeLastWheel()
    return S.wheelAt
end

-- Shift is held: the wheel scrolls the window under the cursor and never buys (FRV-374)
local function ShiftHeld()
    return IsShiftKeyDown ~= nil and IsShiftKeyDown() and true or false -- guide: snipe.shiftWheel
end

-- The wheel buys now: sniping runs and Shift is not held (the sniper window's list scrolls otherwise, FRV-374)
function FM.SnipeWheelBuys()
    return S.active and not ShiftHeld()
end

buyButton:SetScript("OnClick", function(self, _, down)
    -- Shift + wheel never buys (FRV-374), whatever the bindings do: nothing starts, no quote is confirmed, no light
    if ShiftHeld() then return end
    local now = GetTime()
    WheelStep()
    if down == false and self.lastDown and now - self.lastDown < PAIR_GAP then return end
    if down then self.lastDown = now end
    local ok, err = pcall(FM.SnipeBuyClick)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- Shift + wheel (FRV-374): without a keybinding of its own the client would fall back onto the plain wheel's, which is
-- the buy button's while sniping; it gets the plain wheel's own action instead (the camera's zoom by default)
local SHIFT_WHEEL = { MOUSEWHEELUP = "SHIFT-MOUSEWHEELUP", MOUSEWHEELDOWN = "SHIFT-MOUSEWHEELDOWN" }

-- The plain wheel's action for each Shift + wheel key that has no keybinding of its own (override ones included),
-- read before the sniper's own override bindings are set; a Shift + wheel keybinding of yours is left alone
local function ShiftWheelActions()
    local actions = {}
    if not GetBindingAction then return actions end
    for plain, shifted in pairs(SHIFT_WHEEL) do
        local ok, own = pcall(GetBindingAction, shifted, true)
        local okPlain, action = pcall(GetBindingAction, plain)
        if ok and own == "" and okPlain and type(action) == "string" and action ~= "" then actions[shifted] = action end
    end
    return actions
end

local bound = false
local function SetBindings(on)
    if InCombatLockdown() then
        S.bindWanted = on -- bindings cannot change in combat
        return
    end
    S.bindWanted = nil
    if on and not bound then
        local shifted = ShiftWheelActions()
        local ok = pcall(SetOverrideBindingClick, bindingOwner, true, "MOUSEWHEELUP", BUTTON_NAME, "LeftButton") -- guide: snipe.wheel, snipe.confirm
        ok = pcall(SetOverrideBindingClick, bindingOwner, true, "MOUSEWHEELDOWN", BUTTON_NAME, "LeftButton") and ok -- guide: snipe.wheel, snipe.confirm
        bound = ok
        if not ok then FM.PrintError("Failed to put buying on the mouse wheel.") end
        -- set and cleared with the plain ones (ClearOverrideBindings), never in combat
        for key, action in pairs(shifted) do pcall(SetOverrideBinding, bindingOwner, true, key, action) end -- guide: snipe.shiftWheel
    elseif not on and bound then
        pcall(ClearOverrideBindings, bindingOwner)
        bound = false
    end
end

-- FRV-82: a binding fires only where no frame takes the wheel (the market table, a profession window, chat), so
-- while sniping an invisible full-screen frame above every window takes it first: the wheel only, clicks and hover
-- pass through to the windows below. A plain frame, so showing and hiding it is allowed in combat too
local catcher = CreateFrame("Frame", "ForeverMarketSnipeWheelCatcher", UIParent)
catcher:SetAllPoints(UIParent)
catcher:SetFrameStrata("TOOLTIP")
catcher:SetFrameLevel(10000)
catcher:EnableMouseWheel(true)
catcher:SetMouseClickEnabled(false)
catcher:SetMouseMotionEnabled(false)
catcher:Hide()
local catcherOff = false -- the game blocked a purchase call from it: the bindings buy until /reload

catcher:SetScript("OnMouseWheel", function() -- guide: snipe.wheel, snipe.confirm, snipe.shiftWheel
    -- Shift held before the catcher could hide (FRV-374): the step is swallowed, nothing is bought
    if ShiftHeld() then return end
    WheelStep()
    S.wheel = true
    local ok, err = pcall(FM.SnipeBuyClick)
    S.wheel = nil
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- Shown while sniping, unless the game blocked it or Shift is held (FRV-374: then the window under the cursor gets the
-- wheel itself; the sniper never calls another frame's wheel script)
local function ShowCatcher(on)
    if on and not catcherOff and not ShiftHeld() then catcher:Show() else catcher:Hide() end
end

-- Shift pressed or released while sniping (FRV-374): the catcher follows, and the sniper window's list takes the wheel
-- while Shift is held. On MODIFIER_STATE_CHANGED and on every tick, which heals a release the client did not report
FollowShift = function()
    if not S.active then return end
    ShowCatcher(true)
    local shift = ShiftHeld()
    if shift == S.shift then return end
    S.shift = shift
    if FM.SnipeWheelChanged then pcall(FM.SnipeWheelChanged) end
end

FM.On("MODIFIER_STATE_CHANGED", function(key)
    if key == "LSHIFT" or key == "RSHIFT" then FollowShift() end
end)

-- The game blocked a purchase call of a wheel step on the catcher: it goes, the bindings buy again (only where no
-- window takes the wheel, as before 1.30). A blocked start sent nothing; a blocked click confirm waits for the next
-- wheel step again
CatcherBlocked = function(which)
    catcherOff = true
    catcher:Hide()
    local buy = S.buy
    if buy then
        if which == "confirm" and buy.stage == "confirm" then
            UncountUnits(buy)
            Release(buy.budget, buy.key, buy.reserved, buy.qty)
            buy.reserved = nil
            EnterClick(buy)
        elseif which == "start" then
            S.buy = nil
            Ended(buy, "blocked")
        end
    end
    FM.PrintError("Failed to buy with a wheel step over a window: the game does not allow it there. Until /reload the wheel buys only where no window takes it.")
    Refresh()
end

-- The game blocked a purchase call of a row's Buy button (FRV-40; that the client takes its click as a hardware event
-- for these calls: the maintainer's test of the Buy tab's button passed (1.181.3), this one was not looked at on its own,
-- FRV-439): the buttons go until /reload and the wheel buys as before. A blocked
-- start sent nothing; a blocked click confirm counts nothing and waits for a wheel step
ButtonBlocked = function(which)
    S.buttonOff = true
    local buy = S.buy
    if buy then
        if which == "confirm" and buy.stage == "confirm" then
            UncountUnits(buy)
            Release(buy.budget, buy.key, buy.reserved, buy.qty)
            buy.reserved = nil
            EnterClick(buy)
        elseif which == "start" then
            S.buy = nil
            Ended(buy, "blocked")
        end
    end
    FM.PrintError("Failed to buy with the Buy button: the game does not allow it. Until /reload the mouse wheel buys.")
    Refresh()
end

---------------------------------------------------------------- start / stop

local ticker

function FM.SnipeIsActive()
    return S.active
end

-- The items of the list that wait for their max units (FRV-506), named in one chat line at the first start of sniping in a
-- session while the requirement is on (an item saved without a number used to buy what the budget allowed)
local unitsNamed = false
local function NameWaitingForUnits()
    if unitsNamed or not UnitsRequired() then return end
    unitsNamed = true
    local names = {}
    for _, key in ipairs(FM.SnipeList()) do
        if Kind(key) ~= "item" and NeedsUnits(key) then names[#names + 1] = Name(key) end
    end
    if not names[1] then return end
    local one = #names == 1
    FM.Print(string_format("%d sniped item%s without max units %s nothing until you set %s (click its row in the sniper "
        .. "window): %s. Settings > Sniper: Every sniped item needs max units.", #names, one and "" or "s", one and "buys" or "buy",
        one and "it" or "them", table_concat(names, ", ")))
end

-- Sniping runs while the snipe window is open at the Auction House
function FM.SnipeStart()
    -- the sniper off (FRV-253): no searches, nothing on the mouse wheel
    if S.active or not FM.ahOpen or not FM.snipeWindowShown or (FM.SniperEnabled and not FM.SniperEnabled()) then
        Refresh()
        return
    end
    S.active = true
    S.halted = nil
    S.unanswered = 0
    S.noQuote = 0
    wipe(S.fails)
    wipe(S.answer) -- the answers the client held are not known to be the sniper's
    FM.SnipeNoteForget() -- what earlier quotes told is old (FRV-614)
    wipe(S.hot)
    wipe(S.held)
    S.first, S.lastKey = nil, nil
    S.shift = nil -- the sniper window's list follows Shift from the first tick (FRV-374)
    S.waiting = nil
    S.lastSent = 0
    S.watchSent = 0
    S.roundStart, S.roundTime = nil, nil
    Budget(true)
    SetBindings(true)
    ShowCatcher(true)
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(TICK, SafeTick)
    Refresh()
    NameWaitingForUnits()
end

function FM.SnipeStop()
    S.active = false
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
    SetBindings(false)
    ShowCatcher(false)
    S.waiting = nil
    S.wheelAt = nil -- the window's light is off, also when sniping starts again within its half second (FRV-128)
    wipe(S.hits)
    if S.buy and S.buy.stage ~= "confirm" then CancelBuy() end
    WritePace()
    Refresh()
end

FM.On("AUCTION_HOUSE_SHOW", function()
    if FM.snipeWindowShown then FM.SnipeStart() end
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    FM.SnipeStop()
    S.slow = nil -- the next visit starts at the AH's own pace again (FRV-715)
end)

FM.On("PLAYER_REGEN_DISABLED", function()
    if S.buy and S.buy.stage ~= "confirm" then CancelBuy(WHY.combat) end
    Refresh()
end)

FM.On("PLAYER_REGEN_ENABLED", function()
    if S.bindWanted ~= nil then SetBindings(S.bindWanted and S.active) end
    Refresh()
end)

---------------------------------------------------------------- window info

-- "(2s 10c each)", or "(2s 10c to 2s 20c each)" when the hit takes units of several prices
local function EachText(hit)
    local low = hit.rows and hit.rows[1] and hit.rows[1][1] or hit.top
    if not low or low == hit.top then return "(" .. FM.FormatMoney(hit.top) .. " each)" end
    return "(" .. FM.FormatMoney(low) .. " to " .. FM.FormatMoney(hit.top) .. " each)"
end

-- The banner of the window (FRV-40): text and its kind, which the window colors: "hit" (green, large), "bought"
-- (green), "buying" (blue), "paused" (orange), "stopped" (red, with "Try again" when sniping itself stopped:
-- FM.SnipeHalted), "sniping" (plain; "watching" until 1.80, FRV-144) and "idle" (plain, nothing runs)
function FM.SnipeStatus()
    local list = FM.SnipeList()
    -- away from the AH a stop does not matter: opening the window there starts sniping again (FM.SnipeStart)
    if not FM.ahOpen then return "Open the Auction House to snipe items.", "idle" end
    if S.halted then return "Stopped: " .. S.halted .. ".", "stopped" end
    -- the watched items the round checks (FRV-151): with them an empty list still searches
    local watching = S.active and CountWatches(Budget(false)) or 0
    if #list == 0 and watching == 0 then return "Add an item to start sniping.", "idle" end
    if InCombatLockdown() then return "Paused in combat.", "paused" end
    local buy = S.buy
    if buy then
        if buy.stage == "click" then
            return string_format("%s: %s %s for %s", S.buttonOff and "Scroll once more to confirm"
                or "Scroll once more or click Confirm", FM.FormatCount(buy.qty), Name(buy.key),
                FM.FormatMoney(buy.quote or buy.expected)), "hit"
        end
        return string_format("Buying %s %s ...", FM.FormatCount(buy.qty), Name(buy.key)), "buying"
    end
    if S.bought and GetTime() - S.bought.t < BOUGHT_SHOW then return S.bought.text, "bought" end
    if not S.active then return "Sniping is off.", "idle" end
    local hold = HoldReason()
    if hold then return "Paused: " .. hold .. ".", "paused" end
    -- a hit can be bought during a deep scan and on any page (only the searches pause then): it comes first
    local hit = NewestHit()
    if hit then
        return string_format("%s: %s %s for %s %s", S.buttonOff and "Scroll to buy" or "Scroll or click Buy",
            FM.FormatCount(hit.qty), Name(hit.key), FM.FormatMoney(hit.total), EachText(hit)), "hit"
    end
    if DeepScanBusy() then return "Paused while the deep scan runs.", "paused" end
    local page = BlizzardPageInTheWay()
    if page == "selling" then
        return "Paused while Selling shows, so that Post stays ready. Another tab goes on.", "paused"
    elseif page == "sell" then
        return "Paused while the AH shows a Sell page. Go back to the item list.", "paused"
    elseif page == "buy" then
        return "Paused while the AH shows the Buy page of an item you don't snipe. Go back to the item list.", "paused"
    end
    if #list == 0 then
        -- only watched items (FRV-151): they wait on any Blizzard page, the Auctions tab too
        if WatchPageShown() then return "Paused while the AH shows one of its pages. Go back to the item list.", "paused" end
        return "Checking " .. WatchedText(watching), "sniping"
    end
    local b = Budget(false)
    if b then
        local any = false
        for _, key in ipairs(list) do
            if Searchable(key, b) then
                any = true
                break
            end
        end
        if not any then
            -- an item that could still be bought waits for the budget; else every item is done, paused, waits for its
            -- max units (FRV-506) or is no commodity
            local waits, paused, bare = false, false, false
            for _, key in ipairs(list) do
                local left = Left(key)
                if Paused(key) then
                    paused = true
                elseif NeedsUnits(key) and Kind(key) ~= "item" then
                    bare = true
                elseif Kind(key) ~= "item" and ItemPrice(key) and not (left and left <= 0) then
                    waits = true
                    break
                end
            end
            -- the watched items are checked all the same (FRV-151)
            local also = watching > 0 and ("  ·  checking " .. WatchedText(watching)) or ""
            if not waits and watching > 0 then
                return "Checking " .. WatchedText(watching) .. "  ·  no sniped item to search (paused, done, "
                    .. (bare and "without max units " or "") .. "or not a commodity)", "sniping"
            elseif not waits and bare then
                return "Every item is paused, done, without max units or cannot be sniped. Click a row to set its max units, or add another.", "idle"
            elseif not waits and paused then
                return "Every item is paused, done (its number bought) or cannot be sniped. Resume one or add another.", "idle"
            elseif not waits then
                return "Every item is done (its number bought) or cannot be sniped. Refresh a done item to buy its number again, or add another.", "idle"
            end
            local remaining, cap = Allowance(b)
            if remaining > 0 then
                return string_format("Your gold is down to what the budget keeps (%s). Sniping waits until you have more.",
                    FM.FormatMoney(math_max(0, b.base - cap))) .. also, "stopped"
            end
            return "The budget is spent. Sniping waits for the daily reset or a refresh of the budget." .. also, "stopped"
        end
        for _, key in ipairs(list) do
            local seen = S.seen[key]
            if seen and seen.short then
                return "Offers at your price, but the budget left is too small for one unit.", "paused"
            end
        end
    end
    local pageItem = BuyPageItem()
    if pageItem and Paused(tostring(pageItem)) then
        -- the Buy page keeps sniping to its item, which is paused: nothing is searched
        return "Paused: " .. Name(tostring(pageItem)) .. " is paused. Resume it, or go back to the item list for the others.", "paused"
    elseif pageItem and NeedsUnits(tostring(pageItem)) then
        -- the same for an item that waits for its max units (FRV-506, review round 1 of PR 203): nothing is searched
        return "No max units: " .. Name(tostring(pageItem)) .. " buys nothing until you set them in its row, or go back to the item list for the others.", "paused"
    elseif pageItem then
        -- the Buy page of a sniped item: only that one is searched
        return "Sniping " .. Name(tostring(pageItem)) .. " on its Buy page" .. (#list > 1 and
            ". Go back to the item list for the others." or " ..."), "sniping"
    end
    -- what runs: how many items are searched in turn, and how long a round over them took last time
    local n = b and CountSearchable(b) or #list
    return string_format("Sniping %d item%s%s%s", n, n == 1 and "" or "s", S.roundTime
        and string_format("  ·  a round takes about %d s", math_max(1, math_floor(S.roundTime + 0.5))) or " ...",
        watching > 0 and ("  ·  also checking " .. WatchedText(watching)) or ""), "sniping"
end

-- Sniping stopped by itself (the game blocked it, the server did not answer): the banner's "Try again" starts it
-- again (FM.SnipeStart clears it), FRV-40
function FM.SnipeHalted()
    return S.halted ~= nil
end

-- State of one sniped item for the window's list: hit, seen, kind, budget info, what the sniper bought of it today
-- (units, spent; FRV-40), whether its quote waits for a confirm (confirm), its "buy at most" (n, left, done; nil
-- without a number), what it bought since its count was last reset (got, paid; with or without a number, FRV-128),
-- whether it is paused (paused, FRV-101; only you pause an item, FRV-482), whether it waits for its max units
-- (needsUnits, FRV-506), the most a unit may cost now (price) and what it still buys at which price (prices: Prices,
-- FRV-927)
function FM.SnipeItemState(key)
    local hit = FreshHit(key)
    local seen = S.seen[key]
    local left, n = Left(key)
    local saved = FM.SnipeSaved(key)
    local budget = FM.SnipeBudgetInfo()
    local buy = S.buy
    local prices = FM.SnipePrices(key)
    return {
        price = prices and prices[#prices].p,
        prices = prices or {},
        hit = hit,
        seen = seen,
        seenAge = seen and (GetTime() - seen.t) or nil,
        kind = Kind(key),
        buying = buy ~= nil and buy.key == key,
        confirm = buy ~= nil and buy.key == key and buy.stage == "click",
        budget = budget,
        units = budget and tonumber(budget.units[key]) or 0,
        spent = budget and tonumber(budget.spent[key]) or 0,
        n = n,
        got = saved and math_max(0, math_floor(tonumber(saved.got) or 0)) or 0,
        paid = saved and tonumber(saved.paid) or 0,
        left = left,
        done = left ~= nil and left <= 0,
        paused = Paused(key),
        needsUnits = NeedsUnits(key) -- waits for its max units (FRV-506)
    }
end
