local _, FM = ...

-- Picks: what to do after a deep scan, ranked, with the reasons. Built on the market table's rows
-- (trade/calc/). The formula (1.40, FRV-103, measured in FRV-111 and FRV-115) is on the page "ForeverFreeMarket
-- Picks: the formula" (internal; the AddOn's AGENTS.md links it).
-- Change that page together with the formula (its constants, the batch, Expected, the wait table):
--   * the batch: what one 8h listing sells (Batch). Your own record first: "proven" = the most of your units sold
--     within 8h of a post of yours in the last 72h (trade/Listings.lua reads your posts, auctions and mail), x 1.25
--     when your units ran out in that time (an item under half its buyers of 8h grows faster: x 2, at most to that half,
--     FRV-956), x 0.75 when units were left; without one a first batch (an item: its buyers of 8h, at most 10 and at
--     least 1, FRV-956, measured in FRV-951; a
--     commodity: 6% of them, at most the settings panel's first batch share of C/24h). Half that when the margin is under the
--     deposit of the pick's length (2h or 8h, FRV-830), twice for a commodity whose margin is 4 deposits of 8h
--     or more; at most the room on the AH and 100 units (an item) or 200 (a commodity), less what you list
--   * its listing (FRV-1022; FM.PickListing): the price of the price rule for its units and their cost and the Confidence of
--     that price, the chance that a unit sells in its hours (FM.ConfidencePrices, trade/Confidence.lua; measured in
--     FRV-1015), 2h or 8h, the one that brings more (a flip's 8h). An 8h one whose new units earn less than the 8h deposit
--     makes them only up to half the batch, whatever yours cost (FRV-873). Under 15% it is no pick. A wait's, a Dip's too:
--     at its target price, its Confidence x the chance that the price comes back. Until 1.257 the row's price, the share
--     FM.SellShare gives and a product of factors for how far the numbers could be trusted stood in place of the two
--   * buyers per day come from units that left the AH while nothing cheaper stayed listed (soldLow,
--     since 1.4; older records: early-gone units x0.3 with relist bursts capped); the first batch and the stock
--     check use them
--   * an item you sold before (FRV-1359, EndRecord.lua): its Confidence is the chance that a unit sells in the end, over all its
--     listings, its price what yours sold for, and the deposits lost on the way come off; no 15% is asked of it
--   * Expected: units x (Confidence x (95% of the price - cost) - (1 - Confidence) x the deposit of its length); a wait's
--     counts both ends of it, a Dip's is the rule's (FM.FlipOutcome). None at 0 or less. The order's score = Expected x
--     Confidence x 8 / (8 + the hours of a wait): the Confidence counts twice, the profit once (FRV-1022), so 1g at 90%
--     stands before 5g at 20%. Where a pick is held against gold (the least one must bring, a station's price) it is
--     Expected without the second Confidence (pick.brings). The plan is ordered
--     by the Picks formula (FRV-368, measured in FRV-366; the Picks tab's dropdown, FM.PicksFormula): score /
--     (gold^(1 - theta) x seconds^theta), the gold put in counting at least a quarter of one pick's share. theta 0 =
--     Maximize PPG (score per gold: time does not count, the plan of 1.102), 0.5 = Optimized profit (the default), 1 =
--     Maximize PPH (score per second)
--   * a pick's time (FM.PickSeconds, COUNT.TIME; FRV-368, measured in FRV-366 from 284 of his sessions): 80 s per
--     different item it buys on the AH, 95 s per craft pick besides its casts, each craft's cast + 0.5 s (and the
--     materials it crafts itself), 25 s for its listing, 6 s per mail of it (a unit of an item, 3 for a commodity),
--     60 s for a recipe to learn; 240 s per plan (the way to the AH and the mailbox, the scan) in the count
--   * Craft and wait (WaitInfo): the price is 15%+ under its usual level, it was back at 95% of it within the last
--     24h, and the wait table says it comes back: make now only with materials at most 15% over their usual cost
--     (FRV-346) and list later at 95% of the usual price. Only a usual price from all 7 days makes a dip (FRV-781); units you hold wait as "Stock, wait" (a Dip's units with the
--     Dip's own count, FRV-344). The gold is tied up longer: the score counts 8 / (8 + the hours it takes)
--   * a pick only as a wait (FRV-748, measured in FRV-724): a craft or a recipe to learn that earns too little now waits
--     from 95% of its usual price down, judged on the wait alone: the price at least 70% of its weighted week's
--     (FM.ListedWeek; under it a new level, no dip), the week in profit on 80% and earning your minimum at the cost now,
--     and chance x target + (1 - chance) x the price now earning it too. An item of 10g and more comes back less often
--   * the weighted week (FRV-750, measured in FRV-724; FM.RecipeWeek, since FRV-1291 by what buyers paid, as Learn shows
--     it): a recipe to learn in profit on under 80% of it is no pick (one you
--     set stays, its status warns)
--   * one plan for a budget: "Picks [Y] Invest [X] % [ ] | [g] [s] [c] [ ] Profit [P] % [ ] | [g] [s] [c] [ ]" (1.20;
--     1.35, FRV-95: Y = its picks at most, default 3; the budget X % of your gold, default 90 and at most 100 (90 until
--     1.75, FRV-250), or an amount set by hand, capped at your gold unless "Allow a budget over your gold"
--     (settings panel; % up to 999 then), or both (1.42, FRV-126: the smaller by default, a setting); with "Gold of all characters" (FRV-36) your
--     gold counts your other characters' as last recorded). Picks are chosen greedily, each
--     gets a fair share of the budget that is left (left / picks still open), so what one does not use goes to the
--     later ones; a plan that fills fewer places than Y with gold left is planned again with the places it filled
--     (1.71, FRV-240), a pick that cannot use more keeping its size, so the gold of the empty places goes to the
--     picks it found; when no candidate is a pick with one share while places are empty, one refused for its share
--     is judged again with the gold of all the empty places and takes a place when it earns more per gold than the
--     picks that could still use that gold (1.76, FRV-243); each buys
--     from what the earlier ones left on the AH, materials are priced craft by craft (the ladder gets
--     dearer), crafting stops where a craft no longer earns its margin
--   * how many picks (1.76, FRV-268): with "Let the plan choose the number of picks" (settings panel, per character, on by default) a new
--     plan reads every candidate on its own with the whole budget your set picks leave and FM.PicksCount chooses the
--     count (Maximize PPG: the fewest places keeping 95% of the best plan's score; Optimized profit and Maximize PPH,
--     FRV-368: the count with the highest total score / (240 s + the plan's seconds)^theta; in all three spread up to
--     3 places while it keeps 75%), each set pick one place more; Y is then that count, the Picks input shows it
--     greyed, an edit keeps it and the formula. While the count is dynamic, gold a pick cannot use goes to the picks
--     that can, also when every place is filled (FRV-240's pass). Off, the count is Y and the formula still orders
--   * gold left once a dynamic count's places are filled (FRV-751, MorePicks): a candidate refused for its share (one
--     piece dearer than the budget over the places) is judged with that gold, at most half of the budget, and the best by
--     the formula takes one more place after the others, again while gold is left, up to 12 picks in all. The count is not
--     chosen again: the picks before it keep their places and their gold. One whose single piece costs more than half of
--     the budget stays out and says so
--   * your position first: units you already list count against the buyers; units of the pick's item you hold are
--     the pick's own (1.29, FRV-89: it makes or buys only the rest and lists them all; when they cover it, the pick
--     stays as "Stock": list them); your own materials are used first unless "Exclude stock for crafting" (FRV-90;
--     valued at what they would sell for), nothing is bought that you are selling
--   * linked picks (FRV-722, trade/PickLinks.lua): a pick of the plan that makes a material another pick buys gives it its
--     units before they are listed. Each pick is judged as if there were no link (its score and place); the gold that
--     saves goes to the picks after them (FM.SettleLinks), and the plan's totals count each unit once
--   * the sell price (FRV-780, measured in FRV-776; FM.JudgedPrice, trade/Week.lua): the price now while it is not over
--     the item's history (its last 3 days weigh 100, the 4 before 50, each held to 50% to 125% of its usual price); over
--     it history + 0.5 x guard x (now - history), at most 1.5 x history, the guard by the units bought in the last 8
--     hours per unit of the pick: 30 and more 1, 10 0.7, 5 0.4, 2 0.2, under 2 none. It is listed at that price with
--     guard 1 (FM.RisenListPrice, FRV-783): the guard lowers what a unit counts at, not what is asked for it. A pick's batch
--     and crafts are planned at it; its listing has its own price (above)
--   * a pick into a risen market (the price now over the history, FRV-784): judged at the price for the batch the plan
--     would take, then for 3 units, then for 1; the first that earns the minimum without a loss is the pick (EvaluateKind,
--     P.most; FM.WEEK TRIES)
--   * no loss: at its history (without one its usual price, else the lowest of the last 3 days) still a profit
--   * the minimum profit (1.42, FRV-126): the Profit of the Picks row, P % of what one unit costs you (default 10)
--     and / or an amount of the whole pick, all its units together (1.172, FRV-635; per unit until then; default 1g,
--     unchecked), both checked the lower by default (a setting); 10c and 3% of the cost were built in before. The amount
--     is checked once the pick has its size (its batch, its gold, the materials left): FM.PickEarns. The % of a craft of an
--     item (no commodity) holds for what a unit of its listing is expected to bring too (FRV-957, FewerCrafts in Craft.lua):
--     the batch is cut to the most units at which it does, and is no pick when not one craft holds. Not where the amount
--     alone is enough and reached, for a number you set, a frozen pick or one you crafted of already
--   * units of the pick's item you hold that cost gold count at what they cost (1.42, FRV-134, FM.PaidBasis: your pool
--     of the item, the item tooltip's basis), the rest (looted ones cost nothing, FRV-395) at what one more costs now
--   * recipes to learn need a known price and a known skill requirement; the price is part of the plan. One you
--     cannot learn yet (its skill or its character level above yours, within the caps of "Over skill level" and
--     "Over character level", FRV-91) is "Level for" information, never a step of the plan; one of a
--     specialization you have not chosen (FRV-110, craft.specNeed) is neither: its reason names the specialization
--   * after the plan: further good picks, each judged on its own with one pick's share of the plan's gold ("out
--     of scope"), so each can take the place of a plan pick; its tooltip says why it is not in the plan (1.42,
--     FRV-133: the plan pick that took what it would use and what it would pay after it), the summary why the plan has
--     fewer picks than Y
--   * every filter of the Picks tab is an input of the plan, never a filter of a finished plan: the Picks filters
--     (FM.TableFilters("picks"), FRV-89; its Rarities, FRV-278), "Invest [X] % across [Y] picks", the profession
--     (crafts and recipes only), its Profit, and the settings panel's share of C/24h, logic dropdowns and the thresholds
--     in use of "Exclude already listed items"
--   * "Exclude already listed items" (FRV-89; four thresholds since 1.107, FRV-389, ListedOut): an item you list is no
--     candidate once your listings reach every threshold in use (ticked in the Picks filters: count, with a number of its
--     own for items that stack (FRV-1122), value, a share of C/8h, a share of C/24h; count and share of C/8h by default),
--     or at least one of them (Settings > Picks, tableListedLogic, FRV-1087); none in use: any listing
--   * "Crafting diversity [N]" (FRV-364, default 12 since FRV-453, 8 before; 0 = no limit): at most N different items you crafted on the AH at
--     once, the plan's new crafts included. Counted: the items you list (all characters) whose listed units are crafts
--     of yours (FM.PostedCrafted: the origins your posts left the pool with; where they cannot tell, units posted before
--     1.105 or by a character without a pool, an item counts when your craft log holds a craft of it). A craft pick
--     (Craft and sell, Craft and wait, a recipe to learn) of an item not counted takes a place, a refill of a listed one
--     none; with no place free it is no pick of the plan (out of scope, its note says why) and the dynamic count gets no
--     reading of it. Your set picks keep their places first and stay beyond the limit. Stock, vendor resells and flips
--     are never limited, nor (FRV-453, HeldCraft) a craft whose materials you hold: one that buys nothing (no material,
--     no tool, no station) after the plan's picks before it took theirs joins whatever the limit says, crafting only what
--     your materials cover (P.heldOnly: Buy buys nothing); it still takes a place. A recipe to learn never, nothing with
--     "Exclude stock for crafting"
--   * a craft that earns too little at the AH's material prices while you hold materials for at least one of it (FRV-782:
--     heldLook, the HeldLook of Candidates and EvaluateKind) is judged from those alone, at what they bring sold back
--     (StockValue): a pick of at most the crafts they cover when it earns your minimum, else its reason names both numbers.
--     Its finished units are a Stock pick at that cost once no materials are left for another craft (FRV-792: P.soldBack)
--   * room on the AH (1.19): a batch is at most a share of what circulates of the item in 24h (the table's
--     C/24h, default 25%); what you already list on all your characters (FM.OwnListings: the auction lists and the
--     posts since) comes off the batch. No room for one craft or one unit = no pick. Your bags and bank do not touch it
--   * pick.steps: what to do, in order (learn > use > buy > make > wait > list), shown under the pick
--   * what you crafted counts toward a craft pick's target (1.45, FRV-104, FM.PickProgress): "Make: 20 / 51",
--     "make 31 more"; an automatic plan (the lock off) keeps the target of a pick in progress and makes only the rest,
--     whatever the batch says now (it was about that target)
--   * every plan is logged with its formula (R.plans, LogPlan), so the order can be measured against what sold later
--   * AH flips (1.73, FRV-135, FRV-279, FRV-280): the Flip tab's rule (FM.FlipRule, trade/calc/FlipRule.lua; measured in FRV-137
--     and FRV-274, its Confluence page is named there) on the listings left for the pick, within its gold (the rule
--     sizes the buy, not Picks' batch or room): Underpriced and a Buy-out list now, at the price rule's price among the
--     listings that stay, a Dip waits for the price; the Profit minimum is checked on Expected per item, a Dip's
--     score counts its wait.
--     A plan's Dip picks are remembered (R.dipWaits, 1.76, FRV-248): units bought for one wait as a Stock, wait at its
--     target after the item leaves the Flip tab, until the price is back there or 48 hours after that plan

-- Split by responsibility into trade/picks/*.lua (FRV-1069; one trade/Picks.lua until 1.229.0), loaded in the .toc's
-- order: Base (this file: the constants, the texts, the minimum profit of a pick), PassState, Supply, Candidates, Craft,
-- Flip, Pass, Kept, Progress, Frozen, Count, Camp, Plan, Remake; the head of each says what it holds. The files share
-- their top-level locals as fields of FM.PicksPlan (PP): each file takes what it needs from the files before it at its
-- top and hands on what the files after it use at its end. What functions assign to is a field, never a local:
--   * PP.P, "P" in the comments: the state of one pass: view, demand cache, own position, plan state (made by StartPass
--     in Count.lua; nil while no pass runs)
--   * PP.nameToKey: an item's key by its name (KeyOfName in Supply.lua; made anew for each pass)

FM.PicksPlan = {} -- the files of trade/picks/ share their top-level locals here
local PP = FM.PicksPlan

local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort

local AH_CUT = 0.05
local PCT_MAX = 100             -- the highest "[X] %": all your gold (FRV-250; 90 until 1.75, the rest kept for the
                                -- deposits, which every pick now counts against your gold, Evaluate)...
local OVER_PCT_MAX = 999        -- ...and with "Allow a budget over your gold" (FRV-95)
local PICK_SLOTS = 3            -- default "across [Y] picks": the plan has up to this many picks
local PROFIT_PCT = 10           -- "Profit [P] %" (FRV-126): a pick earns at least 10% of a unit's cost per item...
local PROFIT_AMOUNT = 10000 -- the Profit amount of a pick without a saved one: 1g (FRV-635)
local MIN_SCORE = 200           -- 2s expected profit, or 1% of one pick's share of the plan's gold when that is more
local MAX_PICKS = 12
-- "Let the plan choose the number of picks" (FRV-268, FM.PicksCount): how many picks a plan has, from the readings of its candidates (one
-- table: the one file's main chunk was at Lua's limit of 200 locals until FRV-1069)
local COUNT = {
    KEEP = 0.95,        -- the fewest places that keep 95% of the best plan's score: a tail of picks that adds under 5%
                        -- is not worth a place (on the logged plans this equals their own count in 82% of them, so it
                        -- trims little; a choice)
    SPREAD_MOST = 3,    -- spread up to 3 places, the default count since FRV-59 (a fourth equal share lowers the
                        -- largest one by only 8 points of the budget)
    SPREAD_KEEP = 0.75, -- one more place while the plan keeps 75% of the best score: Expected is an estimate (it ranks
                        -- 20 crafts' real profit at +0.65), so a pick returning half of the best per gold can be as
                        -- good, and an undercut hits one item (a choice, no backtest)
    SPREAD_STEP = 0.10, -- and the largest pick takes at least a tenth of the budget less: a few silver off the largest
                        -- one spread nothing (a choice)
    USED_UP = 0.01,     -- under 1% of the budget left counts as used up (the threshold of FRV-240's passes)
    MORE_SHARE = 0.5,   -- a pick beyond the count, of the gold the others leave (FRV-751), takes at most half of the budget:
                        -- dear crafts that did not sell were the costly mistakes (FRV-366), so one never takes it all
    -- the Picks formula (FRV-368, FM.PicksFormula): how much a pick's time counts against its gold, in the order (Rate)
    -- and the count (FM.PicksCount). A further pick is worth its place when it raises the plan's profit by more than
    -- theta times what it adds to the plan's time, both in percent
    THETA = { ppg = 0, optimized = 0.5, pph = 1 },
    -- what the plan's picks earn more of, by the formula: the note of a pick out of scope and of one that left the plan
    EARN = { ppg = "more per gold put in", optimized = "more for the gold and the time put in", pph = "more per hour" },
    -- a pick's time in seconds (FM.PickSeconds; measured in FRV-366 from 284 of his sessions, 54.5 hours, the fits'
    -- R² 0.86 to 0.90, unless marked as assumed)
    TIME = {
        BUY = 80,          -- per different item a pick buys on the AH (a vendor resell's: assumed, no plan log has one)
        CRAFT = 95,        -- per craft pick besides its casts: the profession window, the recipe, the way
        CAST = 13,         -- one craft whose cast time the client does not tell: 12.5 s (the median of his recipes) + 0.5 s
        POST = 25,         -- per item a pick lists
        MAIL = 6,          -- per mail of its listing: one per unit of an item...
        COMMODITY_MAILS = 3, -- ...3 for a commodity (assumed)
        LEARN = 60,        -- a recipe to learn first (assumed)
        SESSION = 240,     -- per plan, in the count: the way to the AH and the mailbox, opening the windows, the scan (the
                           -- fits gave 87 to 290 s; 240 is the assumed middle)
    },
}
FM.PICKS_COUNT = COUNT -- its constants and its plan estimate (COUNT.Simulate) for the tests
local MAX_SHOWN = 20            -- plan picks and further good ones together
local MAX_LEVEL = 3
-- the batch (FRV-103, Batch; the Confluence page has why these values)
local ITEM_LIMIT = 100          -- units of an item one pick lists at most...
local COMMODITY_LIMIT = 200     -- ...and of a commodity
local GROW = 1.25               -- your units ran out within 8h: one listing of a quarter more
local HOLD = 0.75               -- units were left: three quarters of what sold
-- a first batch of an item (FRV-956): its buyers of 8h, at most MOST units and at least 1 (FRV-951 measured his first
-- batches of more units than buyers at a loss). Once a batch ran out the item grows by TWICE while that is at most SHARE
-- of its buyers of 8h, then by GROW. One table: the main chunk was at Lua 5.1's 200 locals until FRV-1069
local FIRST_ITEM = { MOST = 10, TWICE = 2, SHARE = 0.5 }
local FIRST_COMMODITY_SHARE = 0.06 -- of a commodity: 6% of the buyers of 8h (its buyers are mostly relists)
local ECO_HALF = 0.5            -- the margin under the deposit: an unsold unit costs more than a sold one earns
local ECO_TWICE = 2             -- a commodity whose margin is 4 deposits or more: an unsold unit costs next to nothing
local ECO_DEPOSITS = 4
local LISTING_HOURS = 8
-- Craft and wait (FRV-103, WaitInfo)
local DIP = 0.85                -- the price is at most 85% of its usual level...
local FRESH = 0.95              -- ...and was at 95% of it within the last 24h (FRESH_MINUTES)
local FRESH_MINUTES = 24 * 60
local TARGET = 0.95             -- list later at 95% of the usual price
local MIN_GAIN = 0.05           -- what waiting must earn over selling now, against the risk
local MISS_LOSS = 0.15          -- what a price that does not come back costs
local CHEAP_MATERIALS = 1.15    -- craft now only with materials at most 15% over their usual cost (FRV-346)
local MISS_PRICE = 0.85         -- the price a wait that misses sells at (of the price now)
local UPSIDE = 3                -- the chance of the upside must outweigh the downside three times
-- the chance the price is back within 2 days and the hours it takes: by item or commodity, the share of the listed
-- units at the dip price (under 5%, 5 to 25%, 25%+) and a flood (1.5 times the usual units listed); measured by
-- tools/fm_analyze.py waits on 20 days, 15.11. to 05.12.2026 (FRV-346: 39,293 dips, Kaplan-Meier)
local WAIT_TABLE = {
    item = { { 0.90, 4 }, { 0.89, 8 }, { 0.84, 10 }, { 0.81, 15 }, { 0.80, 16 }, { 0.73, 23 } },
    commodity = { { 0.96, 2 }, { 0.94, 3 }, { 0.92, 5 }, { 0.89, 9 }, { 0.83, 13 }, { 0.78, 19 } },
    -- by price class (FRV-748, measured in FRV-724 on hourly records of crafted gear): how far the price fell, at 90% of
    -- its usual and more, over DIP, and down to it and under; an item whose usual price is DEAR or more has the smaller of
    -- the cell above and dear, a cheaper one cheap (none: the cell above)
    DEAR = 100000,
    HIGH = { cheap = { 0.89, 3 }, dear = { 0.69, 3 } },
    MID = { cheap = { 0.83, 4 }, dear = { 0.63, 9 } },
    DEEP = { dear = { 0.62, 12 } },
    HIGH_FROM = 0.90,
    -- a pick only as a wait (FRV-748): the price at most SHALLOW of its usual one, at least FLOOR of its week's (under it
    -- 34% came back within 5 days, 22% sold under cost: a real fall)
    SHALLOW = 0.95,
    FLOOR = 0.70,
}
local FLOOD = 1.5
local RATE_FLOOR = 0.25         -- the order's gold (Rate): a pick needing less counts as a quarter of one share
local PLAN_DAYS = 14            -- the plan log (LogPlan)
local PLAN_MAX = 6000
local PLAN_SAME_MINUTES = 60    -- the same plan again within the hour is not logged again
local CIRC_PCT = 25             -- default share of an item's C/24h one pick may add to the AH (tableCircPct)
local FIRST_PCT = 2             -- default share of a commodity's C/24h a first batch may plan (tableFirstPct, FRV-71)
local LONGEST_LISTING = 86400   -- a 24h auction: an auction list older than this holds nothing still running
local SNAPSHOT_LAG = 600        -- what you listed up to 10 min before a deep scan's time may be missing in it
local FEED_LAG = 7200           -- a feed snapshot: 2h (it carries the newer time of the API's item and commodity
                                -- lists, each renewed about hourly, so one half can be an hour older)
local VENDOR_LISTED_SHARE = 0.2 -- vendor goods: at most 20% of what others list
local DEPOSIT_SHARE = 0.12      -- deposit of a 24h listing as a share of the price when invoices don't tell
local LIST_HOURS = 24
local LEARN_DAYS = 3
local DAY0 = time({ year = 2020, month = 1, day = 1, hour = 0 })
local EMPTY = {}

FM.PICKS_READY = true
FM.PICKS_MAX = MAX_PICKS -- the most "across [Y] picks" takes

local function M(copper)
    return (FM.MoneyShort or FM.FormatMoney)(copper)
end

local function Signed(copper)
    if math.abs(copper) < 0.5 then return M(0) end -- rounds to 0c: no sign
    return (copper < 0 and "-" or "+") .. M(math.abs(copper))
end

local function Name(key)
    return FM.GetName(key)
end

local function Count(n)
    if not n then return "?" end
    if n > 0 and n < 1 then return "<1" end
    return FM.FormatCount(math_floor(n + 0.5))
end

local function DayOf(seconds)
    return math_floor((seconds - DAY0) / 86400)
end

local function Median(list)
    if #list == 0 then return nil end
    table_sort(list)
    return list[math_floor(#list / 2) + 1]
end

local function Clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

local GREY, ORANGE, WHITE = "|cFF9D9D9D", "|cFFFF9933", "|cFFFFFFFF"

---------------------------------------------------------------- the minimum profit of a pick (FRV-126, FRV-635)

-- The Picks row's "Profit [P] % [x] [g] [s] [c] [ ]": the minimum profit of a pick after the AH cut. The % is of what one
-- unit costs you (so also of the whole pick's cost), the amount is of the whole pick, all its units together (FRV-635:
-- per unit until 1.171, so 1g left out a pick of 20 units that earns 8g). tableProfitLogic with both checked: "either"
-- (the default) passes a pick that meets one of them (the lower minimum), "both" one that meets both (the higher).
-- Returns { pct, amount (nil = unchecked), logic ("either" | "both", only with both) }
function FM.PicksProfit(s)
    s = s or FM.GetSettings()
    local amountOn = s.tableProfitManual == true
    local pctOn = s.tableProfitPctOn ~= false or not amountOn -- one box at least
    local rule = {}
    if pctOn then rule.pct = Clamp(math_floor(tonumber(s.tableProfitPct) or PROFIT_PCT), 0, 999) end
    if amountOn then rule.amount = math_max(0, math_floor(tonumber(s.tableProfitAmount) or PROFIT_AMOUNT)) end
    if pctOn and amountOn then rule.logic = s.tableProfitLogic == "both" and "both" or "either" end
    return rule
end

-- The minimum profit of one unit that costs you unitCost (copper). The rules of the settings page's pairs use it too
-- (FRV-558, FRV-559: FM.SettingRule): their logic "higher" is "both" (the higher value), "lower" is "either" (the
-- lower one), "sum" adds the two; with neither the % nor the amount, 0
function FM.PicksMinUnit(rule, unitCost)
    local byPct = rule.pct and rule.pct / 100 * math_max(0, unitCost or 0)
    if byPct and rule.amount then
        if rule.logic == "sum" then return byPct + rule.amount end
        local higher = rule.logic == "both" or rule.logic == "higher"
        return higher and math_max(byPct, rule.amount) or math_min(byPct, rule.amount)
    end
    return byPct or rule.amount or 0
end

-- Whether a pick earns the Picks row's Profit (rule, FM.PicksProfit; FRV-635): unit = the profit of one of its units,
-- unitCost = what that unit costs you, units = all the pick's units (what it lists, and what its plan made already and
-- is no longer here), total = what they earn together (nil: unit x units). The % is checked on a unit, which is the same
-- as on the whole pick; the amount on the total. units nil: the size is not known yet (a candidate before it is sized),
-- so the amount can only rule out one that earns nothing. What a unit of a craft's batch is expected to bring is held against the
-- % once its listing is known (FewerCrafts in Craft.lua, FRV-957). Returns whether it does, and whether the % and the amount hold
function FM.PickEarns(rule, unit, unitCost, units, total)
    local byPct = not rule.pct or unit >= rule.pct / 100 * math_max(0, unitCost or 0)
    local byAmount = true
    if rule.amount then
        if units then
            byAmount = (total or unit * units) >= rule.amount - 1e-6
        else
            byAmount = unit > 0 or (rule.amount <= 0 and unit >= 0)
        end
    end
    if rule.pct and rule.amount and rule.logic ~= "both" then return byPct or byAmount, byPct, byAmount end
    if not (rule.pct or rule.amount) then return unit >= 0, true, true end
    return byPct and byAmount, byPct, byAmount
end

-- Why a pick does not earn it, in words (the same arguments; verb: "earns", a flip's "is expected to earn"): "under your
-- minimum profit per item, 10% = 8c" (the % alone), "it earns 45c on its 10 units, under 1g per pick", with both checked
-- whichever failed
function FM.PickUnderText(rule, unit, unitCost, units, total, verb)
    if not rule.amount then return "under your minimum profit per item, " .. FM.PicksProfitText(rule, unitCost) end
    local _, byPct, byAmount = FM.PickEarns(rule, unit, unitCost, units, total)
    local pct = rule.pct and string_format("%d%% = %s per item", rule.pct, M(rule.pct / 100 * math_max(0, unitCost or 0)))
    verb = verb or "earns"
    if byAmount and not byPct then return string_format("it %s %s per item, under %s", verb, M(math_max(0, unit)), pct) end
    total = total or (units and unit * units)
    local text
    if not units or total < 0.5 then
        text = string_format("it %s nothing after the AH cut", verb)
    else
        text = string_format("it %s %s on its %s unit%s", verb, M(total), FM.FormatCount(units), units == 1 and "" or "s")
    end
    return text .. ", under " .. M(rule.amount) .. " per pick" .. (not byPct and (" and under " .. pct) or "")
end

-- The rule in words. The reasons (with a unit's cost): "10% = 8c", "25c", "10% = 33c or 25c, the lower one" ("... and
-- 25c, the higher one"); style "short" (a table's own pair, the settings page's): "10%", "10% or 25c, the lower"; the
-- Picks row's Profit, whose amount is per pick (FRV-635): style "pick" (the summary line): "10%", "1g per pick", "10% per
-- item or 1g per pick, the lower"; style "line" (tooltips): "at least 10% per item or 1g per pick, the lower one". The
-- settings page's pairs (FM.SettingRule): "higher" reads as "both", "lower" as "either", "sum" as "10% + 25c"
function FM.PicksProfitText(rule, unitCost, style)
    local pct
    if rule.pct then
        pct = rule.pct .. "%"
        if unitCost and not style then pct = pct .. " = " .. M(rule.pct / 100 * math_max(0, unitCost)) end
    end
    local amount = rule.amount and M(rule.amount)
    if style == "line" or style == "pick" then
        if pct and (amount or style == "line") then pct = pct .. " per item" end
        if amount then amount = amount .. " per pick" end
    end
    local main, tail = pct or amount or M(0), nil
    if pct and amount and rule.logic == "sum" then
        main = pct .. " + " .. amount
    elseif pct and amount then
        local both = rule.logic == "both" or rule.logic == "higher"
        main = pct .. (both and " and " or " or ") .. amount
        tail = both and "the higher" or "the lower"
    end
    if style == "line" then return "at least " .. main .. (tail and (", " .. tail .. " one") or "") end
    if style == "short" or style == "pick" then return main .. (tail and (", " .. tail) or "") end
    return main .. (tail and (", " .. tail .. " one") or "")
end

-- Handed on to the files after this one
PP.AH_CUT, PP.PCT_MAX, PP.OVER_PCT_MAX, PP.PICK_SLOTS = AH_CUT, PCT_MAX, OVER_PCT_MAX, PICK_SLOTS
PP.MIN_SCORE, PP.MAX_PICKS, PP.COUNT, PP.MAX_SHOWN, PP.MAX_LEVEL = MIN_SCORE, MAX_PICKS, COUNT, MAX_SHOWN, MAX_LEVEL
PP.ITEM_LIMIT, PP.COMMODITY_LIMIT, PP.GROW, PP.HOLD, PP.FIRST_ITEM = ITEM_LIMIT, COMMODITY_LIMIT, GROW, HOLD, FIRST_ITEM
PP.FIRST_COMMODITY_SHARE, PP.ECO_HALF, PP.ECO_TWICE = FIRST_COMMODITY_SHARE, ECO_HALF, ECO_TWICE
PP.ECO_DEPOSITS, PP.LISTING_HOURS = ECO_DEPOSITS, LISTING_HOURS
PP.DIP, PP.FRESH, PP.FRESH_MINUTES, PP.TARGET = DIP, FRESH, FRESH_MINUTES, TARGET
PP.MIN_GAIN, PP.MISS_LOSS, PP.CHEAP_MATERIALS, PP.MISS_PRICE = MIN_GAIN, MISS_LOSS, CHEAP_MATERIALS, MISS_PRICE
PP.UPSIDE, PP.WAIT_TABLE, PP.FLOOD, PP.RATE_FLOOR, PP.PLAN_DAYS = UPSIDE, WAIT_TABLE, FLOOD, RATE_FLOOR, PLAN_DAYS
PP.PLAN_MAX, PP.PLAN_SAME_MINUTES, PP.CIRC_PCT, PP.FIRST_PCT = PLAN_MAX, PLAN_SAME_MINUTES, CIRC_PCT, FIRST_PCT
PP.LONGEST_LISTING, PP.SNAPSHOT_LAG, PP.FEED_LAG = LONGEST_LISTING, SNAPSHOT_LAG, FEED_LAG
PP.VENDOR_LISTED_SHARE, PP.DEPOSIT_SHARE, PP.LIST_HOURS = VENDOR_LISTED_SHARE, DEPOSIT_SHARE, LIST_HOURS
PP.LEARN_DAYS, PP.EMPTY, PP.M, PP.Signed, PP.Name, PP.Count, PP.DayOf = LEARN_DAYS, EMPTY, M, Signed, Name, Count, DayOf
PP.Median, PP.Clamp, PP.GREY, PP.ORANGE, PP.WHITE = Median, Clamp, GREY, ORANGE, WHITE
