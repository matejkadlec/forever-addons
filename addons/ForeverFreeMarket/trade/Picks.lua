local _, FM = ...

-- Picks: what to do after a deep scan, ranked, with the reasons. Built on the market table's rows
-- (trade/Calc.lua). The formula (1.40, FRV-103, measured in FRV-111 and FRV-115) is on the Confluence page
-- "ForeverFreeMarket Picks: the formula":
-- https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24182786
-- Change that page together with the formula (its constants, the batch, Expected, the wait table):
--   * the batch: what one 8h listing sells (Batch). Your own record first: "proven" = the most of your units sold
--     within 8h of a post of yours in the last 72h (trade/Listings.lua reads your posts, auctions and mail), x 1.25
--     when your units ran out in that time (an item under half its buyers of 8h grows faster: x 2, at most to that half,
--     FRV-956), x 0.75 when units were left; without one a first batch (an item: its buyers of 8h, at most 10 and at
--     least 1, FRV-956, measured in FRV-951; a
--     commodity: 6% of them, at most the settings panel's first batch share of C/24h). Half that when the margin is under the
--     deposit of the pick's length (2h or 8h, FRV-830), twice for a commodity whose margin is 4 deposits of 8h
--     or more; at most the room on the AH and 100 units (an item) or 200 (a commodity), less what you list
--   * its length: 2h or 8h by the length rule (FM.ListingLength, FRV-828, FRV-830; FM.PickListing), a flip's always 8h; the
--     batch stays the one of 8h, a 2h listing sells 0.8 of its share (a commodity 0.75) and loses the 2h deposit
--   * buyers per day come from units that left the AH while nothing cheaper stayed listed (soldLow,
--     since 1.4; older records: early-gone units x0.3 with relist bursts capped); the first batch and the stock
--     check use them
--   * Expected: of one 8h listing of the batch the share FM.SellShare gives sells (FRV-441, measured in FRV-371; the flat
--     75% of an item's and 40% of a commodity's until 1.123): an item's by its load, its units and yours already listed
--     against the buyers of 8h, and by its price against the usual price; a commodity's small lot 90%, a larger one 40%.
--     An item's share is also moved by its own last batches (FM.OwnShareCorrection, FRV-444: the sum of (share sold -
--     share counted) / (n + 8) over its last 10 batches, the result within 3% and 95%); commodities and flips are not
--     corrected. What does not sell loses the deposit of its length (a flip, 8h: FM.FlipOutcome, an Underpriced flip's listing
--     55% / 80%, FRV-356; a Buy-out's and a Dip's FLIP.SELLS, 75% / 40%). The plan is ordered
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
--     (FM.RecipeWeek; under it a new level, no dip), the week in profit on 80% and earning your minimum at the cost now,
--     and chance x target + (1 - chance) x the price now earning it too. An item of 10g and more comes back less often
--   * the weighted week (FRV-750, measured in FRV-724): a learned craft in profit on under 80% of it counts x 0.85, a
--     recipe to learn under it is no pick (one you set stays, its status warns)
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
--     guard 1 (FM.RisenListPrice, FRV-783): the guard lowers what a unit counts at, not what is asked for it
--   * a pick into a risen market (the price now over the history, FRV-784): judged at the price for the batch the plan
--     would take, then for 3 units, then for 1; the first that earns the minimum without a loss is the pick (EvaluateKind,
--     P.most). Its confidence is at most what its buyers of the last 8 hours bear out: under 1 35%, under 3 60%, under 10
--     75%, under 50 90% (FM.WEEK TRIES, RISEN_CONF)
--   * no loss: at its history (without one its usual price, else the lowest of the last 3 days) still a profit
--   * the minimum profit (1.42, FRV-126): the Profit of the Picks row, P % of what one unit costs you (default 10)
--     and / or an amount of the whole pick, all its units together (1.172, FRV-635; per unit until then; default 1g,
--     unchecked), both checked the lower by default (a setting); 10c and 3% of the cost were built in before. The amount
--     is checked once the pick has its size (its batch, its gold, the materials left): FM.PickEarns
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
--     candidate once your listings reach every threshold in use (ticked in the Picks filters: count, value, a share of
--     C/8h, a share of C/24h; count and share of C/8h by default); none in use: any listing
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
--   * what you crafted counts toward a craft pick's target (1.45, FRV-104, FM.PickProgress below): "Make: 20 / 51",
--     "make 31 more"; an automatic plan (the lock off) keeps the target of a pick in progress and makes only the rest,
--     whatever the batch says now (it was about that target)
--   * every plan is logged with its formula (R.plans, LogPlan), so the order can be measured against what sold later
--   * AH flips (1.73, FRV-135, FRV-279, FRV-280): the Flip tab's rule (FM.FlipRule, trade/Calc.lua; measured in FRV-137
--     and FRV-274, its Confluence page is named there) on the listings left for the pick, within its gold (the rule
--     sizes the buy, not Picks' batch or room): Underpriced and a Buy-out list now under the cheapest listing that
--     stays, a Dip waits for the price; Expected is the rule's, the Profit minimum is checked on it per item, a Dip's
--     score counts its wait.
--     A plan's Dip picks are remembered (R.dipWaits, 1.76, FRV-248): units bought for one wait as a Stock, wait at its
--     target after the item leaves the Flip tab, until the price is back there or 48 hours after that plan

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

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
-- table: the main chunk is at Lua's limit of 200 locals)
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
-- of its buyers of 8h, then by GROW. CONF: a first batch's confidence (51% of one sold in its first 8h, 56% of a proven
-- one). One table: the main chunk is at Lua 5.1's 200 locals
local FIRST_ITEM = { MOST = 10, TWICE = 2, SHARE = 0.5, CONF = 0.9 }
local FIRST_COMMODITY_SHARE = 0.06 -- of a commodity: 6% of the buyers of 8h (its buyers are mostly relists)
local ECO_HALF = 0.5            -- the margin under the deposit: an unsold unit costs more than a sold one earns
local ECO_TWICE = 2             -- a commodity whose margin is 4 deposits or more: an unsold unit costs next to nothing
local ECO_DEPOSITS = 4
-- Expected: the share of one 8h listing that sells is FM.SellShare's (trade/Calc.lua, FRV-441; SELLS_ITEM 0.75 and
-- SELLS_COMMODITY 0.40 until 1.123)
local LISTING_HOURS = 8
local FEW_AT_PRICE = 10         -- a material with fewer units within 5% of its cheapest price: confidence x 0.9
local STOCK_DAYS = 4            -- stock listed by others over this many days of buyers: confidence x 0.85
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
-- so the amount can only rule out one that earns nothing. Returns whether it does, and whether the % and the amount hold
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

---------------------------------------------------------------- pass state

local P -- state of one pass: view, demand cache, own position, plan state

-- Whether a pick earns the Profit of the Picks row (FRV-126, FRV-635), and why it does not (FM.PickEarns,
-- FM.PickUnderText)
local function Earns(unit, unitCost, units, total)
    return (FM.PickEarns(P.profit, unit, unitCost, units, total))
end

local function UnderProfit(unit, unitCost, units, total, verb)
    return FM.PickUnderText(P.profit, unit, unitCost, units, total, verb)
end

-- Behind the reason of a pick under the amount whose gold stopped it (FRV-635): a larger share can make it one
-- (ShareRefused, IsGoldShort). With no amount checked a larger buy does not change the profit per item: nothing
function FM.PickShareNote(limited)
    if not (limited and P.profit.amount) then return "" end
    return P.places > 1 and string_format(" (one pick's share, %s, buys no more)", M(P.perPick))
        or string_format(" (the plan's gold, %s, buys no more)", M(P.budgetLeft))
end

-- Units you own (bags, bank and what waits in your mail, FRV-309; not what you wear): usable for crafting. Read once per
-- pass, as OwnedOf's: a plan takes several frames (FRV-570)
local function ItemCount(key)
    local counted = P.counted
    if P.asked then P.asked[key] = true end
    if not counted[key] then counted[key] = (FM.Owned(key) or 0) + (FM.InMail and FM.InMail(key) or 0) end
    return counted[key]
end

local function Ladder(key)
    local p = P.view.Get(key)
    return p and p.ladder or EMPTY
end

local function OthersListed(key)
    local n = 0
    for _, level in ipairs(Ladder(key)) do n = n + level[2] end
    return n
end

-- Units of others within 5% of the cheapest: the queue in front of a new listing
local function NearMin(key)
    local ladder = Ladder(key)
    if not ladder[1] then return 0 end
    local limit = ladder[1][1] * 1.05
    local n = 0
    for _, level in ipairs(ladder) do
        if level[1] > limit then break end
        n = n + level[2]
    end
    return n
end

-- Your own record of an item (trade/Listings.lua, FRV-103): { proven, ranOut, at, sold72, pace }
local function OwnRecord(key)
    if P.asked then P.asked[key] = true end
    return P.book.Proven(key)
end

-- Deposit as a share of the sale, from your invoices of the item (deposit / sale total); kept until a sale mail comes
-- (FRV-770)
local function DepositShares()
    local list = FM.R().invoices or EMPTY
    local kept = FM.kept.deposits
    if kept and kept.list == list and kept.n == #list and kept.first == list[1] and kept.last == list[#list] then
        return kept.shares
    end
    local sums = {}
    for _, inv in ipairs(list) do
        local f = FM.Split(inv, ",")
        local bid, deposit = Dec(f[7]), Dec(f[9])
        if f[3] == "seller" and f[4] and bid and bid > 0 and deposit then
            local s = sums[f[4]] or { 0, 0 }
            sums[f[4]] = s
            s[1], s[2] = s[1] + deposit / bid, s[2] + 1
        end
    end
    local out = {}
    for name, s in pairs(sums) do out[name] = s[1] / s[2] end
    FM.kept.deposits = { list = list, n = #list, first = list[1], last = list[#list], shares = out }
    return out
end

-- Your listings of an item, all characters: the auction lists with the posts since (FM.OwnListings). Units
-- last seen before the latest snapshot count only as far as they can still be in it: the units it holds at
-- exactly your unit prices, up to what you listed at each. Its "yours" marks are not asked: the mark is a guess by
-- item, quantity and unit price (a best fit since FRV-58), so it can still land on another seller at your price.
-- The rest sold or ended. The snapshot alone adds nothing: it knows your auctions from the same lists and posts.
-- Units listed in the last minutes before the snapshot count in full: whether it has them is not known, and
-- counting too many shows in the reason, too few would plan against your own auctions.
local function Yours(key)
    if P.asked then P.asked[key] = true end
    local e = P.listings[key]
    if not e then return 0 end
    if e.old == 0 then return e.n end
    local known = P.yours[key]
    if known then return known end
    local p = P.view.Get(key)
    local there = 0
    if p then
        local unmarked = {}
        for _, level in ipairs(p.ladder) do
            if e.units[level[1]] then unmarked[level[1]] = level[2] end
        end
        for price, mine in pairs(e.units) do
            local held = (unmarked[price] or 0) + (p.ownLevels and p.ownLevels[price] or 0)
            there = there + math_min(mine, held)
        end
    end
    known = e.n - e.old + math_min(e.old, there)
    P.yours[key] = known
    return known
end

-- How fresh "you list" is, for the reasons: the snapshot took units off, or when the listings were last seen
local function ListingSeen(key, listed)
    local e = P.listings[key]
    if not e then return "none known" end
    if listed < e.n then return string_format("%s of %s can still be in the latest snapshot", Count(listed), Count(e.n)) end
    if P.asked then P.asked.clock = true end
    return string_format("last seen %s ago", FM.FormatAge(P.now - e.t))
end

-- Room for new units of an item on the AH: a share of what circulates of it in 24h (the table's C/24h =
-- sold12 x 2; the share is the settings panel's "share of C/24h"): the upper limit of every batch (Batch, where what
-- you list already comes off). firstCap: the settings panel's first batch share of C/24h, the upper limit of a
-- commodity's first batch (FRV-71). need = one craft's units, or 1.
-- An item whose scans tell no circulation yet (a new one, under 2 hours of scan intervals) that you sold yourself has
-- your own pace instead (FRV-638: Winter Boots sold within minutes and were "not known yet"); own = true then.
-- Returns { circ, cap, pct, firstCap, firstPct, own }, or nil and why the item is no pick. any: an amount you set
-- (FRV-188, review round 3 of PR 90): the room as it is, also none (your number does not end because the item
-- circulates little)
local function Room(row, need, any)
    local pace = type(row.sold12) ~= "number" and OwnRecord(row.key).pace or nil
    if type(row.sold12) ~= "number" and not pace and not any then return nil, "circulation not known yet (C/24h)" end
    local circ = pace or (tonumber(row.sold12) or 0) * 2
    local pct = math_floor(P.circShare * 100 + 0.5)
    local share = circ * P.circShare
    -- the share itself must reach one craft or one unit: half a unit a day is not rounded up to a pick
    if share < need and not any then
        -- not rounded: "is 5, one craft makes 5" would contradict itself
        local shown = share < 1 and "<1" or (string_format("%.1f", math_floor(share * 10) / 10):gsub("%.0$", ""))
        return nil, string_format("too little circulation: C/24h %s%s, your share (%d%%) is %s%s", Count(circ),
            pace and " by your own sales" or "", pct, shown,
            need > 1 and string_format(", one craft makes %d", need) or "")
    end
    return { circ = circ, cap = math_floor(share + 0.5), pct = pct, firstCap = circ * P.firstShare,
        firstPct = math_floor(P.firstShare * 100 + 0.5), own = pace and true or nil }
end

-- How "you list" is known, never a silent 0: the auction lists (as old as the last look at the AH's Auctions
-- tab) and the posts since, checked against the latest snapshot. Returns the note and its color.
local function ListingNote(key, listed)
    local e = P.listings[key]
    local known = e and e.n or 0
    local info = P.listInfo
    if listed < known then
        return string_format("Your listings: %s of the %s you listed can still be in the latest snapshot (%s old: what it "
            .. "holds at your prices), the rest sold or ended.", Count(listed), Count(known), FM.FormatAge(P.now - (P.view.t or P.now))), GREY
    end
    if known > 0 then
        local bits = {}
        if e.list > 0 then bits[#bits + 1] = string_format("%s in your auction lists", Count(e.list)) end
        if e.posts > 0 then bits[#bits + 1] = string_format("%s posted since", Count(e.posts)) end
        return string_format("Your listings: %s; last seen %s ago, what sold since counts until the AH says so.", table_concat(bits, ", "),
            FM.FormatAge(P.now - e.t)), GREY
    end
    if info.lists == 0 then
        return "Your auctions were never read: open the Auctions tab at the AH once. Until then only what you posted "
            .. "in the last 24h counts.", ORANGE
    end
    local age = P.now - info.newest
    if age > LONGEST_LISTING then
        return string_format("Your auctions were last read %s ago (the Auctions tab at the AH reads them): only what you "
            .. "posted since counts.", FM.FormatAge(age)), ORANGE
    end
    return string_format("Your listings: none known (auctions last read %s ago, posts since counted).", FM.FormatAge(age)), GREY
end

local function DepositPerItem(key, price)
    local share = P.deposits[Name(key)] or DEPOSIT_SHARE
    return share * price
end

-- The 8h deposit of one unit (FRV-103): what an unsold unit of one listing costs (FM.Deposit: the deposits you paid,
-- else the vendor price; without either the share of the price your invoices show, for 8 of 24 hours)
local function Deposit8(key, price)
    local d = FM.Deposit and FM.Deposit(key, 1, 2)
    if type(d) == "number" then return d end
    return DepositPerItem(key, price) * LISTING_HOURS / LIST_HOURS
end

-- One listing of n units at margin m per unit sold: the share q that sells (Share) earns m, the rest loses its
-- deposit dep. Returns the profit and the units that sell
local function ListingExpected(n, m, dep, q)
    local sold = q * n
    return sold * m - (n - sold) * dep, sold
end

-- The share q of one 8h listing of n units of row's item listed at price that sells (FM.SellShare, FRV-441; in a risen
-- market the price it is listed at, not the lower one its units count at, FRV-783): with your listed
-- units of it (Batch's b.listed) against its buyers a day (Demand's d.perDay, trusted or not) and the price against
-- row.usual, an item's corrected by its own listings (FM.OwnShareCorrection, FRV-444). Returns q and how it came about
-- (FM.SellShareText). A pick that is no flip only: flips keep FLIP's shares
local function Share(row, d, n, listed, price)
    return FM.SellShare(n, listed, d.perDay, d.commodity, price, row.usual, row.key)
end

-- Buyers of an item from the deep scan records of the last 3 days (FM.Buyers in trade/Calc.lua: one copy for Picks
-- and the flip rule, FRV-135), the units listed on average, today's scans' minimums
local function Demand(key)
    local d = P.demand[key]
    if d then return d end
    local seen = FM.ItemDemand(key, P.nowMinutes) -- one parse of its records per pass (FRV-566)
    local b = seen.buyers
    d = { intervals = b.intervals, auctions = b.auctions, day = seen.day }
    P.demand[key] = d
    if b.perDay then
        d.perDay = b.perDay
        d.trusted = d.intervals >= 3 and d.auctions >= 5
        d.source = b.oldStyle and "estimated" or "bought"
    end
    d.avgQty = seen.qty
    d.todayMedian = Median(seen.mins)
    d.todayMins = seen.mins -- each of today's scans' minimum, for a flip's falling price (FM.FlipFalling, FRV-239)
    -- a commodity (FRV-71: it stacks) sells from one auction per post; Forever hides sellers, so every cancel and relist
    -- of its cheapest stacks looks like a purchase: its buyers run far above anyone's sales
    d.commodity = (FM.ItemStacks and FM.ItemStacks(key, P.view.Get(key))) and true or false
    return d
end

-- A number of units of a batch as the reasons show it: whole units, never rounded up ("<1" under one)
local function Units(n)
    if n > 0 and n < 1 then return "<1" end
    return Count(math_floor(n + 1e-9))
end

-- A factor as the reasons show it: 1.25, 0.75, 2
local function Factor(x)
    local text = string_format("%.2f", x):gsub("0+$", ""):gsub("%.$", "")
    return text
end

-- How long a listing of n units of row's item at price runs by the length rule (FRV-830, FM.ListingLength): 2 or 8 hours.
-- m = what a unit that sells earns after the cut: its cost is the price after the cut less m (in a risen market a unit
-- counts at less than it lists at). Returns { hours, q (the share of it that sells), q8, info (the same of 8h and how it
-- came about, Share), dep (the deposit of one unit for those hours), dep8, commodity }; the 2h deposit is a quarter of the 8h one
-- where nothing tells it
function FM.PickLength(row, d, n, listed, price, m, hours)
    local q, info = Share(row, d, n, listed, price)
    local duration, why = FM.ListingLength(row.key, { n = n, price = price, cost = price * (1 - AH_CUT) - m,
        commodity = d.commodity, share = q, info = info })
    hours = hours or duration == 1 and 2 or LISTING_HOURS
    local dep = Deposit8(row.key, price)
    return { hours = hours, q = FM.LengthShare(q, hours, d.commodity), q8 = q, info = info, dep8 = dep,
        dep = hours == 2 and (why.d2 or dep / 4) or dep, commodity = d.commodity }
end

-- The listing of a pick that is no flip (FRV-830), FM.PickLength's for its n units (b = Batch's). c: its candidate; a pick
-- that is kept keeps its length: one of a plan that is held (set.was, c.hours a Stock pick's) or with a number of yours
-- (set.hours, "Keep edits"). A batch that is whole because it goes up for 2h (b.halved: what half of it would be) goes up
-- for 2h, unless the pick has no more units than half of it or its own units earn the 8h deposit (what you hold cost you
-- less than one more now): then 8h would not have halved it
function FM.PickListing(c, row, d, b, n, price, m)
    local set = c.set or EMPTY
    local keep = c.hours or set.hours or set.was and set.was.listHours
    local L = FM.PickLength(row, d, n, b.listed, price, m, keep)
    if not keep and L.hours ~= 2 and b.halved and n > b.halved and m < b.dep8 then L = FM.PickLength(row, d, n, b.listed, price, m, 2) end
    -- the deposit its Room lines hold the margin against: of its length, or the 8h one where only that is over the margin
    if b.eco == ECO_HALF then b.dep = b.m < L.dep and L.dep or b.dep8 end
    b.hours = L.hours
    return L
end

-- How many units one listing of a pick has (FRV-103: of 8h, and a 2h one takes the same, FRV-830), what you hold included (the
-- pick makes or buys only the
-- rest), what you list already off. m = the margin of a unit that sells (after the cut), dep = its 8h deposit
-- (Deposit8), room = Room's. Returns b = { batch (floor(cap - listed)), cap, base, source ("proven" | "first"), eco
-- (0.5 | 1 | 2), limit (what set the cap: "base" | "room" | "first" | "most"), most, listed, own (OwnRecord), b8 (the
-- buyers of 8h), firstBy (an item's first batch: which bound set it, "most" | "buyers" | "one" | "flip", FRV-956), faster (a proven
-- item's that ran out, when more than x GROW: "twice" | "half" of its buyers of 8h, FRV-956), m, dep,
-- dep8, commodity, key }, or nil and why the item is no pick. any: an amount you set (FRV-188, review round 3 of PR 90):
-- without sales known a batch of none (source "none"), so your number does not end there. price: what the pick lists at
-- (FRV-830; none for a flip, which lists for 8h): dep is then the deposit of the length the whole batch would go up for,
-- and halved the batch half of it would be, when only the 2h deposit is under the margin. flip: units of a flip, sized as
-- the flip rule sizes its one listing (FLIP.BATCH: half an item's buyers of 8h), not as a first batch, a test of the item
local function Batch(row, d, m, dep, room, any, price, flip)
    local own = OwnRecord(row.key)
    local B = (d.perDay and d.trusted) and d.perDay or nil
    local b = { own = own, b8 = B and B * LISTING_HOURS / 24, m = m, dep = dep, dep8 = dep, commodity = d.commodity, key = row.key }
    if own.proven > 0 then
        b.source = "proven"
        b.base = own.proven * (own.ranOut and GROW or HOLD)
        if own.ranOut and b.b8 and not d.commodity then
            -- an item still far under its buyers: twice what sold, at most half the buyers of 8h (FRV-956)
            local twice, half = own.proven * FIRST_ITEM.TWICE, FIRST_ITEM.SHARE * b.b8
            local faster = math_min(twice, half)
            if faster > b.base then b.base, b.faster = faster, twice <= half and "twice" or "half" end
        end
    elseif b.b8 and d.commodity then
        b.source = "first"
        b.base = FIRST_COMMODITY_SHARE * b.b8
    elseif b.b8 then
        -- an item: its buyers of 8h, at most 10 and at least 1 (FRV-956)
        b.source = "first"
        local listing = flip and FM.FLIP.BATCH.item * b.b8 or 0
        if listing > FIRST_ITEM.MOST then
            b.base, b.firstBy = listing, "flip"
        elseif b.b8 >= FIRST_ITEM.MOST then
            b.base, b.firstBy = FIRST_ITEM.MOST, "most"
        elseif b.b8 >= 1 then
            b.base, b.firstBy = b.b8, "buyers"
        else
            b.base, b.firstBy = 1, "one"
        end
    elseif any then
        b.source, b.base, b.b8 = "none", 0, 0
    else
        return nil, "too few scans with sales of it yet (needs 3 intervals with buys)"
    end
    b.most = d.commodity and COMMODITY_LIMIT or ITEM_LIMIT
    b.listed = Yours(row.key)
    -- the batch with that factor, its cap and what set it
    local function Units(eco)
        local cap, limit = b.base * eco, "base"
        if room.cap < cap then cap, limit = room.cap, "room" end
        if b.source == "first" and d.commodity and room.firstCap < cap then cap, limit = room.firstCap, "first" end
        if b.most < cap then cap, limit = b.most, "most" end
        return math_max(0, math_floor(cap - b.listed + 1e-9)), cap, limit
    end
    if price then b.dep = FM.PickLength(row, d, math_max(1, (Units(1))), b.listed, price, m).dep end
    b.eco = 1
    if m < b.dep then
        b.eco = ECO_HALF
    elseif m < dep then
        b.halved = not any and Units(ECO_HALF) or nil
    elseif d.commodity and m >= ECO_DEPOSITS * dep then
        b.eco = ECO_TWICE
    end
    b.batch, b.cap, b.limit = Units(b.eco)
    return b
end

-- What set a batch's cap, in words: "one listing sells 55 (1.25 x the 44 you sold within 8h)", "a first batch is 3
-- (6% of the 50 buyers of 8h)", "the cap is 11 (25% of C/24h 43)"
local function CapText(b, room)
    if b.limit == "room" then
        return string_format("the cap is %s (%d%% of C/24h %s%s)", Units(b.cap), room.pct, Count(room.circ),
            room.own and " by your own sales" or "")
    elseif b.limit == "first" then
        return string_format("a first batch is %s (%d%% of C/24h %s)", Units(b.cap), room.firstPct, Count(room.circ))
    elseif b.limit == "most" then
        return string_format("one pick lists at most %d", b.most)
    end
    local eco = (b.eco == ECO_HALF and ", half: the margin is under the deposit")
        or (b.eco == ECO_TWICE and ", twice: the margin is 4 deposits or more") or ""
    if b.source == "none" then return "no sales of it known: none (your number decides)" end
    if b.faster == "half" then
        -- FRV-956: more than x 1.25, less than twice what sold
        return string_format("one listing sells %s (half of the %s buyers of 8h, you sold %s within 8h%s)", Units(b.cap),
            Count(b.b8), Units(b.own.proven), eco)
    elseif b.source == "proven" then
        return string_format("one listing sells %s (%s x the %s you sold within 8h%s)", Units(b.cap),
            Factor(b.faster and FIRST_ITEM.TWICE or b.own.ranOut and GROW or HOLD), Units(b.own.proven), eco)
    elseif b.commodity then
        return string_format("a first batch is %s (6%% of the %s buyers of 8h%s)", Units(b.cap), Count(b.b8), eco)
    elseif b.firstBy == "flip" then
        return string_format("one listing of a flip is %s (half of the %s buyers of 8h%s)", Units(b.cap), Count(b.b8), eco)
    elseif b.firstBy == "buyers" then
        return string_format("a first batch is %s (the buyers of 8h%s)", Units(b.cap), eco)
    elseif b.firstBy == "one" then
        return string_format("a first batch is %s (at least 1: the buyers of 8h are fewer%s)", Units(b.cap), eco)
    end
    return string_format("a first batch is %s (at most %d until you sold some%s)", Units(b.cap), FIRST_ITEM.MOST, eco)
end

-- Why a batch is no pick: under one craft or one unit, by itself or after what you list ("you list 70 already: one
-- listing sells 55 (1.25 x the 44 you sold within 8h)"); need = one craft's units, or 1
local function BatchShort(b, room, need)
    local craft = need > 1 and string_format(", one craft makes %d", need) or ""
    if b.listed > 0 and b.cap >= need then
        return string_format("you list %s already (%s): %s%s", Count(b.listed), ListingSeen(b.key, b.listed),
            CapText(b, room), craft)
    end
    return CapText(b, room) .. craft
end

-- The tooltip's account of the batch and the room on the AH (FRV-103): where the batch comes from (your proven
-- listing or a first batch), the margin against the deposit, then "C/24h 43, cap 11 (25%), you list 0 -> make 11"
-- and how "you list" is known
local function RoomLines(list, row, room, b, verb, n)
    list[#list + 1] = { "h", "Room on the AH", "room" } -- its id in Settings > Tooltips (FRV-546)
    local own = b.own
    if b.source == "none" then
        -- an amount you set on an item without sales known (FRV-188): the formula has no batch, your number is the batch
        list[#list + 1] = { "n", "No sales of it known yet: the formula has no batch, the number you set is the listing.", WHITE }
    elseif b.source == "proven" then
        -- why it grew by more than x 1.25 (FRV-956)
        local by = "x " .. Factor(b.faster and FIRST_ITEM.TWICE or own.ranOut and GROW or HOLD)
        if b.faster == "twice" then
            by = string_format("%s: still under half of the %s buyers of 8h", by, Count(b.b8))
        elseif b.faster == "half" then
            by = string_format("half of the %s buyers of 8h", Count(b.b8))
        end
        list[#list + 1] = { "n", string_format("Proven: %s sold within 8h (%s), %s: one listing %s (%s)", Units(own.proven),
            own.at and (FM.FormatDate(FM.EPOCH + own.at * 60, true) .. date(" %H:%M", FM.EPOCH + own.at * 60)) or "?",
            own.ranOut and "your units ran out" or "units were left", Units(b.base), by), WHITE }
    elseif b.commodity then
        list[#list + 1] = { "n", string_format("No sales of your own yet: a first batch, 6%% of the %s buyers of 8h = %s",
            Count(b.b8), Units(b.base)), WHITE }
    elseif b.firstBy == "flip" then
        list[#list + 1] = { "n", string_format("No sales of your own yet: one listing of a flip, half of the %s buyers of 8h = %s",
            Count(b.b8), Units(b.base)), WHITE }
    elseif b.firstBy == "buyers" then
        list[#list + 1] = { "n", string_format("No sales of your own yet: a first batch, the buyers of 8h = %s; more once it ran out",
            Units(b.base)), WHITE }
    elseif b.firstBy == "one" then
        list[#list + 1] = { "n", "No sales of your own yet: a first batch of 1 (the buyers of 8h are under one)", WHITE }
    else
        list[#list + 1] = { "n", string_format("No sales of your own yet: at most %d for a first batch (%s buyers of 8h); more once it ran out",
            FIRST_ITEM.MOST, Count(b.b8)), WHITE }
    end
    if b.eco == ECO_HALF then
        list[#list + 1] = { "n", string_format("Margin %s under the %sdeposit %s: half, %s", M(b.m),
            b.hours == 2 and b.dep == b.dep8 and "8h " or "", M(b.dep), Units(b.base * b.eco)), WHITE }
    elseif b.eco == ECO_TWICE then
        list[#list + 1] = { "n", string_format("Margin %s is %s %sdeposits (%s): twice, %s", M(b.m),
            Count(b.dep8 > 0 and b.m / b.dep8 or 0), b.hours == 2 and "8h " or "", M(b.dep8), Units(b.base * b.eco)), WHITE }
    end
    local limit = ""
    if b.limit == "first" then
        limit = string_format(", a first batch at most %d%% of C/24h (%s)", room.firstPct, Units(room.firstCap))
    elseif b.limit == "most" then
        limit = string_format(", at most %d per pick", b.most)
    end
    list[#list + 1] = { "n", string_format("C/24h %s%s, cap %s (%d%%)%s, you list %s -> %s %s", Count(room.circ),
        room.own and " (your own sales: the AH's are not known yet)" or row.soldWide and " (3 day rate)" or "",
        Count(room.cap), room.pct, limit, Count(b.listed), verb, Count(n)), WHITE }
    local note, color = ListingNote(row.key, b.listed)
    list[#list + 1] = { "n", note, color, seen = b.listed } -- (seen: it names an age, written anew for a pick that is kept)
end

-- Buyers per day of an item for the stock check: the market's, or your own pace without them (over the time you had
-- it listed, FRV-638: until 1.169 over 3 days, so 65 boots of others were 97 days of stock an hour after you sold two)
local function BuyersPerDay(d, b)
    return d.perDay or b.own.pace or 0
end

-- What you own of an item, once per pass: { all (bags, bank and mail, your other characters' too), sellable (not
-- soulbound), sellable in bags, all in bags, all in your mail, sellable in your mail, all on your other characters,
-- sellable on them, the list of them (FM.OtherCharsStock: { char, all, free, ... }, the most first) }. What waits in
-- your mail is yours (FRV-309, FM.InMail): the mailbox as last seen and your AH purchases since, so a plan made after
-- you bought a pick's materials holds them and does not spend the gold they cost again. What your other characters
-- hold is yours too while "Count my other characters" is on (FRV-11): their materials are used after your own and
-- before anything is bought, their units for sale count with yours (their soulbound units never)
-- Whose stock a pick uses (FRV-622, "Stock of all characters" of Picks' filters): unchecked (P.ownStock) only the stock
-- of the character that crafts it (P.holder, nil: the logged-in one; set for each candidate and pick by
-- FM.PicksHolder); another character's units of an item are then an entry of their own in P.owned, P.stockLeft and
-- P.taken (FM.PicksStockKey). Checked: everyone's are one stock, the crafter's own first
function FM.PicksHolder(char)
    P.holder = P.ownStock and char ~= nil and char ~= P.me and char or nil
end

-- What a candidate's pick has done since the plan before (P.carry, FRV-104): only for the character it was made by (FRV-892)
function FM.PicksCarry(c)
    local carry = P.carry and P.carry[c.row.key]
    return carry and carry.char == FM.CraftOtherChar(c.row.craft) and carry or nil
end

function FM.PicksStockKey(key)
    return P.holder and (key .. "@" .. P.holder) or key
end

local function OwnedOf(key)
    local sk = FM.PicksStockKey(key)
    if P.asked then P.asked[sk] = true end
    local o = P.owned[sk]
    if not o and P.holder then
        -- another character's units alone (no purchase of yours is in them)
        for _, c in ipairs(FM.OtherCharsStock and FM.OtherCharsStock(key) or EMPTY) do
            if c.char == P.holder then o = { c.all or 0, c.free or 0, nil, nil, 0, 0, c.all or 0, c.free or 0, { c } } end
        end
        o = o or { 0, 0, nil, nil, 0, 0, 0, 0, EMPTY }
        P.owned[sk] = o
    end
    if not o then
        local all, sellable, bagSellable, bagAll = FM.Owned(key)
        local mail, mailSellable = 0, 0
        if FM.InMail then mail, mailSellable = FM.InMail(key) end
        mail, mailSellable = mail or 0, mailSellable or 0
        local chars, charsAll, charsFree = EMPTY, 0, 0
        if FM.OtherCharsStock and not P.ownStock then chars, charsAll, charsFree = FM.OtherCharsStock(key) end
        charsAll, charsFree = tonumber(charsAll) or 0, tonumber(charsFree) or 0
        o = { (all or 0) + mail + charsAll, (sellable or 0) + mailSellable + charsFree, bagSellable, bagAll, mail,
            mailSellable, charsAll, charsFree, chars or EMPTY }
        -- a plan made again after an edit (FM.ReplanPicks, P.asOf = its plan's time, FRV-188) reads an item its plan
        -- never asked about: as of the plan too, so without what was bought of it since (those purchases count as the
        -- picks' progress, review round 4 of PR 69); the read stays with the plan (P.owned is the plan's pickOwned then),
        -- the same at every later edit. A new plan the same, as of its pass's start (P.now, its picks' planAt): what the
        -- sniper bought while the pass ran was in this stock and came off the picks' purchases again (FRV-608). The units
        -- bought wait in the mail until taken out, then in your bags
        local asOf = P.asOf or P.now
        if asOf then
            local bought = FM.BoughtSince and FM.BoughtSince(key, asOf) or 0
            if bought > 0 then
                local fromMail, fromMailSellable = math_min(bought, o[5]), math_min(bought, o[6])
                o[1], o[2] = math_max(0, o[1] - bought), math_max(0, o[2] - bought)
                o[5], o[6] = o[5] - fromMail, o[6] - fromMailSellable
                if o[3] then o[3] = math_max(0, o[3] - (bought - fromMailSellable)) end
                if o[4] then o[4] = math_max(0, o[4] - (bought - fromMail)) end
            end
            -- what a vendor sold you since is progress too (FRV-634): it went into your bags at once
            local sold = FM.BoughtSince and FM.BoughtSince(FM.VendorKey(key), asOf) or 0
            if sold > 0 then
                for i = 1, 4 do
                    if o[i] then o[i] = math_max(0, o[i] - sold) end
                end
            end
        end
        P.owned[sk] = o
    end
    return o
end

-- Your materials: bags, bank and mail (FRV-309), used first; "Exclude stock for crafting" (FRV-90, default off) plans
-- as if all three were empty (tools you own still count)
local function StockOf(key)
    if P.noStock then return 0 end
    return OwnedOf(key)[1]
end

-- Units of an item you hold that can go to the AH (soulbound ones never do): they always count (1.29, FRV-89)
local function SellableOf(key)
    return OwnedOf(key)[2]
end

-- Of those, the ones still yours to list: what earlier picks of the plan use of your stock as material is not
local function HeldOf(key)
    local held = SellableOf(key)
    if held <= 0 then return 0 end
    local left = P.stockLeft[FM.PicksStockKey(key)]
    if left and not P.noStock then held = held - math_max(0, StockOf(key) - left) end
    return math_max(0, held)
end

-- Where n of your units of an item are: "your bags", "your bank", "your bags and bank", "your mailbox", "your bags,
-- bank and mailbox", ... (FRV-309: what waits in your mail is named the mailbox, also a purchase still on its way);
-- units on your other characters by their names (FRV-11): "your bags and Bankalt", "Bankalt and Miner".
-- The units outside your mail count first (they need no trip to the mailbox), of those the bags' first, then your
-- mail, then your other characters, the one that holds the most first; sellable: of the units that can go to the AH.
-- Also how many of the n wait in your mail, true when all of them are a pickup (in your mail or on other characters),
-- how many are on other characters, those characters' names ("Bankalt and Miner"), where the pickup is ("the
-- mailbox", "Bankalt", "the mailbox and Bankalt") and the places of those outside your mail ("bags and bank").
-- after: the n units come after those the plan's picks take of your units (P.taken), each pick's own (FRV-337: 50
-- Heavy Leather in your bags and 90 in your mail, pick #1 uses the 50, pick #2 takes its 90 from the mailbox); true:
-- after every pick of the plan so far (a pick judged now), a number: after the picks before that rank.
-- crafter: another character's recipe (FRV-12, its key): that character's own units come first (FRV-354: it holds
-- 50, so a pick that needs 30 takes none of yours, and a later pick of yours uses your own), and the units are named
-- from its side, as its steps are done on it: its own units are "your bags" (its places as last read) and the rest,
-- the logged-in character's by its name too, are the pickup ("your bags and Elfiehu", "take 20 Wool Cloth from
-- Elfiehu"). yours: the crafter's units still first, named from the logged-in character's side (its tooltip)
local function StockWhere(n, key, sellable, after, crafter, yours)
    local o = OwnedOf(key)
    local all = (sellable and o[2] or o[1]) or 0
    local others = (sellable and o[8] or o[7]) or 0
    local own = math_max(0, all - others) -- yours: bags, bank and mail
    local bags = sellable and o[3] or o[4]
    local inMail = math_min(own, (sellable and o[6] or o[5]) or 0)
    local outside = own - inMail -- in your bags and bank
    -- the holders in order: your bags and bank, your mail, then your other characters, the one that holds the most first
    local holders = { { left = outside }, { left = inMail } }
    for _, c in ipairs(o[9] or EMPTY) do holders[#holders + 1] = { left = (sellable and c.free or c.all) or 0, c = c } end
    -- m units taken, those of the character who (a crafter) first, then in that order: { [holder] = units }
    local function Take(m, who)
        local got = {}
        for pass = 1, 2 do
            for i, h in ipairs(holders) do
                if m > 0 and h.left > 0 and (pass == 1) == (who ~= nil and h.c ~= nil and h.c.char == who) then
                    local x = math_min(m, h.left)
                    got[i], h.left, m = x, h.left - x, m - x
                end
            end
        end
        return got
    end
    -- the units the picks before take, each in its own order (a crafter's pick its crafter's first)
    if after then
        for _, t in ipairs(P.taken[FM.PicksStockKey(key)] or EMPTY) do
            if after == true or t.rank < after then Take(t.n, t.char) end
        end
    end
    local outUsed = outside - holders[1].left -- the bags' units are the first of those outside your mail
    local got = Take(n, crafter)
    local mail = got[2] or 0
    local fromOthers = 0
    local names, onCrafter, crafterPlaces = {}, 0, nil
    for i = 3, #holders do
        local x, c = got[i] or 0, holders[i].c
        if x > 0 then
            fromOthers = fromOthers + x
            if crafter and not yours and c.char == crafter then
                onCrafter, crafterPlaces = x, c.places
            else
                names[#names + 1] = c.name or c.char
            end
        end
    end
    local rest = n - mail - fromOthers -- in your bags and bank (also units over what you hold)
    local places = {}
    if type(bags) ~= "number" then
        -- nothing tells the bags from the bank
        if rest > 0 then places[1], places[2] = "bags", "bank" end
    else
        local inBags = math_min(math_max(0, bags), outside)
        local fromBags = math_max(0, math_min(inBags, outUsed + (got[1] or 0)) - outUsed)
        if fromBags > 0 then places[#places + 1] = "bags" end
        if rest - fromBags > 0 then places[#places + 1] = "bank" end
    end
    local outsideText = table_concat(places, " and ")
    if mail > 0 then places[#places + 1] = "mailbox" end
    if not places[1] and fromOthers <= 0 then places[1], places[2] = "bags", "bank" end
    local ownPlaces = #places
    if fromOthers > 0 and not names[1] and onCrafter < fromOthers then names[1] = "your other characters" end
    if crafter and not yours then
        -- from the crafter's side: its places, then the logged-in character (its bags, bank and mail) and the others
        local holding, mine = {}, n - fromOthers
        if mine > 0 then holding[1] = FM.PlayerName() end
        for _, name in ipairs(names) do holding[#holding + 1] = name end
        local its = {}
        if onCrafter > 0 then
            for _, place in ipairs({ "bags", "bank", "mailbox" }) do
                if ((crafterPlaces or EMPTY)[place] or 0) > 0 then its[#its + 1] = place end
            end
            if not its[1] then its[1] = "bags" end
        end
        local list = {}
        for _, place in ipairs(its) do list[#list + 1] = place end
        for _, name in ipairs(holding) do list[#list + 1] = name end
        local text = list[#list] or "your bags"
        if #list > 1 then text = table_concat(list, ", ", 1, #list - 1) .. " and " .. text end
        if its[1] then text = "your " .. text end
        local away = n - onCrafter
        local who = #holding > 1 and (table_concat(holding, ", ", 1, #holding - 1) .. " and " .. holding[#holding]) or holding[1]
        return text, 0, away > 0 and onCrafter <= 0, away, who, who, outsideText
    end
    for _, name in ipairs(names) do places[#places + 1] = name end
    local text = places[#places]
    if #places > 1 then text = table_concat(places, ", ", 1, #places - 1) .. " and " .. text end
    if ownPlaces > 0 then text = "your " .. text end
    local function Join(list)
        if #list <= 1 then return list[1] end
        return table_concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
    end
    local pickup = {}
    if mail > 0 then pickup[1] = "the mailbox" end
    for _, name in ipairs(names) do pickup[#pickup + 1] = name end
    local pickupOnly = mail + fromOthers > 0 and mail + fromOthers >= n
    return text, mail, pickupOnly, fromOthers, Join(names), Join(pickup), outsideText
end

-- Your materials the plan uses, the most first: { key, n } (not the spare units of its own crafts)
local function FromStock(trial)
    local list = {}
    for key, n in pairs(trial.stock) do
        local own = n - (trial.fromMade[key] or 0)
        if own > 0 then list[#list + 1] = { key = key, n = own } end
    end
    table_sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    return list
end

-- The plan picks that take your units of an item (P.taken, FRV-98): "pick #2", "picks #1, #2"
local function TakenBy(key)
    local taken = P.taken[FM.PicksStockKey(key)]
    if not taken or not taken[1] then return nil end
    local ranks = {}
    for i, t in ipairs(taken) do ranks[i] = "#" .. t.rank end
    return (#ranks > 1 and "picks " or "pick ") .. table_concat(ranks, ", ")
end

-- The use step: "use 9 Heavy Leather from your bags (+1 more)", "use 216 Rugged Leather from your bags, bank and
-- mailbox" (the tooltip's material lines name each). mode true: the pickup step instead (FRV-309), of the materials whose
-- units wait only in your mail (in the mailbox, or bought on the AH and on their way): "take 90 Warbear Leather from the
-- mailbox (+1 more)", where the plan would otherwise buy them again. mode "mail": the units your other characters hold
-- (FRV-11, with "Stock of all characters"), who mails them to whom (FRV-622): "mail 30 Thick Leather from Retribae to
-- Shapri". A plan pick's units come after those the picks before it use (FRV-337).
-- crafter: another character's recipe, named from its side (FRV-12, StockWhere).
-- marked: a pick out of scope, judged before the plan took your units (FRV-133): " (used by pick #2)" when the plan's
-- picks leave fewer of them than it uses
local function UseStep(trial, marked, mode, crafter)
    local list = {}
    for _, e in ipairs(FromStock(trial)) do
        local _, _, _, away, names = StockWhere(e.n, e.key, nil, not marked, crafter)
        if mode == "mail" then
            if away > 0 then list[#list + 1] = { key = e.key, n = away, where = names } end
        elseif e.n > away then
            -- the crafter's own units, which StockWhere takes first
            local where, _, pickupOnly, _, _, pickup = StockWhere(e.n - away, e.key, nil, not marked, crafter)
            if (not pickupOnly) == (not mode) then
                list[#list + 1] = { key = e.key, n = e.n - away, where = mode and pickup or where }
            end
        end
    end
    table_sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    local first = list[1]
    if not first then return nil end
    local by = marked and (P.stockLeft[FM.PicksStockKey(first.key)] or StockOf(first.key)) < first.n and TakenBy(first.key)
    local text = string_format(mode == "mail" and "mail %s %s from %s" or mode and "take %s %s from %s" or "use %s %s from %s",
        Count(first.n), Name(first.key), first.where)
    if mode == "mail" then text = text .. " to " .. tostring(crafter or FM.PlayerName()) end
    return text
        .. (by and (" (used by " .. by .. ")") or "")
        .. (#list > 1 and string_format(" (+%d more)", #list - 1) or "")
end

-- The steps that name your units, written again for a pick out of scope (marked, UseStep); a function of FM, as the main
-- chunk is at Lua 5.1's 200 locals
function FM.PickRemark(p)
    if not (p.trial and p.steps) then return end
    FM.PicksHolder(p.char)
    if p.useStep then p.steps[p.useStep] = UseStep(p.trial, true, nil, p.char) or p.steps[p.useStep] end
    if p.takeStep then p.steps[p.takeStep] = UseStep(p.trial, true, true, p.char) or p.steps[p.takeStep] end
    if p.mailStep then p.steps[p.mailStep] = UseStep(p.trial, true, "mail", p.char) or p.steps[p.mailStep] end
end

---------------------------------------------------------------- material supply (shared by all picks)
-- A trial records what a plan would take: used[key] = units of others' auctions, stock[key] = your units,
-- made[key] = spare intermediates, madeAt[key] = their unit cost, fromMade[key] = of stock[key] the spare ones,
-- vendor[key], top[key] = highest AH price paid, crafted[key] = units of an intermediate the plan makes; for one it
-- buys, why (buyWhy[key], the newest bought run, the dearest: both ladders only climb): { at = what crafting its
-- units would have cost each, vs = what buying them cost each, secs = the seconds of crafting one unit it saves }
-- or { missing = the material that ran out for crafting them } or { cooldown = why its recipe's cooldown gives no
-- cast, FRV-520 } or { station = why it is crafted at no camp station now, gone, FRV-1003, FM.CampMats }; for one it
-- crafts, craftWhy[key] of the newest crafted run: { at, vs } (FRV-69, the line says how much dearer buying was). Trials
-- chain to a parent.

local function NewTrial(parent)
    -- short: the units of used that no listing at or under your max price holds now (FRV-381, Buy)
    -- cd: the recipe cooldowns it casts (FRV-520, FM.PicksCooldownWhy)
    -- ahCost: what its units of used were counted at, in sum by key (Buy: a unit at least at the material's reference
    -- price, FRV-196), for the sniper's dynamic price (FRV-558, FM.PickAHCounted)
    -- secs: the seconds of crafting at each camp station, by its name (FRV-1004)
    return { parent = parent, used = {}, stock = {}, made = {}, madeAt = {}, fromMade = {}, vendor = {}, top = {},
        crafted = {}, buyWhy = {}, craftWhy = {}, short = {}, cd = {}, ahCost = {}, secs = {} }
end

local function Sum(trial, field, key)
    local n = 0
    while trial do
        n = n + (trial[field][key] or 0)
        trial = trial.parent
    end
    return n
end

local function Merge(dst, src)
    for _, field in ipairs({ "used", "stock", "made", "fromMade", "vendor", "crafted", "short", "ahCost", "secs" }) do
        for key, n in pairs(src[field]) do dst[field][key] = (dst[field][key] or 0) + n end
    end
    for key, u in pairs(src.top) do
        if not dst.top[key] or u > dst.top[key] then dst.top[key] = u end
    end
    -- src is always the newer trial: its reasons and its runs' unit cost replace the older ones
    for key, why in pairs(src.buyWhy) do dst.buyWhy[key] = why end
    for key, why in pairs(src.craftWhy) do dst.craftWhy[key] = why end
    for key, u in pairs(src.madeAt) do dst.madeAt[key] = u end
    for owner, recipe in pairs(src.cd or EMPTY) do
        if dst.cd and not dst.cd[owner] then dst.cd[owner] = recipe end
    end
end

-- Recipe cooldowns in a plan (FRV-520, trade/Cooldowns.lua): a recipe with a cooldown is crafted once while it is
-- ready, and one cast of a cooldown (a group's, shared by its recipes: the transmutes) serves one pick of the plan.
-- trial.cd[owner] = the recipe a trial casts it for (owner: FM.CooldownOwner, the character and the cooldown);
-- P.cooldownUsed[owner] = { key = the pick's item, recipe, set = your set or frozen pick's } once a pick has it

-- Why a craft of a recipe gets no cast in this plan, nil when one is free (or the recipe has no cooldown). trial: the
-- trial being planned (its chain counts), key: the pick's own item (its cast is no other pick's)
function FM.PicksCooldownWhy(craft, trial, key)
    if not FM.CraftCooldown then return nil end
    local secs, _, left = FM.CraftCooldown(craft, P.now)
    if not secs then return nil end
    if P.asked then P.asked.clock = true end
    if left > 0 then return FM.CooldownReadyText(left) end
    local owner = FM.CooldownOwner(craft)
    local used = P.cooldownUsed and P.cooldownUsed[owner]
    if used and used.key ~= key then
        return string_format(used.set and "its cooldown is kept for your pick of %s (%s)"
            or "its cooldown is used by the plan's pick of %s (%s)", Name(used.key), tostring(used.recipe))
    end
    while trial do
        local by = trial.cd and trial.cd[owner]
        if by then return string_format("its cooldown is used by %s in this pick", tostring(by)) end
        trial = trial.parent
    end
    return nil
end

-- FRV-521: of the ready recipes of one cooldown group whose candidates gave a pick (a craft or wait of the plan's own,
-- not your set pick), only the one with the most profit per hour of its effective cooldown stays (FM.CooldownChoice:
-- profit = its Craft row's profit per craft); the others give none (picks[i] = nil) and reasons[i] names the winner.
-- out[i]: a pick Crafting diversity keeps out (FRV-364), no pick of the plan: it takes no part, so it leaves the cooldown
-- to the best of the others
function FM.PicksCooldownChoice(candidates, picks, reasons, out)
    if not FM.CooldownChoice then return end
    local entries, index = {}, {}
    for i, c in ipairs(candidates) do
        local pick = picks[i]
        if pick and not (out and out[i]) and c.kind == "craft" and not c.set and not c.stockOnly and (pick.kind == "craft" or pick.kind == "wait")
            and type(c.row.profit) == "number" and FM.CooldownOwner(c.row.craft) then
            entries[#entries + 1] = { craft = c.row.craft, profit = c.row.profit }
            index[#entries] = i
        end
    end
    if #entries < 2 then return end
    for j, lost in pairs(FM.CooldownChoice(entries, P.now)) do
        local i = index[j]
        picks[i] = nil
        reasons[i] = FM.CooldownLostText(entries[lost.by].craft, lost.rate, lost.best)
    end
end

-- The unit cost of the plan's own spare units of a material: the newest run that made some
local function MadeAt(trial, key)
    while trial do
        if trial.madeAt[key] then return trial.madeAt[key] end
        trial = trial.parent
    end
    return nil
end

-- What one of your own units is worth: what it would sell for, never more than buying it
local function StockValue(key, buyUnit)
    local ladder = Ladder(key)
    local sellNet = ladder[1] and (ladder[1][1] - 1) * (1 - AH_CUT)
    if sellNet then return math_min(sellNet, buyUnit) end
    return buyUnit
end

-- Buy n units of a material: the AH ladder unit by unit while it is cheaper than the vendor, the rest at the
-- vendor. A unit under the material's reference price counts at the reference (FRV-196, FM.MaterialRef), at most at
-- the vendor's price (the vendor is there when the cheap units are gone): the plan buys one scan's cheap units but
-- does not count on them; top keeps what the ladder asks (the buy step's "up to").
-- A pick you added with your max prices (FRV-381, P.caps by material): no unit over its max price; what the AH does not
-- hold at or under it now counts at it (short: bought as it comes, the sniper's target) unless a vendor sells the
-- material, and the buy step's "up to" is your max price.
-- Returns what it costs, or nil when the AH runs out and no vendor sells it; nil too while a craft is judged on what you
-- hold alone (P.heldOnly, FRV-453: HeldCraft in FM.ComputePicks)
local function Buy(key, n, trial)
    if P.heldOnly then return nil end
    local cost = 0
    local vendorUnit = FM.VendorUnit(key, false)
    local ref = FM.MaterialRef and FM.MaterialRef(key, P.view.t)
    local cap = P.caps and P.caps[key]
    -- never buy what you are selling yourself
    local ladder = Yours(key) > 0 and EMPTY or Ladder(key)
    local skip = (P.used[key] or 0) + Sum(trial, "used", key)
    local bought = 0
    for _, level in ipairs(ladder) do
        if n <= 0 or (cap and level[1] > cap) then break end
        local q = level[2]
        if skip >= q then
            skip = skip - q
        else
            q = q - skip
            skip = 0
            if vendorUnit and vendorUnit <= level[1] then break end
            local counted = (ref and ref > level[1]) and ref or level[1]
            if vendorUnit and counted > vendorUnit then counted = vendorUnit end
            local take = math_min(q, n)
            cost = cost + take * counted
            trial.used[key] = (trial.used[key] or 0) + take
            trial.ahCost[key] = (trial.ahCost[key] or 0) + take * counted
            if not trial.top[key] or level[1] > trial.top[key] then trial.top[key] = level[1] end
            n = n - take
            bought = bought + take
        end
    end
    if n > 0 and cap and not vendorUnit then
        cost = cost + n * cap
        trial.used[key] = (trial.used[key] or 0) + n
        trial.ahCost[key] = (trial.ahCost[key] or 0) + n * cap
        trial.short[key] = (trial.short[key] or 0) + n
        bought, n = bought + n, 0
    end
    if cap and bought > 0 and (not trial.top[key] or cap > trial.top[key]) then trial.top[key] = cap end
    if n > 0 then
        if not vendorUnit then return nil end
        cost = cost + n * vendorUnit
        trial.vendor[key] = (trial.vendor[key] or 0) + n
    end
    return cost
end

-- Take n units of a material for a plan: your stock, then for a material you can craft, run by run crafting one run
-- (its materials from what is left of their ladders) or buying the same units next, by FM.CraftBeatsBuying (FRV-78:
-- the table chose one route for a batch of 5 crafts; a bigger plan reaches dearer units of either; FRV-69: buying
-- may cost more by the allowance of the crafting time it saves), else the cheaper of vendor and the AH ladder unit
-- by unit. Returns value, capital or nil.
local function Take(key, n, part, trial, depth)
    local value, capital = 0, 0
    local spare = Sum(trial, "made", key) - Sum(trial, "fromMade", key)
    local sk = FM.PicksStockKey(key)
    if P.asked then P.asked[sk] = true end -- (what the plan's picks left of it too, which StockOf is not asked for)
    if P.edited then FM.EditedStock(key, sk) end
    local have = (P.stockLeft[sk] or StockOf(key)) - Sum(trial, "stock", key) + Sum(trial, "made", key)
    if have > 0 then
        local take = math_min(have, n)
        trial.stock[key] = (trial.stock[key] or 0) + take
        -- the spare units of the plan's own crafts first, at what crafting them cost (the run that made them counted
        -- only its own units); the material line counts only the rest as yours
        local fromMade = math_min(take, math_max(0, spare))
        if fromMade > 0 then trial.fromMade[key] = (trial.fromMade[key] or 0) + fromMade end
        local own = StockValue(key, part.unit)
        value = value + (take - fromMade) * own + fromMade * (fromMade > 0 and MadeAt(trial, key) or own)
        n = n - take
    end
    if n <= 0 then return value, capital end
    local craft = depth < 1 and (part.src == "craft" and part or part.craftAlt)
    if craft and craft.parts then
        -- the units a run makes for sure (FRV-477: a Cooking intermediate with Master Chef buys for its sure yield)
        local makes = craft.sure or craft.makes or 1
        -- a recipe with a cooldown (FRV-520: a transmute's bar): one run while its cooldown is ready and no other pick
        -- or run of this one casts it, the rest bought
        local owner = FM.CooldownOwner and FM.CooldownOwner(craft)
        -- a recipe crafted at a camp station (FRV-1003, FM.CampMats): where the plan may craft it, or why it buys it
        local camp = P.campMats or EMPTY
        local station, noStation = camp.of and camp.of[key], camp.no and camp.no[key]
        while n > 0 do
            local units = math_min(n, makes)
            -- one run crafted, against buying the units still needed, per unit: a run's spare units stay as made for
            -- the next crafts (a recipe that makes 3, a product that needs 1)
            local run = NewTrial(trial)
            local runValue, runCapital = 0, 0
            local missing
            local cooldown = owner and FM.PicksCooldownWhy(craft, trial)
            -- no station for it, or no time left there (FRV-1004); your own pick still crafts what nobody sells
            local refused = noStation
            if station and camp.room and Sum(trial, "secs", station.name) + station.cast > camp.room[station.name] then
                refused = { station = camp.full[station.name] .. ": no more crafts fit", full = camp.full[station.name] }
            end
            local none = cooldown or refused and not camp.soft
            if none then runValue = nil end
            for _, sub in ipairs(not none and craft.parts or EMPTY) do
                local v, c = Take(sub.key, sub.n, sub, run, depth + 1)
                if not v then
                    runValue, missing = nil, sub.key
                    break
                end
                runValue, runCapital = runValue + v, runCapital + c
            end
            local bought = NewTrial(trial)
            local cost = Buy(key, units, bought)
            local secs = craft.secs and craft.secs / makes -- seconds of crafting per unit (nil: not known)
            if runValue and (not cost or not refused and FM.CraftBeatsBuying(runValue / makes, cost / units, secs)) then
                run.parent = nil
                Merge(trial, run)
                -- false: nothing left to buy them (no reason in the line, the older run's no longer holds)
                trial.craftWhy[key] = cost and { at = runValue / makes, vs = cost / units } or false
                trial.crafted[key] = (trial.crafted[key] or 0) + makes
                if owner then trial.cd[owner] = craft.recipe or Name(key) end
                if station then trial.secs[station.name] = (trial.secs[station.name] or 0) + station.cast end
                if makes > units then
                    trial.made[key] = (trial.made[key] or 0) + makes - units
                    trial.madeAt[key] = runValue / makes
                end
                -- the units used now at their share of the run; the gold for the whole run goes out now
                value, capital = value + runValue * units / makes, capital + runCapital
            elseif cost then
                bought.parent = nil
                Merge(trial, bought)
                -- why the plan buys: what crafting these units would have cost against buying them, or what ran out
                -- (or its recipe's cooldown, FRV-520)
                trial.buyWhy[key] = cooldown and { cooldown = cooldown } or refused
                    or runValue and { at = runValue / makes, vs = cost / units, secs = secs } or { missing = missing }
                value, capital = value + cost, capital + cost
            else
                if refused and not cooldown then P.campShort = { key = key, why = refused.station, full = refused.full } end
                return nil
            end
            n = n - units
        end
        return value, capital
    end
    local cost = Buy(key, n, trial)
    if not cost then return nil end
    return value + cost, capital + cost
end

-- Craft one by one until the margin, the gold or the batch run out; sellAt = the price the units list at (row.sell,
-- or a wait's target price); anyMargin: an amount you set (FRV-188), which your minimum profit no longer cuts.
-- A craft that makes more on average than for sure (a Legacy perk's extra results, FRV-412, FM.CraftYieldAverage):
-- unitsCap counts the units its crafts make for sure, so the crafts and their materials are the ones of a sure yield
-- (FRV-477: an amount of 200 at 1 a craft buys the materials of 200 crafts); each run's profit is at the average, and
-- plan.bonus is the whole units the extra results add on average (0 for a sure yield)
-- The Profit of the Picks row: the % holds for each craft. Its amount is of the whole pick (FRV-635), which no craft alone
-- has to earn: one goes on while a craft earns more than its deposit (dep per unit), and EvaluateCraft checks the total.
-- With both checked and one enough, a plan whose next craft is under the % goes on for the amount only while the crafts
-- left can still reach it (extra: the units the pick has besides), P.pastPct then says so; P.byPct: planned by the %
-- alone, once the amount was not reached (EvaluateKind)
-- camp: the camp stations it crafts at (FM.CampMats, nil: not looked at). Its crafts there, its materials' too, fit into the
-- time the station has left (FRV-1004): the next one that does not ends the plan (stop "station", stopText); of your own
-- pick (soft) all are made, and its materials get what they leave
local function PlanCraft(row, cap, unitsCap, sellAt, anyMargin, dep, extra, camp)
    local makes = FM.CraftYield(row.craft) -- on average
    local sure = row.craft.makes or 1
    local sellNet = (sellAt or row.sell) * (1 - AH_CUT)
    local trial = NewTrial()
    -- its recipe's cooldown (FRV-520): this pick casts it, no material run of it again
    local owner = FM.CooldownOwner and FM.CooldownOwner(row.craft)
    if owner then trial.cd[owner] = row.craft.recipe or Name(row.key) end
    local plan = { runs = 0, value = 0, capital = 0, profit = 0, trial = trial }
    local maxRuns = math_floor(unitsCap / sure + 1e-9)
    P.campMats = camp
    local at = camp and camp.room and camp.own
    local cast = at and FM.CampCast(row.craft) or 0
    if at and camp.soft then trial.secs[at] = maxRuns * cast end
    while plan.runs < maxRuns do
        local run = NewTrial(trial)
        if at and not camp.soft then
            if (trial.secs[at] or 0) + cast > camp.room[at] then
                plan.stop = "station"
                plan.stopText = camp.full[at] .. (plan.runs > 0 and ": no more crafts fit" or camp.others[at]
                    and ": the plan's other crafts there leave no time for it" or ": not one craft fits")
                break
            end
            run.secs[at] = cast
        end
        P.campShort = nil
        local value, capital, ok = 0, 0, true
        for _, part in ipairs(row.parts) do
            local v, c = Take(part.key, part.n, part, run, 0)
            if not v then
                ok = false
                break
            end
            value, capital = value + v, capital + c
        end
        if not ok then
            local short = P.campShort -- what its material's station says when nobody sells it either
            plan.stop = short and short.full and "station" or "materials"
            plan.stopText = short and (short.full and string_format("%s: no more %s can be crafted there, and none is for sale",
                short.full, Name(short.key)) or Name(short.key) .. " " .. short.why)
            break
        end
        local runProfit = sellNet * makes - value
        local stop = false
        if not anyMargin then
            local rule, unit = P.profit, runProfit / makes
            local _, byPct = FM.PickEarns(rule, unit, value / makes)
            if not rule.amount or (P.byPct and rule.pct) then
                stop = not byPct
            elseif rule.logic == "both" then
                stop = not byPct or unit <= dep
            elseif not (rule.pct and byPct) then
                stop = unit <= dep
                if rule.pct and not stop then
                    stop = plan.profit + (maxRuns - plan.runs) * runProfit + extra * unit < rule.amount
                    if not stop then P.pastPct = true end
                end
            end
        end
        if stop then
            plan.stop = "margin"
            plan.tried = run -- the run that no longer earns it: what its materials would cost (FRV-133)
            break
        end
        if plan.capital + capital > cap then
            plan.stop = "gold"
            break
        end
        run.parent = nil
        Merge(trial, run)
        plan.runs = plan.runs + 1
        plan.value = plan.value + value
        plan.capital = plan.capital + capital
        plan.profit = plan.profit + runProfit
    end
    plan.items = plan.runs * sure
    plan.bonus = math_max(0, math_floor(plan.runs * (makes - sure) + 1e-9))
    return plan
end

---------------------------------------------------------------- tools

local nameToKey
local function KeyOfName(name)
    if not nameToKey then
        nameToKey = {}
        for key, n in pairs(FM.R().names) do nameToKey[n] = key end
    end
    return nameToKey[name]
end

-- Tools a recipe needs (Tanning Rack, Sewing Machine): bought into the plan when you have none. A crafting station
-- (FRV-362, FM.CraftStations in trade/Sources.lua) is yours when you learned its Blueprint or hold one at the skill it
-- asks for to be placed; one you hold without that skill is not bought again, its line is red (the color of FRV-246's
-- reputation line) and names the skill it misses. One the plan buys is an extra purchase (FRV-407): its line is orange,
-- like a tool that could not be checked. Candidates has already left out a recipe whose stations the Picks filters do
-- not let count. FRV-407: a station's price comes out of the pick's profit (st.cost); picks that need the same one
-- share it (P.stationGroup = { name, price, n, share }: the plan buys it once, each of the n picks pays share[craft],
-- the part of the price its score is of the group's, so none pays more than it brings; the first buys it), and a pick
-- whose station an earlier pick of the plan buys (P.stationBuyer) rides on it (st.ride: that pick's item and the
-- station's price). FRV-454: with "Include not learned crafting stations" checked a station
-- you lack can come from its Blueprint (FM.PicksBlueprintOf): when none is on the AH, or when the Blueprint over
-- LEARN_DAYS and one station's materials cost the pick less than one on the AH (never for a group's shared one, nor for
-- c, a recipe to level for); st.blueprint then, its cost (that charge) out of the profit, the Blueprint and the
-- materials in the gold it needs. FRV-522, FRV-532: a tool the client's data names by its items (trade/RequirementData.lua
-- FM.CRAFT_TOOL; the tool they belong to is the one trade/Sources.lua FM.CraftRequirements named, craft.toolItems) is
-- checked by those items, not by its name among the items on the AH: any of them you hold (a Mithril Blacksmith Hammer
-- is a Blacksmith Hammer), no line. None: one that can never be bought (crafted: a Philosopher's Stone, bound on
-- pickup, made by a recipe) gets a red line "Needs a Philosopher's Stone: craft it once." and the confidence of a
-- station you lack with none on the AH; another is bought into the plan at the cheapest vendor price of its items
-- (FM.VendorUnit: ForeverArtisan's contacts, a merchant seen; else a vendor QuestieDB names at the client's buy price,
-- FM.CRAFT_TOOL_PRICE), else at the AH's lowest. A spell focus that stands in one place (craft.focusPlaces: the Black
-- Anvil) gets the orange line "Only at the Black Anvil (Blackrock Depths)." and that confidence; nothing is bought.
-- FRV-740: a station is used up when it is placed, so a learned Blueprint alone gives none: without one of yours (held, or
-- placed and still standing) the plan gets one, from the AH or crafted by its learned recipe, whichever is cheaper
-- (FM.PicksStationPrice), paid as above. Each station is an entry of st.list (trade/Stations.lua: pick.stations), and its
-- line among the reasons, { "t", its number }, is written when the tooltip shows it.
-- FRV-1003: the camp stations the materials it crafts itself need (camp.list, FM.CampMats) come after its own, each entry
-- with mat; one it gets costs the pick as its own does, and st.try = { [name] = why not } has it judged without it too
-- (EvaluateKind). A station another pick gets serves the material as well, without tying the picks together (st.matRide).
-- Returns their cost, a confidence factor, the names of the tools the plan buys and st = { cost, ride, price, name,
-- blueprint, list, tools = the bought ones that are no station, made = the stations it crafts, mats = the names of those
-- for its materials that it buys or crafts }
local function Tools(craft, reasons, c, camp)
    local cost, conf, bought, st = 0, 1, {}, { cost = 0, list = {}, tools = {}, made = {} }
    local stations = {}
    for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft, P.toolsBought, not P.ownStock) or EMPTY) do stations[s.name] = s end
    -- another character's recipe (FRV-892) uses the tools that character holds, yours only while everyone's stock counts;
    -- a tool an earlier pick buys the same (a station, once placed, serves whoever is near)
    local char = craft.other and craft.char or nil
    local function Has(key)
        if not char then return ItemCount(key) > 0 end
        local was = P.holder
        P.holder = char
        local n = OwnedOf(key)[1]
        P.holder = was
        return n > 0 or not P.ownStock and ItemCount(key) > 0
    end
    local function ToolBought(name) return P.toolsBought[name .. "@" .. (P.ownStock and char or "")] end
    local group = P.stationGroup
    -- the station from its Blueprint (FRV-454): one your skill can place, for a pick that plans gold; none while the
    -- pick is judged again buying the one on the AH (P.noBlueprint, EvaluateKind)
    local function Blueprint(s)
        if P.noBlueprint or not (c and c.kind ~= "level" and FM.PicksBlueprintOf) or (s.gap or 0) > 0 then return nil end
        return FM.PicksBlueprintOf(s, craft)
    end
    -- a station's entry and its line (FRV-740, trade/Stations.lua)
    local function Station(s, how, e)
        e = e or {}
        e.key, e.name, e.how = s.key, s.name, how
        local short = FM.StationShortText(s)
        if short ~= "" and not s.learned then e.short, e.gap = short, s.gap end
        st.list[#st.list + 1] = e
        reasons[#reasons + 1] = { "t", #st.list }
    end
    local function UseBlueprint(s, bp, ahPrice)
        -- it beat one on the AH: when the pick fails with it, EvaluateKind judges it again buying that one
        if ahPrice then P.blueprintOverAH = true end
        cost = cost + bp.price + bp.mats
        st.cost = st.cost + bp.cost
        st.price, st.name, st.blueprint = bp.cost, bp.name, bp
        st.made[#st.made + 1] = bp.name
        Station(s, "blueprint", { price = bp.mats, learn = bp.price, ah = ahPrice })
    end
    for _, name in ipairs(craft.tools or EMPTY) do
        local s = stations[name]
        local key = not s and KeyOfName(name) or nil
        local text = FM.StationName and FM.StationName(name) or ("a " .. name)
        local top = key and Ladder(key)[1]
        -- the share of a station its group pays (FRV-407)
        local shared = s and group and group.name == name
        -- its part: as much of the price as of the group's profit it brings (review round 1: never a pick at a loss)
        local part = shared and (group.share and group.share[craft] or group.price / group.n)
        -- a tool by its items (FRV-522, FRV-532), as FM.BuildSources named them for this tool; a focus in one place
        local items = not s and type(craft.toolItems) == "table" and craft.toolItems[name] or nil
        local place = not s and type(craft.focusPlaces) == "table" and craft.focusPlaces[name] or nil
        local held = false
        for _, id in ipairs(items or EMPTY) do held = held or Has(tostring(id)) end
        -- the cheapest of its items at a vendor (the contacts' price, else the client's buy price of one a vendor
        -- QuestieDB names sells), else on the AH: price, at a vendor
        local buyAt, atVendor
        if items and not items.crafted and not held then
            for _, id in ipairs(items) do
                local k = tostring(id)
                local unit = FM.VendorUnit and FM.VendorUnit(k)
                if not unit and FM.CRAFT_TOOL_PRICE and FM.CRAFT_TOOL_PRICE[id] and FM.QuestieSells and FM.QuestieSells(k) then
                    unit = FM.CRAFT_TOOL_PRICE[id]
                end
                if unit and (not atVendor or unit < buyAt) then buyAt, atVendor = unit, true end
            end
            for _, id in ipairs(atVendor and EMPTY or items) do
                local level = Ladder(tostring(id))[1]
                if level and (not buyAt or level[1] < buyAt) then buyAt = level[1] end
            end
        end
        if place then
            conf = conf * 0.8
            reasons[#reasons + 1] = { "n", place ~= "" and string_format("Only at the %s (%s).", name, place)
                or string_format("Only at %s.", text), ORANGE }
        elseif items and items.crafted then
            if not held then
                conf = conf * 0.8
                reasons[#reasons + 1] = { "n", string_format("Needs %s: craft it once.", text), "|cFFFF5555" }
            end
        elseif items and (held or ToolBought(name)) then
            -- you have one, or an earlier pick of the plan buys one
        elseif items and buyAt then
            cost = cost + buyAt
            bought[#bought + 1], st.tools[#st.tools + 1] = name, name
            reasons[#reasons + 1] = { "n", string_format("Needs %s: you have none, one is in the plan (%s%s).", text,
                M(buyAt), atVendor and " at a vendor" or ""), ORANGE }
        elseif items then
            conf = conf * 0.8
            reasons[#reasons + 1] = { "n", string_format("Needs %s: you have none, and none is on the AH or at a vendor now.",
                text), "|cFFFF5555" }
        elseif s and s.have and (s.own > 0 or s.placed) then
            Station(s, s.own > 0 and "held" or "placed") -- yours
        elseif s and s.own > 0 then
            Station(s, "short") -- you miss the skill to place it: another one would not help
        elseif s and P.toolsBought[name] then
            -- one an earlier pick of the plan gets (FRV-407): this one rides on it (its group's: a share of its price)
            local buyer = P.stationBuyer[name]
            -- (what it would pay itself: the cheapest of the AH's, its learned recipe's and its Blueprint's charge, FRV-454)
            local own, price = (Blueprint(s) or EMPTY).cost, FM.PicksStationPrice(s, craft)
            price = shared and group.price or (price and own and math_min(price, own)) or price or own
            if shared then
                st.cost = st.cost + part
            elseif buyer then
                st.ride, st.price, st.name = buyer, price or 0, name
            end
            Station(s, "ride", { price = price, from = buyer or nil, shared = shared and group.n or nil, part = part or nil })
        elseif s then
            local price, how, ahPrice = FM.PicksStationPrice(s, craft)
            local bp = not shared and Blueprint(s)
            if bp and not (price and price <= bp.cost) then
                UseBlueprint(s, bp, price)
            elseif price then
                cost = cost + price
                local names = how == "buy" and bought or st.made
                names[#names + 1] = name
                -- a station's price comes out of the profit (FRV-407): all of it, or its group's share
                st.cost = st.cost + (shared and part or price)
                st.price, st.name = price, name
                Station(s, how, { price = price, ah = how == "craft" and ahPrice or nil, shared = shared and group.n or nil,
                    part = part or nil })
            elseif s.learned then
                Station(s, "make")
            else
                conf = conf * 0.8
                Station(s, "none")
            end
        elseif ToolBought(name) or (key and Has(key)) then
            -- you have one
        elseif top then
            cost = cost + top[1]
            bought[#bought + 1], st.tools[#st.tools + 1] = name, name
            reasons[#reasons + 1] = { "n", string_format("Needs %s: you have none, one is in the plan (%s).", text, M(top[1])), ORANGE }
        else
            conf = conf * 0.8
            reasons[#reasons + 1] = { "n", "Needs " .. name .. " (could not check if you have one).", ORANGE }
        end
    end
    for _, m in ipairs(camp and camp.list or EMPTY) do
        local s, e = m.s, { mat = m.key, mats = m.more }
        if s.own > 0 and s.gap > 0 and not s.learned then
            Station(s, "short", e) -- (your own pick, P.campYes)
        elseif s.own > 0 or s.placed then
            Station(s, s.own > 0 and "held" or "placed", e)
        elseif P.toolsBought[s.name] then
            e.price, e.from, st.matRide = FM.PicksStationPrice(s, m.craft), P.stationBuyer[s.name] or nil, true
            Station(s, "ride", e)
        else
            local price, how, ahPrice = FM.PicksStationPrice(s, m.craft)
            if price then
                cost, st.cost = cost + price, st.cost + price
                st.price, st.name = st.price or price, st.name or s.name
                local names = how == "buy" and bought or st.made
                names[#names + 1] = s.name
                st.mats = st.mats or {}
                st.mats[#st.mats + 1] = s.name
                st.try = st.try or {}
                st.try[s.name] = FM.CampCostText(s.name, price)
                e.price, e.ah, e.paid = price, how == "craft" and ahPrice or nil, true
            end
            if not price and not s.learned then conf = conf * 0.8 end
            Station(s, price and how or s.learned and "make" or "none", e)
        end
    end
    return cost, conf, bought, st
end

---------------------------------------------------------------- confidence

-- How far a pick's numbers can be trusted (FRV-103): an item's first batch x 0.9 (FRV-956), buyers estimated from older
-- records behind a first batch x 0.6, little price history x 0.7, listings over 125% of usual ("maybe cornered") x 0.6, estimated prices x 0.8, stock
-- listed by others over 4 days of buyers x 0.85, a material of the plan with under 10 units within 5% of its
-- cheapest price x 0.9 (trial: the plan's purchases), a learned craft it makes (trial) in profit on under 80% of its
-- weighted week x 0.85 (FRV-750; without a week nothing). A price swing over 30% is a note, no factor: the share that
-- sells in Expected and the batch carry what your own record says. sell: what its units count at
local function Confidence(row, d, b, saturation, notes, trial, sell)
    local c = 1
    if b.source == "first" and not d.commodity then
        c = c * FIRST_ITEM.CONF
        notes[#notes + 1] = "not sold by you yet"
    end
    if b.source == "first" and d.source == "estimated" then
        c = c * 0.6
        notes[#notes + 1] = "buyers estimated from older records"
    end
    local base = row.usual or row.sell
    if (row.avgN or 0) >= 3 and row.rawMin and row.rawMax and base and base > 0 then
        local vol = (row.rawMax - row.rawMin) / base
        if vol > 0.3 then notes[#notes + 1] = string_format("price swung %d%% in 3 days", math_floor(vol * 100 + 0.5)) end
    else
        c = c * 0.7
        notes[#notes + 1] = "little price history"
    end
    if row.capped and row.usual and row.capped > FM.WEEK.CORNERED * row.usual then
        c = c * 0.6
        notes[#notes + 1] = string_format("listings now at %s+, usual %s: maybe cornered, counted at %s", M(row.capped),
            M(row.usual), M(sell or row.sell))
    end
    if saturation > STOCK_DAYS then
        c = c * 0.85
        notes[#notes + 1] = string_format("%.0f days of stock listed", saturation)
    end
    if row.approx then
        c = c * 0.8
        notes[#notes + 1] = "some prices estimated"
    end
    if trial then
        local few = {}
        for key, n in pairs(trial.used) do
            if n > 0 and NearMin(key) < FEW_AT_PRICE then few[#few + 1] = Name(key) end
        end
        if few[1] then
            table_sort(few)
            c = c * 0.9
            notes[#notes + 1] = string_format("few %s at this price", table_concat(few, ", "))
        end
        local short = row.learned and FM.RecipeWeek and FM.WeekShort(FM.RecipeWeek(row))
        if short then
            c = c * FM.WEEK.CONF
            notes[#notes + 1] = short
        end
    end
    return c
end

---------------------------------------------------------------- candidates

local function ShortWhere(where)
    return where and (where:match("^([^,]+)") or where) or "a vendor"
end

-- What a pick's plan does with each material, the data of its tooltip's Materials section (FRV-68, ui/RowTips.lua
-- formats it: "your 20", "from the mailbox 90", "buy 112 up to 2s 29c", "buy 84 at 45c", "craft 28"), by key, for the
-- row's materials and the materials of the ones it crafts: { stock = your units outside the mail, where = "bags" /
-- "bank" / "bags and bank", mail = your units in the mailbox (FRV-309), chars = the units on your other characters and
-- charNames = theirs, "Bankalt and Miner" (FRV-11), own = all you hold, taken = { { rank, n } } the earlier picks of the
-- plan that use your units (FRV-98), ah = units bought on the AH, top = the dearest AH price (your max price for a pick
-- you added, FRV-381), short = the units of ah not on the AH at or under your max price now,
-- vendor = units bought at a vendor, vendorUnit, barterPct = your Bartering's discount on it (FRV-477), craft = units
-- crafted, craftWhy = { at, vs } (FRV-69), and for a row material it buys: buyWhy = { at, vs, secs }, { missing = key } or
-- { cooldown = why } (FRV-520), noCraft (trade/Calc.lua, FRV-78) }. crafter: another character's recipe (FRV-12): its
-- own units first, as its steps take them, named from your side (FRV-354)
local function MaterialPlan(row, trial, crafter)
    local plan = {}
    local function describe(key)
        local e = plan[key]
        if e then return e end
        e = {}
        plan[key] = e
        local fromStock = (trial.stock[key] or 0) - (trial.fromMade[key] or 0)
        if fromStock > 0 then
            -- what waits in your mail on its own (FRV-309) and what is on your other characters, by their names (FRV-11)
            -- (after the units the picks before it use, FRV-337)
            local _, mail, _, onChars, chars, _, outside = StockWhere(fromStock, key, nil, true, crafter, true)
            local rest = fromStock - mail - onChars
            if rest > 0 then e.stock, e.where = rest, outside ~= "" and outside or "bags and bank" end
            if mail > 0 then e.mail = mail end
            if onChars > 0 then e.chars, e.charNames = onChars, chars end
        end
        local taken = P.taken[FM.PicksStockKey(key)]
        if taken and taken[1] then
            e.taken = {}
            for i, t in ipairs(taken) do e.taken[i] = { rank = t.rank, n = t.n } end
        end
        e.own = StockOf(key)
        if (trial.used[key] or 0) > 0 then e.ah, e.top = trial.used[key], trial.top[key] end
        if (trial.short[key] or 0) > 0 then e.short = trial.short[key] end
        if (trial.vendor[key] or 0) > 0 then
            -- barterPct: your Bartering's discount on the vendor's price, in percent (FRV-477)
            local unit, offer = FM.VendorUnit(key, false)
            e.vendor, e.vendorUnit, e.barterPct = trial.vendor[key], unit, FM.BarterPct and FM.BarterPct(offer) or nil
        end
        if (trial.crafted[key] or 0) > 0 then e.craft, e.craftWhy = trial.crafted[key], trial.craftWhy[key] or nil end
        return e
    end
    for _, part in ipairs(row.parts) do
        local e = describe(part.key)
        -- why the plan buys one it could craft: what crafting would have cost, what ran out, why it cannot be crafted
        if (e.ah or 0) + (e.vendor or 0) > 0 then e.buyWhy, e.noCraft = trial.buyWhy[part.key], part.noCraft end
        local craft = part.src == "craft" and part or part.craftAlt
        if (e.craft or 0) > 0 and craft and craft.parts then
            for _, sub in ipairs(craft.parts) do describe(sub.key) end
        end
    end
    return plan
end

local function MainPurchase(trial)
    local bestKey, bestSpent
    for key, n in pairs(trial.used) do
        local spent = n * (trial.top[key] or 0)
        if not bestSpent or spent > bestSpent then bestKey, bestSpent = key, spent end
    end
    return bestKey
end

-- What a plan buys per item, the biggest spend first: { key, ah = units, top = highest AH price, vendor = units, cost =
-- what its AH units count at in its Invest, in sum (FRV-722: what a unit it gets from another pick saves it) }
local function Purchases(trial)
    local byKey, list = {}, {}
    local function Entry(key)
        local e = byKey[key]
        if not e then
            e = { key = key, ah = 0, vendor = 0, spent = 0 }
            byKey[key] = e
            list[#list + 1] = e
        end
        return e
    end
    for key, n in pairs(trial.used) do
        if n > 0 then
            local e = Entry(key)
            e.ah, e.top, e.cost = n, trial.top[key], trial.ahCost[key]
            e.spent = e.spent + n * (trial.top[key] or 0)
        end
    end
    for key, n in pairs(trial.vendor) do
        if n > 0 then
            local e = Entry(key)
            e.vendor = n
            e.spent = e.spent + n * (FM.VendorUnit(key, false) or 0)
        end
    end
    table_sort(list, function(a, b)
        if a.spent ~= b.spent then return a.spent > b.spent end
        return a.key < b.key
    end)
    return list
end

-- What a trial's AH units were counted at in the plan's cost, in sum (FRV-558: the rest of a craft pick's cost is what
-- its dynamic snipe price keeps as the plan counts it)
function FM.PickAHCounted(trial)
    local n = 0
    for _, cost in pairs(type(trial) == "table" and trial.ahCost or EMPTY) do n = n + cost end
    return n
end

-- What the sniper gets from a pick (FRV-44, Shift-click and the row menu of the market table): its AH purchases,
-- { key, ah = units, top = highest AH price }, the biggest spend first; purchases at a vendor stay out
local function AHBuys(trial)
    local list = {}
    for _, e in ipairs(Purchases(trial)) do
        if e.ah > 0 and e.top then list[#list + 1] = { key = e.key, ah = e.ah, top = e.top } end
    end
    return list
end

-- What a pick's AH purchases cost at their "up to" prices, every unit at its top (FRV-558: the spend of the sniper's
-- dynamic price, recorded with pick.buys before a set flip's units bought since its plan come off them, ShowSet)
function FM.PickAHSpend(buys)
    local n = 0
    for _, b in ipairs(type(buys) == "table" and buys or EMPTY) do
        if type(b.ah) == "number" and type(b.top) == "number" and b.ah > 0 then n = n + b.ah * b.top end
    end
    return n
end

---------------------------------------------------------------- shopping list (FRV-79)
-- What a row click of the market table lists on the Buy tab: only what you would buy at the AH (FRV-503,
-- ui/table/Actions.lua).

-- The AH materials of a craft: an intermediate you make replaced by its materials (two levels deep, as the table
-- prices them), vendor materials never; "last" = an AH material none of which is listed right now
local function CraftMaterials(parts, add)
    for _, m in ipairs(parts or EMPTY) do
        if m.src == "craft" and m.parts then
            CraftMaterials(m.parts, add)
        elseif m.src ~= "vendor" then
            add(m.key)
        end
    end
end

-- kind "pick": a pick's row (pick.shopping, the AH purchases of its plan); "craft": a craft or recipe row of the
-- Craft and Learn tabs (the pattern when its cheapest way is the AH, or the items its vendor is paid in, then its AH
-- materials, never the item);
-- anything else (Flip, vendor resells, an item without a craft): the item itself. Item keys, each once
function FM.ShoppingList(kind, row)
    local list, seen = {}, {}
    local function add(key)
        if type(key) == "string" and not seen[key] then
            seen[key] = true
            list[#list + 1] = key
        end
    end
    if kind == "pick" and row.shopping then
        for _, key in ipairs(row.shopping) do add(key) end
    elseif kind == "craft" and row.parts then
        add(row.learned == false and row.learnAH or nil)
        -- or the items its vendor is paid in (FRV-533: 15 Carved Centaur Totem)
        for _, c in ipairs(row.learned == false and row.learnItems or EMPTY) do add(c.key) end
        CraftMaterials(row.parts, add)
        -- a material without any price stops the pricing: it and the reagents after it, unless a vendor sells them
        if row.missing and row.craft then
            local priced = {}
            for _, m in ipairs(row.parts) do priced[m.key] = true end
            for _, g in ipairs(row.craft.reagents or EMPTY) do
                if not priced[g.key] and not FM.VendorUnit(g.key, false) then add(g.key) end
            end
        end
    else
        add(row.key)
    end
    return list
end

-- FM.AtVendor (trade/Places.lua) for a pick's step. Which vendor is the nearest changes with where you are: noted, so a pick
-- kept from an earlier plan names the one of now (FRV-770)
function FM.PicksAtVendor(...)
    if P and P.asked then P.asked[{ ... }] = true end
    return FM.AtVendor(...)
end

-- One purchase as a step: "buy 144 Heavy Leather up to 2s 75c", "buy 20 Salt at Tamar (Trade District, 5c each)": the
-- vendor nearest to the character that buys (char; nil: the logged-in one), "at vendor (5c each)" when none is known
-- (FRV-649, FRV-650: FM.AtVendor, trade/Places.lua)
local function BuyText(e, char)
    local text = string_format("buy %s %s", Count(e.ah + e.vendor), Name(e.key))
    if e.vendor <= 0 then return text .. (e.top and " up to " .. M(e.top) or "") end
    local unit, offer = FM.VendorUnit(e.key, false)
    local atVendor = FM.PicksAtVendor(e.key, unit, offer, char)
    if e.ah > 0 then
        return text .. string_format(": %s up to %s, %s %s", Count(e.ah), M(e.top), Count(e.vendor), atVendor)
    end
    return text .. " " .. atVendor
end

-- The buy step of a craft: the main purchase, the rest counted ("(+3 more)"; the tooltip lists them)
local function BuyStep(trial, tools, char)
    local buys = Purchases(trial)
    if not buys[1] then
        return tools[1] and ("buy " .. table_concat(tools, ", ")) or nil
    end
    local more = #buys - 1 + #tools
    return BuyText(buys[1], char) .. (more > 0 and string_format(" (+%d more)", more) or "")
end

-- Learning a recipe as a step: at a trainer or vendor, or its pattern bought on the AH; a vendor's price with your
-- Bartering names the discount (FRV-477: "learn at Drac Roughcut (90s, -10%)"), one paid in items names them (FRV-533:
-- "learn at Muuran (15 Carved Centaur Totem, 44s)")
local function LearnStep(c)
    if c.ah then return string_format("buy the recipe on the AH (%s), learn it", M(c.learnCost)) end
    if c.paidIn then return string_format("learn at %s (%s, %s)", ShortWhere(c.where), c.paidIn, M(c.learnCost)) end
    return string_format("learn at %s (%s%s)", ShortWhere(c.where), M(c.learnCost),
        FM.BarterSuffix and FM.BarterSuffix(c) or "")
end

-- Why a candidate got no gold in its first reading: one pick's share of the plan does not pay for one unit of it
-- (the reasons are kept from the first pass, where nothing is spent yet; a plan planned again with the places it filled,
-- FRV-240, names its larger share)
local function NoGold()
    if P.places > 1 then
        -- with a dynamic count (FRV-268) you do not set the count
        if P.dynamic then
            return string_format("one pick's share (%s) does not pay for it: a bigger budget in the Picks row", M(P.perPick))
        end
        return string_format("one pick's share (%s) does not pay for it: fewer picks or a bigger budget in the Picks row", M(P.perPick))
    end
    return string_format("the plan's gold (%s) does not pay for it", M(P.budgetLeft))
end

---------------------------------------------------------------- waiting (FRV-103)

-- What the materials of one unit usually cost: each material of the recipe at the smaller of its usual price (median
-- daily low, last week) and its vendor price, one without a usual price at its price now
local function CostUsual(row)
    local total = 0
    for _, part in ipairs(row.parts or EMPTY) do
        local usual = P.usual[part.key]
        if usual == nil then
            usual = FM.UsualNow and FM.UsualNow(part.key, P.now) or false
            P.usual[part.key] = usual
        end
        local unit = usual or nil
        local vendor = FM.VendorUnit(part.key, false)
        if vendor and (not unit or vendor < unit) then unit = vendor end
        total = total + part.n * (unit or part.unit or 0)
    end
    return total / FM.CraftYield(row.craft) -- per unit, at the average yield (FRV-412)
end

-- Whether waiting for the price beats listing now (FRV-103). The cheapest price of others p is at most 85% of the
-- usual price U (row.usual), a record of the last 24h saw it at 95% of U or more ("fresh": waiting holds until 24h
-- after that record, freshUntil), and the wait table gives the chance P48 that it is back within 2 days and the hours
-- that takes, by the share of the listed units at the dip price (dipShare) and a flood of listings, an item of 10g and
-- more by how far it fell (WAIT_TABLE.DEAR, FRV-748). gain = what listing later at T (95% of U) earns over listing now,
-- less the risk that the price does not come back.
-- alone (FRV-748): the cost per unit now of a craft or a recipe to learn that earns too little now, so there is no
-- listing now to weigh the wait against. With a weighted week it may wait from 95% of U down, while p is at least 70% of
-- the week's price, the week is in profit on 80% and its price earns your minimum at that cost; a miss then sells at p
-- (miss 1, w.alone), and EvaluateCraft asks the minimum of the two outcomes. Without a week a learned craft keeps the
-- rule above, a recipe to learn never waits
-- Returns { pays, U, p, T, P48, hours, gain, dipShare, flood, freshUntil, stale, miss, alone, week, why (why a wait alone
-- is none), also (the same, behind the reason that it earns too little now) }, or nil (no usual price from all 7 days, FRV-781;
-- nothing listed)
local function WaitInfo(row, d, alone)
    local U = row.usual
    local ladder = Ladder(row.key)
    if not U or U <= 0 or not FM.UsualFullWeek(row) or not ladder[1] then return nil end
    local p = ladder[1][1]
    local w = { U = U, p = p, T = math_floor(TARGET * U), miss = MISS_PRICE }
    local week = alone and FM.RecipeWeek and FM.RecipeWeek(row) or nil
    if alone and not week and not row.learned then return w end
    if p > (week and WAIT_TABLE.SHALLOW or DIP) * U then return w end
    if week and p < WAIT_TABLE.FLOOR * week.sell then
        w.why = string_format("the price fell to %d%% of its week: no dip, a new level", math_floor(p / week.sell * 100))
        return w
    end
    local freshAt = FM.SeenAt(d.day, FRESH * U)
    if not freshAt then
        w.stale = true
        return w
    end
    w.freshUntil = FM.EPOCH + (freshAt + FRESH_MINUTES) * 60
    local listed = OthersListed(row.key)
    w.dipShare = listed > 0 and NearMin(row.key) / listed or 0
    w.flood = (d.avgQty and listed >= FLOOD * d.avgQty) and true or false
    local band = w.dipShare < 0.05 and 0 or (w.dipShare < 0.25 and 1 or 2)
    local cell = WAIT_TABLE[d.commodity and "commodity" or "item"][band * 2 + (w.flood and 2 or 1)]
    local fell = p > DIP * U and (p >= WAIT_TABLE.HIGH_FROM * U - 1e-6 and WAIT_TABLE.HIGH or WAIT_TABLE.MID) or WAIT_TABLE.DEEP
    local class = fell[U >= WAIT_TABLE.DEAR and "dear" or "cheap"]
    if class and (fell ~= WAIT_TABLE.DEEP or class[1] < cell[1]) then cell = class end
    w.P48, w.hours = cell[1], cell[2]
    if week then
        w.alone, w.miss, w.week = true, 1, week
        w.also = FM.WeekShort(week) or not Earns(week.sell * (1 - AH_CUT) - alone, alone)
            and "its price of the last week earns too little too" or nil
        w.pays = not w.also
        return w
    end
    w.gain = w.P48 * (w.T / p - 1) - (1 - w.P48) * MISS_LOSS
    w.pays = w.gain >= MIN_GAIN
    return w
end

local function Pct(x)
    return math_floor(x * 100 + 0.5)
end

-- "estimated 12h, 81% within 2 days"
local function WaitChance(w)
    return string_format("estimated %dh, %d%% within 2 days", w.hours, Pct(w.P48))
end

-- When waiting ends at the latest: "06:52 today", "06:52 tomorrow", "06:52 on 11/25"
local function WhenText(t)
    if P.asked then P.asked.clock = true end
    local days = DayOf(t) - P.today
    local clock = date("%H:%M", t)
    if days == 0 then return clock .. " today" end
    if days == 1 then return clock .. " tomorrow" end
    if days == -1 then return clock .. " yesterday" end -- a past time (FRV-248: the plan of a Dip pick)
    return clock .. " on " .. FM.FormatDate(t, true)
end

-- The wait step: "wait until the price is 17s 52c (estimated 12h, 81% within 2 days; waits until 06:52 tomorrow at
-- the latest)"
local function WaitStep(w)
    return string_format("wait until the price is %s (%s; waits until %s at the latest)", M(w.T), WaitChance(w),
        WhenText(w.freshUntil))
end

-- Why a craft in a dip is no pick: "wait, craft later: the price is 24% under usual and comes back in about 10h (about
-- 84% within 2 days, measured on the author's realm); the materials cost more than 15% over their usual cost now"
local function WaitLater(w, cheap)
    return string_format("wait, craft later: the price is %d%% under usual and comes back in about %dh (about %d%% "
        .. "within 2 days, measured on the author's realm); %s", Pct(1 - w.p / w.U), w.hours, Pct(w.P48),
        cheap and string_format("crafting now would not pay at %s", M(w.T))
            or string_format("the materials cost more than %d%% over their usual cost now", Pct(CHEAP_MATERIALS - 1)))
end

-- The tooltip section "Why wait": the price now against the usual one, the units at the low price, the chance, the
-- materials now against their usual cost, what listing now would earn, and when the wait ends
local function WaitLines(list, row, w, costNow, costUsual, sellNow)
    list[#list + 1] = { "h", "Why wait", "wait" }
    -- the price now and the usual one in one line (FRV-547): "Price now: 9s 10c, usual 14s (35% under)"
    list[#list + 1] = { "l", "Price now", string_format("%s, usual %s (%d%% under)", M(w.p), M(w.U), Pct(1 - w.p / w.U)) }
    list[#list + 1] = { "l", "At the low price", string_format("%s of %s listed%s", Count(NearMin(row.key)),
        Count(OthersListed(row.key)), w.flood and ", more listed than usual" or "") }
    -- the chance is FM.FLIP.WAIT's or WAIT_TABLE's, measured on the author's realm: an estimate on another (FRV-428;
    -- the help says so, FRV-547 left the grey tail out)
    list[#list + 1] = { "l", "Back at " .. M(w.T), string_format("estimated %dh, about %d%% within 2 days", w.hours,
        Pct(w.P48)) }
    if costNow and costUsual and costUsual > 0 then
        list[#list + 1] = { "l", "Materials", string_format("%s now, %s usually (%d%%)", M(costNow), M(costUsual),
            Pct(costNow / costUsual)) }
    end
    if sellNow then list[#list + 1] = { "l", "Listing now", Signed(sellNow) .. GREY .. "  at " .. M(row.sell) .. "|r" } end
    -- the units of a Dip (FRV-135): the flip rule's wait
    if w.dip then
        list[#list + 1] = { "n", "A Dip: judged again by each plan until the price is back.", GREY }
        return
    end
    -- when the wait ends (the price was last back at 95% of usual a day before; then the pick is judged again at that
    -- moment's price, as Craft and sell or a held stock)
    list[#list + 1] = { "n", string_format("Waits until %s at the latest, then it is judged again.", WhenText(w.freshUntil)),
        GREY }
end

---------------------------------------------------------------- picks

-- The reasons of a pick that does not reach the minimum score or whose Expected is not above 0
local function TooSmall(score, conf, hours)
    return string_format("expected profit too small (%s for one %dh listing at %d%% confidence)", M(score), hours, Pct(conf))
end

-- q = the share of its listing that sells (Share)
local function DepositsEat(q)
    return string_format("the deposits of what does not sell eat the profit: about %d%% of its listing sells", Pct(q))
end

-- The Sells line of a pick that is no flip (FRV-441): where its share comes from, "Sells: 58% of one listing (22 units
-- for 30 buyers in 8h, listed 12% over its usual price)" (FM.SellShareText), of a 2h listing with what 8h would sell
-- (FRV-830, FM.ShortSellsText); L = its listing (FM.PickListing). short: the line of the One listing section, "about 44% in
-- 2h" (FRV-547), and of a 2h listing why it is one
local function SellsLine(list, L, short)
    local twoHours, commodity = L.hours == 2, L.commodity
    if not short then
        list[#list + 1] = { "l", "Sells", twoHours and FM.ShortSellsText(L.q8, L.info, commodity) or FM.SellShareText(L.q, L.info) }
        return
    end
    list[#list + 1] = { "l", "Sells", string_format("about %d%% in %dh", Pct(L.q), L.hours) }
    if twoHours then list[#list + 1] = { "n", FM.ShortLengthText(L.dep, L.dep8, commodity), GREY } end
end

-- What the n units of a pick's item you hold cost you (FRV-134), the basis of the item tooltip (FM.PaidBasis in
-- trade/Cost.lua: your pool of the item): the units that cost gold at what they cost, `now` (what one more unit costs
-- the pick now) for the rest, looted ones included (FRV-395: they cost no gold, and today's price is what they could
-- bring). A pick that lists another character's units (P.holder) reads that character's pool (FRV-892). char: the other
-- character whose recipe it is (nil: yours): while everyone's stock counts its units are counted by whose they are, that
-- character's first, then yours. Returns the cost per unit and the units that cost gold
local function HeldUnit(key, n, now, char)
    if n <= 0 or not FM.PaidBasis then return now, 0 end
    local id = FM.PicksStockKey(key) .. ":" .. n .. (char and "@" .. char or "")
    local basis = P.paid[id]
    if not basis then
        basis = { 0, 0 }
        local left = n
        local function Add(units, who)
            units = math_min(left, math_max(0, units))
            if units <= 0 then return end
            left = left - units
            local known, total = FM.PaidBasis(key, units, who)
            basis[1] = basis[1] + math_max(0, math_min(tonumber(known) or 0, units))
            basis[2] = basis[2] + (tonumber(total) or 0)
        end
        if char and not P.holder then
            local o = OwnedOf(key)
            for _, c in ipairs(o[9]) do if c.char == char then Add(c.free or 0, char) end end
            Add(o[2] - o[8])
            for _, c in ipairs(o[9]) do if c.char ~= char then Add(c.free or 0, c.char) end end
        else
            Add(n, P.holder)
        end
        P.paid[id] = basis
    end
    local known, total = basis[1], basis[2]
    if known <= 0 then return now, 0 end
    return (total + (n - known) * now) / n, known
end

-- How that cost is known: "you paid", "you paid for 3, one more now for 2", "one more now"
local function HeldBasisText(n, known)
    if known >= n then return "you paid" end
    if known <= 0 then return "one more now" end
    return string_format("you paid for %s, one more now for %s", Count(known), Count(n - known))
end

-- The tooltip line of your held units next to new ones when what you paid for them is known (FRV-134): "Your 2
-- held: +32s 37c per item against 2g 40s 17c you paid"; mHeld = what one of them earns when it sells
local function HeldLine(list, held, known, heldUnit, mHeld)
    if held <= 0 or known <= 0 then return end
    list[#list + 1] = { "l", string_format("Your %s held", Count(held)), Signed(mHeld) .. GREY .. string_format("  per item "
        .. "against %s: %s|r", M(heldUnit), HeldBasisText(held, known)) }
end

-- The item tooltip's "Sell at least" (FRV-134, FRV-396): the bare floor, what one unit must bring so that after the
-- AH's cut you have what it cost (the average of your units that cost gold; looted ones cost nothing), or what a
-- vendor pays when that is more; no deposit (Picks' own Expected keeps the deposits). A pick that lists units you hold
-- under it says why, whenever some of them cost gold. The tooltip's own number (FM.CostInfo, all your units, cached
-- per pass in P.least); without it (no trade/Cost.lua, or a pick of another character's recipe, char, that can list units
-- of another character, FRV-892) the held units' own, when all of them cost gold
local function SellAtLeastNote(list, key, n, heldUnit, known, listAt, char)
    if n <= 0 or known <= 0 or not listAt then return end
    local info = P.least[key]
    local theirs = P.holder or char and OwnedOf(key)[8] > 0
    if theirs then
        info = false
    elseif info == nil then
        info = FM.CostInfo and FM.CostInfo(key) or false
        P.least[key] = info
    end
    local least, count, gold, vendor
    if info and info.owned and type(info.floor) == "number" then
        least, count, gold, vendor = info.floor, info.n, math_floor((info.goldN or 0) + 0.5), info.floorKind == "vendor"
    elseif known >= n then
        least, count, gold = heldUnit / (1 - AH_CUT), n, n
    end
    if not least or listAt >= least then return end
    local what = vendor and "what a vendor pays" or gold >= count and "what they cost you"
        or string_format("what the %s of them that cost gold cost you", Count(gold))
    local earn = listAt * (1 - AH_CUT) - heldUnit
    list[#list + 1] = { "n", string_format("List at %s is under %s, the Sell at least of your %s%s "
        .. "(%s, after the cut): %s", M(listAt), M(math_ceil(least - 0.001)), Count(count), theirs and "" or " on the item tooltip", what,
        earn >= 0 and string_format("each one that sells still earns %s, Expected counts the deposits of those that do not.", M(earn))
            or string_format("each one sells at a loss of %s; the pick is chosen for its new units, Expected counts that loss.", M(-earn))),
        ORANGE }
end

-- Why a pick with new units and units you hold is none when its Expected is not above 0 (FRV-134): the held units at
-- what you paid when without them (heldPart: what they add to Expected) it would be above 0, else the deposits (q =
-- the share of its listing that sells)
local function NoExpected(q, expected, heldPart, held, known, heldUnit)
    if held > 0 and known > 0 and expected - heldPart > 0 then
        return string_format("your %s held cost %s each (%s): listed with the new ones they lose more than the new ones earn",
            Count(held), M(heldUnit), HeldBasisText(held, known))
    end
    return DepositsEat(q)
end

-- A pick into a risen market (FRV-784; row.sellSrc "blend", its price now over its last days): its units count at sell
-- (pick.countAt: what its profit and its status are of) and list at pick.listAt. Returns the tooltip line that says so,
-- nil for any other pick and for a wait, which lists once the price is back at its target
function FM.PickRisen(pick, row, sell)
    if pick.wait or row.sellSrc ~= "blend" or not (row.capped and row.history) then return nil end
    pick.countAt = sell
    return FM.RisenText(row.capped, row.history, row.buyers8, row.usualDays, row.unlisted, sell, pick.listUnits)
end

-- The confidence of a pick into a risen market is at most what the buyers of its last 8 hours bear out (FRV-784)
function FM.PickRisenConf(row, conf, notes)
    local most = row.sellSrc == "blend" and FM.RisenConf(row.buyers8) or 1
    if conf <= most then return conf end
    notes[#notes + 1] = string_format("the price has risen and %s bought in the last 8 hours: at most %d%%",
        Count(math_floor((row.buyers8 or 0) + 0.5)), Pct(most))
    return most
end

-- What you hold covers the pick (1.29, FRV-89): nothing to make or buy, list n of what you hold (heldAll; "Stock",
-- its Type). Its margin is the sale against what the units cost you (FRV-134, HeldUnit: what you paid where the logs
-- tell, else unitCost, what one more unit would cost the pick now); conf and notes are the candidate's own. w
-- (WaitInfo, waiting pays, FRV-103): "Stock, wait", listed at the target price once the price is back; its gold is
-- tied up longer, the score counts 8 / (8 + the hours). The units of a Dip (w.dip: bought for a Dip pick, held of a
-- Dip or of a Buy-out the gold cannot pay for) count their listing as the Dip's own Expected does (FRV-344)
-- gone: units its plan crafted that are no longer here (listed or sold): they count in the pick's profit (FRV-635)
-- Units of a craft a plan made from held materials alone (P.soldBack, FRV-792) cost what those brought sold back, as in
-- the pick that made them: neither what you paid for the materials nor what one more would cost now
-- In a risen market its units count at the price for that many (FRV-784) and list at row.listAt (FRV-783)
-- Its listing runs 2 or 8 hours (FRV-830, FM.PickListing), a Dip's units 8, as FM.FlipOutcome counts them
local function StockPick(c, row, n, heldAll, d, room, b, unitCost, conf, notes, w, gone)
    local commodity = d.commodity
    local sell = w and row.sell or FM.CountAt(row, n)
    local sellNet = sell * (1 - AH_CUT)
    local maker = FM.CraftOtherChar(row.craft) -- another character's recipe (FRV-892)
    local paidUnit, known = HeldUnit(row.key, n, unitCost, maker)
    local sold = c.stockOnly and P.soldBack[row.key] or nil
    if sold then
        paidUnit, known, gone = sold.cost, 0, math_max(0, sold.units - n)
    end
    -- the share of its listing that sells, at the price it lists at (FRV-441; a wait's at its target), and its length
    local L
    if w and w.dip then
        L = FM.PickLength(row, d, n, b.listed, row.listAt or sell, sellNet - paidUnit, LISTING_HOURS)
    else
        L = FM.PickListing(c, row, d, b, n, w and w.T or row.listAt or sell, (w and w.T * (1 - AH_CUT) or sellNet) - paidUnit)
    end
    local q = L.q
    local m, expected, listAt
    if w and w.dip then
        -- FM.FlipOutcome's Dip (FRV-341): with P48 each unit of its one listing brings what such listings brought once the
        -- price was back (FLIP.BACK: a share of the target after the cut, less some deposits), else 85% of the price now
        -- less its deposit; less what the units cost. Not the share of a listing made now (Share)
        m = w.T * (1 - AH_CUT) - paidUnit
        expected = FM.FlipOutcome({ kind = "dip", sell = w.T, rp = w.p, wait = { p48 = w.P48, hours = w.hours },
            shallow = w.shallow }, commodity, b.dep8, n, n * paidUnit)
        listAt = w.T
    elseif w then
        -- the price is back at T (P48), or it is not and the units sell at 85% of the price now (a wait alone, FRV-748:
        -- at the price now, as the pick that made them counted)
        m = w.T * (1 - AH_CUT) - paidUnit
        expected = n * (q * (w.P48 * w.T + (1 - w.P48) * w.p * (w.miss or MISS_PRICE)) * (1 - AH_CUT) - q * paidUnit - (1 - q) * L.dep)
        listAt = w.T
    else
        m = sellNet - paidUnit
        expected = ListingExpected(n, m, L.dep, q)
        listAt = row.listAt or sell
    end
    local units = n + (gone or 0)
    if not Earns(m, paidUnit, units) then
        return nil, UnderProfit(m, paidUnit, units) .. (known > 0 and string_format(" (your %s cost %s each: %s)", Count(n),
            M(paidUnit), HeldBasisText(n, known)) or "")
    end
    if expected <= 0 then
        -- a Dip's units: no share of a listing that sells is to blame (FRV-344)
        if w and w.dip then
            return nil, string_format("no expected profit: what a Dip's listing at %s brings does not pay for the %s (%s each)",
                M(w.T), Count(n), M(paidUnit))
        end
        return nil, DepositsEat(q)
    end
    local score = expected * conf * (w and LISTING_HOURS / (LISTING_HOURS + w.hours) or 1)
    if score < P.minScore then return nil, TooSmall(score, conf, L.hours) end
    -- unitCost and sellShare: what one unit costs and the share of a listing that sells, for its status (FM.PickStatus)
    local pick = { key = row.key, kind = "stock", wait = w, score = score, conf = conf, listAt = listAt, invest = 0,
        unitProfit = m, unitCost = paidUnit, profitUnits = units, profitAll = m * units,
        sellShare = q, listHours = L.hours, depositUnit = L.hours == 2 and L.dep or nil,
        held = n, listUnits = n, batch = n, expected = expected * conf,
        cand = c, trial = NewTrial(), steps = {}, shopping = {} }
    if w then pick.steps[1] = WaitStep(w) end
    local risen = FM.PickRisen(pick, row, sell)
    local list = {
        { "h", "One listing", "listing" },
        { "l", "You hold", string_format("%s in %s%s", Count(heldAll), (StockWhere(heldAll, row.key, true)),
            n < heldAll and string_format(", list %s", Count(n)) or "") },
        { "n", w and "What you hold is the pick: nothing to make or buy, list it once the price is back."
            or "What you hold covers the pick: nothing to make or buy, list them.", GREY },
    }
    -- the share of one listing that sells, short (FRV-547; its long form under Market or Sell): not for a Dip's units,
    -- which sell once the price is back
    if not (w and w.dip) then SellsLine(list, L, true) end
    if risen then list[#list + 1] = { "l", "Price risen", risen } end
    list[#list + 1] = { "l", "Profit per item", M(m) .. GREY .. "  against " .. M(paidUnit) .. (known > 0 and (": "
        .. HeldBasisText(n, known)) or sold and ": what the materials you held brought sold back" or " for one more now") .. "|r" }
    -- (the listing now: its share and its length at the price now)
    if w then
        local now = FM.PickLength(row, d, n, b.listed, row.listAt or row.sell, sellNet - paidUnit, w.dip and LISTING_HOURS or nil)
        WaitLines(list, row, w, nil, nil, (ListingExpected(n, sellNet - paidUnit, now.dep, now.q)))
    end
    -- the Sells line: a Dip's units by what a Dip's listing brought once the price was back (FRV-344: never the share
    -- of a listing made now, which its Expected does not count), the others by the share that sells
    local function Sells()
        if not (w and w.dip) then return SellsLine(list, L) end
        -- a commodity's shallow Dip by its own pair (FRV-375)
        local back = (commodity and w.shallow and FM.FLIP.BACK.shallow) or FM.FLIP.BACK[commodity and "commodity" or "item"]
        list[#list + 1] = { "l", "Sells", string_format("once the price is back, as a Dip's listing in the backtest: "
            .. "%d%% of %s after the cut, less %s deposits per unit", Pct(back.yield), M(w.T), tostring(back.deposits)) }
    end
    pick.demand = { perDay = d.perDay, estimated = d.source == "estimated" or nil, sold72 = b.own.sold72 }
    if c.kind == "flip" then
        -- units of a flip keep the flip's own layout (its row is the Flip tab's)
        list[#list + 1] = { "h", "Sell", "sell" }
        list[#list + 1] = { "l", "List at", M(listAt) }
        SellAtLeastNote(list, row.key, n, paidUnit, known, listAt, maker)
        if d.perDay then list[#list + 1] = { "l", "Buyers", string_format("%s per day", Count(d.perDay)) } end
        if b.own.sold72 > 0 then list[#list + 1] = { "l", "Your sales", string_format("%s in 3 days", Units(b.own.sold72)) } end
        list[#list + 1] = { "l", "Listed by others", Count(row.qty - (row.own or 0)) }
        if b.listed > 0 then list[#list + 1] = { "l", "Yours listed", Count(b.listed) } end
        Sells()
    else
        -- Sell and Market as on the Craft tab and the Vendor flips (FRV-68, ui/RowTips.lua)
        list[#list + 1] = { "s", "sell" }
        SellAtLeastNote(list, row.key, n, paidUnit, known, listAt, maker)
        list[#list + 1] = { "s", "market" }
        Sells()
    end
    RoomLines(list, row, room, b, "list", n)
    list[#list + 1] = { "h", "Confidence", "conf" }
    list[#list + 1] = { "c", expected } -- "85% of the expected X = Y" (FRV-547, PickTooltip)
    for _, note in ipairs(notes) do list[#list + 1] = { "n", note, ORANGE } end
    pick.reasons = list
    return pick
end

-- A craft (learned, or learn = the recipe price goes into the plan, or level = info only). Units of it you hold are
-- the pick's own: it makes only the rest of the batch and lists them all. A learned craft in a dip of its price is
-- "Craft and wait" (kind wait) when its materials cost at most 15% over their usual cost now (CHEAP_MATERIALS), else no
-- pick; units you hold of it are "Stock, wait". A recipe to learn waits by the same rules (FRV-748): its kind stays learn,
-- pick.wait says that it waits
-- In a risen market (row.sellSrc "blend", FRV-784) row.sell is the price for one unit: the pick's units count at the price
-- for as many as it lists (sell, FM.CountAt), and P.most keeps it to that many units, at least one craft's (the smaller
-- tries of EvaluateKind; P.judged tells it the units this one was judged at)
local function EvaluateCraft(c)
    local row = c.row
    local makes = row.craft.makes or 1 -- for sure: the room and the batch must hold one craft
    -- a Legacy perk's extra results (FRV-412, Master Chef): values per unit at the average; the plan's units (the batch,
    -- your amount, a carried target), its crafts and their materials at the sure yield, the extra units on top of them,
    -- listed and counted in Expected (FRV-477: "make 200 (+20%)")
    local yield, avg = FM.CraftYield(row.craft), FM.CraftYieldAverage(row.craft)
    local d = Demand(row.key)
    -- an amount you set for this pick in the table (FRV-154, FRV-188: P.want, what it still makes of your number): it
    -- makes that many, whatever the room, the batch, its share of the gold, the stock listed and your minimum profit say
    -- (your choice; under your minimum profit or at a loss its status says so, FM.PickStatus); the materials still stop it
    local want = c.kind ~= "level" and not c.stockOnly and P.want[row.key] or nil
    local room, noRoom = Room(row, makes, want)
    if not room then return nil, noRoom end
    local others = row.qty - (row.own or 0)
    local sell, sellNet = row.sell, row.sell * (1 - AH_CUT)
    -- judged from the materials you hold alone (FRV-782, EvaluateKind): they count at what they bring sold back
    local look = P.heldLook
    local tableCost = look and look.cost or row.cost / yield
    local dep = Deposit8(row.key, row.listAt or row.sell)
    -- a recipe is bought for what it earns on most days, not at this hour's price (FRV-750); your own number stays, its
    -- status says so (FM.PickStatus)
    local weekShort = c.kind == "learn" and FM.RecipeWeek and FM.WeekShort(FM.RecipeWeek(row)) or nil
    if weekShort and not want then return nil, weekShort .. ": no recipe to buy" end
    -- waiting: a craft, what you hold of it and a recipe to learn (FRV-748); one to level for never waits. One that earns
    -- too little at the price now (dipOnly) is a pick only as a wait, judged alone; the look at held materials (FRV-782)
    -- and your own number fall back to the wait weighed against listing now
    local waits = c.kind == "craft" or c.kind == "learn"
    local w = waits and WaitInfo(row, d, c.dipOnly and not look and tableCost or nil) or nil
    if want and c.dipOnly and not (w and w.pays) and waits then w = WaitInfo(row, d) end
    local waiting = w and w.pays and w or nil
    local onlyHeldWhy -- why no more of it is made, while the units you hold still wait
    if c.dipOnly and not waiting and not look and not want then
        local why = w and w.why or UnderProfit(sellNet - tableCost, tableCost) .. (w and w.also and ("; no wait: " .. w.also) or "")
        -- the week says whether to make more of it: units you hold already wait by the rule of every held stock
        local keeps = c.kind == "craft" and HeldOf(row.key) > 0 and WaitInfo(row, d) or nil
        if not (keeps and keeps.pays) then return nil, why end
        waiting, onlyHeldWhy = keeps, why
    end
    -- the batch's margin is the one of the price its units count at (a wait's: its target)
    local b, noBatch = Batch(row, d, (waiting and waiting.T * (1 - AH_CUT) or sellNet) - tableCost, dep, room, want,
        waiting and waiting.T or row.listAt or row.sell)
    if not b then return nil, noBatch end
    -- (FRV-784) a risen market: the units count at the price for that many of them; a wait lists at its target instead
    local risen = row.sellSrc == "blend" and not waiting
    local most = risen and not want and P.most and math_max(P.most, makes) or nil
    local function CountFor(units)
        sell = FM.CountAt(row, units)
        sellNet = sell * (1 - AH_CUT)
    end
    if risen and not want then
        CountFor(math_min(b.batch, most or b.batch))
        b = Batch(row, d, sellNet - tableCost, dep, room, nil, row.listAt or row.sell)
    end
    local buyers = BuyersPerDay(d, b)
    local saturation = buyers > 0 and others / buyers or 99
    if saturation > 7 and not want then return nil, "over 7 days of stock listed by others" end
    local batch = b.batch
    local vendorOnly = true
    for _, part in ipairs(row.parts) do
        if not FM.FromVendor(part) then vendorOnly = false end
    end
    -- a pick of the plan before that stays in it (an automatic plan, FRV-104): its target stays, and what you crafted of
    -- it since that plan counts toward it, never again as units you hold; the room, the gold share and the batch size
    -- were about that target, so the rest of it is made whatever the batch says now (your listings of its crafts take
    -- room from it)
    local carry = c.kind ~= "level" and not c.stockOnly and FM.PicksCarry(c) or nil
    if vendorOnly and not carry and not want then batch = math_min(batch, math_max(makes, math_floor(VENDOR_LISTED_SHARE * others))) end
    if batch < 1 and not carry and not want then return nil, BatchShort(b, room, makes) end
    if most then batch = math_min(batch, most) end
    -- what you hold first (a recipe to level for is information only: nothing of yours goes into it)
    local heldAll = c.kind ~= "level" and HeldOf(row.key) or 0
    local held = math_min(heldAll, batch)
    -- a carried pick: the units crafted for it that you still hold go to the AH with it, and of the rest what you held
    -- when its plan was made (heldOwn)
    local crafted, craftedHeld = 0, 0
    local gone = 0 -- of those the ones listed or sold already: the pick's profit counts its whole target (FRV-635)
    local bonus = 0 -- the extra units of a craft that makes more on average (FRV-477), from its plan below
    if carry then
        -- (done: the progress, at the sure yield for one that makes more on average; units: what its crafts made, FRV-477)
        crafted = carry.done
        craftedHeld = math_min(carry.units or crafted, heldAll)
        gone = (carry.units or crafted) - craftedHeld
        held = math_min(heldAll - craftedHeld, carry.held) + craftedHeld
    end
    -- its target and progress (FRV-104): a new pick's target is what it makes now, from now on; a carried one keeps its
    -- own (FM.PickProgress reads them)
    -- (a plan made again after an edit counts from its own moment, P.asOf, FRV-188: what happened since is progress)
    local function Track(pick, made)
        if carry then
            -- (never more than it makes now, whatever the reason: less gold, fewer units listed, a thinner margin (FRV-890),
            -- held materials alone (FRV-782), a risen market (FRV-784): the make step and the craft queue read the target.
            -- One made again after an edit, keep, has units bought since its plan that neither your stock as of the plan
            -- nor the AH shows: the next automatic plan counts them)
            local whole = carry.target
            local can = carry.keep and not (look or most) and whole or crafted + made
            pick.target = math_min(whole, can)
            -- the plan's own number, for the next automatic plan: what is short now can be there again (FM.PickCarry)
            pick.targetWhole = not (look or most) and pick.target < whole and whole or nil
            pick.since, pick.base = carry.since, crafted
        else
            pick.target, pick.since, pick.base = made, P.asOf or P.now, 0
        end
        pick.made, pick.makes, pick.heldOwn, pick.craftedHeld = made, makes, held - craftedHeld, craftedHeld
        -- more on average (FRV-412, FRV-477): its target and progress at the sure yield (sure: what a craft counts,
        -- FM.PickProgress), the average for "+20%" (yield) and the extra units its plan expects
        pick.makesAvg = avg or nil
        pick.sure, pick.yield = avg and makes or nil, avg and yield or nil
        pick.bonus = avg and made > 0 and bonus > 0 and bonus or nil
        pick.planAt = P.asOf or P.now -- its plan: its purchases are counted from here (FM.PickBuyStep)
        pick.madeBy = FM.CraftOtherChar(row.craft) -- whose crafts count toward it (FM.PickMaker, FRV-892)
        return pick
    end
    local reasons = {}
    local cap = math_min(P.perPick, P.budgetLeft)
    local learnCost = 0
    if c.kind == "learn" then
        learnCost = c.learnCost
        cap = cap - learnCost
    end
    -- the camp stations it crafts at, its materials' too (FRV-1003); one a material needs that costs something: judged
    -- without it as well (P.campTry, EvaluateKind)
    local camp = c.kind ~= "level" and FM.CampMats(row, c) or nil
    local toolCost, toolConf, toolsToBuy, st = Tools(row.craft, reasons, c, camp)
    P.campTry = st.try
    -- a station from its Blueprint (FRV-454)
    local bp = c.kind ~= "level" and st.blueprint or nil
    cap = cap - toolCost
    -- (a pick with progress since its plan, carried into the plan made again after an edit: FRV-188, review round 1 of
    -- PR 90, keep: its target stands, the gold is spent already or due)
    if c.kind == "level" or want or (carry and carry.keep) then cap = math.huge end
    -- a Stock pick when what you hold covers the batch or nothing more can be made ("Stock, wait" in a dip); a carried
    -- pick keeps its progress there: the make step comes first, done once its target is reached (FRV-104)
    local function OnlyHeld(why)
        if look then return nil, why end -- (FRV-782) no Stock pick: the look is about a craft of held materials
        if held <= 0 then
            if carry and crafted >= carry.target then
                return nil, string_format("the %s of its plan are made, none left in your bags, bank or mail to list", Count(carry.target))
            end
            return nil, why
        end
        local notes = {}
        if risen then
            CountFor(held)
            P.judged = P.judged or not want and held or nil
        end
        local conf = FM.PickRisenConf(row, Confidence(row, d, b, saturation, notes, nil, sell), notes)
        local pick, reason = StockPick(c, row, held, heldAll, d, room, b, tableCost, conf, notes, waiting, gone)
        -- (one that makes none before its first craft: a plain Stock pick, FRV-784, FRV-890. A target of 0 would read as
        -- made and be carried on, and nothing more was made once the buyers or the gold came back. Your number keeps its
        -- own target, and so does one made again after an edit)
        if pick and carry and (crafted > 0 or (want or carry.keep) and not most) then
            Track(pick, 0)
            table.insert(pick.steps, 1, "make") -- written by FM.PickMakeStep
            pick.makeStep = 1
            table.insert(pick.reasons, 2, { "p", "Make" }) -- written by FM.PickMakeText
        end
        return pick, reason
    end
    -- Exclude crafting (FRV-209, review round 3) or a recipe under Skill up's color (FRV-291): only the units you hold,
    -- as a Stock pick
    if c.stockOnly then return OnlyHeld(c.stockWhy or "crafting is off (Exclude crafting)") end
    if onlyHeldWhy then return OnlyHeld(onlyHeldWhy) end
    local runsMax = math_floor((batch - held) / makes)
    if carry then
        runsMax = math_ceil(math_max(0, carry.target - crafted) / makes)
        if most then runsMax = math_min(runsMax, math_max(0, math_floor((most - held) / makes))) end
    end
    if want then runsMax = math_ceil(want / makes) end
    -- a recipe with a cooldown (FRV-520): one craft while it is ready (also of your amount and a carried pick's rest),
    -- none while it runs or another pick of the plan has its cast (what you hold is still listed)
    local cdCapped = false
    if runsMax >= 1 and FM.CooldownOwner and FM.CooldownOwner(row.craft) then
        local cdWhy = FM.PicksCooldownWhy(row.craft, nil, row.key)
        if cdWhy then return OnlyHeld(cdWhy) end
        cdCapped, runsMax = runsMax > 1, 1
    end
    local unitsMax = runsMax * makes
    if runsMax < 1 then return OnlyHeld(BatchShort(b, room, makes)) end
    if cap <= 0 then return OnlyHeld(NoGold()) end
    -- (b.dep: the deposit of the batch's length, FRV-830)
    local plan = PlanCraft(row, cap, unitsMax, waiting and waiting.T or sell, want ~= nil or risen, b.dep, held + gone, camp)
    if risen and not want then
        -- the batch the plan would take: what its gold and the materials left make of it, whatever that earns. Its crafts
        -- are planned at the price for that many
        P.judged = math_max(1, plan.items + plan.bonus + held)
        CountFor(P.judged)
        plan = PlanCraft(row, cap, unitsMax, sell, false, b.dep, held + gone, camp)
    end
    P.tried = plan.tried or plan.trial -- what the materials would cost, for the reason of a later drop (FRV-133)
    if plan.runs == 0 then
        if plan.stop == "gold" then return OnlyHeld(NoGold()) end
        if plan.stopText then return OnlyHeld(plan.stopText) end -- (FRV-1003, FRV-1004)
        if look and plan.stop == "margin" then return nil, look.Why(UnderProfit(sellNet - tableCost, tableCost)) end
        local rule = P.profit
        return OnlyHeld(plan.stop == "margin" and (rule.pct and (not rule.amount or rule.logic == "both")
            and string_format("no craft earns your minimum profit per item (%d%%) with the materials on the AH now", rule.pct)
            or "no craft earns more than its deposit with the materials on the AH now")
            or "no craft earns its margin with the materials on the AH now")
    end
    -- its stations as the plan uses them (FRV-1003); one it would get and craft nothing at: without it is the pick
    -- (EvaluateKind)
    if camp and not FM.CampUsed(camp, plan, st, reasons, row) then return nil end
    local made = plan.items
    -- the whole units a Legacy perk's extra results add on average (FRV-477): listed with the others, in Expected and
    -- the cost per item, never in the crafts or the materials
    bonus = plan.bonus
    local items = made + bonus + held
    if risen then CountFor(items) end -- (fewer than planned where a craft no longer earned: never a lower price)
    local costPerItem = plan.value / (made + bonus)
    -- the units you hold at what they cost you (FRV-134): what you paid where the logs tell, else as a new one; they
    -- earn heldGain more (less) per sale than new ones
    local heldUnit, heldKnown = HeldUnit(row.key, held, costPerItem, FM.CraftOtherChar(row.craft))
    local heldGain = held * (costPerItem - heldUnit)
    -- the share of its listing that sells (FRV-441): its units (your number's, FRV-188) and yours listed against its
    -- buyers, at the price they are listed at (a wait's at its target); its length by what they earn together (FRV-830)
    local L = FM.PickListing(c, row, d, b, items, waiting and waiting.T or row.listAt or sell,
        (waiting and waiting.T * (1 - AH_CUT) or sellNet) - costPerItem + heldGain / items)
    local q = L.q
    local notes = {}
    local conf = FM.PickRisenConf(row, Confidence(row, d, b, saturation, notes, plan.trial, sell) * toolConf, notes)
    local m, expected, pessProfit, pessSell, costUsual, evu
    if waiting then
        -- craft now only with materials at most 15% over their usual cost (FRV-346: crafting at the dip earned more than
        -- waiting up to there), and only when the upside outweighs the downside three times. A wait alone (FRV-748): when
        -- the two outcomes together, and the week's price, earn your minimum at what the plan pays; a miss sells at the
        -- price now
        costUsual = CostUsual(row)
        -- both per unit at the average yield (FRV-412): costPerItem counts the extra results' whole units only (FRV-477),
        -- which the average exceeds; at a sure yield the two are the same
        local cheap = plan.value / (plan.runs * yield) <= CHEAP_MATERIALS * costUsual
        local up = waiting.T * (1 - AH_CUT) - costPerItem
        local down = waiting.p * waiting.miss * (1 - AH_CUT) - costPerItem
        evu = waiting.P48 * up + (1 - waiting.P48) * down
        local earns = Earns(evu, costPerItem, items + gone, evu * (items + gone) + heldGain)
        local safe = waiting.P48 * up >= UPSIDE * (1 - waiting.P48) * math_max(0, -down)
        if waiting.alone then
            local unit = waiting.week.sell * (1 - AH_CUT) - costPerItem
            safe = Earns(unit, costPerItem, items + gone, unit * (items + gone) + heldGain)
        end
        if not want and (not cheap or not earns or not safe) then
            if held > 0 then return OnlyHeld() end
            if cheap and not earns and (P.profit.amount or waiting.alone) then
                return nil, UnderProfit(evu, costPerItem, items + gone, evu * (items + gone) + heldGain)
                    .. FM.PickShareNote(plan.stop == "gold")
            end
            return nil, WaitLater(waiting, cheap)
        end
        m = up
        expected = items * (q * evu - (1 - q) * L.dep) + q * heldGain
    else
        -- worst case: selling at the price of its last days (row.history, FRV-780; without it the usual price) when that
        -- is under the price it is judged at: a rise that ends must not make a loss. One dip in a scan is not the price
        -- you must take, you can wait it out
        pessSell = math_min(sell, row.history or row.usual or row.sellMin or sell)
        pessProfit = pessSell * (1 - AH_CUT) - costPerItem
        if pessProfit <= 0 and not want then
            return nil, row.history and string_format("could lose money at its average price of the last 7 days (%s)", M(row.history))
                or "could lose money at its usual low price"
        end
        m = sellNet - costPerItem
        -- the Profit of the Picks row: its amount on all the units the pick sells, what its plan listed already too
        if not want and not Earns(m, costPerItem, items + gone, m * (items + gone) + heldGain) then
            if look then return nil, look.Why(UnderProfit(m, costPerItem, items + gone, m * (items + gone) + heldGain)) end
            return nil, UnderProfit(m, costPerItem, items + gone, m * (items + gone) + heldGain)
                .. FM.PickShareNote(plan.stop == "gold")
        end
        expected = ListingExpected(items, m, L.dep, q)
        expected = expected + q * heldGain
    end
    if expected <= 0 and not want then return nil, NoExpected(q, expected, q * heldGain, held, heldKnown, heldUnit) end
    local slower = waiting and LISTING_HOURS / (LISTING_HOURS + waiting.hours) or 1 -- the hours a wait adds
    local score = expected * conf * slower
    if c.kind == "learn" then
        -- the recipe pays only through what you make: back within 3 days of their sales (a recipe you added to Picks with
        -- your number, FRV-381: your choice, as the minimum profit)
        if not want and (m <= 0 or learnCost / m > LEARN_DAYS * (made + bonus)) then
            return nil, "the recipe would not pay back within 3 days of sales"
        end
        -- (a listing a day, which a wait and its listing fit into too: its hours count in what the recipe leaves)
        score = (LEARN_DAYS * expected * conf - learnCost) / LEARN_DAYS
        if score > 0 then score = score * slower end
    end
    -- a station from its Blueprint (FRV-454): the Blueprint pays back as a recipe to learn, within 3 days of sales;
    -- else (none on the AH) the recipe stays information only, as before
    local function BlueprintOff()
        local text = string_format("its Blueprint (%s) with one's materials (%s) does not pay off with this recipe",
            M(bp.price), M(bp.mats))
        if c.blueprintNone then return string_format("needs %s: none on the AH now, and %s", FM.StationName(bp.name), text) end
        return string_format("the %s: %s", bp.name, text)
    end
    if bp and not want and (m <= 0 or bp.price / m > LEARN_DAYS * (made + bonus)) then return nil, BlueprintOff() end
    -- the crafting station it buys pays out of its profit (FRV-407): the price, or its group's share of it. Alone it
    -- must earn your minimum after the whole price; in a group (P.stationGroup) after none of it, the group as a whole
    -- after the price once (Groups in FM.ComputePicks)
    local stationCost = c.kind ~= "level" and st.cost or 0
    local own = score
    score = score - stationCost
    if (P.stationGroup and own or score) < P.minScore and not want then
        if stationCost > 0 and own >= P.minScore then
            if bp then return nil, BlueprintOff() end
            return nil, string_format("the %s (%s) does not pay off with this recipe, alone or with other picks", st.name, M(st.price))
        end
        return nil, TooSmall(own, conf, L.hours)
    end

    -- a recipe to learn that waits stays kind learn (FRV-748): its goal is the recipe (FM.PickGoal), learned it is planned
    -- again as a craft
    local pick = { key = row.key, kind = waiting and c.kind == "craft" and "wait" or c.kind, wait = waiting, score = score, conf = conf,
        listAt = waiting and waiting.T or row.listAt or sell,
        -- a recipe to level for: what learning it and the stations it lacks would cost (FRV-362: a learned recipe whose
        -- station asks for more skill than yours learns nothing)
        invest = c.kind == "level" and ((c.learnCost or 0) + toolCost) or (plan.capital + learnCost + toolCost),
        unitProfit = m, prof = row.craft.prof,
        learned = row.learned, trial = plan.trial, cand = c, tools = row.craft.tools, held = held, listUnits = items,
        batch = items, runs = plan.runs, -- runs: the crafts of "make N", for Ctrl+click's count box (FRV-132)
        unitCost = costPerItem, sellShare = q, -- for its status (FM.PickStatus, FRV-188)
        listHours = L.hours, depositUnit = L.hours == 2 and L.dep or nil, -- its listing's length (FRV-830)
        -- the whole pick's profit (FRV-635): its units, what they earn together and the part of what it makes now
        profitUnits = items + gone, profitAll = m * (items + gone) + heldGain, profitNew = m * (made + bonus),
        -- the sniper's dynamic price (FRV-558, trade/SnipePrice.lua): v = the value per item its Profit check compares
        -- the cost per item with (a wait's: the outcome it weighs), other = what the plan counted for all but its AH
        -- units, div = the items its cost is spread over
        snipeDyn = { v = (waiting and evu or m) + costPerItem, other = math_max(0, plan.value - FM.PickAHCounted(plan.trial)),
            div = made + bonus, units = made + bonus,
            -- what the units it does not buy for earn (FRV-635: the Profit's amount is of the whole pick)
            earned = (waiting and evu or m) * (held + gone) + heldGain },
        -- another character's recipe (FRV-12): its steps start "on Bankalt:" (FM.PickStepsText)
        char = FM.CraftOtherChar(row.craft), charClass = row.craft.other and row.craft.charClass or nil }
    -- one listing of the crafts and what you hold, at your confidence; a recipe to learn pays its price over 3 days
    pick.expected = expected * conf - (c.kind == "learn" and learnCost / LEARN_DAYS or 0) - stationCost
    -- what a wait's listing brings, before those prices (FM.PickExpected; any other pick's is worked out from its numbers)
    pick.waitListing = waiting and expected * conf or nil
    local risenText = FM.PickRisen(pick, row, sell)
    pick.weekShort = weekShort -- a recipe you set whose week is short: its status warns (FM.PickStatus, FRV-750)
    if weekShort then notes[#notes + 1] = weekShort end
    -- FRV-407: the station's price (or share) it pays; one an earlier pick buys that it would not pay for alone ties it
    -- to that pick ("Only do with Pick #1.", stationWith: the items of the picks it needs, FM.PickOnlyWithText)
    pick.stationCost = stationCost > 0 and stationCost or nil
    if st.ride and c.kind ~= "level" and own - (st.price or 0) < P.minScore then pick.stationWith = { st.ride } end
    if st.mats then -- (FRV-1003) the stations of its materials are among the tools it brings the plan (Commit)
        pick.tools = {}
        for _, list in ipairs({ row.craft.tools or EMPTY, st.mats }) do
            for _, name in ipairs(list) do pick.tools[#pick.tools + 1] = name end
        end
    end
    pick.campSecs = camp and camp.secs -- its crafting at each camp station (FRV-1004, FM.CampAdd)
    -- FRV-453: a craft that buys nothing (no material, no tool, no station; none another pick buys): what you hold covers
    -- it, Crafting diversity does not keep it out (HeldCraft in FM.ComputePicks)
    pick.fromHeld = c.kind == "craft" and not P.noStock and plan.capital <= 0 and toolCost <= 0 and stationCost <= 0
        and not st.ride and not st.matRide or nil
    -- what to do, in order (Evaluate adds the listing): learn > use > take > mail > buy > make > wait
    local steps = {}
    if c.kind == "learn" then steps[#steps + 1] = LearnStep(c) end
    -- the station from its Blueprint (FRV-454): "buy Blueprint: Sewing Machine on the AH (43g), learn it, buy its
    -- materials (2g 10s) and craft a Sewing Machine"; a later pick that needs it rides on it (Commit: P.stationBuyer)
    if bp then
        local l = bp.learn
        -- (at a vendor with your Bartering: "(43g, -5%)", FRV-477)
        steps[#steps + 1] = string_format("%s (%s%s), learn it, buy its materials (%s) and craft %s", l.ah
            and string_format("buy %s on the AH", Name(l.pattern)) or string_format("buy Blueprint: %s at %s", bp.name,
            ShortWhere(l.where)), M(bp.price), l.paidIn and (", " .. l.paidIn) or not l.ah and FM.BarterSuffix
            and FM.BarterSuffix(l) or "", M(bp.mats),
            FM.StationName(bp.name))
    end
    if st.made[1] then pick.stationsMade = st.made end -- (from its Blueprint, or by its learned recipe, FRV-740)
    local use = c.kind ~= "level" and UseStep(plan.trial, nil, nil, pick.char) or nil
    if use then
        steps[#steps + 1] = use
        pick.useStep = #steps -- marked later when the pick is out of scope and plan picks use those units (FRV-133)
    end
    -- the materials that wait only in your mail: a pickup, not a purchase (FRV-309); those another character holds are
    -- mailed to the one that crafts (FRV-622)
    local take = c.kind ~= "level" and UseStep(plan.trial, false, true, pick.char) or nil
    if take then
        steps[#steps + 1] = take
        pick.takeStep = #steps
    end
    local mailed = c.kind ~= "level" and UseStep(plan.trial, false, "mail", pick.char) or nil
    if mailed then
        steps[#steps + 1] = mailed
        pick.mailStep = #steps
    end
    local beforeBuy = #steps
    steps[#steps + 1] = BuyStep(plan.trial, st.tools, pick.char)
    -- the buy step follows your AH purchases since this plan (FRV-104, review round 1: FM.PickBuyStep; Evaluate keeps
    -- the plan's purchases for it)
    if c.kind ~= "level" then
        if #steps > beforeBuy then pick.buyStep = #steps end
        pick.toolsToBuy, pick.buyTools = toolsToBuy, st.tools -- (all of them; those of the buy step: no station)
    end
    -- its crafting stations (FRV-740): "use your Tanning Rack", "buy a Tanning Rack up to 2g 10s 0c and use it"; the step
    -- follows what became of them (FM.PickStationStep)
    if st.list[1] then
        pick.stations = st.list
        local step = FM.PickStationStep(pick, true)
        if step then
            steps[#steps + 1] = step
            pick.stationStep = #steps
        end
    end
    -- more on average (FRV-477): "make 200 (+20%)", "make 50 (10 crafts, +20%)"
    steps[#steps + 1] = string_format("make %s", Count(made)) .. FM.MakeExtraText(makes, avg and yield, plan.runs)
    -- the make step follows your crafts (FRV-104: "make 31 more", "made 51"), a recipe to level for has none
    if c.kind ~= "level" then pick.makeStep = #steps end
    if waiting then steps[#steps + 1] = WaitStep(waiting) end
    pick.steps = steps
    -- Shift-click and the row menu snipe every AH purchase of the plan with its units (pick.buys); the sniper
    -- window opens on the main one
    local mainKey = MainPurchase(plan.trial)
    if mainKey and c.kind ~= "level" then
        pick.mainKey = mainKey
        pick.mainTop = plan.trial.top[mainKey]
        pick.buys = AHBuys(plan.trial)
        pick.snipeDyn.spend = FM.PickAHSpend(pick.buys)
    end
    -- the station it buys goes to the sniper with them (FRV-740): not in pick.buys, the materials its crafts use up, but
    -- added by FM.PickBuysLeft; it is the purchase of a pick that buys nothing else
    for _, s in ipairs(c.kind ~= "level" and st.list or EMPTY) do
        if s.how == "buy" then
            pick.buys = pick.buys or {}
            if not pick.mainKey then pick.mainKey, pick.mainTop = s.key, s.price end
        end
    end

    -- the tooltip (FRV-68): the sections it shares with the Craft tab's, { "s", id } (ui/RowTips.lua FM.TipPickSection),
    -- between the plan's own; their numbers from the row as on Craft, the plan's from pick.mats and pick.demand
    local list = { { "s", "recipe" } }
    -- (a learned recipe to level for, FRV-362, waits only for the skill its station asks for: nothing to learn)
    if c.kind == "learn" or (c.kind == "level" and c.where) then
        list[#list + 1] = { "h", "Learn it", "learn" }
        list[#list + 1] = { "l", "Where", c.where }
        -- a way that needs a standing you lack, taken with "Over reputation level" checked (FRV-325): in red
        if c.repNeed then list[#list + 1] = { "l", "Reputation", "|cFFFF5555" .. FM.RepNeedText(c.repNeed) .. "|r" } end
        list[#list + 1] = { "l", "Price", M(c.learnCost) .. (c.paidIn and (" (" .. c.paidIn .. ")") or "") }
        -- another character's recipe (FRV-12): who learns it, at its skill and level
        local who = FM.CraftOtherChar(row.craft)
        if who then list[#list + 1] = { "l", "Who", FM.CraftCharLabel(row.craft) } end
        list[#list + 1] = { "l", "Skill", string_format("%d (%s %d)", c.req, who and (who .. " has") or "you have", c.skill) }
        if (c.level or 0) > 0 then
            list[#list + 1] = { "l", "Level", c.charLevel and string_format("%d (%s %d)", c.level,
                who and (who .. " is") or "you are", c.charLevel) or tostring(c.level) }
        end
        list[#list + 1] = { "l", "Pays back after", m > 0 and string_format("%d items", math_ceil((c.learnCost or 0) / m))
            or "never at this price" }
    end
    -- (FRV-407: a station with none on the AH, "With a Sewing Machine, one listing could look like")
    list[#list + 1] = { "h", c.kind == "level" and (c.where and "Once learned, one listing could look like"
        or c.none and string_format("With %s, one listing could look like", FM.StationName(c.none.name))
        or "With the skill to place the station, one listing could look like") or "One listing", "listing" }
    if c.kind == "level" then
        list[#list + 1] = { "l", "Make", Count(made) .. (avg and FM.MakeExtraText(makes, yield, plan.runs)
            or makes > 1 and string_format(" (%d crafts)", plan.runs) or "") }
    else
        list[#list + 1] = { "p", "Make" } -- "20 / 51": crafted since the plan / its target (FM.PickMakeText, FRV-104)
    end
    if held > 0 then
        list[#list + 1] = { "l", "You hold", string_format("%s in %s, listed with them%s", Count(held), (StockWhere(held, row.key, true)),
            craftedHeld > 0 and string_format(" (%s crafted for this pick)", Count(craftedHeld)) or "") }
    end
    -- (Gold needed and Expected profit are the Invest and Expected columns, FRV-547) the share of one listing that
    -- sells, short: its long form under Market; the deposit goes before it (Evaluate)
    SellsLine(list, L, true)
    if risenText then list[#list + 1] = { "l", "Price risen", risenText } end
    -- the crafting station it buys comes out of its Expected (FRV-407): the price, or its share in a group
    if stationCost > 0 then
        list[#list + 1] = { "l", "Station", "-" .. M(stationCost) .. GREY .. (bp and "  its Blueprint over 3 days and one's "
            .. "materials, out of Expected|r" or P.stationGroup and "  its share, out of Expected|r" or "  out of Expected|r") }
    end
    -- the profit per item at the price now is Result per craft's (a craft makes more than one: per craft there); a wait
    -- sells at its target
    if waiting then list[#list + 1] = { "l", "Profit per item", M(m) .. GREY .. "  at " .. M(waiting.T) .. "|r" } end
    HeldLine(list, held, heldKnown, heldUnit, m + costPerItem - heldUnit)
    if pessProfit then
        list[#list + 1] = { "l", "Worst case per item", M(pessProfit) .. GREY .. "  at " .. M(pessSell) .. "|r" }
    end
    -- (a pick a light pass holds, FRV-768: its number is the plan's, so is what ended it)
    pick.stopWhy = plan.stopText or plan.stop or c.set and c.set.pin and c.set.was.stopWhy or nil
    if pick.stopWhy then
        local stops = { margin = "the next craft would earn too little", gold = "your gold share ends there",
            materials = "no more materials at a usable price" }
        list[#list + 1] = { "n", "Stops there: " .. (stops[pick.stopWhy] or pick.stopWhy) .. ".", GREY }
    end
    if waiting then
        local now = FM.PickLength(row, d, items, b.listed, row.listAt or sell, sellNet - costPerItem)
        WaitLines(list, row, waiting, plan.value / (plan.runs * yield), costUsual,
            (ListingExpected(items, sellNet - costPerItem, now.dep, now.q)))
    end
    -- what the plan does with each material, for plan.runs crafts (a recipe to level for: what it would do)
    pick.mats, pick.matRuns = MaterialPlan(row, plan.trial, pick.char), plan.runs
    list[#list + 1] = { "s", "materials" }
    for _, r in ipairs(reasons) do list[#list + 1] = r end
    list[#list + 1] = { "s", "result" }
    list[#list + 1] = { "s", "sell" }
    SellAtLeastNote(list, row.key, held, heldUnit, heldKnown, pick.listAt, FM.CraftOtherChar(row.craft))
    pick.demand = { perDay = d.perDay, estimated = d.source == "estimated" or nil, sold72 = b.own.sold72 }
    list[#list + 1] = { "s", "market" }
    SellsLine(list, L)
    RoomLines(list, row, room, b, "make", made)
    list[#list + 1] = { "h", "Confidence", "conf" }
    list[#list + 1] = { "c", expected } -- "85% of the expected X = Y" (FRV-547, PickTooltip)
    for _, note in ipairs(notes) do list[#list + 1] = { "n", note, ORANGE } end
    pick.reasons = list
    -- the shopping list of a row click: the plan's AH purchases (FRV-79); a recipe to level for has no plan to buy
    if c.kind == "level" then
        pick.shopping = FM.ShoppingList("craft", row)
    else
        local shopping = {}
        if c.ah and c.pattern then shopping[#shopping + 1] = c.pattern end
        -- the items the recipe's vendor is paid in (FRV-533)
        for _, cost in ipairs(c.kind == "learn" and c.costs or EMPTY) do shopping[#shopping + 1] = cost.key end
        for _, buy in ipairs(pick.buys or EMPTY) do shopping[#shopping + 1] = buy.key end
        for _, name in ipairs(st.tools) do shopping[#shopping + 1] = KeyOfName(name) end
        -- its crafting stations (FRV-740): the one it buys, the materials of the one it crafts
        for _, s in ipairs(st.list) do
            if s.how == "buy" then shopping[#shopping + 1] = s.key end
            local made = s.how == "craft" and FM.PicksCampRow(s, row.craft)
            for _, part in ipairs(made and made.parts or EMPTY) do
                if part.src ~= "vendor" then shopping[#shopping + 1] = part.key end
            end
        end
        -- the station's Blueprint on the AH and its materials there (FRV-454)
        if bp then
            if bp.learn.ah and bp.learn.pattern then shopping[#shopping + 1] = bp.learn.pattern end
            for _, cost in ipairs(bp.learn.costs or EMPTY) do shopping[#shopping + 1] = cost.key end
            for _, part in ipairs(bp.row.parts or EMPTY) do
                if part.src ~= "vendor" then shopping[#shopping + 1] = part.key end
            end
        end
        pick.shopping = shopping
    end
    pick.toolCost = toolCost
    if c.kind ~= "level" then Track(pick, made) end
    -- a carried pick's target its one craft (FRV-520): the next plan does not carry the casts its cooldown refused
    if cdCapped and carry then pick.target, pick.targetWhole = math_min(pick.target, crafted + made), nil end
    -- fewer than the amount you set: the steps line says what is short in a few words, the input's tooltip in full
    -- (FRV-154, FRV-187). Your minimum profit no longer cuts your number (FRV-188: its status icon warns instead), so
    -- only the materials and its recipe's cooldown (FRV-520) can
    if want and made < want and cdCapped then
        pick.amountNote = "one craft per cooldown"
        pick.amountWhy = string_format("Only %s can be made now: its recipe is crafted once per cooldown (%s)", Count(made),
            (FM.CooldownLine(row.craft) or ""):lower())
    elseif want and made < want then
        pick.amountNote = "no more materials on the AH at a usable price"
        pick.amountWhy = string_format("Only %s can be made now: the AH has no more materials at a usable price", Count(made))
    end
    return pick
end

-- The confidence of a vendor resell or a flip (FRV-103): buyers estimated from older records behind a first batch
-- x 0.6, stock listed by others over 4 days of buyers x 0.85
local function TradeConfidence(d, b, saturation, notes)
    local conf = 1
    if b.source == "first" and d.source == "estimated" then
        conf = conf * 0.6
        notes[#notes + 1] = "buyers estimated from older records"
    end
    if saturation > STOCK_DAYS then
        conf = conf * 0.85
        notes[#notes + 1] = string_format("%.0f days of stock listed", saturation)
    end
    return conf
end

-- Vendor resells and flips never wait; units of their item you hold do, as "Stock, wait"
local function HeldWait(row, d)
    local w = WaitInfo(row, d)
    return w and w.pays and w or nil
end

local function EvaluateVendor(c)
    local row = c.row
    local d = Demand(row.key)
    -- an amount you set for this pick in the table (FRV-154, FRV-188: P.want, what it still buys of your number): it
    -- buys that many, whatever the room, the batch, its share of the gold, the stock listed and your minimum profit say;
    -- a vendor's limited stock still holds
    local want = P.want[row.key]
    local room, noRoom = Room(row, 1, want)
    if not room then return nil, noRoom end
    local others = row.qty - (row.own or 0)
    local unit = row.vendorUnit
    local b, noBatch = Batch(row, d, row.sell * (1 - AH_CUT) - unit, Deposit8(row.key, row.sell), room, want, row.sell)
    if not b then return nil, noBatch end
    local buyers = BuyersPerDay(d, b)
    local saturation = buyers > 0 and others / buyers or 99
    if saturation > 7 and not want then return nil, "over 7 days of stock listed by others" end
    -- the units the pick sells: what you hold first, the vendor's for the rest; vendor goods at most 20% of what
    -- others list
    local units = math_min(b.batch, math_max(1, math_floor(VENDOR_LISTED_SHARE * others)))
    if units < 1 and not want then return nil, BatchShort(b, room, 1) end
    local cap = math_min(P.perPick, P.budgetLeft)
    local heldAll = HeldOf(row.key)
    local held = math_min(heldAll, math_max(0, units))
    local n = math_floor(math_min(units - held, row.offer.limited or math.huge, cap / unit))
    if want then n = math_floor(math_min(want, row.offer.limited or math.huge)) end
    if n < 1 then
        if held <= 0 then return nil, NoGold() end
        local notes = {}
        local conf = TradeConfidence(d, b, saturation, notes)
        return StockPick(c, row, held, heldAll, d, room, b, unit, conf, notes, HeldWait(row, d))
    end
    local items = n + held
    local pessSell = row.sell
    if row.usual then pessSell = math_min(pessSell, row.usual) end
    local pessProfit = pessSell * (1 - AH_CUT) - unit
    if pessProfit <= 0 and not want then return nil, "could lose money at its usual price" end
    local m = row.sell * (1 - AH_CUT) - unit
    -- the units you hold at what they cost you (FRV-134), else at the vendor's price
    local heldUnit, heldKnown = HeldUnit(row.key, held, unit)
    local all = m * items + held * (unit - heldUnit) -- what the whole pick earns (FRV-635)
    if not want and not Earns(m, unit, items, all) then
        return nil, UnderProfit(m, unit, items, all)
            .. FM.PickShareNote(n < math_min(units - held, row.offer.limited or math.huge))
    end
    -- the share that sells (FRV-441) and the length, by what they earn together (FRV-830)
    local L = FM.PickListing(c, row, d, b, items, row.sell, all / items)
    local q = L.q
    local expected = ListingExpected(items, m, L.dep, q)
    local heldPart = q * held * (unit - heldUnit)
    expected = expected + heldPart
    if expected <= 0 and not want then return nil, NoExpected(q, expected, heldPart, held, heldKnown, heldUnit) end
    local notes = {}
    local conf = TradeConfidence(d, b, saturation, notes)
    local score = expected * conf
    if score < P.minScore and not want then return nil, TooSmall(score, conf, L.hours) end
    -- offer: the vendor whose price the pick counts (its own for a limited stock)
    local pick = { key = row.key, kind = "vendor", score = score, conf = conf, listAt = row.sell, invest = n * unit,
        unitProfit = m, unitCost = unit, profitUnits = items, profitAll = all, profitNew = m * n, sellShare = q, cand = c, trial = NewTrial(), held = held, listUnits = items,
        batch = items, offer = row.offer, expected = expected * conf,
        listHours = L.hours, depositUnit = L.hours == 2 and L.dep or nil }
    if want and n < want then
        pick.amountNote = "the vendor has no more"
        pick.amountWhy = string_format("Only %s can be bought now: the vendor sells %s at a time", Count(n), Count(row.offer.limited or n))
    end
    pick.steps = { FM.VendorFlipStep(pick) }
    local list = {
        { "h", "One listing", "listing" },
        { "l", "Buy", string_format("%s at %s each", Count(n), M(unit)) },
        { "w", "Where" },
    }
    if held > 0 then
        list[#list + 1] = { "l", "You hold", string_format("%s in %s, listed with them", Count(held), (StockWhere(held, row.key, true))) }
    end
    -- (Gold needed and Expected profit: the Invest and Expected columns, FRV-547) the share that sells, short
    SellsLine(list, L, true)
    HeldLine(list, held, heldKnown, heldUnit, m + unit - heldUnit)
    list[#list + 1] = { "l", "Worst case per item", M(pessProfit) .. GREY .. "  at " .. M(pessSell) .. "|r" }
    if row.offer.limited then list[#list + 1] = { "n", "Limited stock: " .. row.offer.limited .. " at a time.", ORANGE } end
    -- Sell and Market as on the Vendor flips (FRV-68, ui/RowTips.lua)
    list[#list + 1] = { "s", "sell" }
    SellAtLeastNote(list, row.key, held, heldUnit, heldKnown, row.sell)
    if row.usual then list[#list + 1] = { "l", "Usual price", M(row.usual) .. FM.UsualDaysText(row.usualDays) } end
    pick.demand = { perDay = d.perDay, estimated = d.source == "estimated" or nil, sold72 = b.own.sold72 }
    list[#list + 1] = { "s", "market" }
    SellsLine(list, L)
    RoomLines(list, row, room, b, "buy", n)
    list[#list + 1] = { "h", "Confidence", "conf" }
    list[#list + 1] = { "c", expected } -- "85% of the expected X = Y" (FRV-547, PickTooltip)
    for _, note in ipairs(notes) do list[#list + 1] = { "n", note, ORANGE } end
    pick.reasons = list
    return pick
end

-- The levels of a ladder without its `skip` cheapest units (what earlier picks of the plan buy of the item)
local function LadderAfter(ladder, skip)
    if skip <= 0 then return ladder end
    local out = {}
    for _, level in ipairs(ladder) do
        local q = level[2]
        if skip >= q then
            skip = skip - q
        else
            out[#out + 1] = { level[1], q - skip }
            skip = 0
        end
    end
    return out
end

-- The listings of an item seen at `seen`, with the units you bought from `at` on and before that search or snapshot put
-- back at what you paid per unit (FRV-608): a plan made after the sniper bought a part of a flip sized it on the rest and
-- took the purchases off that again
function FM.LadderAsOf(ladder, key, at, seen)
    if not (FM.BoughtLevels and type(at) == "number" and type(seen) == "number" and seen > at) then return ladder end
    local bought = FM.BoughtLevels(key, at, seen)
    if not bought[1] then return ladder end
    local units, prices, out = {}, {}, {}
    for _, list in ipairs({ ladder, bought }) do
        for _, level in ipairs(list) do
            if not units[level[1]] then prices[#prices + 1] = level[1] end
            units[level[1]] = (units[level[1]] or 0) + level[2]
        end
    end
    table_sort(prices)
    for i, price in ipairs(prices) do out[i] = { price, units[price] } end
    return out
end

---------------------------------------------------------------- live listings of a flip (FRV-214)
-- A deep scan is a look at the AH minutes before you buy, and its cheapest listings go first (measured on FRV-214: of
-- the flip picks searched about 2 minutes after their scan, 13% had lost their cheap units; at the next scan, about 1.5
-- hours later, 73%). So a flip pick is judged on the listings of a full AH search of its item that is newer than the
-- snapshot when there is one (scan/Search.lua FM.live: confirmed), else on the snapshot with its confidence at most
-- 85% of what it would be (UNCONFIRMED, the 87% still there at the first search, rounded down): never 100%.

local UNCONFIRMED = 0.85
local CONFIRM_FRESH = 300 -- a confirming search counts for 5 minutes (review round 2: 28% of the cheapest listings go
                          -- within 5 to 10 minutes); at the AH the check searches each flip again after 2

-- FM.FlipLive (the live listings of others of an item newer than a snapshot), FM.FlipLadder, FM.FlipBrowseGone and
-- FM.FlipGoneWhy are in trade/Calc.lua: the Flip tab judges its rows by them too (FRV-390)

-- "18:52"
local function Clock(t)
    return date("%H:%M", t)
end

-- Units of an item this character bought since a time: commodities from trade/Cost.lua's purchase log, items sold per
-- auction from this session's buyouts (scan/Search.lua, review round 2)
local function BoughtSince(key, since)
    return (FM.BoughtSince and FM.BoughtSince(key, since or 0) or 0)
        + (FM.ItemBoughtSince and FM.ItemBoughtSince(key, since or 0) or 0)
end

-- The units a search shows at or under a price, and whether it knows them all: a partial answer (FRV-625,
-- FM.FlipPartial) knows only the listings under its dearest price, the rest of its ladder is what was known before
function FM.FlipLiveUnits(live, top)
    local n = 0
    for _, level in ipairs(type(live) == "table" and live.ladder or EMPTY) do
        if level[1] > top then break end
        n = n + level[2]
    end
    return n, not (live and live.partial) or live.upTo > top
end

-- A confirming search still counts: at most CONFIRM_FRESH old
local function Fresh(live)
    return live ~= nil and FM.Now() - live.t <= CONFIRM_FRESH
end

-- A flip pick of the plan shown against the newest search of its item (FRV-214): "confirmed" while that search, newer
-- than the snapshot the pick came from, still shows the units it buys at its prices (of others, at most its highest
-- price) or you bought them since that snapshot (review round 1: your own purchase is no "gone"; one the sniper
-- confirmed and the server has not answered yet counts too), "gone" when there are fewer, or when a browse search since
-- shows its cheapest listing above the pick's price (FRV-391, FM.FlipBrowseGone: it never confirms one); nil without
-- such a search. A partial answer counts as far as it tells (FRV-625, FM.FlipLiveUnits): the units it shows are enough,
-- or it shows every listing up to the pick's price; else the last full one decides. Also the search, the units it counts
-- and the units the pick needs. A frozen pick counts what its own plan buys and has bought (FM.FrozenFlipBought)
function FM.FlipLiveState(pick)
    if type(pick) ~= "table" or pick.kind ~= "flip" or not pick.mainTop then return nil end
    local since = pick.seenAt or 0
    local _, live = FM.FlipLadder(pick.key, since, EMPTY)
    local browse = FM.FlipBrowseGone(pick.key, since, pick.mainTop)
    if not (live or browse) then return nil end
    local need, have
    local flight = FM.SnipeInFlight and FM.SnipeInFlight(pick.key) or 0
    if pick.frozen or pick.boughtAt then
        need, have = 0, FM.FrozenFlipBought(pick, pick.key, nil, nil, flight)
        for _, b in ipairs(type(pick.buys) == "table" and pick.buys or EMPTY) do
            if b.key == pick.key then need = need + (b.ah or 0) end
        end
    else
        need = math_max(1, (pick.listUnits or 0) - (pick.held or 0))
        have = BoughtSince(pick.key, pick.seenAt) + flight
    end
    if browse and have < need then return "gone", browse, have, need end
    if not live then return nil end
    local units, known = FM.FlipLiveUnits(live, pick.mainTop)
    if not known and have + units < need then
        live = FM.FlipLive(pick.key, since)
        if not live then return nil end
        units = FM.FlipLiveUnits(live, pick.mainTop)
    end
    have = have + units
    return have >= need and "confirmed" or "gone", live, have, need
end

-- What the buy step of a flip pick adds (ui/table/PicksRow.lua's steps line): "(not confirmed yet)" until a search confirms it,
-- "(confirmed 18:52)", "" for any other pick
function FM.FlipBuyNote(pick)
    if type(pick) ~= "table" or pick.kind ~= "flip" or FM.PickDone(pick) then return "" end
    local state, live = FM.FlipLiveState(pick)
    if state == "confirmed" then
        -- an old confirmation says when it was (review round 2): away from the AH nothing confirms it again
        if Fresh(live) then return " (confirmed " .. Clock(live.t) .. ")" end
        return " (not confirmed since " .. Clock(live.t) .. ")"
    end
    if state == "gone" then return "" end
    return " (not confirmed yet)"
end

-- The tooltip note of a flip pick's live state: one line of pick.reasons, marked live (review round 2: an out of scope
-- pick gets lines put in front of its reasons, so FM.FlipSearched finds it by the mark, not by its place)
local function LiveNote(pick, state, live, have, need)
    if state == "confirmed" then
        return { "n", string_format("Confirmed by the AH search at %s: its cheap listings are there.", Clock(live.t)), GREY,
            live = true }
    elseif state == "gone" then
        -- (FRV-625: it leaves, or is cut to what is left, a second later: FM.PicksSettle)
        return { "n", string_format("Gone: the AH search at %s shows %s of its %s cheap units.", Clock(live.t),
            Count(have or 0), Count(need or 1)), "|cFFFF5555", live = true }
    end
    return { "n", string_format("Seen in the %s of %s, not confirmed yet: cheap listings go fast. While the AH is open FFM searches it within seconds; confidence at most %d%% until then.",
        pick.seenSource == "api" and "feed snapshot" or "deep scan", Clock(pick.seenAt or FM.Now()), Pct(UNCONFIRMED)), ORANGE,
        live = true }
end

-- What a Dip pick says of its wait, by the units of others under its list price (FRV-831). pick.dip = { depth, hours =
-- those units and their hours of buyers, buyers (a day), commodity, p8, p24 (pick.chance: within 48h), at = the time of
-- the AH search they were counted from (nil: the plan's own), plan = { depth, p, hours, conf, expected, score = as
-- planned, all, worst = its expected profit before the confidence and its worst case } }.
-- Sets the count and writes everything that follows from it: the wait step, the tooltip's lines marked dip ("list",
-- "sells", "size", "note"), the hours and chances (FM.FlipWait) and the Confidence: what the chance of the depth now
-- leaves of the profit the plan expected, never more than planned (a smaller depth shows its hours and chances, its
-- profit counts from the next plan on). Behind more than FLIP.DEPTH_MAX hours the rule makes no Dip (it lost there): the
-- pick says so in orange and nothing is expected of it. A pick judged before can share its tables with this one (Again
-- below): new ones are set, none is changed
function FM.SetPickDepth(pick, depth, at)
    local d = pick.dip
    local plan, most = d.plan, FM.FLIP.DEPTH_MAX
    local cell, hours, depthHours = FM.FlipWait(d.commodity, depth, d.buyers)
    pick.dip = { depth = depth, hours = depthHours, p8 = cell.p8, p24 = cell.p24, at = at, buyers = d.buyers,
        commodity = d.commodity, plan = plan }
    local over = depthHours > most
    local share = 1
    if over then
        share = 0
    elseif cell.p48 ~= plan.p and plan.all > 0 and plan.p > 0 then
        share = math_max(0, math_min(1, (plan.worst + cell.p48 / plan.p * (plan.all - plan.worst)) / plan.all))
    end
    pick.chance, pick.waitHours = cell.p48, hours
    pick.conf, pick.expected = plan.conf * share, plan.expected * share
    pick.score = plan.score * share * ((LISTING_HOURS + plan.hours) / (LISTING_HOURS + hours))
    local about = math_floor(depthHours + 0.5)
    if over then about = math_max(about, most + 1) end -- (24h 10m of buyers is over 24, not "24h")
    if type(pick.steps) == "table" and pick.steps[2] then
        pick.steps[2] = over and string_format("wait until the price is %s (%sno longer a Dip: %dh of buyers under it|r)",
                M(pick.listAt), ORANGE, about)
            or string_format("wait until the price is %s (estimated %dh, %d%% within a day; %s of others under it)",
                M(pick.listAt), hours, Pct(cell.p24), Count(depth))
    end
    local reasons, note = {}, nil
    for _, line in ipairs(pick.reasons or EMPTY) do
        if line.dip == "list" then
            line = { "l", line[2], M(pick.listAt) .. GREY .. string_format("  once the price is back, estimated %dh|r", hours),
                dip = "list" }
        elseif line.dip == "sells" then
            -- the chances come from the backtest on the author's realm: an estimate for yours (FRV-428); none was
            -- measured behind more than 24h of buyers
            line = { "l", line[2], string_format("back within 8h %s %d%%, a day %d%%, 2 days %d%%", over and "at most" or "about",
                Pct(cell.p8), Pct(cell.p24), Pct(cell.p48)) .. GREY .. " (measured on the author's realm)|r"
                .. string_format("; %s of others under it (about %dh of buyers)", Count(depth), about), dip = "sells" }
        elseif line.dip == "size" then
            line = { "n", string_format("The buy is one listing's worth: %s. Under your price stay %s of others: about %dh of buyers",
                Count(line.n), Count(depth), about), line[3], dip = "size", n = line.n }
        end
        if line.dip ~= "note" then reasons[#reasons + 1] = line end
    end
    pick.reasons = reasons
    if over then
        note = string_format("No longer a Dip: %dh of buyers under the target (%s units of others%s). A Dip waits behind %dh at most: behind more, it lost.",
            about, Count(depth), at and ", the AH search at " .. Clock(at) or "", most)
    elseif share < 1 then
        note = string_format("The AH search at %s shows %s of others under your price, %s when it was planned: the price comes back later.",
            Clock(at or FM.Now()), Count(depth), Count(plan.depth))
    end
    if note then
        local place = #reasons
        for i, line in ipairs(reasons) do
            if line.live then place = i end
        end
        table.insert(reasons, place + 1, { "n", note, ORANGE, dip = "note" })
    end
end

-- The units of others under a Dip pick's list price counted again on the AH search that confirms it (FRV-831): live,
-- have and need = FM.FlipLiveState's answer; the units it still buys of those are its own. A partial answer that ends
-- under the price (FRV-625) knows only a part: it can show more of them than known, never fewer. Returns whether the
-- pick changed. A Dip pick frozen by a build before FRV-831 has no pick.dip and keeps its numbers
function FM.FlipRecount(pick, live, have, need)
    local d = pick.flipKind == "dip" and pick.dip
    if type(d) ~= "table" or type(live) ~= "table" or type(live.ladder) ~= "table" then return false end
    local cheap = FM.FlipLiveUnits(live, pick.mainTop)
    local depth = 0
    for _, level in ipairs(live.ladder) do
        if level[1] < pick.listAt then depth = depth + level[2] end
    end
    depth = depth - math_min(cheap, math_max(0, (need or 0) - ((have or 0) - cheap)))
    if depth == d.depth then return false end
    local known = not live.partial or live.upTo >= pick.listAt or FM.FlipLive(pick.key, pick.seenAt or 0) ~= nil
    if not known and depth < d.depth then return false end
    FM.SetPickDepth(pick, depth, live.t)
    return true
end

-- A search of an item came (scan/Search.lua): a flip pick of it in the plan shown follows in place, no pass (a search is
-- no new AH data, FRV-455): confirmed (its confidence back from the unconfirmed cut) or gone (grey; it leaves a second
-- later, or stays with what is left of it, FRV-625: FM.PickGone in trade/PickState.lua). A frozen pick (FRV-404) shows
-- confirmed or gone too. Every answer that confirms a Dip counts the units of others under its price again
-- (FM.FlipRecount, FRV-831), a frozen one's too, also in its saved copy: the answers are gone after a /reload
function FM.FlipSearched(key)
    local trade = FM.trade
    if not (trade and trade.picks) then return end
    local changed = false
    for _, pick in ipairs(trade.picks) do
        if pick.kind == "flip" and pick.key == key then
            local state, live, have, need = FM.FlipLiveState(pick)
            -- the plan goes on without it on every answer that shows it gone, also one after a plan that could not
            if state == "gone" and FM.PickGone then FM.PickGone(key) end
            -- only a new answer changes anything (review round 1: a pick confirmed again plans nothing again)
            local before = pick.expected or 0
            local other = state and state ~= pick.liveState
            if other and state == "confirmed" and pick.unconfirmed and not pick.frozen then
                local function Full(p)
                    p.conf, p.score, p.expected = p.conf / UNCONFIRMED, p.score / UNCONFIRMED, p.expected / UNCONFIRMED
                end
                Full(pick)
                if pick.dip then -- (its planned numbers too: the count below starts from them)
                    pick.dip = FM.FrozenCopy(pick.dip)
                    Full(pick.dip.plan)
                end
                pick.unconfirmed = nil
            end
            local counted = state == "confirmed" and FM.FlipRecount(pick, live, have, need)
            local saved = counted and pick.frozen and FM.FrozenPickEntry(key)
            if saved and saved.pick ~= pick then FM.FlipRecount(saved.pick, live, have, need) end
            -- the plan's expected follows (review round 1); its tooltip's Confidence line reads pick.conf
            if state == "confirmed" and not (pick.extra or pick.done) and type(trade.pickExpected) == "number" then
                trade.pickExpected = trade.pickExpected + pick.expected - before
            end
            if other or counted then
                changed = true
                pick.liveState = state
                pick.gone = state == "gone" and live.t or nil
                for i, line in ipairs(pick.reasons or EMPTY) do
                    if line.live then pick.reasons[i] = LiveNote(pick, state, live, have, need) end
                end
            end
        end
    end
    if changed and FM.RefreshTable then FM.RefreshTable() end
end

-- Whether a flip's price falls today (FRV-239): judged on what stays after the flip's buy, never on the cheap listings
-- it buys, which are the minimum of every scan while they are listed (until 1.70 the median of today's scans' minimums
-- refused every dip that lasted a few scans). left = the listings of others left for it, top = the dearest unit the
-- flip buys (the Flip tab's rule on them). Falling when the cheapest listing that stays above top is under 80% of the
-- usual price, or when today's scans whose minimum was above top (a scan that shows the market under the dip: the
-- records keep only their minimum, not the ladder) had a median minimum under it. todayMins = each of today's scans'
-- minimum (Demand). Returns the reason ("price falling today: what stays after its buy starts at 7g 50s, 69% of the
-- usual price"), or nil. A field, not a local: the file's main chunk is at Lua's 200 locals
function FM.FlipFalling(left, top, usual, todayMins)
    local falling = 0.8 * usual
    local price, what
    for _, level in ipairs(left) do
        if level[1] > top then
            if level[1] < falling then price, what = level[1], "what stays after its buy starts at" end
            break
        end
    end
    if not price then
        local above = {}
        for _, minPrice in ipairs(todayMins or EMPTY) do
            if minPrice > top then above[#above + 1] = minPrice end
        end
        local today = Median(above)
        if today and today < falling then price, what = today, "today's scans above its buy were at" end
    end
    if not price then return nil end
    return string_format("price falling today: %s %s, %d%% of the usual price", what, M(price), Pct(price / usual))
end

-- A flip pick: the flip rule of the Flip tab (FM.FlipRule in trade/Calc.lua, FRV-135, FRV-279) on the listings left for
-- it, within this pick's gold (and your number). The rule sizes the buy (FRV-280): Underpriced buys whole price levels
-- and lists now under the cheapest listing that stays (FRV-172); a Buy-out buys every unit under its list price and
-- lists now; a Dip buys one listing's worth of the cheapest units with the margin and waits for the price to come back
-- at 95% of usual, its gold tied up longer (its score counts 8 / (8 + the hours), as a Stock, wait). A pick whose gold
-- does not pay for the rule's buy is none (the units it cannot buy would stay under its list price). Picks' batch and
-- room no longer cut or refuse it: they give its confidence and how many of the units you hold it lists (without sales
-- of yours the rule's one listing, not a first batch's 10: FRV-956). Expected is
-- the rule's (FM.FlipOutcome), worst case and chance with it; the Profit minimum is checked on Expected per item
local function EvaluateFlip(c)
    local row = c.row
    -- The Size section of a flip pick's tooltip (FRV-280): the flip rule's own numbers, which size its buy; Picks' batch,
    -- first batch and room do not (they would cut a Buy-out short or refuse a flip the rule's gates passed). f = the rule's
    -- row, st its signals, n the units bought, b Picks' batch (what you list), want your number (FRV-188)
    -- (local to EvaluateFlip: the main chunk is at Lua's 200 locals)
    local function SizeLines(list, row, f, st, n, b, want)
        list[#list + 1] = { "h", "Room on the AH", "room" } -- "Size" until 1.150 (FRV-547: as every pick's)
        local b8 = (st.buyers or 0) * LISTING_HOURS / 24
        list[#list + 1] = { "n", string_format("One listing sells about %s (%s of the %s buyers of 8h)", Count(f.batch),
            st.commodity and "6%" or "half", Count(b8)), WHITE }
        if want then
            list[#list + 1] = { "n", string_format("The number you set decides the buy: %s", Count(n)), WHITE }
        elseif f.kind == "buyout" then
            list[#list + 1] = { "n", string_format("The buy is every unit under your list price: %s (two listings' worth at "
                .. "most: %s). What one listing does not sell counts at half the list price", Count(n),
                Count(FM.FLIP.BUYOUT * f.batch)), WHITE }
        elseif f.kind == "dip" then
            list[#list + 1] = { "n", "", WHITE, dip = "size", n = n } -- (FM.SetPickDepth writes it)
        else
            list[#list + 1] = { "n", string_format("The buy is every cheap unit under the listing that stays: %s", Count(n)), WHITE }
        end
        list[#list + 1] = { "n", ListingNote(row.key, b.listed) }
    end

    -- Why a flip's expected profit per item is under your minimum (FRV-280): "expected 8s 95c per item (7.7%) is under your
    -- minimum profit per item, 15% = 17s 53c"
    -- (the amount, FRV-635: "it is expected to earn 45c on its 10 units, under 1g per pick")
    local function ExpectedUnderProfit(perItem, unitCost, units, total)
        if P.profit.amount then return UnderProfit(perItem, unitCost, units, total, "is expected to earn") end
        local pct = unitCost > 0 and string_format("%.1f", perItem / unitCost * 100):gsub("%.0$", "") or "0"
        return string_format("expected %s per item (%s%%) is %s", M(math_floor(perItem + 0.5)), pct, UnderProfit(perItem, unitCost))
    end
    -- FRV-248: units bought for a Dip pick of an item no longer on the Flip tab wait at the Dip's target (z) as a Stock,
    -- wait, with the rule's chance, until the price is back there or 48 hours after the plan that had the Dip pick; a
    -- commodity's shallow Dip (s) by its own pair (FRV-375)
    local e = c.dipHeld
    if e then
        local ladder = Ladder(row.key)
        local cheapest = ladder[1] and ladder[1][1] or nil
        if cheapest and cheapest >= e.z then return nil, "the price is back at the Dip's target: list them" end
        local d = Demand(row.key)
        local room, noRoom = Room(row, 1)
        if not room then return nil, noRoom end
        local price = cheapest or row.sell
        local b, noBatch = Batch(row, d, e.z * (1 - AH_CUT) - price, Deposit8(row.key, e.z), room, nil, nil, true)
        if not b then return nil, noBatch end
        local heldAll = HeldOf(row.key)
        local held = math_min(heldAll, math_max(1, b.batch))
        local buyers = BuyersPerDay(d, b)
        local notes = {}
        local conf = TradeConfidence(d, b, buyers > 0 and (row.qty - (row.own or 0)) / buyers or 99, notes)
        local untilT = e.t + 48 * 3600
        local left = math_max(1, (untilT - P.now) / 3600)
        local w = { pays = true, dip = true, U = row.usual, p = price, T = e.z, P48 = tonumber(e.p) or 0.5,
            hours = math_min(left, math_max(1, (tonumber(e.h) or left) - (P.now - e.t) / 3600)), freshUntil = untilT,
            shallow = e.s == true or nil }
        local pick, why = StockPick(c, row, held, heldAll, d, room, b, price, conf, notes, w)
        if pick then
            table.insert(pick.reasons, 2, { "n", string_format("Bought for a Dip pick of the plan at %s: the market is no Dip "
                .. "any more, so the units wait at its target until %s (%dh left), then they are ordinary stock.",
                WhenText(e.t), WhenText(untilT), math_floor(left)), GREY })
        end
        return pick, why
    end
    -- an amount you set for this pick in the table (FRV-154, FRV-188: P.want, what it still buys of your number): it
    -- buys up to that many, whatever the market's mood, its share of the gold and your minimum profit say; the flip
    -- rule's prices still hold (whole price levels listed under what stays; a dip's margin; a commodity's shallow dip
    -- its units up to 82% of usual, FLIP.SHALLOW_BUY, while your number passes its 10g gate: FRV-340, FRV-376)
    local want = P.want[row.key]
    if Yours(row.key) > 0 and not want then return nil, "you list it yourself" end
    local d = Demand(row.key)
    -- the listings of a search newer than the snapshot when there is one (FRV-214), else the snapshot's: the Flip tab's
    -- own judgement (FM.FlipLadder, trade/Calc.lua, FRV-390)
    local ladder, live = FM.FlipLadder(row.key, P.view.t, Ladder(row.key))
    -- as of the plan's moment, as your stock is (OwnedOf): what you bought since is back in it and comes off the pick's
    -- purchase instead (buysAt, FM.PickBuysLeft, FRV-608). Your number counts from when you set it (ShowSet): what you
    -- bought before that is gone from the listings it can buy
    local from = math_max(P.asOf or P.now, c.set and c.set.from == "flip" and c.set.at or 0)
    ladder = FM.LadderAsOf(ladder, row.key, from, live and live.t or P.view.t)
    -- the listings left for this pick: without the units earlier picks of the plan buy
    local left = LadderAfter(ladder, P.used[row.key] or 0)
    local st = row.st or {}
    st.floor = FM.MinListPrice and FM.MinListPrice(row.key, P.view.Get(row.key)) or 1
    st.under = row.under
    -- your max price of a flip you added (FRV-381): only the listings at or under it are bought, as under a vendor's
    -- price (the rule's st.under, on a copy: the row's signals are cached for the next pass); its buy step says "up to" it
    local capTop = P.caps and P.caps[row.key]
    if capTop and (not st.under or capTop + 1 < st.under) then st = setmetatable({ under = capTop + 1 }, { __index = st }) end
    local anyLim = want and { any = true } or nil
    -- the Flip tab's rule on them, without this pick's gold: the flip of the item now
    local whole = FM.FlipRule(left, st, anyLim)
    local kind = whole and whole.kind or row.kind
    local dip = kind == "dip"
    -- Exclude dip flips (FRV-259): no Dip buy, also of an item whose listings left for it now make a Dip; your number
    -- keeps it. A Buy-out lists now: the option does not touch it (FRV-279). Units of a Dip you hold buy nothing: they
    -- stay a Stock, wait at the Dip's target (review round 1 of PR 105)
    local dipOff = dip and P.filters.noDip and not want
    if dipOff and HeldOf(row.key) <= 0 then return nil, "dip flips are off (Exclude dip flips)" end
    -- an Underpriced flip needs the usual price to hold today: no falling price (judged on what stays after the flip's
    -- buy, FRV-239), no flood of new listings. A Buy-out and a Dip are the falling price: they passed the Dip's gates
    if kind == "under" and not want then
        local falling = FM.FlipFalling(left, whole and whole.top or row.top or 0, row.usual, d.todayMins)
        if falling then return nil, falling end
        if d.avgQty and row.qty > 2 * d.avgQty then return nil, "twice as many listed as usual" end
    end
    -- the room on the AH is no limit of a flip (FRV-280): its circulation still has to be known
    local room, noRoom = Room(row, 0, want)
    if not room then return nil, noRoom end
    local cheapest = ladder[1] and ladder[1][1] or row.top
    local heldAll = HeldOf(row.key)
    local cap = math_min(P.perPick, P.budgetLeft)
    -- a Dip's one listing (the rule's batch, its last level bought in part anyway): what you hold of the item fills it
    -- first and the Dip buys only the rest, so a Dip you hold already waits as a Stock, wait (review round 1 of PR 102).
    -- Underpriced and a Buy-out buy whole price levels: what you hold goes with them and cuts nothing (FRV-280)
    local heldDip = dip and not want and whole and math_min(heldAll, whole.batch) or nil
    -- the rule within this pick's gold (or your number): its own size, whole price levels, never a buy that leaves units
    -- of others under its list price (FRV-280); the third value is the market's flip the gold did not pay for
    local f, fWhy, market
    if not dipOff and not (heldDip and whole.batch - heldDip < 1) then
        f, fWhy, market = FM.FlipRule(left, st, { maxUnits = want or (heldDip and whole.batch - heldDip) or nil,
            maxCost = not want and cap or nil, any = want and true or nil })
    end
    local sell = f and f.sell or (whole and whole.sell) or row.sell
    -- Picks' batch (FRV-103): not the size of a flip, but its confidence and the units of it you hold that go with the
    -- buy, one at least (a commodity's first batch can be under one unit: review round 1 of PR 112); "too few scans with
    -- sales of it yet" says its buyers are not known
    local b, noBatch = Batch(row, d, sell * (1 - AH_CUT) - cheapest, Deposit8(row.key, sell), room, want, nil, true)
    if not b then return nil, noBatch end
    local held = heldDip or math_min(heldAll, math_max(1, b.batch))
    local buyers = BuyersPerDay(d, b)
    local saturation = buyers > 0 and (row.qty - (row.own or 0)) / buyers or 99
    local trial = NewTrial()
    local n, cost = 0, 0
    -- a search newer than the snapshot holds no flip any more, whatever this pick could buy: gone (FRV-214; a flip
    -- that is only too big for its gold keeps the reasons below); so does a browse search since whose cheapest listing
    -- is above the market's flip (FRV-391). The reason is the Flip tab's (FM.FlipGoneWhy: units you bought yourself
    -- since the snapshot are no "gone")
    local browse = held <= 0 and whole and FM.FlipBrowseGone(row.key, P.view.t, whole.top) or nil
    if held <= 0 and ((live and not f and not whole) or browse) then
        return nil, FM.FlipGoneWhy(row.key, P.view.t, browse or live, whole and whole.top)
    end
    if f then
        n, cost = f.units, f.cost
        trial.used[row.key], trial.top[row.key] = n, capTop or f.top
    elseif not dipOff then
        -- no buy within the gold that earns the margin (an Underpriced one or a Buy-out listed under every listing that
        -- stays): what it could buy of the market's flip, for the reason
        local ref = market or whole or row
        for _, level in ipairs(left) do
            if level[1] > (ref.top or 0) then break end
            local take = want and math_min(level[2], want - n) or math_min(level[2], math_floor((cap - cost) / level[1]))
            if take <= 0 then break end
            n = n + take
            cost = cost + take * level[1]
            trial.used[row.key] = (trial.used[row.key] or 0) + take
            trial.top[row.key] = level[1]
        end
    end
    P.tried = trial -- what the flip would buy, for the reason of a later drop (FRV-133)
    local notes = {}
    local conf = TradeConfidence(d, b, saturation, notes)
    if n < 1 or not f then
        if held > 0 then
            -- what you hold at the cheapest price on the AH now, which a flip would pay for one more. Nothing is
            -- bought, so every listing of others stays: your units list under the cheapest of them, not at the
            -- flip's price above it (FRV-172)
            local under = row
            if left[1] and left[1][1] <= row.sell then
                under = setmetatable({ sell = math_max(st.floor, left[1][1] - 1) }, { __index = row })
            end
            -- units of a Dip you hold (its batch, bought for it): they wait for the price as the rule says, its target,
            -- chance and hours (review round 1 of PR 102: Picks' own wait wants a record at 95% of usual within the
            -- day, which a dip the rule takes may not have, and listed them at once at the dip price)
            local rule = whole or row
            local w = HeldWait(under, d)
            if dip and rule.kind == "dip" then
                -- shallow: a commodity's shallow Dip counts its listing by its own pair (FRV-375)
                w = { pays = true, dip = true, U = rule.U or row.usual, p = rule.rp or cheapest, T = rule.sell,
                    P48 = rule.p48 or rule.chance, hours = rule.hours, freshUntil = P.now + 48 * 3600, shallow = rule.shallow }
            elseif rule.kind == "buyout" then
                -- a Buy-out this pick's gold cannot pay for (FRV-279, review rounds 4 and 5 of PR 112): the market
                -- passed the Dip's gates, so what you hold waits at the Dip's target as a Dip would, behind every unit of
                -- others under it (the cheap ones and thin listings the Buy-out lists under), its cell by that depth;
                -- over 24 hours of buyers no Dip waits (the rule's DEPTH_MAX), Picks' own wait stays
                local F = FM.FLIP
                local U = rule.U or row.usual
                local T = math_floor(F.TARGET * U)
                local depth = 0
                for _, level in ipairs(left) do
                    if level[1] >= T then break end
                    depth = depth + level[2]
                end
                local cell, hours, depthHours = FM.FlipWait(st.commodity, depth, st.buyers)
                if depthHours <= F.DEPTH_MAX then
                    w = { pays = true, dip = true, U = U, p = rule.rp or cheapest, T = T, P48 = cell.p48, hours = hours,
                        freshUntil = P.now + 48 * 3600 }
                end
            end
            return StockPick(c, under, held, heldAll, d, room, b, cheapest, conf, notes, w)
        end
        if n < 1 then return nil, NoGold() end
        if dip then return nil, "a dip pick of this gold earns no margin (" .. tostring(fWhy) .. ")" end
        -- the units of others under the list price that this pick cannot buy
        local ref = market or row
        local stay = -n
        for _, level in ipairs(left) do
            if level[1] >= ref.sell then break end
            stay = stay + level[2]
        end
        if stay < 1 then return nil, "no profit left under the cheapest listing that stays" end
        return nil, string_format("%s cheaper listing%s would stay under %s: this pick can buy %s of the %s", Count(stay),
            stay == 1 and "" or "s", M(ref.sell), Count(n), Count(stay + n))
    end
    dip = f.kind == "dip"
    local buyout = f.kind == "buyout"
    -- a buy not confirmed by a search newer than the snapshot, or by one more than 5 minutes old: never full confidence
    -- (FRV-214; a Stock pick above buys nothing and keeps its own)
    local confirmed = Fresh(live)
    if confirmed and live.partial then -- a partial answer that shows its units (FRV-625)
        local shown, known = FM.FlipLiveUnits(live, f.top)
        confirmed = known or shown >= n
    end
    if not confirmed then conf = conf * UNCONFIRMED end
    local items = n + held
    local unitCost = cost / n
    local m = sell * (1 - AH_CUT) - unitCost
    -- what you hold at what it cost you (FRV-134), else at what the flip pays per unit now: the rule's outcome counts
    -- them at the flip's price, the difference is theirs. The rule counts every unit beyond its batch (one listing) at
    -- half the list price, what you hold too (FRV-280)
    local heldUnit, heldKnown = HeldUnit(row.key, held, unitCost)
    local dep = st.deposit and st.deposit(items, sell) or nil
    local expected, worst, chance, hours = FM.FlipOutcome(f, st.commodity, dep, items, cost + held * unitCost)
    local heldPart = held * (unitCost - heldUnit)
    expected, worst = expected + heldPart, worst + heldPart
    -- the share of its listing that sells: an Underpriced flip's from the rule's row (FLIP.SELLS_UNDER, FRV-356), a
    -- Buy-out's and a Dip's FLIP.SELLS (Picks' own flat share until 1.123, the same 75% / 40%: FRV-441)
    local q = (f.kind == "under" and f.chance) or FM.FLIP.SELLS[d.commodity and "commodity" or "item"]
    if not want and ((sell * (1 - AH_CUT)) <= (trial.top[row.key] or 0) or (expected <= 0 and expected - heldPart <= 0)) then
        return nil, "no profit left after the cut and deposits"
    end
    -- what you hold at what you paid makes it none (FRV-134): that is the reason
    if expected <= 0 and not want then return nil, NoExpected(q, expected, heldPart, held, heldKnown, heldUnit) end
    -- the Profit of the Picks row (FRV-126) holds for flips on what the pick expects to earn per item, before the
    -- confidence (FRV-280: at the list price a Dip that may not come back passed it), but not for your number
    -- (FRV-188: its status warns)
    local perItem = expected / items
    if not want and not Earns(perItem, unitCost, items, expected) then
        return nil, ExpectedUnderProfit(perItem, unitCost, items, expected) .. FM.PickShareNote(market ~= nil)
    end
    local score = expected * conf * LISTING_HOURS / (LISTING_HOURS + hours)
    if score < P.minScore and not want then return nil, TooSmall(score, conf, LISTING_HOURS) end
    -- unitProfit: the expected profit per item, what the status checks against your minimum (FM.PickStatus)
    local pick = { key = row.key, kind = "flip", flipKind = f.kind, score = score, conf = conf, listAt = sell, invest = cost,
        unitProfit = perItem, unitCost = unitCost, profitUnits = items, profitAll = expected, profitNew = perItem * n,
        sellShare = q, cand = c, trial = trial, held = held, listUnits = items, batch = items, expected = expected * conf,
        -- the sniper's dynamic price (FRV-558): every unit at the buy price x earns perItem + unitCost - x per item (what
        -- you hold counted at x too, the worst case)
        snipeDyn = { v = perItem + unitCost, other = 0, div = n },
        worst = worst, chance = chance, waitHours = hours > 0 and hours or nil, shallow = f.shallow, -- a commodity's shallow Dip (FRV-375)
        seenAt = P.view.t, seenSource = P.view.source, unconfirmed = not confirmed or nil, -- the snapshot it came from (FRV-214)
        buysAt = P.asOf or P.now, -- its purchases count from here (FM.PickBuysLeft, FRV-608), as a craft's planAt
        liveState = confirmed and "confirmed" or nil }
    if want and n < want then
        pick.amountNote = "no more available for flipping"
        pick.amountWhy = string_format("Only %s can be bought now: more would leave cheaper listings under the list price or "
            .. "earn no margin", Count(n))
    end
    pick.steps = { string_format("buy %s up to %s", Count(n), M(trial.top[row.key])) }
    -- a Dip lists once the price is back (Evaluate adds the list step); a Buy-out and Underpriced list now. What it says
    -- of its wait is written by FM.SetPickDepth below, again when an AH search counts its depth anew (FRV-831)
    if dip then
        pick.steps[2] = "wait"
        pick.dip = { buyers = st.buyers or 0, commodity = st.commodity and true or nil, plan = { depth = f.depth, p = chance,
            hours = hours, conf = conf, expected = pick.expected, score = score, all = expected, worst = worst } }
    end
    pick.mainKey = row.key -- Shift-click and the row menu snipe its units at the plan's highest price
    pick.mainTop = trial.top[row.key]
    pick.buys = AHBuys(trial)
    pick.snipeDyn.spend = FM.PickAHSpend(pick.buys)
    local overOne = items > (f.batch or items)
    local strategy = (dip and "  the price is under usual and comes back")
        or (buyout and f.thin and "  a thin market: its units at 40% of usual or under, listed now")
        or (buyout and "  the price is under usual: every unit under your price, listed now")
        or "  cheap listings under the price that stays"
    pick.reasons = {
        { "h", "One listing", "listing" },
        { "l", "Strategy", FM.FLIP.NAME[f.kind] .. GREY .. strategy .. "|r" },
        { "l", "Buy", string_format("%s up to %s", Count(n), M(trial.top[row.key])) },
    }
    if held > 0 then
        pick.reasons[#pick.reasons + 1] = { "l", "You hold", string_format("%s in %s, listed with them", Count(held),
            (StockWhere(held, row.key, true))) }
    end
    HeldLine(pick.reasons, held, heldKnown, heldUnit, m + unitCost - heldUnit)
    SellAtLeastNote(pick.reasons, row.key, held, heldUnit, heldKnown, sell)
    -- grouped as every pick's (FRV-547): One listing, Market, Room on the AH, Confidence; Gold needed, Expected profit
    -- and Expected per item are the Invest and Expected columns
    for _, line in ipairs({
        -- listed now: the cheapest listing of others that stays after the buy, and the units up to the next real price
        -- level; a Dip: once the price is back
        { "l", "List at", dip and "" or M(sell) .. GREY .. "  " .. FM.FlipNextText(f) .. "|r", dip = dip and "list" or nil },
        { "l", "Sells", dip and "" or (overOne and string_format("about %d%% of one listing (%s) in 8h", Pct(chance), Count(f.batch))
            or string_format("about %d%% of %s in 8h", Pct(chance), Count(items))), dip = dip and "sells" or nil },
        { "l", "Worst case", M(worst) .. GREY .. (dip and "  the price does not come back"
            or ("  what does not sell, later at 85%" .. (overOne and "; beyond one listing at half" or ""))) .. "|r" },
        { "l", "Profit per item", M(m) .. GREY .. "  at the list price|r" },
        { "h", "Market", "market" },
        { "l", "Usual price", M(row.usual) .. FM.UsualDaysText(row.usualDays) .. GREY .. "  the lower of 72h and 7 days|r" },
        { "l", "Today", d.todayMedian and M(d.todayMedian) or "?" },
        { "l", "Buyers", d.perDay and string_format("%s per day", Count(d.perDay)) or "?" },
    }) do pick.reasons[#pick.reasons + 1] = line end
    SizeLines(pick.reasons, row, f, st, n, b, not (c.set and c.set.pin) and want)
    -- its own section (FRV-546), so Market off does not hide the confidence and the notes on it
    pick.reasons[#pick.reasons + 1] = { "h", "Confidence", "conf" }
    pick.reasons[#pick.reasons + 1] = { "c", expected } -- "85% of the expected X = Y" (FRV-547, PickTooltip)
    -- why it lists under the cheapest listing that stays, and what the AH search says of its buy (FRV-214)
    local capText = FM.FlipCapText and FM.FlipCapText(f)
    if capText then pick.reasons[#pick.reasons + 1] = { "n", capText, GREY } end
    pick.reasons[#pick.reasons + 1] = LiveNote(pick, confirmed and "confirmed" or nil, live)
    for _, note in ipairs(notes) do pick.reasons[#pick.reasons + 1] = { "n", note, ORANGE } end
    if dip then FM.SetPickDepth(pick, f.depth) end
    return pick
end

---------------------------------------------------------------- the pass

-- Why a way to learn a recipe is beyond the Picks filters' limits: "needs level 45, you are 43 (Over character
-- level is off)", "needs skill 300, you have 280 (Over skill level cap is 10)"; another character's recipe (FRV-12,
-- who = its name) at its skill and level: "Bankalt has 280", "Bankalt is 43"
local function LimitReason(e, skill, level, who)
    local F = P.filters
    local maxSkill, maxLevel = FM.RecipeLimits(F, skill, level)
    local bits = {}
    if e.req > maxSkill then
        bits[#bits + 1] = string_format("needs skill %d, %s %d (%s)", e.req, who and (who .. " has") or "you have", skill,
            F.overSkill and string_format("Over skill level cap is %d", F.overSkillCap) or "Over skill level is off")
    end
    if e.level > maxLevel then
        bits[#bits + 1] = string_format("needs level %d, %s %d (%s)", e.level, who and (who .. " is") or "you are", level or 0,
            F.overLevel and string_format("Over character level cap is %d", F.overLevelCap) or "Over character level is off")
    end
    return table_concat(bits, "; ")
end

-- The cheapest way to learn a recipe with a known price and a known skill requirement: one you can learn now
-- ("learn": your skill and your character level reach it), else one within the Picks filters' "Over skill level" and
-- "Over character level" caps ("level": information only, FRV-89, FRV-91; an unknown level counts as none). A way
-- that asks for a reputation you do not have (FRV-325) is taken only when no other way fits and "Over reputation
-- level" is checked (unchecked by default: "needs Honored with Timbermaw Hold (you are Friendly)"), so a recipe that
-- another vendor or a pattern on the AH teaches without it is learned there. The skill and level are those of the
-- recipe's character (FRV-12: another character's as ForeverArtisan and its last login saved them). A vendor paid in
-- items counts at their price on the market (FRV-533, row.learnPrices); one paid in something without a price
-- (Merchant's Favor) and a pattern that only drops (FRV-535) are no way to plan with, the reason names them.
-- Returns it, or nil and why none fits
local function Learnable(row)
    local skill = tonumber(row.craft.skillNow) or 0
    -- another character's level as last saved, nil when not known (no limit then, as on Craft and Learn)
    local level = P.level
    if row.craft.other then level = row.craft.charLevel end
    local maxSkill, maxLevel = FM.RecipeLimits(P.filters, skill, level)
    local now, later, blocked, lockedNow, lockedLater, unpriced
    for _, route in ipairs(row.craft.learn or EMPTY) do
        local price = FM.LearnRoutePrice(row, route)
        if route.kind == "ah" then
            local ladder = Ladder(route.key)
            price = ladder[1] and ladder[1][1]
        end
        if not price and (route.costs or route.kind == "drop") then unpriced = unpriced or route end
        if price and route.req and not route.est then
            local e = { price = price, req = route.req, level = route.level or 0, ah = route.kind == "ah",
                pattern = route.kind == "ah" and route.key or nil,
                where = route.kind == "ah" and "pattern on the AH" or (route.where or "?"),
                repNeed = FM.RouteRepLocked and FM.RouteRepLocked(row.craft, route) or nil,
                barter = route.kind == "vendor" and route.barter or nil, -- your Bartering on its price (FRV-477)
                -- the items it is paid in (FRV-533)
                costs = route.costs, paidIn = route.costs and FM.RouteCostsText(route) or nil,
                route = route } -- where its character goes for it (FRV-622, FM.SortCrafters)
            if e.req <= skill and (not level or e.level <= level) then
                if e.repNeed then
                    if not lockedNow or price < lockedNow.price then lockedNow = e end
                elseif not now or price < now.price then
                    now = e
                end
            elseif e.req <= maxSkill and e.level <= maxLevel then
                if e.repNeed then
                    if not lockedLater or price < lockedLater.price then lockedLater = e end
                elseif not later or price < later.price then
                    later = e
                end
            elseif not blocked or e.req + e.level < blocked.req + blocked.level then
                blocked = e -- the nearest one names the limit
            end
        end
    end
    local best = now or later
    if not best and P.filters.overRep then best = lockedNow or lockedLater end
    if not best then
        local locked = lockedNow or lockedLater
        if locked then return nil, "needs " .. FM.RepNeedText(locked.repNeed) end
        if blocked then return nil, LimitReason(blocked, skill, level, FM.CraftOtherChar(row.craft)) end
        if unpriced then return nil, FM.UnpricedRouteText(row.craft, unpriced) end
        return nil, "recipe price or skill requirement not known yet"
    end
    best.skill, best.charLevel = skill, level
    best.kind = (best == now or best == lockedNow) and "learn" or "level"
    return best
end

-- The Blueprint of a crafting station you lack (FRV-454), for Tools and Candidates: only with "Include not learned
-- crafting stations" checked; the Camping recipe of the craft's character that makes the station (P.campRows), not
-- learned, its materials priced, and one you can learn now (Learnable: your skill, character level and reputation, the
-- skill rules of FRV-362 on the Blueprint's own requirement; one only within the caps is none). Returns { price, mats,
-- cost, learn, row, name }: the Blueprint's price, one station's materials, the charge a pick pays (the Blueprint over
-- LEARN_DAYS, as a recipe to learn, and the materials), the way to learn it, its row and the station's name; else nil.
-- A function of FM, not a local: the file's main chunk is at Lua 5.1's 200 locals
function FM.PicksBlueprintOf(s, craft)
    if not (P.filters and P.filters.stations) then return nil end
    local row = FM.PicksCampRow(s, craft)
    if not row or row.learned or row.missing or not row.cost then return nil end
    local l = Learnable(row)
    if not (l and l.kind == "learn") then return nil end
    local mats = row.cost / FM.CraftYield(row.craft)
    return { price = l.price, mats = mats, cost = l.price / LEARN_DAYS + mats, learn = l, row = row, name = s.name }
end

-- What a crafting station you have none of costs a pick (FRV-740): the cheaper of one on the AH and, when the craft's
-- character learned its Blueprint, the materials of its recipe. Returns the price, "buy" or "craft" and the AH's price
-- (nil: none there); nil when neither has a price. One whose Blueprint you could still learn is FM.PicksBlueprintOf's
function FM.PicksStationPrice(s, craft)
    local level = s.key and Ladder(s.key)[1]
    local top = level and level[1] or nil
    local row = s.learned and FM.PicksCampRow(s, craft)
    local mats = row and row.learned and not row.missing and row.cost or nil
    if mats and (not top or mats < top) then return mats, "craft", top end
    if top then return top, "buy", top end
    return nil
end

-- The row of the Camping recipe that makes a station, of the craft's character (P.campRows), or nil
function FM.PicksCampRow(s, craft)
    if not (P.campRows and type(s) == "table" and type(craft) == "table") then return nil end
    return P.campRows[tostring(craft.char) .. "|" .. tostring(s.key)]
end

-- The Camping recipes, learned or not, by character and station (P.campRows, FM.PicksCampRow's table), from
-- the pass's crafts (out.crafts). Every pass that judges a craft builds it (FRV-463): Candidates for the plan,
-- FM.RemakePick for an edited pick out of scope and FM.PreviewPick for "Add item to Picks...", so these take a
-- station's Blueprint or recipe as the plan does. A function of FM, not a local: the main chunk is at Lua 5.1's 200 locals
function FM.PicksCampRows(out)
    P.campRows = {}
    FM.EachCrafterRow(type(out) == "table" and out.crafts or EMPTY, function(row)
        if row.craft.camping then P.campRows[tostring(row.craft.char) .. "|" .. row.key] = row end
    end)
end

-- "Exclude already listed items" (FRV-89; four thresholds since 1.107, FRV-389): your listings of the item (all your
-- characters, as the room on the AH counts them, Yours) reach every threshold in use (P.listedOn: its box
-- in the Picks filters, FRV-587): units, their value at your listing prices, a share of the row's C/8h and of its C/24h (the table's own
-- numbers, sold12 x 8 / 12 and sold12 x 2, not rounded: X% of C/24h is 3X% of C/8h). A share threshold of a row whose
-- circulation is not known (no sold12) is not reached: the room refuses the item then, with its own reason; with C = 0
-- any listing reaches it (listed x 100 >= X x C, no division). No threshold in use: any listing. A threshold not in use
-- is ignored whatever its stored value. Returns why, naming the item's numbers and the thresholds that left it out, or nil
local function ListedOut(row)
    local F, on = P.filters, P.listedOn
    if not F.noListed then return nil end
    local n = Yours(row.key)
    if n <= 0 then return nil end
    local e = P.listings[row.key]
    -- the value of the units still counted: the average of what you listed them at; the lowest threshold (1c) holds
    -- for any listing, also one whose price is not known (a bid only auction no post tells about)
    local value = (e and e.value and e.n > 0) and e.value * n / e.n or 0
    local sold12 = type(row.sold12) == "number" and row.sold12 or nil
    local shares = { { on = on.share8, pct = F.listedShare8, circ = sold12 and sold12 * 8 / 12, name = "C/8h" },
        { on = on.share24, pct = F.listedShare24, circ = sold12 and sold12 * 2, name = "C/24h" } }
    if on.count and n < F.listedCount then return nil end
    if on.value and F.listedValue > 1 and value < F.listedValue then return nil end
    -- a share is reached at exactly X% too (the small term: C/8h = sold12 x 8 / 12 is seldom exact in floating point)
    for _, t in ipairs(shares) do
        if t.on and (not t.circ or n * 100 < t.pct * t.circ - 1e-6) then return nil end
    end
    -- the item's numbers and the thresholds in use (a count of 1 and a value of 1c are reached by any listing: unnamed)
    local bits, from = { string_format("you list %s already", Count(n)) }, {}
    if on.count and F.listedCount > 1 then from[#from + 1] = string_format("%s units", FM.FormatCount(F.listedCount)) end
    if on.value and F.listedValue > 1 then
        bits[#bits + 1] = "worth " .. M(value)
        from[#from + 1] = M(F.listedValue) .. " worth"
    end
    for _, t in ipairs(shares) do
        if t.on then
            if t.circ <= 0 then
                bits[#bits + 1] = string_format("its %s is 0", t.name)
            else
                -- reached, so at least the threshold's whole percent (the small term keeps 15.0 from showing as 14%)
                bits[#bits + 1] = string_format("%d%% of its %s", math_floor(n * 100 / t.circ + 1e-6), t.name)
            end
            from[#from + 1] = string_format("%d%% of %s", t.pct, t.name)
        end
    end
    return string_format("%s (Exclude already listed items%s)", table_concat(bits, ", "),
        from[1] and (": from " .. table_concat(from, " and ")) or "")
end

-- A craft or a recipe to learn (FRV-748) whose price now is at most 95% of the usual one, which has a price on all 7 days
-- (FRV-781), and that would earn your minimum profit per item (FRV-126) listed at 95% of the usual price: a wait may make
-- it a pick although it earns too little now (WaitInfo says whether it does)
local function MayWait(row)
    if not (row.usual and row.sell and row.cost) or not FM.UsualFullWeek(row)
        or (row.capped or row.sell) > WAIT_TABLE.SHALLOW * row.usual then
        return false
    end
    local unit = row.cost / FM.CraftYield(row.craft) -- per unit at the average yield (FRV-412)
    return Earns(math_floor(TARGET * row.usual) * (1 - AH_CUT) - unit, unit)
end

-- A craft row of the table earns too little for a pick now: no known profit, or under the Profit of the Picks row
-- (FRV-126). Its size is not known yet, so the amount per pick (FRV-635) leaves out only one that earns nothing; the
-- evaluator checks the pick's total once it is sized
local function TooLittle(row)
    local makes = FM.CraftYield(row.craft) -- per unit at the average yield (FRV-412)
    return not row.profit or not Earns(row.profit / makes, row.cost / makes)
end

-- Break: called between two rows by a plan, which goes on in the next frame there (FM.PlanBreak, FRV-570). only: the items
-- to make candidates for, { [key] = true } (a light pass, FRV-768), nil: every row's
local function Candidates(out, why, Break, only)
    Break = Break or function() end
    local function Rows(rows)
        if not only then return rows or EMPTY end
        local mine = {}
        for _, row in ipairs(rows or EMPTY) do
            if only[row.key] then mine[#mine + 1] = row end
        end
        return mine
    end
    local list = {}
    local OUT_OF_SCOPE = "a recipe of another of your characters (Character)"
    -- Picks' Rarities (FRV-278): an item of an unchecked quality is no candidate (the crafted, resold or listed item;
    -- materials of any quality are still bought). A pick you set stays (SetCandidate, whatever the filters say)
    local function RarityOut(key)
        local hidden, quality = FM.TableRarityHidden("picks", key)
        if hidden then why[key] = string_format("%s items are hidden (Rarities)", FM.RarityName(quality)) end
        return hidden
    end
    -- Why a recipe is under the Skill up of Picks' filters (FRV-291): "green at your skill 250 (Skill up: Yellow and
    -- up)"; a local of this function, as the file's main chunk is at Lua 5.1's 200 locals
    local function SkillUpWhy(craft)
        local level, skill = FM.SkillUpLevel(craft)
        local want = P.filters.skillUp or 0
        local option = string_format("Skill up: %s%s", FM.SKILL_UP_NAMES[want] or "?", want < 3 and " and up" or "")
        -- another character's recipe (FRV-12): "at Bankalt's skill 250"
        local whose = FM.CraftOtherChar(craft)
        whose = whose and (whose .. "'s") or "your"
        if level == FM.SKILL_UP_RED then return string_format("not learnable at %s skill %d yet (%s)", whose, skill or 0, option) end
        if not level then return string_format("its skill-up color is not known (%s)", option) end
        -- the highest skill (FRV-380): no recipe gives a skill-up any more
        if skill and skill >= FM.PROFESSION_MAX_SKILL then
            return string_format("no more skill-ups at %s skill %d, the max (%s)", whose, skill, option)
        end
        return string_format("%s at %s skill %d (%s)", string.lower(FM.SKILL_UP_NAMES[level] or "?"), whose, skill or 0, option)
    end
    -- whether a crafting station is on the AH (FRV-407): the plan can buy it, whatever Include not learned crafting
    -- stations says
    local function OnAH(s)
        return s.key ~= nil and Ladder(s.key)[1] ~= nil
    end
    -- the first station the plan buys for a recipe (FRV-407): you lack it, your skill can place it, one is on the AH; or
    -- you learned its Blueprint and have none, and one can be bought or crafted (FRV-740)
    local function BuyStation(craft)
        for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft, nil, not P.ownStock) or EMPTY) do
            if not s.have and s.gap == 0 and OnAH(s) then return s end
            if s.learned and s.own <= 0 and not s.placed and FM.PicksStationPrice(s, craft) then return s end
        end
        return nil
    end
    -- the Camping recipes, by character and station (FRV-454: FM.PicksBlueprintOf, FRV-740: FM.PicksStationPrice)
    FM.PicksCampRows(out)
    -- every station a recipe lacks with none on the AH comes from its Blueprint (FRV-454): then the plan may learn it
    -- and craft the station (Tools), so the recipe is no information only (FRV-407) but a candidate; EvaluateCraft
    -- says when the Blueprint does not pay off with it
    local function BlueprintsCover(craft)
        local any = false
        for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft, nil, not P.ownStock) or EMPTY) do
            if not s.have and s.gap == 0 and not OnAH(s) then
                if not FM.PicksBlueprintOf(s, craft) then return false end
                any = true
            end
        end
        return any
    end
    -- Who lists units of a craft's item that nothing is crafted of (a Stock pick): the character judged, else with "All
    -- characters" the logged-in one; nil when neither holds any (FRV-622)
    local function Holder(row, foreign)
        local own = foreign and P.char or (row.craft.other and row.craft.char) or P.me
        for k = 1, 2 do
            if k == 2 and P.char ~= FM.CHAR_ALL then break end
            local who = k == 1 and own or P.me
            FM.PicksHolder(who)
            if HeldOf(row.key) > 0 then return who end
        end
        return nil
    end
    -- A learned craft that earns too little at the AH's material prices while you hold all the materials of at least one
    -- craft of it (FRV-782): kept for a second look that counts them at what they bring sold back (EvaluateKind), when the
    -- filters let it be crafted. Returns why it is no pick at the AH's prices (the reason when the look finds nothing held
    -- any more), or nil: then it is judged as without them, a carried pick with nothing held too
    local function HeldLook(row, foreign, stationsOk)
        local craft = row.craft
        if not row.learned or foreign or P.noStock or P.filters.noCraft or not stationsOk or not FM.CraftInProf(craft, P.prof)
            or ((P.filters.skillUp or 0) > 0 and not FM.SkillUpPasses(craft, P.filters.skillUp)) then
            return nil
        end
        FM.PicksHolder(craft.other and craft.char or nil)
        P.heldOnly = true
        local ok, plan = pcall(PlanCraft, row, math.huge, craft.makes or 1, nil, true, 0, 0)
        P.heldOnly = nil
        if not ok then error(plan, 0) end
        if plan.runs < 1 then return nil end
        local makes = FM.CraftYield(craft)
        return UnderProfit((row.profit or 0) / makes, row.cost / makes)
    end
    -- One character's craft or recipe judged by Picks' filters at its own skill, level and reputation: its candidate, or
    -- nil and why. foreign: none of the characters that count has the recipe (the character dropdown, FRV-622): only
    -- units of its item the character chosen holds, a Stock pick
    local function Judge(row, foreign)
        local listedWhy = ListedOut(row)
        local holder = Holder(row, foreign)
        local heldLook -- (FRV-782) the craft earns too little, but you hold its materials
        -- its crafting stations (FRV-362): whether the Picks filters let them count (else why not), the first one over
        -- your skill that they let count, and (FRV-407) the first you lack with none on the AH that they let count; one
        -- on the AH counts whatever they say
        local stationsOk, stationWhy, stationOver, stationNone = true, nil, nil, nil
        if FM.StationsPass then
            stationsOk, stationWhy, stationOver, stationNone = FM.StationsPass(row.craft, P.filters, nil, OnAH)
        end
        -- one with none on the AH that its Blueprint can make (FRV-454): the recipe is a candidate (blueprintNone)
        local viaBlueprint = stationNone and not stationOver and BlueprintsCover(row.craft) and stationNone or nil
        if viaBlueprint then stationNone = nil end
        -- units you hold of a recipe whose station is over your skill (or, FRV-407, not on the AH) stay a Stock pick, as
        -- with the options off (review round 1): listing them needs no station; the reason names what the station lacks
        local overStock = holder and (stationOver and string_format("needs %s %d for %s (you have %d)",
            stationOver.prof or "?", stationOver.req or 0, FM.StationName(stationOver.name), stationOver.skill or 0)
            or stationNone and string_format("needs %s: none on the AH now", FM.StationName(stationNone.name))) or nil
        if FM.IsExcluded(row.key) then
            return nil, "excluded"
        elseif RarityOut(row.key) then
            return nil, why[row.key]
        elseif P.filters.noCraft and (not holder or (P.filters.noVendor and P.filters.noFlip)) then
            -- Exclude crafting (FRV-209): no craft, wait or recipe to learn; units you hold stay a Stock pick (below),
            -- unless every kind is excluded: then the plan is empty (review round 5)
            return nil, "crafting is off (Exclude crafting)"
        elseif row.craft.specNeed then
            -- a recipe of a specialization you have not chosen can't be learned yet (FRV-110, FRV-536)
            return nil, string_format("needs the %s specialization", FM.SpecFullName(row.craft.specNeed))
        elseif listedWhy then
            return nil, listedWhy
        elseif not row.sell then
            return nil, "no price to sell at"
        elseif row.missing or not row.cost or not row.parts then
            return nil, "a material has no price"
        end
        if TooLittle(row) then heldLook = HeldLook(row, foreign, stationsOk and not stationOver and not stationNone) end
        -- (FRV-792) units you still hold of a craft a plan made from held materials alone: their listing stays the pick
        -- once no materials are left for another one
        local finished = holder and row.learned and not foreign and P.soldBack[row.key] ~= nil
        if TooLittle(row) and not heldLook and not finished and not MayWait(row) then
            local makes = FM.CraftYield(row.craft)
            return nil, UnderProfit((row.profit or 0) / makes, row.cost / makes)
        elseif not FM.CraftInProf(row.craft, P.prof) then
            -- the profession dropdown limits crafts and recipes only, vendor resells and flips stay
            return nil, "another profession is chosen in the table"
        elseif foreign then
            -- the character dropdown (FRV-622)
            if holder then return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = OUT_OF_SCOPE } end
            return nil, OUT_OF_SCOPE
        elseif P.filters.noCraft then
            -- Exclude crafting keeps what you hold of it (review round 3): a Stock pick lists it, nothing is made or learned
            return { kind = "craft", row = row, stockOnly = true, stockOf = holder }
        elseif (P.filters.skillUp or 0) > 0 and not FM.SkillUpPasses(row.craft, P.filters.skillUp) then
            -- Skill up (FRV-291): a recipe under the color chosen makes no craft, wait, learn or level pick; units of it
            -- you hold can still be a Stock pick, as with Exclude crafting (listing them crafts nothing)
            local skillWhy = SkillUpWhy(row.craft)
            if holder then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = skillWhy }
            else
                return nil, skillWhy
            end
        elseif not stationsOk then
            -- a crafting station you do not have that the filters do not let count (FRV-362): no craft, wait, learn or
            -- level pick; units of it you hold can still be a Stock pick (listing them needs no station)
            if holder then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = stationWhy }
            else
                return nil, stationWhy
            end
        elseif row.learned and (stationOver or stationNone) then
            -- a station that asks for more skill than yours, within the cap (FRV-362), or one you lack with none on the
            -- AH while Include not learned crafting stations is checked (FRV-407): information only, as a recipe to level
            -- for; no gold of the plan (units of it you hold: their Stock pick)
            if overStock then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = overStock }
            else
                return { kind = "level", row = row, learnCost = 0, station = stationOver, none = stationNone }
            end
        elseif finished and TooLittle(row) and not heldLook and not MayWait(row) then
            local makes = FM.CraftYield(row.craft)
            return { kind = "craft", row = row, stockOnly = true, stockOf = holder,
                stockWhy = UnderProfit((row.profit or 0) / makes, row.cost / makes) }
        elseif row.learned then
            -- too little now, but listed later at 95% of its usual price it would earn: only a wait can make it a pick.
            -- buyStation: the station the plan buys for it (FRV-407: picks that need the same one share it)
            -- blueprintNone (FRV-454): a station it lacks with none on the AH comes from its Blueprint
            -- heldLook, heldOnly (FRV-782): judged from the materials you hold too, or (no wait could earn) from them alone;
            -- that look buys no station
            local heldOnly = heldLook and not MayWait(row) or nil
            return { kind = "craft", row = row, dipOnly = TooLittle(row) or nil,
                buyStation = not heldOnly and BuyStation(row.craft) or nil, blueprintNone = viaBlueprint,
                heldLook = heldLook, heldOnly = heldOnly, holder = holder }
        elseif not P.filters.learn then
            return nil, "recipes to learn are off (Include not learned recipes)"
        elseif row.craft.camping and not P.filters.stations then
            -- a Camping recipe (a crafting station's Blueprint, FRV-454) is learned only with its filter checked
            return nil, "a crafting station's Blueprint (Include not learned crafting stations)"
        else
            local l, notWhy = Learnable(row)
            -- a recipe to level for keeps the station as information (FRV-407): no Blueprint for it
            if l and l.kind == "level" and viaBlueprint then
                stationNone, viaBlueprint = viaBlueprint, nil
                overStock = overStock or (holder and string_format("needs %s: none on the AH now",
                    FM.StationName(stationNone.name))) or nil
            end
            if l and overStock then
                return { kind = "craft", row = row, stockOnly = true, stockOf = holder, stockWhy = overStock }
            elseif l then
                -- a station over your skill (FRV-362), or one with none on the AH (FRV-407), makes a recipe you could learn
                -- now information only too
                local info = stationOver or stationNone
                return { kind = info and "level" or l.kind, row = row, dipOnly = TooLittle(row) or nil, learnCost = l.price, req = l.req,
                    skill = l.skill, level = l.level, charLevel = l.charLevel,
                    where = l.where, ah = l.ah, pattern = l.pattern, repNeed = l.repNeed, barter = l.barter,
                    costs = l.costs, paidIn = l.paidIn, station = stationOver,
                    none = stationNone, buyStation = not info and l.kind ~= "level" and BuyStation(row.craft) or nil,
                    blueprintNone = viaBlueprint, route = l.route, holder = holder }
            else
                return nil, notWhy
            end
        end
    end
    -- One candidate per product (FRV-622): of the characters that count those whose own numbers pass, a craft one of them
    -- knows before a recipe to learn, then units to list, then a recipe to level for; the first in their order
    -- (FM.SortCrafters) crafts or learns it, the others are named with it (crafters). Returns it, or nil and why none is
    local function Crafted(base)
        local rows = FM.CrafterRows(base, P.char)
        local best, group, byRow, first, stock = nil, {}, {}, nil, nil
        local function Take(row, foreign)
            local c, notWhy = Judge(row, foreign)
            -- a recipe not learned that earns too little now is a candidate only to learn it and wait (FRV-748): none to
            -- level for, and the units held of it are no Stock pick, as before
            if c and not row.learned and c.kind ~= "learn" and TooLittle(row) then
                local makes = FM.CraftYield(row.craft)
                c, notWhy = nil, UnderProfit((row.profit or 0) / makes, row.cost / makes)
            end
            if c then
                -- (a craft judged from held materials alone, FRV-782, after every other use of the item: the look may
                -- give no pick, and then nothing else may be lost for it)
                local tier = c.heldOnly and 5 or c.stockOnly and 3 or (c.kind == "craft" and 1 or c.kind == "learn" and 2 or 4)
                if tier == 3 then stock = stock or c end
                if not best or tier < best then best, group = tier, {} end
                if tier == best then group[#group + 1], byRow[row] = row, c end
            else
                first = first or notWhy
            end
        end
        for _, row in ipairs(rows) do
            if not row.craft.later then Take(row, false) end
        end
        -- the character chosen has no craft of it, but another one knows the recipe: the units it holds stay a Stock
        -- pick, whether or not it has the recipe still to learn (review round 1 of PR 231)
        if best ~= 1 and best ~= 3 then
            local mine, others = {}, not rows[1] and { base } or FM.CrafterRows(base)
            for _, row in ipairs(rows) do mine[row] = true end
            for _, row in ipairs(others) do
                if not mine[row] and (row.learned or not rows[1]) and not row.craft.later then
                    Take(row, true)
                    break
                end
            end
        end
        local c = byRow[group[1]]
        if group[2] then
            if P.asked then P.asked.clock = true end -- (their order goes by where they are)
            local sorted, entries = FM.SortCrafters(group, function(row) return byRow[row].route end)
            -- (one who earns now, with a better yield, before one who could only wait: FRV-748)
            c = byRow[sorted[1]]
            for i, row in ipairs(sorted) do
                if not byRow[row].dipOnly then
                    c = byRow[row]
                    table.insert(entries, 1, table.remove(entries, i)) -- the Character column names the pick's one first
                    break
                end
            end
            if best ~= 3 then c.crafters = entries end
        end
        -- a recipe to learn one of them knows already: when learning it gives no pick (it does not pay back), the units
        -- held are the pick (EvaluateKind; review round 2 of PR 231)
        if best == 2 then c.orStock = stock end
        return c, not c and (first or OUT_OF_SCOPE) or nil
    end
    for _, base in ipairs(Rows(out.crafts)) do
        Break()
        local c, notWhy = FM.PicksCandidate(out, base, Crafted)
        if c then
            list[#list + 1] = c
        else
            why[base.key] = notWhy
        end
    end
    FM.PicksHolder(nil) -- vendor resells and flips: the logged-in character's stock
    for _, row in ipairs(Rows(out.vendor)) do
        Break()
        local listedWhy = ListedOut(row)
        if FM.IsExcluded(row.key) then
            why[row.key] = "excluded"
        elseif RarityOut(row.key) then
            -- the reason is set
        elseif P.filters.noVendor then
            why[row.key] = "vendor resells are off (Exclude vendor flips)"
        elseif listedWhy then
            why[row.key] = listedWhy
        elseif not row.sell or row.sell > 10 * row.vendorUnit then
            why[row.key] = "AH price over 10x the vendor price looks like an outlier"
        else
            list[#list + 1] = { kind = "vendor", row = row, kept = FM.PicksKept(out, row) }
        end
    end
    for _, row in ipairs(Rows(out.flips)) do
        Break()
        local listedWhy = ListedOut(row)
        if FM.IsExcluded(row.key) then
            why[row.key] = "excluded"
        elseif RarityOut(row.key) then
            -- the reason is set
        elseif P.filters.noFlip then
            -- Exclude AH flips (FRV-209)
            why[row.key] = "AH flips are off (Exclude AH flips)"
        elseif P.filters.noDip and row.kind == "dip" and HeldOf(row.key) <= 0 then
            -- Exclude dip flips (FRV-259, on by default): a Dip buys now and lists once the price is back. Units of it you
            -- hold buy nothing: they stay a candidate for their Stock, wait (review round 1 of PR 105)
            why[row.key] = "dip flips are off (Exclude dip flips)"
        elseif listedWhy then
            why[row.key] = listedWhy
        elseif FM.HasVariants(row.key) or FM.SuffixUnknown(row.key) then
            why[row.key] = "has \"of the ...\" variants the scan can't tell apart"
        elseif FM.FlipStale(row, P.now) then
            -- old prices (FRV-135): the cheap units are probably gone; a search of the item at the AH makes them new
            local _, _, at = FM.FlipStale(row, P.now)
            why[row.key] = string_format("its prices are from %s: too old for %s flip (a new scan or an AH search of it helps)",
                Clock(at), row.kind == "dip" and "a Dip" or (row.kind == "buyout" and "a Buy-out" or "an Underpriced"))
        else
            list[#list + 1] = { kind = "flip", row = row }
        end
    end
    -- FRV-248: units you bought for a Dip pick (R.dipWaits, RememberDips) once the item is no Flip row: a Stock, wait
    -- at the Dip's target while you hold them and the 48 hours since its plan last; bought after that plan only
    local flipRow = {}
    for _, row in ipairs(out.flips or EMPTY) do flipRow[row.key] = true end
    local dips = FM.R().dipWaits
    FM.MendDipWaits(dips)
    local me = FM.PlayerName()
    for _, e in pairs(type(dips) == "table" and not P.filters.noFlip and dips or EMPTY) do
        local key = type(e) == "table" and e.k or nil
        if type(key) == "string" and (not only or only[key]) and not flipRow[key] and e.c == me and type(e.t) == "number" and type(e.z) == "number"
            and P.now - e.t < 48 * 3600 and not FM.IsExcluded(key) and not FM.TableRarityHidden("picks", key)
            and Yours(key) <= 0 and HeldOf(key) > 0
            and (e.b or BoughtSince(key, e.t) > 0) then
            local v = P.view.Get(key) or EMPTY
            local ladder = Ladder(key)
            local row = { key = key, usual = math_floor(e.z / TARGET + 0.5), -- z is 95% of the usual price
                sell = ladder[1] and math_max(1, ladder[1][1] - 1) or e.z, qty = tonumber(v.qty) or 0,
                own = tonumber(v.own) or 0, sold12 = FM.ItemDemand(key, P.nowMinutes).sold }
            list[#list + 1] = { kind = "flip", row = row, dipHeld = e }
        end
    end
    -- an item vendors sell is no AH flip (FRV-233, FM.FlipOf), and a flip an AH search since the snapshot shows gone has
    -- no Flip row (FRV-390, trade/Calc.lua FlipRowNow): said where nothing else speaks for the item, so a vendor resell
    -- of it keeps its own reason
    local listed = {}
    for _, c in ipairs(list) do listed[c.row.key] = true end
    for _, whyOf in ipairs({ out.flipVendorWhy or EMPTY, out.flipGoneWhy or EMPTY }) do
        for key, text in pairs(whyOf) do
            if not why[key] and not listed[key] then why[key] = text end
        end
    end
    return list
end

local function EvaluateKind(c)
    -- the character whose stock it uses (FRV-622): the one that crafts it, or the one whose units a Stock pick lists
    local craft = c.row and c.row.craft
    FM.PicksHolder(c.stockOf or (craft and craft.other and craft.char or nil))
    if c.kind == "vendor" then return EvaluateVendor(c) end
    if c.kind == "flip" then return EvaluateFlip(c) end
    -- (FRV-454, review rounds 1 and 2 of PR 180) a station's Blueprint taken over one on the AH (Tools: its charge was
    -- less) that gives no pick for its payback or profit, or only the Stock pick of your units as its gold is short:
    -- judged again buying the one on the AH, kept when that gives a pick (one that crafts, over a Stock pick); never for
    -- a recipe whose other station only its Blueprint can make (blueprintNone)
    P.blueprintOverAH = nil
    -- (FRV-1003) A pick that crafts a material at a camp station which costs something, or which leaves its own crafts there too
    -- little time (FRV-1004), is judged once more buying that material (P.campNo): the better of the two stays, one that
    -- crafts before a Stock pick, then the higher score. Your own pick that crafts one nobody sells although its station does
    -- not fit (P.campForced) is judged once more with that station (P.campYes): in its steps, notes and costs
    local function Stationed(of)
        P.campTry, P.campForced = nil, nil
        local pick, why = EvaluateCraft(of)
        local no, yes = P.campTry, P.campForced
        P.campTry, P.campForced = nil, nil
        if no or yes then
            local tried, past, units = P.tried, P.pastPct, P.judged
            P.pastPct, P.campNo, P.campYes = nil, not yes and no or nil, yes
            local ok, again, againWhy = pcall(EvaluateCraft, of)
            local forced = P.campForced
            P.campNo, P.campYes, P.campTry, P.campForced = nil, nil, nil, nil
            if not ok then error(again, 0) end
            local stock, stockAgain = pick and pick.kind == "stock", again and again.kind == "stock"
            if yes and again then return again, againWhy end
            local better = again and not forced
                and (not pick or stock and not stockAgain or stock == stockAgain and again.score > pick.score)
            if better or not pick and not why then return again, againWhy end
            P.tried, P.pastPct, P.judged = tried, past, units
        end
        return pick, why
    end
    -- (FRV-635) planned past the % for the amount per pick, which its crafts did not reach: judged again by the % alone.
    -- of: the candidate, c or its Stock pick (c.orStock)
    local function Judged(of)
        P.pastPct = nil
        local pick, why = Stationed(of)
        if P.pastPct and (not pick or (pick.kind == "stock" and not of.stockOnly)) then
            P.byPct = true
            local ok, again, againWhy = pcall(Stationed, of)
            P.byPct = nil
            if not ok then error(again, 0) end
            if again then pick, why = again, againWhy end -- none again: the first reason says what it earns and why
        end
        return pick, why
    end
    -- (FRV-784) A craft whose price has risen counts at less the more of it a pick lists: none at the batch the plan would
    -- take, it is judged again for 3 units, then for 1 (FM.WEEK.TRIES, never more than before: P.judged); the first that
    -- is a pick stays, a Stock pick only until one of them crafts. None at all: the last reason, of the units that count
    -- the most, but with an amount per pick the first, as fewer units earn less of it
    local function Craft(of)
        of = of or c
        P.most, P.judged = nil, nil
        local pick, why = Judged(of)
        local units, tried = P.judged, P.tried
        local function Open() return not pick or (pick.kind == "stock" and not of.stockOnly) end
        for _, n in ipairs(units and Open() and FM.WEEK.TRIES or EMPTY) do
            n = math_max(n, of.row.craft.makes or 1) -- one craft at least
            if n < units and Open() then
                P.most = n
                local ok, again, againWhy = pcall(Judged, of)
                P.most = nil
                if not ok then error(again, 0) end
                units = n
                if again and (not pick or again.kind ~= "stock") then
                    pick, why, tried = again, againWhy, P.tried
                elseif not pick and not P.profit.amount then
                    why, tried = againWhy, P.tried
                end
            end
        end
        P.tried = tried
        return pick, why
    end
    -- (FRV-782) The look at a craft that earns too little at the AH's material prices while you hold materials of it: judged
    -- from those alone (P.heldOnly: nothing is bought), at what they bring sold back after the cut (StockValue); what you
    -- paid decides nothing. A pick only when it buys nothing (fromHeld), of at most the crafts they cover. The reason when
    -- they bring more sold back: both numbers (c.heldWhy, kept: each later look of the plan would count them again)
    local function HeldLook()
        local row = c.row
        local yield, sure = FM.CraftYield(row.craft), row.craft.makes or 1
        local function Why(under)
            if not c.heldWhy then
                local most = 500 -- crafts counted
                local plan = PlanCraft(row, math.huge, most * sure, nil, true, 0, 0)
                local brings, sells = plan.value / math_max(1, plan.runs), row.sell * (1 - AH_CUT) * yield
                c.heldWhy = string_format("You hold materials for %s: sold back they bring %s a craft, crafted %s after the cut",
                    Count(plan.runs) .. (plan.runs >= most and "+" or ""), M(brings), M(sells))
                    .. (sells > brings and "; " .. under or "")
            end
            return c.heldWhy
        end
        local function Judge()
            local one = PlanCraft(row, math.huge, sure, nil, true, 0, 0, FM.CampMats(row, c))
            if one.runs < 1 then return nil, c.heldLook end -- an earlier pick of the plan uses them
            local cost = one.value / yield
            local unit = row.sell * (1 - AH_CUT) - cost
            local w = WaitInfo(row, Demand(row.key))
            if not (w and w.pays) and not Earns(unit, cost) then return nil, Why(UnderProfit(unit, cost)) end
            P.heldLook = { cost = cost, Why = Why }
            local pick, why = Craft()
            if pick and pick.fromHeld then
                pick.soldBack = true -- judged this way again while its plan is held (FRV-768)
                table.insert(pick.reasons, 1, { "n", "Crafted from the materials you hold, counted at what they bring sold back: "
                    .. "at the AH's material prices it would not earn your minimum profit.", GREY })
                return pick
            end
            return nil, not pick and why or c.heldLook -- (one that still buys a tool or a station is none)
        end
        local was = P.heldOnly
        P.heldOnly = true
        local ok, pick, why = pcall(Judge)
        P.heldOnly, P.heldLook = was, nil
        if not ok then error(pick, 0) end
        return pick, why
    end
    -- (FRV-792) No pick of a craft a plan made from held materials alone (the look above finds none left, or they bring more
    -- sold back; no wait either): the units of it you still hold are listed, without them the reason stays
    local function Finished(pick, why)
        if pick or c.kind ~= "craft" or c.stockOnly or c.set or not P.soldBack[c.row.key] or HeldOf(c.row.key) <= 0 then
            return pick, why
        end
        local dipOnly = c.dipOnly
        c.stockOnly, c.stockWhy, c.dipOnly = true, why, nil
        local ok, held = pcall(Craft)
        c.stockOnly, c.stockWhy, c.dipOnly = nil, nil, dipOnly
        if not ok then error(held, 0) end
        return held, why
    end
    if c.heldOnly then return Finished(HeldLook()) end
    local pick, why = Craft()
    if not pick and c.heldLook then
        -- it could wait, but that gives no pick: what you hold may earn now
        local held, heldWhy = HeldLook()
        if held then return held end
        why = c.heldWhy and heldWhy or why
    end
    if (not pick or (pick.kind == "stock" and not c.stockOnly)) and P.blueprintOverAH and not c.blueprintNone
        and not P.noBlueprint then
        P.noBlueprint = true
        local ok, again, againWhy = pcall(Craft)
        P.noBlueprint = nil
        if not ok then error(again, 0) end
        if not pick or (again and again.kind ~= "stock") then pick, why = again, againWhy end
    end
    -- a recipe whose station only its Blueprint can make (FRV-454): when that gives no pick, the units of it you hold
    -- stay a Stock pick, as with none on the AH before (FRV-407: listing them needs no station; review round 1 of PR 180)
    if not pick and c.blueprintNone and c.kind ~= "level" and not c.stockOnly and HeldOf(c.row.key) > 0 then
        local kind = c.kind
        c.kind, c.stockOnly, c.stockWhy = "craft", true, why
        local ok, held, heldWhy = pcall(Craft)
        c.kind, c.stockOnly, c.stockWhy = kind, nil, nil
        if not ok then error(held, 0) end
        pick, why = held, heldWhy
    end
    -- a recipe to learn that gives no pick while another of your characters knows it (FRV-622): its units you hold are
    -- the pick, as without your own recipe (Candidates); the reason stays the recipe's when they are none either
    if not pick and c.orStock then
        c.orStock.of = c -- whose step its note out of scope names
        FM.PicksHolder(c.orStock.stockOf)
        pick = Craft(c.orStock)
    end
    return Finished(pick, why)
end

-- The deposit of a pick's listing (FRV-250): its units for its length (FRV-830): 2h (depositUnit), else 8h, as Deposit8
-- reads them (the deposits you paid, else the
-- vendor price, else the share of the price your invoices show)
local function ListingDeposit(pick)
    local n = pick.listUnits or 0
    if n <= 0 or not pick.listAt then return 0 end
    return math_floor(n * (pick.depositUnit or Deposit8(pick.key, pick.listAt)) + 0.5)
end

-- Why a pick is none when its deposit does not fit in your gold left (FRV-250); the start tells it from the others
local DEPOSIT_SHORT = "your gold left"
local function DepositShort(dep)
    return string_format("%s (%s) does not pay for it with the deposit of its listing (%s)", DEPOSIT_SHORT,
        M(math_max(0, P.goldLeft - (P.goldAhead or 0))), M(dep))
end
local function IsGoldShort(reason)
    return reason ~= nil and (reason == NoGold() or string_sub(reason, 1, #DEPOSIT_SHORT) == DEPOSIT_SHORT
        or string_sub(reason, -#" buys no more)") == " buys no more)")
end

-- Whether a candidate was refused for its share of the gold (FRV-243): too little gold, or a flip that can buy only part
-- of the cheap listings it must buy (its batch can limit that too: judged again, a larger share then does not help). By
-- the reasons' fixed starts: a reason saved in an earlier step names that step's share (review round 1 of PR 109)
local function ShareRefused(reason)
    if type(reason) ~= "string" then return false end
    return reason:find("^one pick's share %(") ~= nil or reason:find("^the plan's gold %(") ~= nil
        or string_sub(reason, 1, #DEPOSIT_SHORT) == DEPOSIT_SHORT or reason:find(": this pick can buy ", 1, true) ~= nil
        or string_sub(reason, -#" buys no more)") == " buys no more)" -- under the amount per pick (FM.PickShareNote)
end

-- A pick whose gold the plan does not hold to it: your number of a set pick (FRV-188), a recipe to level for (no gold
-- of the plan) and a carried pick with progress since its plan (its gold is spent already or due)
local function GoldFree(c, pick)
    local key = c.row and c.row.key
    if (key and P.want[key]) or c.kind == "level" or pick.kind == "level" then return true end
    local carry = key and FM.PicksCarry(c)
    return carry ~= nil and carry.keep == true
end

-- A pick's time (FRV-368, measured in FRV-366; COUNT.TIME): the seconds it takes whatever its size and the seconds that
-- grow with it. Stock and "Stock, wait": its listing, and the mails grow; a flip and a vendor resell: one item bought and
-- its listing, the mails grow; a craft (and Craft and wait): each material bought on the AH (pick.buys, vendor
-- materials none), the craft and its listing, and its crafts (cast + 0.5 s each, with the materials it crafts itself as
-- FM.CraftRowSeconds counts them; 13 s where the client does not tell the cast) and the mails grow; a recipe to learn:
-- as its craft, and the learning. The mails: one per unit of an item, 3 for a commodity (pick.commodity). c: the pick's
-- candidate (its row: the recipe)
function FM.PickSeconds(pick, c)
    local TIME = COUNT.TIME
    local units = math_max(0, tonumber(pick.listUnits) or tonumber(pick.batch) or 0)
    local mails = TIME.MAIL * (pick.commodity and TIME.COMMODITY_MAILS or units)
    if pick.kind == "stock" then return TIME.POST, mails end
    if pick.kind == "flip" or pick.kind == "vendor" then return TIME.BUY + TIME.POST, mails end
    local fixed = #(type(pick.buys) == "table" and pick.buys or EMPTY) * TIME.BUY + TIME.CRAFT + TIME.POST
    if pick.kind == "learn" then fixed = fixed + TIME.LEARN end
    local row = type(c) == "table" and type(c.row) == "table" and c.row or EMPTY
    local cast = FM.CraftRowSeconds and FM.CraftRowSeconds(row, TIME.CAST) or TIME.CAST
    return fixed, math_max(0, tonumber(pick.runs) or 0) * cast + mails
end

-- One candidate judged in the plan's state now. The minimum profit is the Picks row's Profit (FRV-126,
-- Earns in each evaluator); the settings panel's "Market table: minimum profit per item" no longer applies here.
-- P.tried: what a craft or a flip would buy, kept for a candidate that drops out (FRV-133)
local function Evaluate(c)
    P.tried = nil
    FM.TimingCount(P.timing, "evals")
    -- your max prices of a pick you added (FRV-381): Buy and EvaluateFlip read them for this candidate only
    P.caps = c.set and type(c.set.prices) == "table" and c.set.prices or nil
    local craft = c.row and c.row.craft
    local pick, reason = EvaluateKind(c)
    if not pick then return pick, reason end
    -- the deposit of its listing (FRV-250): without "Allow a budget over your gold" what a pick buys and its
    -- deposit fit in the gold the plan has left (P.goldLeft: your gold less what the picks before it buy and their
    -- deposits; less too what your set picks still to come need with their deposits, P.goldAhead, review round 2 of
    -- PR 108), so a plan of 100% never needs more gold than you have when you post. A pick over it is judged again with
    -- that much less gold; none when it still does not fit
    local dep = ListingDeposit(pick)
    local room = P.goldLeft - (P.goldAhead or 0)
    if dep > 0 and (pick.invest or 0) + dep > room and not GoldFree(c, pick) then
        local perPick, left = P.perPick, P.budgetLeft
        P.perPick = math_max(0, math_min(perPick, room - dep))
        P.budgetLeft = math_max(0, math_min(left, room - dep))
        local noGold = NoGold()
        local ok, again, why = pcall(EvaluateKind, c)
        P.perPick, P.budgetLeft = perPick, left
        if not ok then error(again, 0) end
        if again and (again.invest or 0) + ListingDeposit(again) > room then again, why = nil, nil end
        if not again then
            if why == nil or why == noGold then return nil, DepositShort(dep) end
            return nil, why
        end
        pick, dep = again, ListingDeposit(again)
    end
    pick.deposit = dep
    pick.listHours = pick.listHours or LISTING_HOURS -- how long its listing runs: a flip's 8h, else FM.PickListing's (FRV-830)
    if craft then
        -- who crafts or learns it (the Character column, FRV-622), in their order; a Stock pick of another character's
        -- units is that character's to list
        pick.crafters = c.crafters or { FM.CrafterEntry(c.row) }
        if pick.kind == "stock" then
            local who = FM.CrafterPlain(P.holder or P.me)
            pick.crafters = { who }
            if P.holder then pick.char, pick.charClass = P.holder, who.class end
        end
    end
    -- its time (FRV-368): the seconds it takes whatever its size and those that grow with it, for the Picks formula
    pick.commodity = Demand(pick.key).commodity
    pick.secsFixed, pick.secsGrow = FM.PickSeconds(pick, c)
    pick.secs = math_max(1, pick.secsFixed + pick.secsGrow)
    -- its tooltip names the deposit in One listing, before its Sells line (FRV-547), else at the end of its lines
    if dep > 0 and type(pick.reasons) == "table" then
        local at, inside
        for i, line in ipairs(pick.reasons) do
            if inside and ((line[1] == "l" and line[2] == "Sells") or line[1] == "h" or line[1] == "s") then at = i break end
            if line[1] == "h" and line[3] == "listing" then inside = true end
        end
        table.insert(pick.reasons, at or (#pick.reasons + 1), { "l", "Deposit", M(dep) .. GREY .. string_format("  for %dh|r",
            pick.listHours) })
    end
    -- what the buy step's purchases are, for FM.PickBuyStep (review round 1)
    if pick.buyStep and pick.trial then pick.purchases = Purchases(pick.trial) end
    -- the Amount column (FRV-154): what a craft makes ("make N") and what a vendor resell or a flip buys, both yours to
    -- set (amountEdit; a set pick, FRV-188, takes your number and the plan is made again around it); a Stock pick's
    -- units are what you hold; a recipe to learn has one only with your number (FRV-381: added to Picks from Learn), a
    -- recipe to level for none. amountStep: the step a note on a short amount goes behind
    if pick.kind == "craft" or pick.kind == "wait" or (pick.kind == "learn" and P.want[pick.key]) then
        pick.amount, pick.amountEdit, pick.amountStep = pick.made, true, pick.makeStep
    elseif pick.kind == "vendor" or pick.kind == "flip" then
        pick.amount, pick.amountEdit, pick.amountStep = (pick.listUnits or 0) - (pick.held or 0), true, 1
    elseif pick.kind == "stock" then
        pick.amount = pick.listUnits
    end
    pick.goalFrom = P.asOf or P.now -- its progress counts from here (a vendor flip's and a Stock pick's, FM.PickGoal)
    pick.steps = pick.steps or {}
    if pick.listAt then
        local held = pick.held or 0
        -- units of it on your other characters (FRV-11) are mailed before they are listed: "mail 20 Hillman's Cloak from
        -- Bankalt to Elfiehu"; another character's recipe (FRV-12) gets those not on it, yours too
        if held > 0 then
            local _, _, _, onChars, chars = StockWhere(held, pick.key, true, nil, pick.char)
            if onChars > 0 then
                pick.steps[#pick.steps + 1] = string_format("mail %s %s from %s to %s", Count(onChars), Name(pick.key),
                    chars, tostring(pick.char or FM.PlayerName()))
            end
        end
        if pick.kind == "stock" then
            pick.steps[#pick.steps + 1] = string_format("list your %s at %s for %dh", Count(held), M(pick.listAt), pick.listHours)
        elseif held > 0 then
            -- what you hold goes with the new units: "list 12 at 1g for 8h (5 you hold)"
            pick.steps[#pick.steps + 1] = string_format("list %s at %s for %dh (%s you hold)", Count(pick.listUnits or held),
                M(pick.listAt), pick.listHours, Count(held))
        else
            pick.steps[#pick.steps + 1] = string_format("list at %s for %dh", M(pick.listAt), pick.listHours)
        end
    end
    return pick, reason
end

---------------------------------------------------------------- what a plan keeps of its candidates and picks (FRV-770)
-- Making a candidate of a craft and judging one on its own notes what it asks (P.asked): the items whose units, sales or
-- listings it read, each by the character whose stock it was (FM.PicksStockKey). While every one of them has the same
-- answer (Answer) and the rest it can read is the same (Rest; judging: also the gold and the tools of the plan so far,
-- State), the same comes out again, so it is not made again. Kept in FM.kept.picks = { of = the crafts of the rows it is
-- about, by = { [row] = its entry } }, an entry = { rest, out, asked = { item, answer, ... } (nil: it read the clock or
-- where your characters are, made each time), c = the candidate as made, why, looks = the picks judged of it, newest first }.
-- What a plan writes into a candidate or a pick it writes into its own copy. Not kept: flips and waits (they go by the
-- clock), a pick with an amount of yours or carried by its plan. New code that judges a pick and reads something of yours
-- notes the item (P.asked), and what else it reads belongs into Rest or State: else an old reading comes back
do
    local LOOKS = 4 -- of one candidate: on its own and after the plan's picks, both again from what you hold alone

    local function Copy(t)
        if type(t) ~= "table" then return t end
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        return c
    end

    -- What every item's judging reads besides the item and the plan's state, once per plan
    local function Rest()
        if P.rest then return P.rest end
        local sources = FM.kept.sources
        if not sources or sources.of ~= P.sources then
            sources = { of = P.sources, n = (sources and sources.n or 0) + 1 }
            FM.kept.sources = sources
        end
        P.rest = table_concat({ sources.n, tostring(P.view.t), tostring(FM.RowsVersion and FM.RowsVersion()), FM.RowsStep and FM.RowsStep(P.nowMinutes) or P.nowMinutes, P.today,
            tostring(P.me), tostring(P.level), tostring(P.asOf), tostring(P.formula), tostring(P.dynamic),
            tostring(FM.recipesVersion), tostring(FM.visitsVersion), tostring(FM.reputationVersion), tostring(FM.specVersion),
            tostring(FM.itemsVersion), tostring(FM.PlanSettings and FM.PlanSettings()) }, " ")
        return P.rest
    end

    -- What the plan before noted of a craft made from held materials alone (P.soldBack, FRV-792)
    local function SoldBack(key)
        local e = P.soldBack[key]
        return e and " sold back " .. e.cost .. " " .. e.units or ""
    end

    -- What an item (sk, as noted in P.asked) answers now, in one text: your units and where they are, what the plan so far
    -- took of them and of its listings; the item itself also what you list of it, sold, paid and pay as deposit. The first
    -- part is the same for the whole plan (P.answers). A table: the vendor a step names (FM.PicksAtVendor)
    local function Answer(sk)
        if type(sk) == "table" then return FM.AtVendor(unpack(sk, 1, 5)) end
        local at = sk:find("@", 1, true)
        local key, holder = at and sk:sub(1, at - 1) or sk, at and sk:sub(at + 1) or nil
        local still = P.answers[sk]
        if not still then
            local list, was = {}, P.holder
            P.holder = holder
            local o = OwnedOf(key)
            for i = 1, 8 do list[i] = tostring(o[i]) end
            local r = FM.R()
            local pools = type(r.pool) == "table" and r.pool or EMPTY
            for _, c in ipairs(o[9] or EMPTY) do
                list[#list + 1] = tostring(((pools[c.char] or EMPTY).items or EMPTY)[key]) -- what they cost it (HeldUnit, FRV-892)
                list[#list + 1] = tostring(c.char) .. ":" .. tostring(c.all) .. ":" .. tostring(c.free)
                for _, place in ipairs({ "bags", "bank", "mailbox" }) do list[#list + 1] = tostring((c.places or EMPTY)[place]) end
            end
            P.holder = was
            if not holder then
                local e, own, pool = P.listings[key] or EMPTY, P.book.Proven(key), pools[P.me] or EMPTY
                for _, v in ipairs({ ItemCount(key), Yours(key), tostring(e.n), tostring(e.list), tostring(e.posts), tostring(e.old),
                    tostring(e.value), own.proven, tostring(own.ranOut), tostring(own.at), own.sold72, tostring(own.pace),
                    -- (of 1,000 units too, for 8h and 2h: the length rule reads the deposit of the whole listing, FRV-830)
                    tostring(P.deposits[Name(key)]), tostring(FM.Deposit and FM.Deposit(key, 1, 2)),
                    tostring(FM.Deposit and FM.Deposit(key, 1000, 2)), tostring(FM.Deposit and FM.Deposit(key, 1000, 1)), tostring((pool.items or EMPTY)[key]),
                    tostring((pool.out or EMPTY)[key]), tostring((r.batches or EMPTY)[key]),
                    tostring(FM.StationPlaced and FM.StationPlaced(key)) }) do
                    list[#list + 1] = v
                end
            end
            still = table_concat(list, " ")
            P.answers[sk] = still
        end
        if not (P.stockLeft[sk] or P.used[key] or P.taken[sk]) then return still end
        local list = { still, tostring(P.stockLeft[sk]), tostring(P.used[key]) }
        for _, t in ipairs(P.taken[sk] or EMPTY) do list[#list + 1] = t.rank .. ":" .. t.n .. ":" .. tostring(t.char) end
        return table_concat(list, " ")
    end

    -- Runs fn(arg) noting what it asks; rows: the crafts it is about, whose stations FM.CraftStations counts itself. Returns
    -- its results (an error is the caller's) and the answers; nil: not to be kept
    local function Noted(fn, arg, rows)
        local asked = {}
        local function Stations(craft)
            for _, s in ipairs(craft and type(craft.stations) == "table" and craft.stations or EMPTY) do
                if s.key then asked[s.key] = true end
                if s.key and craft.other and craft.char then asked[s.key .. "@" .. craft.char] = true end
            end
        end
        for _, row in ipairs(rows) do
            Stations(row.craft)
            for _, part in ipairs(row.craft and row.parts or EMPTY) do Stations(FM.CampPart(part)) end -- (FRV-1003)
        end
        P.asked = asked
        local ok, a, b = pcall(fn, arg)
        P.asked = nil
        if not ok then error(a, 0) end
        if asked.clock then return a, b end
        local answers = {}
        for sk in pairs(asked) do answers[#answers + 1], answers[#answers + 2] = sk, Answer(sk) end
        return a, b, answers
    end

    -- Whether all of them answer as they did. If not, the units read only to compare are forgotten: what a plan made anew
    -- does not ask for is no part of what it read (out.pickOwned)
    local function SameAnswers(answers)
        local read = {}
        for i = 1, #answers, 2 do
            local sk = answers[i]
            if type(sk) == "string" and not P.answers[sk] then
                read[#read + 1] = { sk, owned = not P.owned[sk], counted = not P.counted[sk] }
            end
            if Answer(sk) ~= answers[i + 1] then
                for _, r in ipairs(read) do
                    P.answers[r[1]] = nil
                    if r.owned then P.owned[r[1]] = nil end
                    if r.counted then P.counted[r[1]] = nil end
                end
                return false
            end
        end
        return true
    end

    -- Whether two candidates of a row are alike: a new one is then the one before, and what was judged of it stays
    local function Alike(a, b, depth)
        if a == b then return true end
        if type(a) ~= "table" or type(b) ~= "table" or depth > 3 then return false end
        for k, v in pairs(a) do
            if not Alike(v, b[k], depth + 1) then return false end
        end
        for k in pairs(b) do
            if a[k] == nil then return false end
        end
        return true
    end

    -- The entry of a row of out
    function FM.PicksKept(out, row)
        local kept = FM.kept.picks
        if not kept or kept.of ~= out.crafts then
            kept = { of = out.crafts, by = {} }
            FM.kept.picks = kept
        end
        local e = kept.by[row]
        if not e then
            e = { looks = {} }
            kept.by[row] = e
        end
        return e
    end

    -- The candidate of a craft's row, or nil and why none is: make(base) makes it
    function FM.PicksCandidate(out, base, make)
        local e = FM.PicksKept(out, base)
        local rest = Rest() .. SoldBack(base.key) .. (FM.IsExcluded(base.key) and " x " or " ") .. tostring((FM.TableRarityHidden("picks", base.key)))
        if not (e.asked and e.rest == rest and SameAnswers(e.asked)) then
            FM.TimingCount(P.timing, "cands")
            local c, why, asked = Noted(make, base, { base })
            if not (c and e.c and Alike(c, e.c, 1)) then e.c, e.looks = c, {} end
            e.rest, e.why, e.asked = rest, why, asked
        end
        if not e.c then return nil, e.why end
        local c = Copy(e.c)
        c.orStock, c.kept = Copy(c.orStock), e
        return c
    end

    -- What judging reads of the plan's state: the gold and what one pick may take of it, the tools and stations bought, the
    -- camp stations it could craft at (FRV-1003)
    local function State(c)
        local list = { Rest(), P.perPick, P.budget, P.budgetLeft, P.goldLeft, P.goldAhead, P.places, P.slots, P.minScore,
            tostring(P.heldOnly), tostring(c.heldWhy), SoldBack(c.row.key), FM.CampState(c.row) }
        local tools = {}
        for name in pairs(P.toolsBought) do tools[#tools + 1] = name .. "=" .. tostring(P.stationBuyer[name]) end
        table_sort(tools)
        return table_concat(list, " ") .. table_concat(tools, " ")
    end

    -- A pick judged before as the plan's own: counted from this plan's moment, its listings' age as of now, c its candidate
    local function Again(look, c)
        local pick = Copy(look.pick)
        for _, field in ipairs({ "since", "planAt", "goalFrom", "buysAt" }) do
            if pick[field] == look.now then pick[field] = P.now end
        end
        pick.steps, pick.reasons = Copy(pick.steps), Copy(pick.reasons)
        for i, line in ipairs(pick.reasons or EMPTY) do
            if line.seen then
                local note, color = ListingNote(pick.key, line.seen)
                pick.reasons[i] = { "n", note, color, seen = line.seen }
            end
        end
        pick.cand = look.stock and c.orStock or c
        if look.stock then c.orStock.of = c end
        return pick
    end

    -- A candidate judged in the plan's state now (Evaluate), or what that gave before in the same state
    function FM.PicksJudge(c)
        local e, key = c.kept, c.row.key
        if not e or c.set or P.stationGroup or P.want[key] or P.carry and P.carry[key] then return Evaluate(c) end
        local state = State(c)
        for _, look in ipairs(e.looks) do
            if look.state == state and SameAnswers(look.asked) then
                P.tried, c.heldWhy = look.tried, look.heldWhy
                if not look.pick then return nil, look.why end
                return Again(look, c), look.why
            end
        end
        local pick, why, asked = Noted(Evaluate, c, { c.row, c.orStock and c.orStock.row })
        if asked and not (pick and pick.wait) then
            local look = { state = state, asked = asked, why = why, tried = P.tried, heldWhy = c.heldWhy, now = P.asOf or P.now,
                pick = pick, stock = pick and pick.cand ~= c }
            table.insert(e.looks, 1, look)
            e.looks[LOOKS + 1] = nil
            if pick then pick = Again(look, c) end
        end
        return pick, why
    end

    -- A new plan is made: of the picks judged only those it shows out of scope are asked for again (a light pass)
    function FM.PicksKeepLooks(picks)
        local mine = {}
        for _, p in ipairs(picks) do
            local c = p.cand and (p.cand.of or p.cand)
            if p.extra and c and c.kept then mine[c.kept] = true end
        end
        for _, e in pairs(FM.kept.picks and FM.kept.picks.by or EMPTY) do
            if not mine[e] then e.looks = {} end
        end
    end
end

-- The order of the plan (FRV-103): the score per gold the pick puts in; one that needs less than a quarter of one
-- pick's share counts as needing that quarter (a pick of 10c does not jump the queue). The share of Y picks
-- (P.rateShare): a plan planned again with fewer places (FRV-240) keeps the order's floor. The Picks formula (FRV-368,
-- P.theta over 0): score / (gold^(1 - theta) x seconds^theta), the floor on the gold part; theta 0 (Maximize PPG) is the
-- score per gold as before
local function Rate(pick)
    local gold = math_max(pick.invest or 0, RATE_FLOOR * (P.rateShare or P.perPick), 1)
    local theta = P.theta or 0
    if theta <= 0 then return pick.score / gold end
    return pick.score / (gold ^ (1 - theta) * math_max(1, pick.secs or 1) ^ theta)
end

-- A pick's kind as the plan log and the Type column name it
local function PlanKind(p)
    if p.kind == "stock" then return p.wait and "swait" or "stock" end
    return p.kind
end
FM.PickKind = PlanKind

-- The plan log (FRV-103): every plan's picks, so the order by score per gold and the plan can be measured against
-- what sold later (FRV-125: the listings report of tools/fm_analyze.py). R.plans, one line per pick:
-- "t,char,key,kind,batch,invest,expected,conf,rank,x" (t = FM.Stamp; kind: craft (Craft and sell), wait (Craft and
-- wait), stock, swait (Stock, wait), learn, vendor, flip; batch = the units of its listing; invest and expected in
-- copper; conf in %; x = "x" for a pick outside the plan, "also good"; FRV-188 adds to it "e" for a pick whose amount
-- you set and "r" for a pick planned around your amounts (a plan with set picks in it, or made again after an edit:
-- around), "xe" and "xr" out of scope, so the formula is measured on its own choices only (FRV-404: a frozen pick is
-- "e" too, and the picks of a plan with one are "r"); FRV-135 adds ",s" to a flip:
-- its strategy, "under", "buyout" (FRV-279) or "dip"; FRV-368 adds ",f" to every line: the plan's Picks formula, "ppg",
-- "optimized" or "pph", its 11th field then empty when the pick is no flip; a line without it is of a plan before
-- 1.103, ordered by score per gold; FRV-830 adds ",2" to a pick listed for 2h, a line without it is of an 8h listing).
-- A plan with the same formula, picks,
-- kinds, batches, lengths and marks as the one logged last is logged again only after an hour; lines older than 14 days go
local lastPlan = { sig = nil, at = 0 }
local function LogPlan(all, around)
    local r = FM.R()
    if type(r.plans) ~= "table" then r.plans = {} end
    local picks = {}
    for _, p in ipairs(all) do
        if not p.done then picks[#picks + 1] = p end -- a completed pick is none of the plan's (FRV-626)
    end
    local parts, marks = {}, {}
    for i, p in ipairs(picks) do
        marks[i] = (p.extra and "x" or "") .. ((p.amountSet or p.frozen) and "e" or (around and "r" or ""))
        parts[#parts + 1] = table_concat({ p.key, PlanKind(p), tostring(math_floor(p.batch or 0)), marks[i], p.listHours == 2 and "2" or nil }, ":")
    end
    local formula = P.formula or "ppg"
    local sig = formula .. "|" .. table_concat(parts, ";")
    if sig == lastPlan.sig and P.now - lastPlan.at < PLAN_SAME_MINUTES * 60 then return end
    lastPlan.sig, lastPlan.at = sig, P.now
    local stamp, char = FM.Stamp(P.now), FM.PlayerName()
    for i, p in ipairs(picks) do
        local fields = { stamp, char, p.key, PlanKind(p), tostring(math_floor(p.batch or 0)),
            tostring(math_floor((p.invest or 0) + 0.5)), tostring(math_floor((p.expected or 0) + 0.5)),
            tostring(Pct(p.conf or 0)), tostring(p.rank or 0), marks[i] }
        -- a flip's strategy (FRV-135): "under" (Underpriced), "buyout" (Buy-out, FRV-279) or "dip", for
        -- tools/fm_analyze.py flips (FRV-139); then the plan's formula (FRV-368)
        fields[11] = p.kind == "flip" and p.flipKind or ""
        fields[12] = formula
        if p.listHours == 2 then fields[13] = "2" end
        r.plans[#r.plans + 1] = table_concat(fields, ",")
    end
    -- the oldest lines first: drop what is older than 14 days, then cap the count
    local oldest = math_floor((P.now - FM.EPOCH) / 60) - PLAN_DAYS * 1440
    local drop = 0
    for _, line in ipairs(r.plans) do
        local minutes = Dec(line:match("^(%w+),"))
        if minutes and minutes >= oldest then break end
        drop = drop + 1
    end
    if drop > 0 then
        local keep = {}
        for i = drop + 1, #r.plans do keep[#keep + 1] = r.plans[i] end
        r.plans = keep
    end
    FM.CapList(r.plans, PLAN_MAX)
end

-- What a pick takes from the pass, applied: took = { used = AH units by item, stock = your units used as material,
-- made = spare units its crafts make, held = the units of its own item it lists, invest, tools = the tools it buys }.
-- rank: the pick's place in the plan (what it takes of your units is named in later picks' material lines); char: the
-- character whose recipe it is (FRV-12), whose own units it takes first (StockWhere, FRV-354)
local function Apply(took, key, rank, char)
    FM.PicksHolder(char) -- whose stock it takes (FRV-622)
    local SK = FM.PicksStockKey
    local before = {}
    local function Left(k)
        local left = P.stockLeft[SK(k)] or StockOf(k)
        if before[SK(k)] == nil then before[SK(k)] = left end
        return left
    end
    for k, n in pairs(took.used) do P.used[k] = (P.used[k] or 0) + n end
    for k, n in pairs(took.stock) do P.stockLeft[SK(k)] = Left(k) - n end
    for k, n in pairs(took.made) do P.stockLeft[SK(k)] = Left(k) + n end
    -- what you hold of its item goes to the AH with it: no later pick uses it as material
    if took.held > 0 then P.stockLeft[SK(key)] = math_max(0, Left(key) - took.held) end
    for k, was in pairs(before) do
        local n = was - (P.stockLeft[k] or was)
        if n > 0 then
            P.taken[k] = P.taken[k] or {}
            P.taken[k][#P.taken[k] + 1] = { rank = rank, n = n, char = char }
        end
    end
    P.budgetLeft = P.budgetLeft - took.invest
    P.goldLeft = P.goldLeft - took.invest - took.deposit -- the deposit of its listing is paid from your gold (FRV-250)
    -- (a station by its name, a tool by its name and whose stock it joins, FRV-892: Tools)
    for _, name in ipairs(took.tools or EMPTY) do
        P.toolsBought[name], P.toolsBought[name .. "@" .. (P.holder or "")] = true, true
    end
end

-- What a pick just judged takes from the pass (pick.took)
function FM.TrialTook(pick)
    local trial = pick.trial
    local took = { used = {}, stock = {}, made = {}, invest = pick.invest or 0, deposit = pick.deposit or 0,
        held = ((pick.held or 0) > 0 and not P.noStock) and pick.held or 0,
        tools = (pick.toolCost or 0) > 0 and FM.PickBrings(pick, pick.tools) or nil }
    -- the units no listing holds at your max price (FRV-381) leave the AH's listings to the picks after it
    for key, n in pairs(trial.used) do took.used[key] = n - (trial.short[key] or 0) end
    for key, n in pairs(trial.stock) do took.stock[key] = n end
    for key, n in pairs(trial.made) do took.made[key] = n end
    return took
end

-- A pick joins the plan: what it takes is applied to the pass and kept on it
local function Commit(pick, rank)
    pick.took = FM.TrialTook(pick)
    Apply(pick.took, pick.key, rank, pick.char)
    -- the crafting stations it buys (FRV-407): a later pick that needs one rides on it (Tools)
    for _, name in ipairs(pick.toolsToBuy or EMPTY) do
        if P.stationBuyer[name] == nil then P.stationBuyer[name] = pick.key end
    end
    -- and the one it crafts from its Blueprint (FRV-454)
    for _, name in ipairs(pick.stationsMade or EMPTY) do
        if P.stationBuyer[name] == nil then P.stationBuyer[name] = pick.key end
    end
    -- the recipe cooldowns it casts (FRV-520): no later pick casts them
    for owner, recipe in pairs(pick.trial.cd or EMPTY) do
        if not P.cooldownUsed[owner] then P.cooldownUsed[owner] = { key = pick.key, recipe = recipe } end
    end
    FM.CampAdd(pick.campSecs) -- its crafting at a camp station leaves the picks after it the rest (FRV-1004)
end

-- A pick as the table keeps it: the market numbers of the row it was made from (FRV-67: On AH with yours, C/8h, C/24h:
-- the product of a craft or a recipe to learn, the item of a vendor resell or a flip), that row itself for the
-- sections its tooltip shares with the row's tab (FRV-68, ui/RowTips.lua), the kind of its candidate (from: what a set
-- pick is planned as again, FRV-188), and the pass's own tables gone
local function Finish(p)
    local c = p.cand
    local row = c and c.row
    if row then p.qty, p.own, p.sold12, p.soldWide = row.qty, row.own, row.sold12, row.soldWide end
    p.row = row or p.row
    p.from = c and c.kind or p.from
    p.trial, p.cand = nil, nil
end

-- The plan's number of picks: its rows without those out of scope and the completed ones (FRV-626). Alone for a pick you
-- unfroze: its gold and Expected wait for the next plan, the number follows the rows at once (FRV-1018)
function FM.CountPicks(out)
    local n = 0
    for _, p in ipairs(out.picks or EMPTY) do
        if not p.extra and not p.done then n = n + 1 end
    end
    out.pickPlan = n
end

-- The plan's totals for the summary line: its picks, the gold they need, the deposits of their listings (FRV-250) and
-- the sum of their Expected; a completed pick (FRV-626) is none of them. pickFrozenNeed: the part of the gold your
-- frozen and accepted picks need (over the budget: the red line under the plan, FRV-627). A unit one pick makes and
-- another uses counts once (FRV-722, trade/PickLinks.lua); pickLinked: the links they were summed up with
local function Totals(out)
    local need, frozen, deposits, expected = 0, 0, 0, 0
    FM.LinksStale()
    local links = FM.PlanLinks(out)
    for _, p in ipairs(out.picks or EMPTY) do
        if not p.extra and not p.done then
            local own, deposit, earns = FM.LinkedTotals(p, links) -- a frozen pick what it still needs (FRV-404)
            need = need + own
            if p.frozen then frozen = frozen + own end
            deposits = deposits + deposit
            expected = expected + earns
        end
    end
    out.pickLinked = FM.LinksText(links)
    out.pickNeed, out.pickDeposits, out.pickExpected, out.pickFrozenNeed = need, deposits, expected, frozen
    FM.CountPicks(out)
end
FM.PlanTotals = Totals -- a pick taken out of the plan shown (trade/Calc.lua)

-- The picks a pick that shares a crafting station needs (FRV-407): "Only do with Pick #2." by their numbers
function FM.PicksOnlyWith(picks)
    local rankOf = {}
    for _, p in ipairs(picks) do rankOf[p.key] = p.rank end
    for _, p in ipairs(picks) do
        local nums = {}
        for _, key in ipairs(p.stationWith or EMPTY) do nums[#nums + 1] = rankOf[key] end
        table_sort(nums)
        p.onlyWith = FM.PickOnlyWithText(nums)
    end
end

-- Camp features share one cooldown (FRV-523, trade/Sources.lua FM.AddCampNotes): a note on your own picks of each further
-- station of the plan, and the time left on the first station's picks while it runs. A note only: amounts, order and
-- confidence stay
function FM.CampRemark(picks)
    if not FM.AddCampNotes then return end
    local ok, err = pcall(FM.AddCampNotes, picks, FM.CampCooldownLeft)
    if ok and FM.StationTimeNotes then ok, err = pcall(FM.StationTimeNotes, picks) end -- your own that take longer (FRV-1004)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- The picks of the plan shown numbered again after one left it, joined it or was made again alone (FRV-646), with what
-- reads their numbers and the plan's totals; a count set by hand is never less than the picks it has now
function FM.NumberPicks(out)
    out.pickRank, out.pickExtra = {}, {}
    for i, p in ipairs(out.picks) do
        p.rank = i
        out.pickRank[p.key] = i
        if p.extra then out.pickExtra[p.key] = true end
    end
    FM.CampRemark(out.picks)
    FM.PicksOnlyWith(out.picks)
    Totals(out)
    if type(out.pickSlots) == "number" then out.pickSlots = math_max(out.pickSlots, out.pickPlan) end
end

---------------------------------------------------------------- why a pick is out of scope (FRV-133)
-- A set pick out of scope (FRV-188), its note under the name (FRV-547: one line)
FM.PICK_AMOUNT_OUT = "Your amount: outside the plan's gold."
-- What out of scope means: the tooltip of the heading row "Also good, but out of scope" (FRV-547; under each such
-- pick's name until 1.150)
FM.PICK_OUT_TIP = "Judged on its own with one pick's share of the gold, as if the plan did not exist: it can take the "
    .. "place of a plan pick, not be one more."
-- The plan is greedy: each next pick is judged after the picks before it took their materials (your stock left, the
-- AH ladder they bought from), and it ends when no candidate is a pick any more, slots and gold left or not. A pick
-- "Also good, but out of scope" is judged on its own (with one pick's share of the gold, as if the plan did not
-- exist): an alternative to a plan pick, not one more. Its tooltip says why it is not in the plan.

-- The first note of a pick out of scope: why it is not in the plan, one sentence (FRV-547: the cause and at most one
-- pick by its number). drop (from Step) = { why, after = the plan picks before the step it dropped out at }: "Not in
-- the plan: after pick #10 your gold left (48s 32c) does not pay for it." Without a drop it was a pick to the end: the
-- plan's picks ranked higher by its Picks formula (they filled the places of the pass, FRV-240; the words of
-- COUNT.EARN: per gold with Maximize PPG), or they used the budget up
local function OutsideNote(p, drop, chosen)
    if not drop then
        if #chosen >= P.places then
            -- (a pick of the gold left after the count's own, FRV-751, took no place from it)
            local n = math_min(#chosen, P.places)
            return string_format("Not in the plan: its %s%d pick%s %s.", n < #chosen and "first " or "", n, n == 1 and " earns" or "s earn",
                COUNT.EARN[P.formula] or COUNT.EARN.ppg)
        end
        if P.light and P.budgetLeft > 0 then -- (FRV-768) a plan that is held takes no pick more
            return "Not in the plan: there is room for it now, the next new plan can take it."
        end
        return "Not in the plan: its picks use up the budget."
    end
    local after = math_min(drop.after or 0, #chosen)
    -- (the deposit's own amount is the One listing's Deposit line)
    local why = (drop.why or "it is no pick"):gsub(" with the deposit of its listing %b()", "")
    if after < 1 then return "Not in the plan: " .. why .. "." end
    return string_format("Not in the plan: after pick #%d %s.", chosen[after].rank or after, why)
end

-- Why the plan has fewer picks than "Picks [Y]" (FRV-133): "budget" (its gold is used up, or every good candidate
-- left wants more than the share it would get), "diversity" (Crafting diversity kept a good candidate out, FRV-364),
-- "station" (each one left needs a crafting station its character cannot place now, FRV-952),
-- "earn" (the good candidates left are no pick after these), "none" (no other good candidate). nil when the plan fills
-- its slots. why: the first reading's reasons by item, for a plan with no pick at all
local function ShortReason(candidates, taken, chosen, why)
    if #chosen >= P.slots then return nil end
    if P.budgetLeft <= 0 or P.goldLeft <= 0 then return "budget" end
    local left, gold, kept, camp, refused = 0, 0, 0, 0, false
    for i, c in ipairs(candidates) do
        if not taken[i] and c.kind ~= "level" then
            if c.valid then
                left = left + 1
                if c.campOut and not c.campHeld then
                    camp = camp + 1
                else
                    if c.drop and c.drop.gold then gold = gold + 1 end
                    if c.keptOut then kept = kept + 1 end
                end
            elseif #chosen == 0 and why and ShareRefused(why[c.row.key]) then
                refused = true
            end
        end
    end
    -- no good candidate: a plan with no pick whose candidates were refused for their share of the gold names the
    -- budget (FRV-417: a few copper leave every candidate unread, so none is good)
    if left == 0 then return refused and "budget" or "none" end
    if kept > 0 then return "diversity" end
    if camp == left then return "station" end
    return gold == left - camp and "budget" or "earn"
end

-- The gold the plan counts (FRV-36): yours now, and with "Gold of all characters" (a Picks filter) also your other
-- characters' of this realm and faction as last recorded (R.goldLast through FM.Characters: /ffm forget drops one).
-- Returns the copper and the characters counted, yours first: { key, name, class, copper, t (nil = now), current }
function FM.PicksGold(all)
    local now = GetMoney and GetMoney() or 0
    if type(now) ~= "number" or FM.IsSecret(now) then now = 0 end
    local me = { key = FM.PlayerName(), copper = now, current = true }
    me.name = me.key
    local chars, total = { me }, now
    for _, c in ipairs(FM.Characters and FM.Characters() or EMPTY) do
        if c.current then
            me.name, me.class = c.name, c.class
        elseif all and type(c.gold) == "number" then
            chars[#chars + 1] = { key = c.key, name = c.name, class = c.class, copper = c.gold, t = c.goldT }
            total = total + c.gold
        end
    end
    return total, chars
end

-- The highest "[X] %" of the Picks row (FRV-95, FRV-250): 100 (your whole gold; the plan keeps the deposits of its
-- listings within it, Evaluate), 999 with "Allow a budget over your gold" (settings panel)
function FM.PicksPctMax(s)
    s = s or FM.GetSettings()
    return s.tablePicksOverGold == true and OVER_PCT_MAX or PCT_MAX
end

-- The plan's budget of this gold (FRV-95, FRV-126): X % of it ("%" checked, tableInvestPctOn, the default:
-- tableInvestPct, at most FM.PicksPctMax, an older X above it counts as the most), the amount set by hand ("[g] [s]
-- [c]" checked: tableInvestManual, tableInvestAmount in copper, which without "Allow a budget over your gold" is
-- capped at the gold, FRV-250; at 90% of it until 1.75), or both: tableInvestLogic "both" (the default) stays within
-- both budgets (the smaller one), "either" within one of them (the larger). Settings saved before FRV-126 have no
-- tableInvestPctOn: the % then counts when the amount is not checked. Returns { budget, gold, mode = "pct" | "manual"
-- | "both", pct, pctBudget, amount, manualBudget, logic (with both), capped (the amount capped and in use), cap = the
-- gold, over }
function FM.PicksBudget(gold, s)
    s = s or FM.GetSettings()
    gold = math_max(0, tonumber(gold) or 0)
    local over = s.tablePicksOverGold == true
    local b = { gold = gold, over = over, cap = gold }
    local manualOn = s.tableInvestManual == true
    local pctOn = s.tableInvestPctOn
    if pctOn == nil then pctOn = not manualOn end
    pctOn = pctOn == true or not manualOn -- one box at least
    local capped
    if pctOn then
        local pct = math_floor(tonumber(s.tableInvestPct) or PCT_MAX)
        b.pct = Clamp(pct, 1, FM.PicksPctMax(s))
        b.pctBudget = gold * b.pct / 100
    end
    if manualOn then
        local amount = math_max(0, math_floor(tonumber(s.tableInvestAmount) or 0))
        b.amount = amount
        if not over and amount > b.cap then
            b.manualBudget, capped = b.cap, true
        else
            b.manualBudget = amount
        end
    end
    if pctOn and manualOn then
        b.mode = "both"
        b.logic = s.tableInvestLogic == "either" and "either" or "both"
        local pick = b.logic == "both" and math_min or math_max
        b.budget = pick(b.pctBudget, b.manualBudget)
        b.used = b.budget == b.pctBudget and "pct" or "manual" -- which one the budget is (the % on a tie)
        b.capped = (capped and b.used == "manual") or nil
    elseif manualOn then
        b.mode, b.budget, b.capped = "manual", b.manualBudget, capped
    else
        b.mode, b.budget = "pct", b.pctBudget
    end
    return b
end

---------------------------------------------------------------- what you crafted of a pick (FRV-104)
-- A craft pick has a target (the units its plan makes) and the time its plan was made (since). What you crafted of
-- its item since then (FM.CraftedSince, the craft log) counts toward the target: the tooltip's Make reads "20 / 51",
-- the make step "make 31 more", and "made 51" once the target is reached. A locked plan is held as it was made, so
-- only these lines follow your crafts; an automatic plan (the lock off) carries the target, the time and what you
-- held over for every craft pick that is in it again (FM.PickCarry, passed back as ctx.carry): it makes only the rest
-- and lists the crafted units with it. A plan you ask for (Refresh, a change of a Picks input) starts new targets,
-- and what you crafted is then units you hold.

-- The other character whose crafts count toward a pick's target (FRV-892), nil: the logged-in one's. Not always its char: with
-- everyone's stock a Stock pick has none, though its target was made by another character
function FM.PickMaker(pick)
    return pick.madeBy or pick.char
end

-- What an automatic plan carries over from the plan shown: { [key] = { target, since, held, sure, char } } of its craft picks.
-- One that could make only a part of its plan's number (targetWhole, FRV-890) carries that number: it makes the rest again
-- once the gold or the materials are there
function FM.PickCarry(picks)
    local carry
    for _, shown in ipairs(type(picks) == "table" and picks or EMPTY) do
        -- a pick whose amount you set is no plan's own target (FRV-154, review round 1: carried, your number came back as
        -- the plan's, unmarked): a new plan keeps it as a set pick with its own progress (FRV-188) or drops your number
        local p = type(shown) == "table" and not shown.amountSet and shown or nil
        if type(p) == "table" and type(p.key) == "string" and type(p.target) == "number" and type(p.since) == "number" then
            carry = carry or {}
            -- sure: a craft that makes more on average counts its progress at the sure yield (FRV-477)
            carry[p.key] = { target = tonumber(p.targetWhole) or p.target, since = p.since, held = p.heldOwn or 0, sure = p.sure,
                char = FM.PickMaker(p) }
        end
    end
    return carry
end

-- A pick's progress: units crafted since its plan was made, its target and what is left; nil for a pick without one.
-- A craft that makes more on average (a Legacy perk, FRV-412) counts its crafts at the sure yield (pick.sure, FRV-477):
-- its target is what its crafts make for sure, the extra units they made on top never cut the crafts still to do. Units
-- made for another pick as its material are none of it (FRV-739, FM.PickCrafted). A pick of another character's recipe
-- counts that character's crafts (FRV-892)
function FM.PickProgress(pick)
    if type(pick) ~= "table" or type(pick.target) ~= "number" or type(pick.since) ~= "number" then return nil end
    local crafted = FM.CraftedSince and FM.CraftedSince(pick.key, pick.since, pick.sure, true, FM.PickMaker(pick)) or 0
    return crafted, pick.target, math_max(0, pick.target - crafted)
end

-- The extra yield of a craft that makes more on average than for sure (FRV-477: Master Chef, FRV-412), in percent of
-- what it makes for sure (average / sure - 1): "+20%", "+0.5%" under one percent; nil for a sure yield. makes: the sure
-- units of a craft, yield: the average
function FM.YieldPctText(makes, yield)
    makes = tonumber(makes) or 1
    if type(yield) ~= "number" or makes <= 0 or yield <= makes + 1e-9 then return nil end
    local pct = (yield / makes - 1) * 100
    if pct < 1 then return string_format("+%.1f%%", pct) end
    return string_format("+%d%%", math_floor(pct + 0.5))
end

-- What follows "make N" of a craft that makes more on average (FRV-477): " (+20%)", with its crafts when one makes
-- several " (10 crafts, +20%)"; "" for a sure yield. runs: the crafts to name (nil: none)
function FM.MakeExtraText(makes, yield, runs)
    local pct = FM.YieldPctText(makes, yield)
    if not pct then return "" end
    if (tonumber(makes) or 1) > 1 and runs then return string_format(" (%d crafts, %s)", runs, pct) end
    return " (" .. pct .. ")"
end

-- The tooltip's Make line: "20 / 51" (crafted / target, "0 / 51" before the first craft), "(9 crafts left)" for a
-- recipe that makes several; one that makes more on average (a Legacy perk, FRV-477) its extra yield and units,
-- "20 / 200 (+20%, about 40 more on average)" ("(about 24 crafts)" for a pick frozen before 1.135, FRV-412)
function FM.PickMakeText(pick)
    local crafted, target, left = FM.PickProgress(pick)
    if not crafted then return "?" end
    local text = Count(crafted) .. " / " .. Count(target)
    local makes = pick.makes or 1
    if left <= 0 then return text .. ", done" end
    local pct = pick.sure and FM.YieldPctText(makes, pick.yield)
    if pct then
        local runs = makes > 1 and string_format("%d crafts%s, ", FM.PickRunsLeft(pick), crafted > 0 and " left" or "") or ""
        local more = (tonumber(pick.bonus) or 0) > 0 and string_format(", about %s more on average", Count(pick.bonus)) or ""
        return text .. " (" .. runs .. pct .. more .. ")"
    end
    if makes > 1 or pick.makesAvg then
        text = text .. string_format(" (%s%d crafts%s)", pick.makesAvg and "about " or "", FM.PickRunsLeft(pick),
            crafted > 0 and " left" or "")
    end
    return text
end

-- The make step: "make 51", "make 31 more", "made 51" once the target is reached (then true: it and the steps
-- before it are done, the next step is the listing)
function FM.PickMakeStep(pick)
    local crafted, target, left = FM.PickProgress(pick)
    if not crafted then return nil, false end
    if left <= 0 then return "made " .. Count(crafted), true end
    -- a craft that makes more on average (a Legacy perk, FRV-477): "make 200 (+20%)", "make 40 more (8 crafts, +4%)";
    -- a pick frozen before 1.135 (no pick.sure) as it was shown, "make 30 (about 24 crafts)" (FRV-412)
    local about = pick.sure and FM.MakeExtraText(pick.makes, pick.yield, FM.PickRunsLeft(pick))
        or pick.makesAvg and string_format(" (about %d crafts)", FM.PickRunsLeft(pick)) or ""
    if crafted > 0 then return "make " .. Count(left) .. " more" .. about, false end
    return "make " .. Count(target) .. about, false
end

-- What a plan buys of an item at a vendor is shared among its picks by the rules of its AH purchases (FRV-634,
-- FM.FrozenBoughtFor), under a key of its own, so the units of the two never mix: "vendor:4291"
function FM.VendorKey(key) return "vendor:" .. key end

-- The item of such a key, nil for an item's own key
function FM.VendorItem(key) return key:match("^vendor:(.+)$") end

-- The units a pick's plan buys of an item: at the AH, for a key of FM.VendorKey at a vendor (FRV-634). e: an entry of
-- pick.purchases, item: FM.VendorItem(key)
function FM.PurchaseUnits(e, key, item)
    if item then return e.key == item and e.vendor or 0 end
    return e.key == key and e.ah or 0
end

-- The units of a vendor flip its count starts with: a number you set counts what you bought before this plan too (more
-- than its buy now); a frozen one has it saved
function FM.VendorFlipBase(p)
    return tonumber(p.goalBase) or math_max(0, (tonumber(p.amount) or 0) - ((tonumber(p.listUnits) or 0) - (tonumber(p.held) or 0)))
end

-- The units a vendor flip bought since its plan (FRV-634): shared with the crafts that buy the item there, the frozen
-- picks first (FM.FrozenBoughtFor; picks: those given, else the plan shown). upTo: only those before it
function FM.VendorFlipBought(p, upTo, picks)
    local from = tonumber(p.goalFrom) or tonumber(p.frozenAt) or tonumber(p.boughtAt)
    if not (from and FM.BoughtSince) then return 0 end
    picks = picks or (type(FM.trade) == "table" and FM.trade.picks)
    local there = false
    for _, other in ipairs(type(picks) == "table" and picks or EMPTY) do
        there = there or other == p or type(other) == "table" and p.frozen and other.frozen and other.key == p.key
    end
    return FM.FrozenBoughtFor(p, FM.VendorKey(p.key), from, 0, there and picks or { p }, upTo)
end

-- What a pick shares with the others: its AH purchases (pick.buys) and, under their own keys, what its plan buys at a
-- vendor, a vendor flip's own units too (FRV-634)
function FM.SharedBuys(p)
    if p.kind == "vendor" then
        return { { key = FM.VendorKey(p.key), ah = math_max(0, (tonumber(p.amount) or 0) - FM.VendorFlipBase(p)) } }
    end
    local list = {}
    for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do list[#list + 1] = b end
    if type(p.planAt) == "number" then
        for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
            if (e.vendor or 0) > 0 then list[#list + 1] = { key = FM.VendorKey(e.key), ah = e.vendor } end
        end
    end
    return list
end

-- Of the AH purchases of an item since a plan was made, the part a pick's purchase of it gets: the picks of the plan
-- shown take them in their order, each up to what it buys (review round 2: two picks needing one material count each
-- unit once, pick #1 first, as the plan hands out your stock); a pick not in it (an older plan) all of them. A plan
-- with a frozen pick in it (FRV-404, its own older plan time), or with picks of different plan times in it (one you
-- unfroze while the plan was held), shares them by FM.FrozenBoughtFor. A purchase the sniper confirmed and the server has
-- not answered yet counts as bought (FRV-608, FM.SnipeInFlight: not in the log yet, a Shift+click in that moment added
-- its units again), unless logged: the purchase log alone. upTo: only the purchases before it. A key of FM.VendorKey: of
-- what you bought of the item from a vendor, shared the same way (FRV-634)
local function BoughtFor(pick, key, planAt, logged, upTo)
    local flight = not logged and FM.SnipeInFlight and FM.SnipeInFlight(key) or 0
    local later = upTo and FM.BoughtSince and FM.BoughtSince(key, upTo) or 0
    local total = math_max(0, (FM.BoughtSince and FM.BoughtSince(key, planAt) or 0) - later) + flight
    local picks = FM.trade and FM.trade.picks
    -- (the buyouts of an item sold per auction are in its frozenBought alone, FM.PickBought)
    local own = type(pick.frozenBought) == "table" and (tonumber(pick.frozenBought[key]) or 0) > 0
    if total <= 0 and not own or type(picks) ~= "table" then return total end
    local coming = flight -- FM.FrozenBoughtFor counts the plan's own flip itself
    -- out of scope: what the plan's own flip of the item bought is not this pick's too (FM.FlipBoughtFor; one accepted
    -- while a pass runs goes before the flip)
    for _, p in ipairs(pick.extra and not pick.frozen and picks or EMPTY) do
        if type(p) == "table" and p.key == key and not p.extra and not p.frozen and not p.boughtAt and type(p.buysAt) == "number" then
            local need = p.buysOff or 0
            for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
                if b.key == key then need = need + (b.ah or 0) end
            end
            local gave = math_min(total, need, FM.FlipBoughtFor(p, key, logged, upTo))
            total, flight = total - gave, flight - gave
        end
    end
    -- a frozen pick you hid and one that left the plan have their purchases too (FM.SharingPicks, FRV-626)
    if FM.FrozenPicksOf(false) or FM.trade.pickSpent then
        return FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, coming)
    end
    local first
    local left, item = total, FM.VendorItem(key)
    for _, p in ipairs(picks) do
        if type(p) == "table" then
            if item and p.kind == "vendor" and p.key == item then return FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, coming) end
            local t = not p.extra and type(p.planAt) == "number" and p.planAt or nil
            if p.frozen or p.boughtAt or (t and first and t ~= first) then return FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, coming) end
            first = first or t
        end
    end
    for _, p in ipairs(picks) do
        if type(p) == "table" and p.planAt == planAt and type(p.purchases) == "table" then
            for _, e in ipairs(p.purchases) do
                local units = FM.PurchaseUnits(e, key, item)
                if units > 0 then
                    local take = math_min(left, units)
                    if p == pick then return take end
                    left = left - take
                end
            end
        end
    end
    return total
end

-- What a craft pick's plan buys and what of it this character bought since the plan was made: a list of { key, ah, vendor
-- = the units still to buy at the AH and at a vendor, top, bought = the units bought }, in the plan's order; the second
-- result: whether anything was bought. The AH's from the purchase log (FM.BoughtSince, shared out over the plan's picks
-- in their order: BoughtFor), a vendor's the same way, whichever vendor sold them (FRV-634, FRV-648). linked = the units
-- it takes from your other picks, which it does not buy (FRV-722). lost = those among them it buys again, as they are not
-- in your bags, bank or mail any more (FRV-739, FM.PickLost), also of an item its plan buys none of. nil for a pick that
-- buys nothing
function FM.PickPurchases(pick)
    if type(pick) ~= "table" or type(pick.planAt) ~= "number" then return nil end
    local list, changed, lost = {}, false, {}
    for _, e in ipairs(FM.PickLost(pick)) do lost[e.key], lost[#lost + 1] = e, e end
    if type(pick.purchases) ~= "table" and not lost[1] then return nil end
    for i, e in ipairs(type(pick.purchases) == "table" and pick.purchases or EMPTY) do
        local ahPlan, vendorPlan = e.ah or 0, e.vendor or 0
        local ah = math_max(0, ahPlan - (ahPlan > 0 and BoughtFor(pick, e.key, pick.planAt) or 0))
        local vendor = math_max(0, vendorPlan - (vendorPlan > 0 and BoughtFor(pick, FM.VendorKey(e.key), pick.planAt, true) or 0))
        local bought = ahPlan - ah + vendorPlan - vendor
        local again, top = lost[e.key], e.top
        if again then
            if again.vendor then vendor = vendor + again.n else ah, top = ah + again.n, again.top end
            lost[e.key] = nil
        end
        local linked = ah > 0 and math_min(ah, FM.LinkedUnits(pick, e.key)) or 0
        changed = changed or bought > 0 or linked > 0 or again ~= nil
        list[i] = { key = e.key, ah = ah - linked, vendor = vendor, top = top, bought = bought, linked = linked, lost = again and again.n or 0 }
    end
    for _, e in ipairs(lost) do
        if lost[e.key] then
            local linked = math_min(e.n, FM.LinkedUnits(pick, e.key))
            local n = e.n - linked
            changed = true
            list[#list + 1] = { key = e.key, ah = e.vendor and 0 or n, vendor = e.vendor and n or 0, top = e.top, bought = 0, linked = linked, lost = e.n }
        end
    end
    return list, changed
end

-- The buy step of a craft pick as it is now (review round 1): the plan's purchases less what was bought since
-- (FM.PickPurchases), "buy 31 more Heavy Leather up to 2s 75c", "buy 12 more Silken Thread at ..." (FRV-634); tools as
-- planned. nil for the step as planned: nothing was bought since, and its first purchase names no vendor (the one
-- nearest to you is asked each time, so a frozen pick's follows a Refresh too, FRV-650); "bought the materials" and true
-- when nothing is left to buy at the AH or a vendor; "" when all it would buy comes from your other picks (FRV-722: its
-- step before says so). A purchase is in your mail until you take it out: this step counts
-- it at once, and a plan made again holds it from then on (FRV-309: its take step names it, and the new plan's purchases
-- since start after it: no unit counts twice)
function FM.PickBuyStep(pick)
    local all, changed = FM.PickPurchases(pick)
    local list, bought = {}, false
    for _, e in ipairs(all or EMPTY) do
        bought = bought or e.bought > 0
        if e.ah + e.vendor > 0 then list[#list + 1] = e end
    end
    local first = list[1]
    if not changed and not (first and first.vendor > 0) then return nil end
    local tools = pick.buyTools or pick.toolsToBuy or EMPTY -- (its station has a step of its own, FRV-740)
    if not first then
        if tools[1] then return "buy " .. table_concat(tools, ", "), false end
        return bought and "bought the materials" or "", true
    end
    local text = BuyText(first, pick.char)
    if first.bought > 0 then text = text:gsub("^buy (%S+)", "buy %1 more", 1) end
    local more = #list - 1 + #tools
    return text .. (more > 0 and string_format(" (+%d more)", more) or ""), false
end

-- The buy step of a vendor flip, "buy 20 Salt ..." without its name: "buy 20 at Tamar (Trade District, 5c each)": the
-- nearest vendor that asks no more than its plan counts, one with limited stock the plan's own (FRV-649, FRV-650)
function FM.VendorFlipStep(pick)
    local n = (tonumber(pick.listUnits) or 0) - (tonumber(pick.held) or 0)
    return string_format("buy %s %s", Count(n), FM.PicksAtVendor(pick.key, pick.unitCost, pick.offer, nil, pick.unitCost))
end

-- A pick that shares a crafting station (FRV-407): the picks it needs, by their numbers, at the start of its steps line
-- in orange: "Only do with Pick #2.", "Only do with Picks #2 and #5.", "Only do with Picks #2, #3 and #5."; nil for none
function FM.PickOnlyWithText(nums)
    if type(nums) ~= "table" or not nums[1] then return nil end
    local list = {}
    for i, n in ipairs(nums) do list[i] = "#" .. tostring(n) end
    if #list == 1 then return "Only do with Pick " .. list[1] .. "." end
    return "Only do with Picks " .. table_concat(list, ", ", 1, #list - 1) .. " and " .. list[#list] .. "."
end

-- The crafts left of a craft pick (Ctrl+click's count box, FRV-132): what its target still needs, else its plan's runs.
-- A craft that makes more on average: what the units left take at the sure yield (FRV-477), as the plan bought for (a
-- pick frozen before 1.135: at the average, pick.makes was the average then, FRV-412)
function FM.PickRunsLeft(pick)
    local crafted, _, left = FM.PickProgress(pick)
    if not crafted then return pick and pick.runs end
    if left <= 0 then return nil end
    return math_ceil(left / (pick.makes or 1) - 1e-9)
end

---------------------------------------------------------------- amounts you set (FRV-154, FRV-188)
-- The Picks tab's Amount column is an input: a craft's "make N", the units a vendor resell or a flip buys. A pick with
-- a number you set is a set pick: it takes your number by the plan's rules (the AH ladder, buy or craft, your stock, the
-- price to list at), whatever the batch, the room on the AH, its share of the gold and your minimum profit say (your
-- choice: under your minimum profit or at a loss its status icon says so, FM.PickStatus); the materials, a vendor's
-- limited stock and the flip rule still stop it, and then it makes or buys what they allow (amountNote in red in its
-- steps line, amountWhy in full in the input's tooltip, FRV-187). It keeps its place, and the plan is made again
-- around it (FM.ReplanPicks in trade/Calc.lua, as of the plan's own moment: what was bought and crafted since the plan
-- stays progress): the set picks take their gold and materials first, the other picks of the plan are chosen again for
-- what is left, with the same "Picks N" (the set picks count in it), and a pick that no longer fits goes out of scope.
-- A number set on a pick out of scope keeps it there: it takes nothing and changes nothing. With "Lock manual plan
-- changes" (tablePicksLockManual, default on) every new plan keeps them in their places with their numbers, the tab's
-- filters too; off, a new plan drops them. They are saved per character (r.setPicks[character][key], as FRV-169 does
-- for the sniper's trace): { n = your number, from = its candidate's kind (craft, vendor, flip; learn: a recipe to learn
-- first, FRV-381), pos = its place in its section, extra = true when out of scope, since = the plan time its crafts
-- count from, at = when it was set (a flip's purchases count from then), held = the units of yours a craft listed with
-- it then, held0 and got = the units of a vendor resell you held then and the most more of them seen since (no log
-- tells vendor purchases), gotPlan = its got when the last new plan kept it (FM.SetPicksPlanned), planAmount = the
-- plan's own total before your first number, what Reset amount gives back (FRV-652; none for an item you added), hours = the
-- length of its listing (FRV-830, 2 or 8: chosen with your number, ShowSet, then every plan that keeps the number keeps it), char = the
-- character whose recipe a craft is when that is not this one (FRV-892: its crafts count toward your number), and for a pick you
-- added from the row menu (FRV-381, "Add item to Picks...") added = true, prices = your max price by AH material
-- ({ [key] = copper }; a flip's is its own item) and addedAt = when it was last confirmed (FRV-386: the order of the
-- added picks at one place; at stays for counting) }. A set pick
-- ends when you empty its input (the plan picks the item again by its own numbers), when it is done (FM.SetPickLeft:
-- made, or for a flip or vendor resell bought), by "Remove from Picks" (the row menu: out of the plan, a later plan may
-- choose it again) and by Ignore.

-- This character's set picks { [key] = entry }; create: make the tables when there are none
local function SetPicksOf(create)
    local r = FM.R()
    if not r then return nil end
    if type(r.setPicks) ~= "table" then
        if not create then return nil end
        r.setPicks = {}
    end
    local char = FM.PlayerName()
    local mine = r.setPicks[char]
    if type(mine) ~= "table" then
        if not create then return nil end
        mine = {}
        r.setPicks[char] = mine
    end
    return mine, r, char
end

-- Your set pick of an item as saved (nil: none)
function FM.SetPickEntry(key)
    local mine = SetPicksOf(false)
    local e = mine and mine[key]
    return type(e) == "table" and e or nil
end

-- Saves your set pick of an item (e = its entry, which gets the key too), or drops it (e nil); the tables go once empty
function FM.SaveSetPick(key, e)
    if type(key) ~= "string" then return end
    local mine, r, char = SetPicksOf(e ~= nil)
    if not mine then return end
    if type(e) == "table" then e.key = key end
    mine[key] = e
    if next(mine) == nil then r.setPicks[char] = nil end
    if next(r.setPicks) == nil then r.setPicks = nil end
end

-- Your set picks dropped at once ("Keep edits" off: a new plan starts from its own numbers)
function FM.ClearSetPicks()
    local mine, r, char = SetPicksOf(false)
    if not mine then return end
    r.setPicks[char] = nil
    if next(r.setPicks) == nil then r.setPicks = nil end
end

-- Your set picks as a plan takes them, the well formed ones: { key, n, from, pos, extra, since, at, held, held0, got,
-- gotPlan, planAmount, hours, char, added, prices, addedAt }, those in the plan by their place, then those out of scope by theirs
function FM.SetPickList()
    local list = {}
    for key, e in pairs(SetPicksOf(false) or EMPTY) do
        local n = type(e) == "table" and tonumber(e.n)
        if type(key) == "string" and n and n >= 1
            and (e.from == "craft" or e.from == "vendor" or e.from == "flip" or e.from == "learn") then
            -- your max prices (FRV-381): whole copper from 1 by item key, the rest left out
            local prices
            for k, v in pairs(type(e.prices) == "table" and e.prices or EMPTY) do
                v = tonumber(v)
                if type(k) == "string" and v and v == v and v >= 1 and v < math.huge then
                    prices = prices or {}
                    prices[k] = math_floor(v)
                end
            end
            list[#list + 1] = { key = key, n = math_floor(n), from = e.from, pos = math_max(1, math_floor(tonumber(e.pos) or 1)),
                extra = e.extra == true or nil, since = tonumber(e.since) or 0, at = tonumber(e.at) or 0,
                held = math_max(0, math_floor(tonumber(e.held) or 0)), held0 = math_max(0, math_floor(tonumber(e.held0) or 0)),
                got = math_max(0, math_floor(tonumber(e.got) or 0)), gotPlan = tonumber(e.gotPlan),
                planAmount = tonumber(e.planAmount), -- the plan's own number before yours (FRV-652)
                hours = (e.hours == 2 or e.hours == 8) and e.hours or nil, char = type(e.char) == "string" and e.char or nil,
                added = e.added == true or nil, prices = prices,
                -- the last Confirm of an added pick (FRV-386); one saved before 1.110 has none: when it was added
                addedAt = e.added == true and (tonumber(e.addedAt) or tonumber(e.at) or 0) or nil }
        end
    end
    table_sort(list, function(a, b)
        if (a.extra or false) ~= (b.extra or false) then return not a.extra end
        if a.pos ~= b.pos then return a.pos < b.pos end
        -- at one place a pick of "Add item to Picks..." first, the newest Confirm of them first (an edit too, FRV-386):
        -- it was priced as the plan's first pick (review round 1 of PR 155)
        if (a.added or false) ~= (b.added or false) then return a.added == true end
        if a.added and a.addedAt ~= b.addedAt then return a.addedAt > b.addedAt end
        return a.key < b.key
    end)
    return list
end

-- What a set pick still makes or buys of your number, what it did since you set it and (a craft) the units its crafts
-- made, the extra units of one that makes more on average included (FRV-477): a craft its crafts since its
-- plan time (since), a flip its AH purchases since you set it (the purchase log, and this session's buyouts of an item
-- sold per auction), a vendor resell the most units more you held since (got). asOf: a plan made again as of its moment
-- (FRV-188) counts only what was done before it; what came after is its progress in that plan (a craft's
-- FM.PickProgress, what a flip's sniper still buys), so a set pick done since stays at its number until a new plan
-- (review round 1 of PR 90: dropped, the plan's own number came back and the sniper bought its materials again)
function FM.SetPickLeft(e, asOf)
    local n = math_floor(tonumber(e.n) or 0)
    local done, units
    if e.from == "craft" or e.from == "learn" then
        local since = tonumber(e.since) or 0
        -- your number of a craft that makes more on average counts its crafts at the sure yield (FRV-477); units: what
        -- they made, the extra units included
        local sure = FM.SureMakesOf(e.key)
        done = FM.CraftedSince and FM.CraftedSince(e.key, since, sure, true, e.char) or 0
        units = sure and FM.CraftedSince and FM.CraftedSince(e.key, since, nil, true, e.char) or nil
        if asOf and FM.CraftedSince then
            done = done - FM.CraftedSince(e.key, math_max(since, asOf), sure, true, e.char)
            if units then units = units - FM.CraftedSince(e.key, math_max(since, asOf), nil, true, e.char) end
        end
    elseif e.from == "flip" then
        local function Bought(since)
            return (FM.BoughtSince and FM.BoughtSince(e.key, since) or 0) + (FM.ItemBoughtSince and FM.ItemBoughtSince(e.key, since) or 0)
        end
        local at = tonumber(e.at) or 0
        done = Bought(at)
        if asOf then done = done - Bought(math_max(at, asOf)) end
    else
        -- no log of vendor purchases: as of a plan made before you set it, none; as of a later one what it had then
        -- (gotPlan, FM.SetPicksPlanned, review round 2 of PR 90: bought in full since, it stays at your number)
        done = tonumber(e.got) or 0
        if asOf then done = (tonumber(e.at) or 0) >= asOf and 0 or (tonumber(e.gotPlan) or done) end
    end
    done = math_max(0, math_floor(done))
    if e.from == "craft" or e.from == "learn" then
        return n - done, done, units and math_max(0, math_floor(units)) or done
    end
    return n - done, done
end

-- What one craft of an item makes for sure when its recipe makes more on average (FRV-477: Master Chef, FRV-412; the
-- recipe the market table uses, FM.Sources().byKey), else nil: what the progress of your number for it counts per craft
function FM.SureMakesOf(key)
    local sources = FM.Sources and FM.Sources()
    local craft = type(key) == "string" and sources and sources.byKey and sources.byKey[key]
    if not (craft and FM.CraftYieldAverage(craft)) then return nil end
    return craft.makes or 1
end

-- Before a plan: the set picks that ended go (done, ignored, malformed); keepDone: a plan made again after an edit
-- keeps the done ones (they end at the next new plan, FRV-188 item 5). Returns how many went
function FM.PruneSetPicks(keepDone)
    local mine = SetPicksOf(false)
    if not mine then return 0 end
    local keep = {}
    for _, e in ipairs(FM.SetPickList()) do
        if (keepDone or FM.SetPickLeft(e) >= 1) and not FM.IsExcluded(e.key) then keep[e.key] = true end
    end
    local gone = 0
    for key in pairs(mine) do
        if not keep[key] then gone = gone + 1 end
    end
    for key in pairs(mine) do
        if not keep[key] then FM.SaveSetPick(key, nil) end
    end
    return gone
end

-- A new plan keeps your set picks (trade/Calc.lua's FM.KeptSetPicks): what each vendor resell had bought by then, for
-- the plans made again of it (FM.SetPickLeft with asOf)
function FM.SetPicksPlanned()
    for _, e in pairs(SetPicksOf(false) or EMPTY) do
        if type(e) == "table" and e.from == "vendor" then e.gotPlan = tonumber(e.got) or 0 end
    end
end

-- Your bags or bank changed (trade/Sources.lua, FM.CheckStock): a vendor resell you set counts the units you hold more
-- than when you set it, the most seen (bought at the vendor; listing them later takes nothing back)
function FM.SetPicksStock()
    for key, e in pairs(SetPicksOf(false) or EMPTY) do
        if type(e) == "table" and e.from == "vendor" and FM.Owned then
            local all = FM.Owned(key)
            local more = math_floor((tonumber(all) or 0) - (tonumber(e.held0) or 0))
            if more > (tonumber(e.got) or 0) then e.got = more end
        end
    end
end

-- The candidate of a set pick from the rows of the pass (the tab's filters do not drop it): a learned craft, a vendor
-- resell, a flip, a recipe to learn you can learn now
-- (FRV-381: its craft once you learned it); nil while the pass has none
-- A pick of the plan a light pass holds (e.pin, FRV-768): the recipe and the character its plan chose (its row)
local function SetCandidate(out, e)
    local own = e.pin and type(e.was.row) == "table" and e.was.row.craft and e.was.row or nil
    local rows = e.from == "vendor" and out.vendor or (e.from == "flip" and out.flips or out.crafts)
    local found
    for _, row in ipairs(rows or EMPTY) do
        if row.key == e.key then
            found = row
            break
        end
    end
    -- a vendor resell or a flip the tabs left out (its price moved): the pass's row of its own (out.setRows, review round
    -- 2 of PR 90)
    if not found and e.from ~= "craft" then
        for _, row in ipairs(out.setRows or EMPTY) do
            if row.key == e.key and row.setFrom == e.from then found = row end
        end
    end
    if not found then return nil end
    if e.from == "vendor" then return { kind = "vendor", row = found } end
    if e.from == "flip" then return { kind = "flip", row = found } end
    -- a craft or a recipe to learn: the first of the characters that count who can make it, else who can learn it now
    -- (FRV-622); of all of them when none that counts can
    local can, learn, ways = {}, {}, {}
    local function Read(rows)
        for _, row in ipairs(rows) do
            if row.sell and row.cost and row.parts and not row.missing and not row.craft.later then
                if row.learned then
                    can[#can + 1] = row
                elseif e.from == "learn" and row.learned == false then
                    -- the cheapest way it can be learned now (Learnable; one only within the filters' caps is
                    -- information, no pick)
                    local l = Learnable(row)
                    if l and l.kind == "learn" then learn[#learn + 1], ways[row] = row, l end
                end
            end
        end
    end
    if own then Read({ own }) end
    -- (a frozen pick made again stays with the character that made its progress, FRV-892)
    if e.crafter then Read(FM.CrafterRows(found, e.crafter)) end
    if not can[1] and not learn[1] then Read(FM.CrafterRows(found, P.char)) end
    if not can[1] and not learn[1] then Read(FM.CrafterRows(found)) end
    if can[1] then
        local sorted, entries = FM.SortCrafters(can)
        return { kind = "craft", row = sorted[1], crafters = entries, dipOnly = TooLittle(sorted[1]) or nil }
    end
    if learn[1] then
        local sorted, entries = FM.SortCrafters(learn, function(row) return ways[row].route end)
        local row = sorted[1]
        local l = ways[row]
        return { kind = "learn", row = row, crafters = entries, dipOnly = TooLittle(row) or nil, learnCost = l.price, req = l.req, skill = l.skill, level = l.level,
            charLevel = l.charLevel, where = l.where, ah = l.ah, pattern = l.pattern, repNeed = l.repNeed, barter = l.barter,
            costs = l.costs, paidIn = l.paidIn }
    end
    return nil
end

-- A set pick's candidate, and what FM.SetPickLeft says of your number by the crafts of the character that makes it now
-- (FRV-892)
function FM.SetPickFor(out, e, asOf)
    local c = SetCandidate(out, e)
    if c and (e.from == "craft" or e.from == "learn") then e.char = FM.CraftOtherChar(c.row.craft) end
    return c, FM.SetPickLeft(e, asOf)
end

-- A pick's status as of now (FRV-188, the Picks tab's column after Expected): "loss" when it loses money (Expected
-- under 0), "warn" when it earns less than your minimum profit (rule: the plan's Profit; its amount on all the pick's
-- units, FRV-635) or is a recipe to learn you set whose weighted week is short (pick.weekShort, FRV-750; the fourth
-- value says why), else nil. sellNow: the
-- price its item counts at in the pass shown when that pass is newer than the plan (a plan held by "Lock plan after
-- refresh" after a scan): a craft, a vendor resell or a Stock pick reads its unit profit and Expected at it (a flip has
-- its own AH check, a wait lists later). Of a pick that keeps units for other picks (FRV-722) only what it lists moves
-- with the price, and one that lists none is not held to your minimum profit. Returns the status, the Expected and the
-- unit profit it read
function FM.PickStatus(pick, sellNow, rule)
    if type(pick) ~= "table" or type(pick.unitProfit) ~= "number" then return nil end
    local unit, expected = pick.unitProfit, FM.PickExpected(pick) or 0
    local kept = FM.KeptUnits(pick)
    -- (one frozen before 1.172 has no total: its listing's units)
    local units = tonumber(pick.profitUnits) or math_max(1, tonumber(pick.listUnits) or 1)
    local total = tonumber(pick.profitAll) or unit * units
    local sell = pick.countAt or pick.listAt -- (in a risen market its profit is of the price it counts at, FRV-784)
    if type(sellNow) == "number" and type(sell) == "number" and sellNow ~= sell and not pick.wait
        and pick.kind ~= "flip" then
        local d = (sellNow - sell) * (1 - AH_CUT)
        unit, total = unit + d, total + units * d
        expected = expected + (pick.conf or 1) * (pick.sellShare or 0) * ((pick.listUnits or 0) - kept) * d
    end
    if expected < -0.5 then return "loss", expected, unit end
    if kept > 0 and kept >= (pick.listUnits or 0) then return nil, expected, unit end
    if type(pick.unitCost) == "number" and type(rule) == "table"
        and not FM.PickEarns(rule, unit, pick.unitCost, units, total) then
        return "warn", expected, unit
    end
    if type(pick.weekShort) == "string" then return "warn", expected, unit, pick.weekShort end
    return nil, expected, unit
end

-- A set pick as the table shows it (FRV-188): your number (amountSet, amountWant), what it reaches (amount: what it did
-- since you set it and what it makes or buys now; a craft's target the same: its make step "make 30" when the materials
-- allow only 30 of your 100), and for a set flip what you bought of it since the plan's moment (by hand or by the sniper;
-- a new plan's is its pass's start, FRV-608) off what it still buys (review round 1 of PR 90; the sniper follows these
-- units): buysOff units, of the purchases since buysAt (FM.PickBuysLeft takes off the later ones, FRV-608). c = its
-- candidate (c.set, c.left); P is the pass's
local function ShowSet(p, c)
    p.amountSet, p.amountWant = true, c.set.n
    p.planAmount = tonumber(c.set.planAmount) -- the plan's own number, for Reset amount (FRV-652)
    -- the length its listing got with your number stays with it (FRV-830), as saved for the next plans
    local saved = not c.set.pin and p.kind ~= "flip" and FM.SetPickEntry(p.key) or nil
    if saved and saved.n == c.set.n and not saved.hours then saved.hours = p.listHours end
    if saved then saved.char = FM.PickMaker(p) end -- whose crafts count toward it (FRV-892)
    -- a pick you added with your max prices (FRV-381): the sniper gets them as they are (FRV-558, no threshold), and an
    -- accepted one has them for a new number also when your number itself is gone (FM.SetFrozenAmount)
    p.ownPrices = type(c.set.prices) == "table" and FM.FrozenCopy(c.set.prices) or nil
    p.amount = c.set.n - c.left + (p.amount or 0)
    -- its profit counts your whole number, what it did of it already too (FRV-635)
    if p.profitUnits and p.amount > p.profitUnits then
        p.profitAll = (p.profitAll or 0) + (p.amount - p.profitUnits) * (p.unitProfit or 0)
        p.profitUnits = p.amount
    end
    if p.target then p.target, p.targetWhole = p.amount, nil end
    if c.set.from == "flip" then
        local since = math_max(c.set.at or 0, P.asOf or P.now)
        p.buysAt = since
        local bought = (FM.BoughtSince and FM.BoughtSince(p.key, since) or 0)
            + (FM.ItemBoughtSince and FM.ItemBoughtSince(p.key, since) or 0)
        for _, b in ipairs(bought > 0 and p.buys or EMPTY) do
            if b.key == p.key then
                p.buysOff = (p.buysOff or 0) + math_min(b.ah or 0, bought)
                b.ah = math_max(0, (b.ah or 0) - bought)
            end
        end
    end
end

---------------------------------------------------------------- a plan that is held (FRV-768)
-- A light pass (trade/Calc.lua, FM.LightStands) reads the plan shown again from what you hold now: the planner judges the
-- plan's items alone, each pick with the number the plan gave it, by the rules of a pick of your number. ctx.light of
-- FM.PlanPass: { only = the items Candidates makes candidates for (those out of scope, the Stock picks, your frozen picks),
-- changed = those of the rows outside the plan with units that came or left, beats (FRV-769; new: the planner names the one
-- that is worth a new plan, SomethingNew),
-- stock = { { key, pos, was }, ... } the plan's Stock picks, after = { [key] = the plan's picks before the step a pick out of
-- scope dropped out at }, share, places = trade.pickShare, trade.pickPlaces }. ctx.set has your set picks and the plan's own
-- (FM.PlanPin), each with was = the pick shown. Those are temporary: nothing of them is saved

-- A pick of the plan's own (no Stock pick) as an entry of ctx.set, in its place; now: the moment of its plan
function FM.PlanPin(p, pos, now)
    local n = tonumber(p.amount) or tonumber(p.made) or 0
    if p.amountSet then
        n = tonumber(p.amountWant) or n
    elseif (p.from == "craft" or p.from == "learn") and p.target ~= n then
        n = n + (tonumber(p.base) or 0) -- one a plan carried (FM.PickCarry) has the rest as its amount
    end
    return { pin = true, was = p, key = p.key, from = p.from, pos = pos,
        -- its whole number since its count began (pinN: as the light pass before had it)
        n = not p.amountSet and tonumber(p.pinN) or n,
        -- a number you set that is saved nowhere any more (Keep edits off, then unfrozen) shows as yours still
        mark = p.amountSet, planAmount = p.planAmount,
        since = tonumber(p.since) or now, at = tonumber(p.goalStart) or tonumber(p.buysAt) or now, char = FM.PickMaker(p),
        held = math_max(0, math_floor(tonumber(p.heldOwn) or 0)), got = p.kind == "vendor" and FM.PickGoal(p) or 0,
        prices = p.ownPrices }
end

-- What a pick read again (p, after ShowSet) keeps of the one shown: set.was, a set pick's or one of FM.PlanPin's, which
-- shows no mark of an amount you set. Returns whether it has fewer units than its number
function FM.PinShown(p, set)
    local was, short = set.was, false
    p.wideShare, p.moreGold, p.listPos = was.wideShare, was.moreGold, was.listPos
    if not set.pin or set.mark then
        p.planInvest = was.planInvest
        return false
    end
    -- (a craft that makes several can make more than its number: it is no other pick for that)
    local less = math_max(0, set.n - (p.amount or 0))
    short = less > 0
    p.pinN, p.amount = set.n, was.amount and was.amount - less
    if not was.amount then p.amountEdit, p.amountStep = nil, nil end -- (a recipe to learn has none)
    p.amountSet, p.amountWant, p.amountNote, p.amountWhy, p.planAmount, p.overBudget = nil, nil, nil, nil, nil, nil
    p.target, p.targetWhole, p.crafters = was.target, was.targetWhole, was.crafters
    if p.kind == "flip" then p.goalStart = set.at end -- (its count goes on from where it began)
    for _, s in ipairs(was.stations or EMPTY) do
        if s.shared then p.stationWith = was.stationWith end
    end
    return short
end

-- A Stock pick of a plan that is held, whose units read again are others than its number: as it was, with where they are
-- now; nil once you hold fewer than it still lists. rank: its place
function FM.PinStock(was, rank)
    FM.PicksHolder(was.char)
    local n = math_floor(tonumber(was.listUnits) or 0)
    local posted = was.goalFrom and FM.PostedSince and FM.PostedSince(was.key, was.goalFrom, was.char) or 0
    local left, all = n - posted, HeldOf(was.key)
    if left < 1 or all < left then return nil end
    local p = FM.FrozenCopy(was)
    p.row, p.extra = was.row, nil
    for _, line in ipairs(p.reasons) do
        if line[1] == "l" and line[2] == "You hold" then
            line[3] = string_format("%s in %s%s", Count(all), (StockWhere(all, p.key, true)), n < all and ", list " .. Count(n) or "")
        end
    end
    local _, _, _, onChars, chars = StockWhere(left, p.key, true, nil, p.char)
    for i = #p.steps - 1, 1, -1 do -- (Evaluate's step of the units on your other characters, anew)
        if p.steps[i]:find("^mail ") then table.remove(p.steps, i) end
    end
    if onChars > 0 then
        table.insert(p.steps, #p.steps, string_format("mail %s %s from %s to %s", Count(onChars), Name(p.key), chars,
            tostring(p.char or FM.PlayerName())))
    end
    FM.KeepTaken(p, rank)
    return p
end

---------------------------------------------------------------- frozen plans (FRV-404)
-- "Freeze this plan" (a Picks row's menu, trade/PickState.lua FM.FreezePick): one pick of the plan stays exactly as it was shown
-- (its amount, Invest, Expected, steps and tooltip) while the other picks follow Auto-refresh and Refresh. It is saved
-- per character (r.frozenPicks[character][key] = { pick = the pick as shown, FM.FrozenCopy; pos = its place in the plan;
-- at = when you froze it }), so it stays across new plans and /reload, with "Keep edits" on or off. Every plan
-- (FM.ComputePicks) puts a copy of it in its place, and it takes what it still needs first (FM.FrozenNeeds,
-- FM.FrozenTake): the gold (its Invest less what was bought for it, at its prices, and less what its crafts made no
-- longer need), the AH units it still buys and your units its crafts still use, so the plan's other picks are chosen
-- for what is left; its item is no choice of the plan's, and it counts in "Picks N" like a set pick. Its progress
-- (crafts, purchases) counts from its own plan as before: what its plan had given it of the purchases when you froze it
-- stays its own (frozenBought), and the purchases since are its own first, before the plan's other picks get any
-- (FM.FrozenBoughtFor). A flip counts what you bought of its item since the scan it came from (as its live check
-- does); a vendor resell has no progress, as in the plan: it keeps its whole Invest. When the AH lists fewer units at
-- its "up to" price than it still buys (frozenShort) it stays frozen with a red note: you decide, Unfreeze plans it
-- anew. It ends by "Unfreeze this plan" (FM.UnfreezePick: the plan chooses the item by its own numbers again, a number
-- you set on it applies again), by Ignore, once it is completed (FRV-626) and by Mark as completed; Hide plan from Picks
-- keeps it away for a time. Since 1.167 its Amount can be set (FM.SetFrozenAmount: your new target, its progress kept);
-- Edit pick... and Remove from Picks wait until you unfreeze it

-- This character's frozen picks { [key] = entry }; create: make the tables when there are none
function FM.FrozenPicksOf(create)
    local r = FM.R()
    if not r then return nil end
    if type(r.frozenPicks) ~= "table" then
        if not create then return nil end
        r.frozenPicks = {}
    end
    local char = FM.PlayerName()
    local mine = r.frozenPicks[char]
    if type(mine) ~= "table" then
        if not create then return nil end
        mine = {}
        r.frozenPicks[char] = mine
    end
    return mine, r, char
end

-- The one-time repair of the frozen picks' targets (FRV-890, R.targetsRepair; a bucket at this number or above is left
-- alone): until 1.225.16 an automatic plan that could make only a part of a carried pick showed the plan's old number, and
-- a pick frozen or accepted from it kept it: "make 54" with the materials of 19, and 54 for the craft queue. Its target
-- becomes what its plan makes and what was crafted before; one whose plan makes none (a Stock pick) loses its make step.
-- A number you set stays. Returns how many changed
local TARGETS_REPAIR = 1
FM.TARGETS_REPAIR = TARGETS_REPAIR -- the test of FRV-437 marks a bucket one above it

function FM.RepairFrozenTargets(r)
    if type(r) ~= "table" or (type(r.targetsRepair) == "number" and r.targetsRepair >= TARGETS_REPAIR) then return 0 end
    r.targetsRepair = TARGETS_REPAIR
    local fixed = 0
    for _, mine in pairs(type(r.frozenPicks) == "table" and r.frozenPicks or EMPTY) do
        for _, e in pairs(type(mine) == "table" and mine or EMPTY) do
            local p = type(e) == "table" and type(e.pick) == "table" and e.pick or EMPTY
            if not p.amountSet and type(p.target) == "number" and type(p.made) == "number" then
                local can = p.made + (tonumber(p.base) or 0)
                if can >= 1 and p.target > can then
                    p.target, fixed = can, fixed + 1
                elseif can < 1 and p.kind == "stock" and p.makeStep == 1 and type(p.steps) == "table" then
                    table.remove(p.steps, 1)
                    for i, line in ipairs(type(p.reasons) == "table" and p.reasons or EMPTY) do
                        if type(line) == "table" and line[1] == "p" and line[2] == "Make" then
                            table.remove(p.reasons, i)
                            break
                        end
                    end
                    p.target, p.since, p.base, p.makeStep, fixed = nil, nil, nil, nil, fixed + 1
                end
            end
        end
    end
    return fixed
end

-- Your frozen pick of an item as saved (nil: none)
function FM.FrozenPickEntry(key)
    local mine = FM.FrozenPicksOf(false)
    local e = mine and mine[key]
    return type(e) == "table" and type(e.pick) == "table" and e or nil
end

-- Saves your frozen pick of an item (e = its entry), or drops it (e nil); the tables go once empty
function FM.SaveFrozenPick(key, e)
    if type(key) ~= "string" then return end
    local mine, r, char = FM.FrozenPicksOf(e ~= nil)
    if not mine then return end
    mine[key] = e
    if next(mine) == nil then r.frozenPicks[char] = nil end
    if next(r.frozenPicks) == nil then r.frozenPicks = nil end
end

-- A pick copied for keeping (the saved one, and each plan's own copy of it): strings, booleans, finite numbers and
-- tables of them; its row and the pass's tables (cand, trial) and anything else stay out
function FM.FrozenCopy(v, depth, seen)
    local t = type(v)
    if t == "string" or t == "boolean" then return v end
    if t == "number" then return (v == v and v ~= math.huge and v ~= -math.huge) and v or nil end
    if t ~= "table" then return nil end
    depth, seen = depth or 0, seen or {}
    if depth > 8 or seen[v] then return nil end
    seen[v] = true
    local out = {}
    for k, x in pairs(v) do
        local kt = type(k)
        if (kt == "string" and k ~= "row" and k ~= "cand" and k ~= "trial") or (kt == "number" and k == k) then
            out[k] = FM.FrozenCopy(x, depth + 1, seen)
        end
    end
    seen[v] = nil
    return out
end

-- Your frozen picks as a plan takes them, the well formed ones by their places: { key, pick, pos, at }
function FM.FrozenPickList()
    local list = {}
    for key, e in pairs(FM.FrozenPicksOf(false) or EMPTY) do
        if type(key) == "string" and type(e) == "table" and type(e.pick) == "table" and e.pick.key == key then
            list[#list + 1] = { key = key, pick = e.pick, pos = math_max(1, math_floor(tonumber(e.pos) or 1)), at = tonumber(e.at) or 0 }
        end
    end
    table_sort(list, function(a, b)
        if a.pos ~= b.pos then return a.pos < b.pos end
        return a.key < b.key
    end)
    return list
end

-- The frozen picks a new plan keeps: one of an item you ignore ends (as a set pick's does), a malformed one goes, and
-- with "Hide completed plans automatically" (FRV-626, on by default) a completed one leaves with its number. Returns
-- them and the items of the completed ones that left ({ key, ... }, the sniper follows: they buy nothing more).
-- Third: what those that left had bought since the new plan's moment (FM.PlanMoment), its trade.pickSpent (nil: nothing)
function FM.KeptFrozenPicks()
    local mine = FM.FrozenPicksOf(false)
    if not mine then return nil, {} end
    local keep, done = {}, {}
    local hide = FM.GetSettings().tablePicksHideDone ~= false
    for _, e in ipairs(FM.FrozenPickList()) do
        if not FM.IsExcluded(e.key) then
            local finished = FM.PickDone(e.pick)
            if finished then e.pick.doneAt = e.pick.doneAt or FM.Now() end
            if hide and finished then done[#done + 1] = e.key else keep[e.key] = true end
        end
    end
    local drop = {}
    for key in pairs(mine) do
        if not keep[key] then drop[#drop + 1] = key end
    end
    if drop[1] then FM.KeepShares() end
    local spent, moment = {}, FM.PlanMoment()
    local shown = type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY
    for _, key in ipairs(drop) do
        local entry = FM.FrozenPickEntry(key)
        if entry then
            -- the plan shown until this one is made: it has the pick still, or had it hidden
            local there = false
            for _, p in ipairs(shown) do there = there or type(p) == "table" and p.frozen and p.key == key end
            if not there and shown ~= EMPTY then FM.SpendShare(entry.pick) end
            local spans = type(entry.pick.boughtIn) == "table" and entry.pick.boughtIn or EMPTY
            local last, since = spans[#spans], 0
            for _, n in pairs(last and moment and last.at >= moment and last.n or EMPTY) do since = since + n end
            if since > 0 then spent[#spent + 1] = FM.SpentPick(entry.pick) end
        end
        FM.SaveFrozenPick(key, nil)
    end
    for _, key in ipairs(done) do FM.SaveSetPick(key, nil) end
    return FM.FrozenPickList(), done, spent[1] and spent or nil
end

-- The picks the purchases of an item are shared over (FRV-626): those given, your frozen picks that are not among them
-- (one you hid, a completed one: what was bought for it stays its own) and those that left the plan shown
-- (trade.pickSpent, FM.SpendShare)
function FM.SharingPicks(picks)
    local list, has = {}, {}
    for _, p in ipairs(picks) do
        list[#list + 1] = p
        if type(p) == "table" and p.key then has[p.key] = true end
    end
    for _, e in ipairs(FM.FrozenPickList()) do
        if not has[e.key] then list[#list + 1] = e.pick end
    end
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.pickSpent) == "table" and FM.trade.pickSpent or EMPTY) do
        list[#list + 1] = p
    end
    return list
end

-- The number of a pick that is frozen now, or whose count starts again now: after all the others of this character (the
-- order they take the purchases in, FM.FrozenBoughtFor)
function FM.NextFrozenNo()
    local no = 0
    for _, e in ipairs(FM.FrozenPickList()) do no = math_max(no, tonumber(e.pick.frozenNo) or 0) end
    return no + 1
end

-- Whenever the picks that share the purchases change (one is accepted or frozen, leaves, starts its count again, is
-- unfrozen or hidden; FRV-626), each frozen pick keeps what was bought for it until now (frozenBought) and takes
-- purchases from now on (boughtAt). Else the purchases of one that goes, used up by its crafts, fell to the next: it
-- showed its materials as bought and the sniper stopped buying them. All of them at once, that one too (FM.SpendShare
-- keeps its count): the share of one counted from now beside one that still counts from earlier mixes their units
function FM.KeepShares()
    if not FM.BoughtSince then return end
    local now, list, kept = FM.Now(), {}, {}
    for _, e in ipairs(FM.FrozenPickList()) do list[#list + 1] = e.pick end
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        -- the others of the plan shown: one you unfroze shares with them, and a completed one that the plan being made
        -- left out already still has its own
        if type(p) == "table" and not (p.frozen and FM.FrozenPickEntry(p.key)) then list[#list + 1] = p end
    end
    for _, p in ipairs(list) do
        -- (a flip frozen before 1.167 has no share, FM.FrozenFlipBought)
        if not p.frozen and p.boughtAt or p.frozen and type(p.frozenAt) == "number" and (p.planAt or p.goalBase) then
            local got, spans = FM.ShareNow(p, list, now)
            kept[p.key] = { got = got, at = math_max(now, tonumber(p.boughtAt) or 0), spans = spans } -- (a hidden one is paused: later)
        end
    end
    for key, k in pairs(kept) do FM.SetShare(key, k.at, k.got, k.spans) end
end

-- What was bought for a pick until now, by item ({ [key] = units }; a frozen one's share among the frozen picks of list,
-- any other's as its plan counts it), and in which times (boughtIn: { at, to, n = { [key] = units }, skip } each, the
-- oldest first): since the plan shown, and since the moment of a plan being made (FM.PlanMoment: a pass takes seconds,
-- and you buy meanwhile). Their other picks count the purchases from there, and the units of before it are none of them.
-- With skip (FM.ShareSkip) and done (it was completed)
function FM.ShareNow(p, list, now)
    local trade = type(FM.trade) == "table" and FM.trade or EMPTY
    local shown = tonumber(trade.pickNow) or tonumber(trade.pickAt) or now
    local moment = FM.PlanMoment()
    local got, spans = {}, { { at = shown, n = {} }, skip = FM.ShareSkip(p, now), done = p.doneAt and true or nil }
    if moment and moment > shown and moment < now then
        spans[1].to, spans[2] = moment, { at = moment, n = {} }
    end
    local function Got(b, upTo)
        if p.kind == "vendor" then return FM.VendorFlipBought(p, upTo, list) end
        if not p.frozen and not p.boughtAt then return math_min(b.ah or 0, FM.UnitsBought(p, b.key, true, upTo)) end
        if type(p.planAt) == "number" then
            return FM.FrozenBoughtFor(p, b.key, p.planAt, FM.BoughtSince(b.key, p.planAt) or 0, list, upTo)
        end
        return FM.FrozenFlipBought(p, b.key, upTo, list)
    end
    for _, b in ipairs(FM.SharedBuys(p)) do
        got[b.key] = Got(b)
        for _, s in ipairs(spans) do
            s.n[b.key] = math_max(0, (s.to and Got(b, s.to) or got[b.key]) - Got(b, s.at))
        end
    end
    spans[#spans].to, spans[#spans].skip = now, spans.skip.n
    return got, spans
end

-- The units of a pick's purchases logged this very second until now: shared out already, none of those it takes from now
-- on (the log counts in seconds)
function FM.ShareSkip(p, now)
    local n = {}
    for _, b in ipairs(FM.BoughtSince and FM.SharedBuys(p) or EMPTY) do n[b.key] = FM.BoughtSince(b.key, now) end
    return { at = now, n = n }
end

-- A frozen pick takes purchases from `at` on and has got of those before (FM.ShareNow's got and spans; nil: what it had,
-- with skip): its saved copy and the one shown
function FM.SetShare(key, at, got, spans, skip)
    local entry = FM.FrozenPickEntry(key)
    local list = { entry and entry.pick or nil }
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if type(p) == "table" and p.key == key and (p.frozen or p.boughtAt) then list[#list + 1] = p end
    end
    for _, p in ipairs(list) do
        p.boughtAt = at
        if got then p.frozenBought, p.boughtIn = FM.FrozenCopy(got), FM.FrozenCopy(spans) end
        if skip then
            p.boughtIn = type(p.boughtIn) == "table" and p.boughtIn or {}
            p.boughtIn.skip = FM.FrozenCopy(skip)
        end
    end
end

-- A frozen pick you hid (FRV-627) keeps what was bought for it and takes no purchases until it is back: until then they
-- are the plan's (boughtAt = the end of its time). One shown again before that takes them from now on. Called when you
-- hide or show one, before each plan (StartPass) and each purchase (FM.PickMark): the hidden picks are the realm's, a
-- frozen pick is one character's, and another character may have hidden the item or shown it again
function FM.SyncPauses()
    if not FM.BoughtSince then return end
    local hidden, now, pause = FM.HiddenPicks(), FM.Now(), {}
    for _, e in ipairs(FM.FrozenPickList()) do
        local p, h = e.pick, hidden[e.key]
        local at = tonumber(p.boughtAt) or 0
        if not p.doneAt and type(p.frozenAt) == "number" and (p.planAt or p.goalBase) then
            if h and at ~= h.till then
                pause[#pause + 1] = { key = e.key, till = h.till }
            elseif not h and at > now then
                FM.SetShare(e.key, now, nil, nil, FM.ShareSkip(p, now))
            end
        end
    end
    if pause[1] then FM.KeepShares() end
    for _, e in ipairs(pause) do FM.SetShare(e.key, e.till) end
end

-- A frozen pick leaves the plan shown, or starts its count again (FRV-626, after FM.KeepShares): what was bought for it
-- until now stays its own for the plan's other picks, which count the purchases since the plan. The next new plan counts
-- from its own moment and needs only what was bought since (FM.KeptFrozenPicks). moved: units of it that go over to its
-- new target instead ({ [key] = units }, FM.SetFrozenAmount). Returns what trade.pickSpent was (to put it back)
function FM.SpendShare(pick, moved)
    local trade = FM.trade
    local before = trade.pickSpent
    if type(pick) ~= "table" or not (pick.frozen or pick.boughtAt) then return before end
    local list = {}
    for i, p in ipairs(type(before) == "table" and before or EMPTY) do list[i] = p end
    list[#list + 1] = FM.SpentPick(pick, moved)
    trade.pickSpent = list
    return before
end

-- What trade.pickSpent has of a pick (FM.SpendShare): the fields of its share, with the units counted until now
function FM.SpentPick(pick, moved)
    local spent = { spent = true }
    for _, field in ipairs({ "key", "kind", "frozen", "frozenAt", "frozenNo", "boughtAt", "boughtIn", "boughtOut", "frozenBought", "planAt", "purchases", "buys",
        "goalBase", "goalStart", "goalFrom", "amount", "listUnits", "held", "doneAt" }) do
        spent[field] = FM.FrozenCopy(pick[field])
    end
    -- it takes nothing any more (FM.KeepShares counted until now)
    spent.doneAt = spent.doneAt or FM.Now()
    if type(spent.boughtIn) == "table" then spent.boughtIn.done = true end
    for key, n in pairs(moved or EMPTY) do
        local spans = type(spent.boughtIn) == "table" and spent.boughtIn or EMPTY
        for _, had in ipairs({ spent.frozenBought or EMPTY, spans[#spans] and spans[#spans].n or EMPTY }) do
            if had[key] then had[key] = math_max(0, had[key] - n) end
        end
    end
    return spent
end

-- The AH purchases of an item shared over the picks of a plan with a frozen pick in it (FRV-404; BoughtFor), or with
-- picks of different plan times (one you unfroze in a plan held: review round 1 of PR 164, it and the newer picks
-- counted the same purchases): a frozen pick keeps what its plan had given it when you froze it (frozenBought, of the
-- purchases from its plan to the freeze) and takes the purchases since then first (you committed to it), the one frozen
-- first before the others; then the other picks, the plan's before those out of scope, the crafts before a flip you
-- unfroze, the oldest plan time first and within one in the plan's order, each from the purchases since its own
-- plan, the oldest first, up to what it buys (at one plan time and without a frozen pick that is BoughtFor's
-- sharing). A frozen pick of a plan being made counts as its copy in the plan shown (the same item, frozen); one
-- frozen before 1.111.1 has no frozenBought and takes the purchases since its plan first. A frozen AH flip takes its
-- share in the same order (FRV-626: a flip you acted on and a craft of the same item counted the same purchases);
-- one frozen before 1.167 has no goalBase and stays out of it (FM.FrozenFlipBought). total: the purchases since
-- planAt; upTo: a plan made again as of its moment (P.asOf) counts only the purchases before it; flight: units just
-- bought that the purchase log does not have yet (FRV-608, BoughtFor), the newest purchase. frozenBought is as of
-- the freeze, or as of boughtAt (since 1.167: when the picks that share last changed, FM.KeepShares, FRV-626;
-- boughtIn: in which times they were bought, FM.ShareNow). One you unfroze in a plan held keeps those three: what
-- was bought for it, and no unit of a pick that left before. A key of FM.VendorKey shares what a vendor sold you of the
-- item the same way (FRV-634); a vendor flip of the item has its part in that (FM.VendorFlipBought)
function FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, flight)
    local Since = FM.BoughtSince
    if not Since then return total end
    local item = FM.VendorItem(key)
    picks = FM.SharingPicks(picks)
    -- a moment: its second, and as a fraction how many units of the item were logged in that second before it
    -- (FM.ShareSkip)
    local function Moment(t, skip)
        return t + (type(skip) == "table" and math_min(65535, tonumber(skip[key]) or 0) or 0) / 65536
    end
    local function At(p)
        local t = tonumber(p.boughtAt) or p.frozenAt
        local skip = type(p.boughtIn) == "table" and p.boughtIn.skip
        return type(skip) == "table" and skip.at == t and Moment(t, skip.n) or t
    end
    local order, times, seen = {}, {}, {}
    local function Time(t)
        if type(t) == "number" and not seen[t] then
            seen[t] = true
            times[#times + 1] = t
        end
    end
    -- the end of what a pick takes: the second it was completed or left the plan shown (FRV-626); completed when its count
    -- was fixed, it takes nothing more
    local function End(p)
        if type(p.doneAt) ~= "number" then return nil end
        return type(p.boughtIn) == "table" and p.boughtIn.done and At(p) or p.doneAt + 1
    end
    for i, p in ipairs(picks) do
        if type(p) == "table" then
            Time(End(p))
            for _, s in ipairs(type(p.boughtIn) == "table" and p.boughtIn or EMPTY) do
                Time(s.at)
                Time(Moment(s.to, s.skip))
            end
        end
        if type(p) == "table" and type(p.planAt) == "number" and type(p.purchases) == "table" then
            order[#order + 1] = { p = p, i = i, planAt = p.planAt, buys = p.purchases }
            Time(p.planAt)
            Time(At(p))
        elseif item and type(p) == "table" and p.kind == "vendor" and p.key == item
            and (p.frozen or p.boughtAt or not p.extra or p == pick) then
            -- a purchase accepts it, so the plan's own has them before its crafts do. One whose share was never
            -- counted with the others (frozen before 1.171) counts from its plan, wherever its boughtAt is
            local from = tonumber(p.goalFrom) or tonumber(p.frozenAt) or tonumber(p.boughtAt)
            if from then
                order[#order + 1] = { p = p, i = i, planAt = from, buys = { { key = item, vendor = FM.SharedBuys(p)[1].ah } }, vendor = true,
                    old = not (p.boughtAt and type(p.frozenBought) == "table" and p.frozenBought[key]) }
                Time(from)
                Time(At(p))
            end
        elseif type(p) == "table" and p.kind == "flip" and type(p.buys) == "table"
            and (p.boughtAt or p.frozen and p.goalBase and type(p.frozenAt) == "number") then
            local from = math_min(tonumber(p.goalStart) or At(p), tonumber(p.frozenAt) or At(p))
            order[#order + 1] = { p = p, i = i, planAt = from, buys = p.buys, flip = true }
            Time(from)
            Time(At(p))
        elseif type(p) == "table" and p.kind == "flip" and type(p.buys) == "table" and type(p.buysAt) == "number"
            and not (p.frozen or p.extra) and pick.extra then
            -- the plan's own flip goes before a pick out of scope (its own count is FM.FlipBoughtFor)
            order[#order + 1] = { p = p, i = i, planAt = p.buysAt, buys = p.buys, flip = true, off = p.buysOff or 0 }
            Time(p.buysAt)
        end
    end
    Time(planAt)
    Time(upTo)
    table_sort(times)
    table_sort(order, function(a, b)
        local fa, fb = a.p.frozen and true or false, b.p.frozen and true or false
        if fa ~= fb then return fa end
        if fa then
            -- (frozenNo tells those of one second apart; one frozen before 1.167 has none and is older)
            local ta, tb = tonumber(a.p.frozenNo) or 0, tonumber(b.p.frozenNo) or 0
            if ta == tb then ta, tb = tonumber(a.p.frozenAt) or 0, tonumber(b.p.frozenAt) or 0 end
            if ta ~= tb then return ta < tb end
        end
        -- the plan's picks before those out of scope (as in FM.FlipBoughtFor)
        local xa, xb = a.p.extra and true or false, b.p.extra and true or false
        if xa ~= xb then return xb end
        if a.vendor ~= b.vendor then return a.vendor == true end
        if a.flip ~= b.flip then return b.flip == true end
        if a.planAt ~= b.planAt then return a.planAt < b.planAt end
        return a.i < b.i
    end)
    -- the purchases from a time on, and between one time and the next (one on its way is bought now: none of a hidden
    -- pick's time, which starts later)
    local soon = FM.Now() + 1
    local function From(t)
        local second = math_floor(t)
        return math_max(0, (Since(key, second) or 0) - (t - second) * 65536) + (t <= soon and flight or 0)
    end
    local bucket = {}
    for j, t in ipairs(times) do
        local after = times[j + 1]
        bucket[j] = math_max(0, From(t) - (after and From(after) or 0))
    end
    -- up to n of the purchases from `from` on (before `till`), the oldest first
    local function Take(n, from, till)
        local got = 0
        for j, t in ipairs(times) do
            if got >= n then break end
            if t >= from and (not till or t < till) then
                local take = math_min(n - got, bucket[j])
                bucket[j] = bucket[j] - take
                got = got + take
            end
        end
        return got
    end
    -- what each pick buys of the item (parts), and the units a frozen one had when its count was fixed (base), each a claim
    -- on the purchases of the time it got them in
    local parts, claims = {}, {}
    local function Claim(part, n, from, till)
        if n > 0 then claims[#claims + 1] = { part = part, n = n, from = from, till = till } end
    end
    for _, o in ipairs(order) do
        local p = o.p
        for _, e in ipairs(o.buys) do
            local units = FM.PurchaseUnits(e, key, item)
            if units > 0 or o.flip and e.key == key or o.vendor then
                local part = { p = p, ah = units + (o.off or 0), planAt = o.planAt, later = 0 }
                local saved = type(p.frozenBought) == "table" and (tonumber(p.frozenBought[key]) or 0) or nil
                if o.old then
                    saved = nil
                elseif o.flip and not o.off then
                    -- (as it was counted then: the buyouts of an item sold per auction are in no log)
                    part.base = math_max(0, saved or 0)
                elseif saved and (p.boughtAt or p.frozen and type(p.frozenAt) == "number") then
                    part.base = math_min(part.ah, math_max(0, math_floor(saved)))
                end
                if part.base then
                    local spans, rest = type(p.boughtIn) == "table" and p.boughtIn or EMPTY, part.base
                    for s = #spans, 1, -1 do
                        local span = spans[s]
                        local n = math_min(rest, tonumber(type(span.n) == "table" and span.n[key]) or 0)
                        Claim(part, n, math_max(span.at, o.planAt), Moment(span.to, span.skip))
                        rest = rest - n
                    end
                    Claim(part, rest, o.planAt, spans[1] and spans[1].at or At(p))
                end
                parts[#parts + 1] = part
            end
        end
    end
    -- those units are given already, so they go first: each purchase to the claim on it that ends first, else a pick with a
    -- long time took the units of one with a short time and its own were left over for the next pick
    for j, t in ipairs(times) do
        while bucket[j] > 0 do
            local first
            for _, c in ipairs(claims) do
                if c.n > 0 and t >= c.from and t < c.till and (not first or c.till < first.till) then first = c end
            end
            if not first then break end
            local take = math_min(first.n, bucket[j])
            first.n, bucket[j] = first.n - take, bucket[j] - take
            if upTo and t >= upTo then first.part.later = first.part.later + take end
        end
        if upTo and t >= upTo then bucket[j] = 0 end -- (as of upTo: not bought yet)
    end
    for _, part in ipairs(parts) do
        local p = part.p
        local got
        if part.base then
            -- its auctions bought out since upTo, in no log (FM.PickBought)
            for _, e in ipairs(upTo and type(p.boughtOut) == "table" and p.boughtOut or EMPTY) do
                if e.key == key and e.t >= upTo then part.later = math_min(part.base, part.later + e.n) end
            end
            -- what it had (as of upTo: less those of it bought later), then the purchases since (a completed pick none
            -- after it was done, FRV-626)
            got = part.base - part.later + Take(math_max(0, part.ah - part.base), At(p), End(p))
        else
            got = Take(part.ah, part.planAt)
        end
        if p == pick or (pick.frozen and p.frozen and p.key == pick.key and not p.spent and not pick.spent) then return got end
    end
    return total
end

-- What a pick takes from its plan (pick.took). One judged out of scope took nothing from it, so it has none: then what it
-- counts with (FRV-888), as Commit would have noted it: your units its materials use, what it buys at the AH, your units of
-- its own item it lists and the tools it buys. Else, frozen or accepted there, its units went to the other picks too
function FM.TookOf(p)
    if type(p.took) == "table" then return p.took end
    local mats = type(p.mats) == "table" and p.mats or EMPTY
    local took = { used = {}, stock = {}, made = {}, invest = tonumber(p.invest) or 0, deposit = tonumber(p.deposit) or 0,
        held = not (P and P.noStock) and math_max(0, tonumber(p.held) or 0) or 0,
        tools = (tonumber(p.toolCost) or 0) > 0 and FM.PickBrings(p, p.tools) or nil }
    for key, m in pairs(mats) do
        local n = type(m) == "table" and (tonumber(m.stock) or 0) + (tonumber(m.mail) or 0) + (tonumber(m.chars) or 0) or 0
        if n > 0 then took.stock[key] = n end
    end
    for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
        local m = type(mats[b.key]) == "table" and mats[b.key] or EMPTY
        took.used[b.key] = math_max(0, (tonumber(b.ah) or 0) - (tonumber(m.short) or 0))
    end
    return took
end

-- A frozen pick in a plan being made (FM.ComputePicks): a copy of the one you froze (the saved one stays as it is) with
-- its place (frozenPos), what it takes (FM.TookOf), the row of its item in this pass for the market numbers its tooltip shares
-- with the row's tab and a flip's newest search (FM.FlipLiveState: gone or confirmed; its buy stays as frozen, a Dip's wait is counted again
-- on it, FM.FlipRecount). candidates: the pass's
function FM.FrozenPassPick(e, candidates)
    local p = FM.FrozenCopy(e.pick)
    if type(p) ~= "table" or p.key ~= e.key then return nil end
    p.frozen, p.frozenPos, p.took = true, e.pos, FM.TookOf(p)
    p.rank, p.extra, p.gone, p.liveState, p.hiddenNow, p.row, p.frozenShort = nil, nil, nil, nil, nil, nil, nil
    p.done = FM.PickDone(p) or nil -- completed (FRV-626): it takes nothing of the plan
    for _, c in ipairs(candidates or EMPTY) do
        if c.row and c.row.key == p.key and (not p.row or c.kind == p.from) then p.row = c.row end
    end
    if p.kind == "flip" then
        local ok, state, live, have, need = pcall(FM.FlipLiveState, p)
        if ok and state then
            p.liveState = state
            p.gone = state == "gone" and live.t or nil
            for i, line in ipairs(type(p.reasons) == "table" and p.reasons or EMPTY) do
                if type(line) == "table" and line.live then p.reasons[i] = LiveNote(p, state, live, have, need) end
            end
            if state == "confirmed" then FM.FlipRecount(p, live, have, need) end
        end
    end
    return p
end

-- What the frozen picks of a plan being made still buy, hold back and need (list: all of them, FM.ComputePicks's). What
-- was bought for each since its plan: the purchases shared among them alone (they take them before the plan's other
-- picks, FM.FrozenBoughtFor), a flip's since the scan it came from (FM.PickBuysLeft); only those before the plan's moment
-- (P.asOf of one made again after an edit, else its pass's start, FRV-608: its read of your units is as of then, OwnedOf,
-- what came after is progress). A craft's
-- crafts since its plan used its materials, as the craft log says (trade/PickLinks.lua, FRV-737; of another character's
-- pick by the share of its crafts made): it buys and holds back only what this plan's crafts left to make still need, the
-- units it crafted for itself too (review round 1 of PR 164: its units used up by its crafts were held back
-- from the other picks, which bought them again). frozenLeft = per AH purchase { key, ah = units still to buy, now = the
-- same as of now (its red note), top, keep = your units it holds back }, frozenKeep = your units it holds back of
-- materials it buys none of at the AH, frozenNeed = its Invest less the purchases it needs no more (bought for it, or
-- for crafts made) at their prices, its crafting station too (FRV-740), those at a vendor too (FRV-634: what a vendor sold you for it is bought and held back),
-- frozenSpent = { [item] = units of its AH purchases not bought for it that its crafts need no more } (FRV-722: they used
-- what your other picks made, trade/PickLinks.lua; those another pick needs it buys again, their gold with the links too,
-- FRV-958). Units of its own that are not there any more it holds back none of: it
-- buys them again (FRV-739: in ah and now, their gold is counted with the links, FM.SettleLinks)
function FM.FrozenNeeds(list)
    local asOf = P and P.asOf or nil
    local boughtTo = P and (P.asOf or P.now) or nil
    FM.LinksStale()
    local links = list[1] and FM.PickLinks(list, P and P.noStock, P and P.ownStock ~= true)
    for _, p in ipairs(list) do
        -- the share of this plan's crafts still to make (1: none made, or no craft): a carried or set craft counts its
        -- target and progress from its first plan, but its purchases and your units cover only what this plan makes
        -- (made, after the base crafts done before it; review round 2 of PR 164)
        local share = 1
        local crafted = FM.PickProgress(p)
        local made = tonumber(p.made) or 0
        if crafted and made > 0 then
            if asOf and FM.CraftedSince then crafted = crafted - FM.CraftedSince(p.key, math_max(p.since, asOf), p.sure, true, FM.PickMaker(p)) end
            share = math_max(0, math_min(1, 1 - (crafted - math_max(0, tonumber(p.base) or 0)) / made))
        end
        local took = type(p.took) == "table" and p.took or EMPTY
        local stock = type(took.stock) == "table" and took.stock or EMPTY
        -- of an item: the units its crafts left to make need of all they take (buys: those its plan buys), those of them it
        -- still crafts itself, the units its crafts so far took that were not its own, and its own: those of yours its plan
        -- set aside and those it crafted of it for itself
        local function Uses(key, buys)
            local own, all, used, mine, others
            if made > 0 and links.Uses then own, all, used, mine, others = links.Uses(p, key, boughtTo) end
            if own then
                local m = type(p.mats) == "table" and type(p.mats[key]) == "table" and p.mats[key] or EMPTY
                return math_max(0, all - used), math_max(0, math_floor(tonumber(m.craft) or 0) - mine), others, own + mine
            end
            own = math_max(0, math_floor(tonumber(stock[key]) or 0))
            return math_ceil(share * (own + buys) - 0.001), 0, 0, own
        end
        -- (of these the units that are not there any more; as of an earlier moment nobody knows)
        local function Gone(key)
            local m = not asOf and links.missing[p] and links.missing[p][key]
            return m and m.gone or 0
        end
        -- The units of an item it holds back: of its own (own: with those bought for it) what its crafts left need (still) and
        -- its plan neither buys nor crafts yet (coming). For each unit its crafts took that was not its own (others) one of its
        -- own is left over, and what is gone is off those too (FRV-1017: off the rest, the plan's own picks used units that
        -- its crafts need)
        local function Held(key, still, coming, others, own)
            return math_max(0, math_min(own, still, still - coming + others) - Gone(key))
        end
        -- the crafting it still needs at a camp station (FRV-1004); a material: what it still crafts of it for itself. Marks
        -- the stations it needs no more, whose price is off its need below
        p.campSecs = FM.CampLeft(p, share, function(key, planned)
            local own, craft
            if made > 0 and links.Uses then own = links.Uses(p, key, boughtTo) end
            if own then _, craft = Uses(key, 0) end
            return craft or share * planned
        end, true)
        -- (its station: bought, there, or needed no more, FRV-740, FRV-1003)
        local need = (tonumber(p.invest) or 0) - FM.StationsPaid(p, boughtTo)
        local left, seen, keep, spent = {}, {}, {}, {}
        -- what it buys of each item at a vendor, and what of it is bought
        local sold = {}
        for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
            if (e.vendor or 0) > 0 then
                local key, bought = FM.VendorKey(e.key), 0
                if type(p.planAt) == "number" and FM.BoughtSince then
                    bought = FM.FrozenBoughtFor(p, key, p.planAt, FM.BoughtSince(key, p.planAt) or 0, list, boughtTo)
                end
                sold[e.key] = { n = e.vendor, bought = math_max(0, math_min(e.vendor, bought)) }
            end
        end
        -- of still units its crafts left need, those it still buys at the vendor: their gold is off the rest's. Returns what
        -- its plan still buys there and what it bought there
        local function AtVendor(key, still)
            local v = sold[key]
            if not v then return 0, 0 end
            local n = math_max(0, math_min(v.n - v.bought, still))
            local unit = FM.VendorUnit and FM.VendorUnit(key, false) or 0
            need = need - (v.n - n) * unit
            return v.n - v.bought, v.bought
        end
        for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
            local function Bought(upTo)
                if type(p.planAt) == "number" and FM.BoughtSince then
                    return FM.FrozenBoughtFor(p, b.key, p.planAt, FM.BoughtSince(b.key, p.planAt) or 0, list, upTo)
                elseif p.kind == "flip" then
                    return FM.FrozenFlipBought(p, b.key, upTo, list)
                end
                return 0
            end
            local planned = math_max(0, math_floor(tonumber(b.ah) or 0))
            local bought = math_max(0, math_min(planned, Bought(boughtTo)))
            local boughtNow = boughtTo and math_max(0, math_min(planned, Bought(nil))) or bought
            local still, craft, others, own = Uses(b.key, planned + (sold[b.key] and sold[b.key].n or 0))
            local ah = math_min(planned - bought, still)
            need = need - (planned - ah) * (tonumber(b.top) or 0)
            spent[b.key] = math_max(0, planned - boughtNow - still)
            local vendor, fromVendor = AtVendor(b.key, still - ah)
            left[#left + 1] = { key = b.key, ah = ah, now = math_min(planned - boughtNow, still), top = b.top,
                keep = Held(b.key, still, planned - bought + vendor + craft, others, own + bought + fromVendor) }
            seen[b.key] = left[#left]
        end
        for k, v in pairs(sold) do
            if not seen[k] then
                local still, craft, others, own = Uses(k, v.n)
                local vendor, fromVendor = AtVendor(k, still)
                keep[k] = Held(k, still, vendor + craft, others, own + fromVendor)
                seen[k] = true
            end
        end
        local function Keep(k)
            if type(k) ~= "string" or seen[k] then return end
            seen[k] = true
            local still, craft, others, own = Uses(k, 0)
            keep[k] = Held(k, still, craft, others, own)
        end
        for k in pairs(stock) do Keep(k) end
        for k, m in pairs(type(p.mats) == "table" and p.mats or EMPTY) do -- what it crafts of one for itself (FRV-737)
            if type(m) == "table" and (tonumber(m.craft) or 0) > 0 then Keep(k) end
        end
        -- the units it buys again at the AH
        for _, e in ipairs(not asOf and not p.done and FM.PickLost(p, links) or EMPTY) do
            if not e.vendor then
                local b = type(seen[e.key]) == "table" and seen[e.key]
                if not b then
                    b = { key = e.key, ah = 0, now = 0, top = e.top, keep = 0 }
                    left[#left + 1] = b
                end
                b.ah, b.now = b.ah + e.n, b.now + e.n
            end
        end
        p.frozenLeft, p.frozenKeep, p.frozenNeed = left, keep, math_max(0, math_floor(need + 0.5))
        p.frozenSpent = spent
    end
end

-- The stations a pick gets that is in the pass already (FRV-407, FRV-740): the picks after it that need one ride on it.
-- None it used up (FM.PickBrings left it out of P.toolsBought)
function FM.StationFrom(p)
    for _, list in ipairs({ p.toolsToBuy or EMPTY, p.stationsMade or EMPTY }) do
        for _, name in ipairs(list) do
            if P.toolsBought[name] then P.stationBuyer[name] = P.stationBuyer[name] or p.key end
        end
    end
end

-- A pick of the plan shown that stays as it is takes what it was planned with from the pass, at its place (rank), without
-- a station it used up since. take: what of it is other than its plan's (used, stock, made, held; FM.ApplyShown)
function FM.KeepTaken(p, rank, take)
    if type(p.took) == "table" then
        take = take or {}
        take.tools = FM.PickBrings(p, p.took.tools)
        Apply(setmetatable(take, { __index = p.took }), p.key, rank, p.char)
    end
    FM.StationFrom(p)
    FM.CampAdd(FM.CampShown(p))
end

-- The units of an item listed at or under a price (nil: at any) that the picks so far leave
function FM.FrozenListed(key, top)
    local listed = 0
    for _, level in ipairs(Ladder(key)) do
        if top and level[1] > top then break end
        listed = listed + level[2]
    end
    return math_max(0, listed - (P.used[key] or 0))
end

-- A frozen pick takes what it still needs from the pass first (FM.ComputePicks, before the plan's own picks): its gold
-- (frozenNeed) and its listing's deposit, the AH units it still buys (the plan's other picks buy from the listings
-- after them; none dearer than its "up to" price, which it never buys: these are the others', FRV-1030), your units its
-- crafts left to make use and those bought for it (they wait in your bags or mail for it) as far as you hold them
-- (FM.FrozenNeeds), the units of its item it lists and the tools it buys. frozenShort: its AH purchases with fewer units
-- listed at its "up to" price than it still buys, { key, left, listed, top }. Returns the entries of P.taken it added (their
-- rank is set to its place when it takes it).
-- P.frozenTook[its item] = { used, stock = the listings and units of yours it takes, wants = its AH purchases, { key, n, top }
-- each }: FM.ReserveLinks puts them right with the links, and the plan keeps them for an amount edited later.
-- An edit (FM.ApplyShown): was = such an entry of its plan, taken as it is; stock: only the units of yours it takes instead
function FM.FrozenTake(p, was, stock)
    local took = type(p.took) == "table" and p.took or EMPTY
    local apply = { used = {}, stock = {}, made = {}, invest = p.frozenNeed or 0, deposit = math_max(0, tonumber(p.deposit) or 0),
        held = math_max(0, math_floor(tonumber(took.held) or 0)),
        tools = FM.PickBrings(p, took.tools) } -- (a station it used up serves no other pick, FRV-740)
    local short
    local wants = {}
    for _, b in ipairs(not was and p.frozenLeft or EMPTY) do
        local left = math_max(0, math_floor(tonumber(b.ah) or 0))
        local now = math_max(0, math_floor(tonumber(b.now) or left))
        if (b.keep or 0) > 0 then apply.stock[b.key] = (apply.stock[b.key] or 0) + b.keep end
        local listed = FM.FrozenListed(b.key, b.top) -- after what the frozen picks before it buy
        if listed < now then
            short = short or {}
            short[#short + 1] = { key = b.key, left = now, listed = listed, top = b.top }
        end
        local had = apply.used[b.key] or 0
        apply.used[b.key] = had + math_min(left, math_max(0, listed - had))
        wants[#wants + 1] = { key = b.key, n = left, top = b.top }
    end
    for k, n in pairs(not was and p.frozenKeep or EMPTY) do apply.stock[k] = (apply.stock[k] or 0) + n end
    for k, n in pairs(was and was.used or EMPTY) do apply.used[k] = n end
    if was or stock then apply.stock = FM.FrozenCopy(stock or was.stock) or {} end
    FM.PicksHolder(p.char)
    for k, n in pairs(apply.stock) do
        local sk = FM.PicksStockKey(k)
        apply.stock[k] = math_max(0, math_min(math_floor(n), P.stockLeft[sk] or StockOf(k)))
    end
    p.frozenShort, p.frozenLeft, p.frozenKeep = short, nil, nil
    P.frozenTook = P.frozenTook or {}
    P.frozenTook[p.key] = { used = apply.used, stock = apply.stock, wants = wants }
    local before = {}
    for k, list in pairs(P.taken) do before[k] = #list end
    Apply(apply, p.key, p.frozenPos or 1, p.char)
    FM.StationFrom(p)
    FM.CampAdd(p.campSecs)
    local entries = {}
    for k, list in pairs(P.taken) do
        for j = (before[k] or 0) + 1, #list do entries[#entries + 1] = list[j] end
    end
    return entries
end

---------------------------------------------------------------- linked picks in the plan being made (FRV-722)

-- The gold the links between the picks so far save (trade/PickLinks.lua: a unit one of them makes is not bought by the
-- other), given back to the plan for its next picks. list: the picks that have taken what they need, completed ones too.
-- Each pick is still judged as if it bought all its materials and listed all it makes, so the order of the picks and what
-- each may invest stay as they were. Returns the links
function FM.SettleLinks(list)
    local links = FM.PickLinks(list, P.noStock, P.ownStock ~= true)
    local gold, deposits = FM.LinkSaved(links, list)
    local was = P.linkSaved or { 0, 0 }
    P.budgetLeft = P.budgetLeft + gold - was[1]
    P.goldLeft = P.goldLeft + gold - was[1] + deposits - was[2]
    P.linkSaved = { gold, deposits }
    return links
end

-- What the links change of what the frozen picks of a new plan took (list: all of them, after FM.FrozenTake):
--   * your units they take from a completed pick, from what a frozen one crafted since or from what was bought for one beyond
--     its need (FRV-1017) are theirs before the plan's own picks see your stock. What they take joins their entries of P.taken
--   * the listings their crafts make them buy again are theirs too (FRV-958; their gold: FM.SettleLinks), those of units given
--     to them are the others' (FRV-1017: these were priced at the listings after them), one after the other as they stand
-- P.frozenTook then has what each of them took: an amount edited later takes exactly that (FM.ApplyShown, FRV-1033)
function FM.ReserveLinks(links, list)
    for _, p in ipairs(list) do
        local took = P.frozenTook[p.key]
        for key, n in pairs(took.used) do P.used[key] = P.used[key] - n end
        took.used = {}
    end
    for _, p in ipairs(list) do
        local took = P.frozenTook[p.key]
        for _, b in ipairs(took.wants) do
            local n = math_min(math_max(0, b.n + FM.BuysAgain(p, b.key, links)), FM.FrozenListed(b.key, b.top))
            took.used[b.key] = (took.used[b.key] or 0) + n
            P.used[b.key] = (P.used[b.key] or 0) + n
        end
    end
    for _, l in ipairs(links.list) do
        if l.to.frozen and not l.stock and l.free > 0 and P.frozenTook[l.to.key] then
            FM.PicksHolder(l.to.char)
            local sk = FM.PicksStockKey(l.key)
            local n = math_min(l.free, P.stockLeft[sk] or StockOf(l.key))
            if n > 0 then
                local stock, before = P.frozenTook[l.to.key].stock, #(P.taken[sk] or EMPTY)
                stock[l.key] = (stock[l.key] or 0) + n
                Apply({ used = {}, stock = { [l.key] = n }, made = {}, invest = 0, deposit = 0, held = 0 }, l.to.key,
                    l.to.frozenPos or 1, l.to.char)
                l.to.frozenTaken = l.to.frozenTaken or {}
                for i = before + 1, #(P.taken[sk] or EMPTY) do table.insert(l.to.frozenTaken, P.taken[sk][i]) end
            end
        end
    end
end

---------------------------------------------------------------- how many picks (FRV-268)

-- The plan with n places as the readings tell it (each candidate judged on its own with the whole budget: gold, what
-- it invests; score; min, the least gold it is a pick with): total score, places filled, gold left, the largest pick's
-- gold and the plan's seconds (FRV-368: its picks' at the gold they end with). Places are filled as the plan fills
-- them (the share is the gold left over the places still open, the best rate of the Picks formula with the
-- quarter-share floor: score per gold for theta 0 or nil, score / (gold^(1 - theta) x seconds^theta) else), then the
-- gold left goes in equal parts to the picks that can use more. into: a table that gets the picks, { r, take } each
-- (FRV-952)
function COUNT.Simulate(budget, readings, n, theta, free, into)
    local USED_UP = COUNT.USED_UP
    theta = tonumber(theta) or 0
    local left, taken, picks = budget, {}, {}
    local minScore = math_max(MIN_SCORE, 0.01 * budget / n)
    local placed = 0 -- Crafting diversity (FRV-364): readings with place taken, at most free (nil: no limit)
    for place = 1, n do
        local share = left / (n - place + 1)
        local best, bestRate, bestTake
        for i, r in ipairs(readings) do
            if not taken[i] and share + 0.5 >= r.min and not (r.place and not r.held and free and placed >= free) then
                local take = math_min(r.gold, share)
                local score = r.gold > 0 and r.score * take / r.gold or r.score
                if score >= minScore then
                    local rate
                    if theta > 0 then
                        rate = score / (math_max(take, RATE_FLOOR * share, 1) ^ (1 - theta)
                            * math_max(1, COUNT.Seconds(r, take)) ^ theta)
                    else
                        rate = score / math_max(take, RATE_FLOOR * share, 1)
                    end
                    if not best or rate > bestRate then best, bestRate, bestTake = i, rate, take end
                end
            end
        end
        if not best then break end
        taken[best] = true
        if readings[best].place then placed = placed + 1 end
        left = left - bestTake
        picks[#picks + 1] = { r = readings[best], take = bestTake }
    end
    -- the gold left goes to the picks that can use more, in equal parts (the passes of FRV-240 with the flow back of FRV-268)
    for _ = 1, 4 do
        local open = 0
        for _, p in ipairs(picks) do
            if p.r.gold - p.take > 0.5 then open = open + 1 end
        end
        if open == 0 or left < USED_UP * budget then break end
        local part = left / open
        for _, p in ipairs(picks) do
            local more = math_min(part, p.r.gold - p.take)
            if more > 0.5 then p.take, left = p.take + more, left - more end
        end
    end
    local total, largest, secs = 0, 0, 0
    for _, p in ipairs(picks) do
        total = total + (p.r.gold > 0 and p.r.score * p.take / p.r.gold or p.r.score)
        if p.take > largest then largest = p.take end
        secs = secs + COUNT.Seconds(p.r, p.take)
    end
    if into then
        for i, p in ipairs(picks) do into[i] = p end
    end
    return total, #picks, left, largest, secs
end

-- A reading's seconds at a take of its gold (FRV-368): the fixed ones and the growing ones for that share of its size
function COUNT.Seconds(r, take)
    local grow = tonumber(r.grow) or 0
    return (tonumber(r.fixed) or 0) + (r.gold > 0 and grow * take / r.gold or grow)
end

-- The number of picks for a budget: n (1 to most) and why ("empty", "all", "gold", "small", "spread", "most", "time").
-- readings = { { gold, score, min, fixed, grow, place } } in copper and seconds; free (Crafting diversity, FRV-364): at
-- most this many readings with place in a plan (nil: no limit). Only an n whose plan fills all n places
-- counts. theta (the Picks formula, FRV-368) 0 or nil (Maximize PPG): the fewest places that keep COUNT_KEEP of the best
-- total; over 0 (Optimized profit, Maximize PPH): the count with the highest total / (SESSION + its seconds)^theta, the
-- fewest places on a tie. Then for every theta up to SPREAD_MOST places while the plan keeps SPREAD_KEEP of the best
-- total and its largest pick takes SPREAD_STEP of the budget less. "time": one more place would have been filled, but
-- the formula did not take it (theta over 0 only; "gold" and "small" are Maximize PPG's)
function FM.PicksCount(budget, readings, most, theta, free)
    local COUNT_KEEP, SPREAD_MOST, SPREAD_KEEP, SPREAD_STEP, USED_UP = COUNT.KEEP, COUNT.SPREAD_MOST, COUNT.SPREAD_KEEP,
        COUNT.SPREAD_STEP, COUNT.USED_UP
    most = math_max(1, math_min(MAX_PICKS, most or MAX_PICKS))
    readings = type(readings) == "table" and readings or EMPTY
    theta = tonumber(theta) or 0
    local T, F, L, G, S, best = {}, {}, {}, {}, {}, 0
    for n = 1, most + 1 do
        T[n], F[n], L[n], G[n], S[n] = COUNT.Simulate(budget, readings, n, theta, free)
        if n <= most and F[n] == n and T[n] > best then best = T[n] end
    end
    if budget <= 0 or not readings[1] then return 1, "empty" end
    -- FRV-282: candidates, but no count whose plan fills every place (a few small picks: each place's minimum score, 1%
    -- of the budget over the places, is more than they earn at few places, and more places stay empty). The count is
    -- the most places any count fills, and the minimum score that of the fewest places that fill them (the third value:
    -- the places it is counted over; the readings' own floor, most, when none fills one), so the plan keeps every
    -- candidate that is a pick at that floor (his plan with Auto-refresh after five of its flips were bought was empty)
    if best <= 0 then
        local fill, floorN = 0, most
        for n = 1, most do
            if F[n] > fill then fill, floorN = F[n], n end
        end
        return math_max(1, fill), "all", floorN
    end
    local n
    if theta > 0 then
        -- the Picks formula (FRV-368): the plan's profit against its time, the session's included
        local bestJ
        for i = 1, most do
            if F[i] == i then
                local j = T[i] / (COUNT.TIME.SESSION + S[i]) ^ theta
                if not bestJ or j > bestJ then n, bestJ = i, j end
            end
        end
    else
        for i = 1, most do
            if F[i] == i and T[i] >= COUNT_KEEP * best then n = i; break end
        end
    end
    local few = n
    for i = few + 1, math_min(SPREAD_MOST, most) do
        if F[i] == i and T[i] >= SPREAD_KEEP * best and G[i] <= G[n] - SPREAD_STEP * budget then n = i end
    end
    if n > few then return n, "spread" end
    if n >= most then return n, "most" end
    if F[n + 1] <= n then return n, "all" end
    if theta > 0 then return n, "time" end
    if L[n] < USED_UP * budget then return n, "gold" end
    return n, "small"
end

-- One candidate's reading for the count (FRV-268): what it invests, its score and the least gold it is a pick with
-- (nothing for a pick that invests nothing; all of it for an Underpriced flip or a Buy-out, which buy whole price
-- levels, and for a recipe to learn, whose price comes first; else one craft's or one unit's gold), and its seconds
-- (FRV-368, FM.PickSeconds: fixed, and grow with its size)
function COUNT.Reading(c, pick)
    local gold = math_max(0, pick.invest or 0)
    local least = 0
    if gold > 0 then
        if (pick.kind == "flip" and pick.flipKind ~= "dip") or c.kind == "learn" then
            least = gold
        elseif pick.kind == "craft" or pick.kind == "wait" then
            least = gold / math_max(1, pick.runs or 1)
        elseif pick.kind == "vendor" or pick.kind == "flip" then
            least = gold / math_max(1, pick.amount or 1)
        end
    end
    -- the amount of the Profit is of the whole pick (FRV-635): the gold that earns it, unless the % is enough for it
    local rule, new = P and P.profit, tonumber(pick.profitNew)
    if gold > 0 and rule and rule.amount and new and new > 0
        and not (rule.pct and rule.logic ~= "both" and FM.PickEarns({ pct = rule.pct }, pick.unitProfit, pick.unitCost)) then
        least = math_max(least, gold * math_max(0, math_min(1, (rule.amount - (pick.profitAll - new)) / new)))
    end
    local fixed, grow = pick.secsFixed, pick.secsGrow
    if not (fixed and grow) then fixed, grow = FM.PickSeconds(pick, c) end
    return { gold = gold, score = math_max(0, pick.score or 0), min = least, fixed = fixed, grow = grow }
end

-- R.dipWaits entries of 1.76.0 to 1.76.3 (FRV-248), keyed by the item alone without k: moved to their key@character
-- (review round 3 of PR 109: builds that wrote them were synced into the game); one already there wins
function FM.MendDipWaits(dips)
    if type(dips) ~= "table" then return end
    local old = {}
    for id, e in pairs(dips) do
        if type(id) == "string" and type(e) == "table" and e.k == nil and type(e.c) == "string" then old[#old + 1] = id end
    end
    for _, id in ipairs(old) do
        local e = dips[id]
        dips[id] = nil
        if not id:find("@", 1, true) and dips[id .. "@" .. e.c] == nil then
            e.k = id
            dips[id .. "@" .. e.c] = e
        end
    end
end

-- The state of one pass (P) from its context: the view, the sources, your listings, the Picks filters and the budget
-- over the picks the plan has at most. Returns the budget (funds, with whose gold) and the gold. A pick made again after
-- an edit (FRV-188, FM.ReplanPicks) is made as of the plan's own moment: ctx.asOf (its time: purchases and crafts since
-- are progress), ctx.owned (your bags and bank as it read them, out.pickOwned) and ctx.funds (its budget and gold)
local function StartPass(ctx)
    nameToKey = nil
    FM.SyncPauses() -- a frozen pick another character hid or showed again (FRV-627)
    local s = FM.GetSettings()
    -- your auctions seen before the latest snapshot are checked against it (Yours)
    local lag = ctx.view.source == "api" and FEED_LAG or SNAPSHOT_LAG
    local listings, listInfo = FM.OwnListings(ctx.view.t and ctx.view.t - lag or nil)
    -- a plan made again after an edit (FRV-188, review round 1 of PR 90): your listings as the plan read them (a pick
    -- whose crafts you posted since must not lose its batch to its own listing)
    local listed = type(ctx.listed) == "table" and type(ctx.listed.listings) == "table" and ctx.listed or nil
    if listed then listings, listInfo = listed.listings, listed.info end
    -- the Picks filters (and its Rarities, FRV-278) are inputs of the plan: the next one uses a change (FM.PlanWaits)
    local filters = FM.TableFilters("picks")
    local gold, chars = FM.PicksGold(filters.allGold)
    P = { view = ctx.view, sources = ctx.sources, now = ctx.now, nowMinutes = ctx.nowMinutes, today = DayOf(ctx.now),
        demand = {}, owned = {}, stockLeft = {}, taken = {}, used = {}, toolsBought = {}, listings = listings,
        counted = type(ctx.counted) == "table" and ctx.counted or {}, -- the tools you hold (ItemCount)
        stationBuyer = {}, -- the item of the pick that buys each crafting station of the plan (FRV-407, Tools)
        cooldownUsed = {}, -- the recipe cooldowns the plan's picks cast (FRV-520, FM.PicksCooldownWhy)
        -- the camp station each character places (FRV-952) and the crafting there (FRV-1004)
        camp = { at = {}, by = {}, left = {}, chosen = {}, options = {}, secs = {}, ahead = {}, wanted = {} },
        listInfo = listInfo, yours = listed and type(listed.yours) == "table" and listed.yours or {},
        book = ctx.book or FM.ListingsRecord(ctx.nowMinutes), usual = {}, deposits = ctx.deposits or DepositShares(),
        filters = filters, noStock = filters.noStock and true or false, level = FM.PlayerLevel(), prof = FM.TableProf(s),
        -- the character whose recipes count (FRV-622): FM.CHAR_ALL or a character's key; me: the logged-in one
        char = FM.TableChar(s), me = FM.PlayerName(),
        -- a pick uses only its crafter's stock (FM.PicksHolder) unless "Stock of all characters" is checked; that box is
        -- off while "Exclude stock for crafting" is checked
        ownStock = filters.allStock ~= true or filters.noStock == true,
        profit = FM.PicksProfit(s), -- the minimum profit: the Picks row's Profit (FRV-126, FRV-635)
        paid = {}, -- what your units of an item cost you, by key and units (HeldUnit, FRV-134)
        hidden = FM.HiddenPicks(ctx.now), -- the picks you hid for a time (FRV-193, FRV-627, trade/PickState.lua)
        least = {}, -- the item tooltip's cost info of an item you hold (SellAtLeastNote, FRV-134)
        want = {}, -- what each set pick still makes or buys of your number, by key (FRV-188)
        removed = {}, -- the items you removed from this plan (FRV-188, Remove from Picks)
        soldBack = type(ctx.soldBack) == "table" and ctx.soldBack or {}, -- FM.PicksSoldBack of the plan before (FRV-792)
        answers = {}, -- what your items answer, by stock key (FRV-770)
        timing = ctx.timing } -- the run its evaluations are counted in (/ffm perf, FRV-564)
    for key in pairs(type(ctx.removed) == "table" and ctx.removed or EMPTY) do P.removed[key] = true end
    -- a plan made again as of its own moment (FRV-188): its reads of your bags and bank (an item it never read is read
    -- now, less what was bought of it since, OwnedOf)
    if type(ctx.owned) == "table" then P.owned = ctx.owned end
    P.asOf = type(ctx.asOf) == "number" and ctx.asOf or nil
    P.planTook = P.asOf and type(ctx.frozenTook) == "table" and ctx.frozenTook or nil -- (FM.ApplyShown)
    -- the craft picks an automatic plan carries over (FRV-104, FM.PickCarry), with what you crafted of each since (as of
    -- the plan's moment for a plan made again: the crafts after it are its progress)
    if type(ctx.carry) == "table" then
        P.carry = {}
        for key, c in pairs(ctx.carry) do
            -- done: its progress (at the sure yield for a craft that makes more on average, c.sure, FRV-477); units: what
            -- its crafts made, the extra units included (the ones of them you hold are listed with it)
            local sure = tonumber(c.sure)
            local done = FM.CraftedSince and FM.CraftedSince(key, c.since, sure, true, c.char) or 0
            local units = sure and FM.CraftedSince and FM.CraftedSince(key, c.since, nil, true, c.char) or done
            if P.asOf and FM.CraftedSince then
                local later = math_max(c.since, P.asOf)
                done = math_max(0, done - FM.CraftedSince(key, later, sure, true, c.char))
                if sure then units = math_max(0, units - FM.CraftedSince(key, later, nil, true, c.char)) else units = done end
            end
            P.carry[key] = { target = c.target, since = c.since, held = c.held or 0, done = done, units = units, keep = c.keep, char = c.char }
        end
    end
    -- the budget (FM.PicksBudget) over Y = the picks the plan has at most; Step gives each pick its share of what
    -- is left
    local funds
    if type(ctx.funds) == "table" and type(ctx.funds.budget) == "number" then
        funds = ctx.funds
        gold = tonumber(funds.gold) or gold
    else
        -- as of the pass's start, as your stock is (OwnedOf): what you paid at the AH since is gold of this plan, whose
        -- picks buy those units (FRV-608: they cost their gold twice)
        local spent = FM.SpentSince and FM.SpentSince(P.now) or 0
        gold, chars[1].copper = gold + spent, chars[1].copper + spent
        funds = FM.PicksBudget(gold, s)
        funds.chars, funds.all = chars, filters.allGold and true or false
    end
    P.budget = funds.budget
    P.budgetLeft = P.budget
    -- the gold the plan's purchases and its listings' deposits fit in (FRV-250): your gold (all your characters' with
    -- Gold of all characters), or no limit with "Allow a budget over your gold" (the plan is sized as if you
    -- had the budget)
    P.goldLeft = funds.over and math.huge or math_max(0, tonumber(funds.gold) or tonumber(gold) or 0)
    P.goldAhead = 0 -- what your set picks still to come need with their deposits (Step sets it, review round 2 of PR 108)
    -- "Let the plan choose the number of picks" (FRV-268): a later pass of the plan and a plan made again after an edit keep the plan's
    -- way and count (ctx.dynamic, ctx.slots, ctx.countWhy); a new plan reads the setting, and while it is on Y is
    -- provisional until FM.ComputePicks has chosen the count
    if ctx.dynamic ~= nil then P.dynamic = ctx.dynamic == true else P.dynamic = FM.PicksDynamic and FM.PicksDynamic() or false end
    P.countWhy = P.dynamic and type(ctx.countWhy) == "string" and ctx.countWhy or nil
    -- the Picks formula (FRV-368): theta, how much a pick's time counts in the order (Rate) and the count; a later pass
    -- and a plan made again after an edit keep the plan's (ctx.formula), as they keep its count
    P.formula = COUNT.THETA[ctx.formula] and ctx.formula or (FM.PicksFormula and FM.PicksFormula()) or "optimized"
    P.theta = COUNT.THETA[P.formula] or 0
    local slots = tonumber(ctx.slots) or tonumber(s.tableInvestPicks)
    P.slots = slots and math_max(1, math_min(MAX_PICKS, math_floor(slots))) or PICK_SLOTS
    -- the places this pass shares the budget over (FRV-240): Y, or for a plan planned again the places the pass before
    -- filled; keep = its picks that could not use more, by key, with what they invested (they keep their size)
    local again = type(ctx.again) == "table" and ctx.again or nil
    P.pass = again and again.pass or 1
    P.places = again and math_max(1, math_min(P.slots, again.places or P.slots)) or P.slots
    P.keep = again and type(again.keep) == "table" and again.keep or {}
    if again and again.camp then P.camp.chosen, P.camp.options = again.camp.chosen, again.camp.options end
    P.limited = {} -- this pass's own picks that could not use more gold (CanUseMore)
    P.perPick = P.budget / P.places
    P.rateShare = P.budget / P.slots -- the order's floor (Rate) stays one share of Y in every pass
    -- the smallest score stays 1% of one share of Y: a plan planned again keeps the picks it found. A dynamic count
    -- may count it over more places than its picks (FRV-282, ctx.minSlots: FM.PicksCount's third value)
    P.minSlots = math_max(P.slots, math_min(MAX_PICKS, math_floor(tonumber(ctx.minSlots) or P.slots)))
    P.minScore = math_max(MIN_SCORE, 0.01 * P.budget / P.minSlots)
    -- "share of C/24h" (settings panel): the most of an item's daily circulation one pick may add to the AH
    local circPct = tonumber(s.tableCircPct)
    P.circShare = (circPct and math_max(1, math_min(100, circPct)) or CIRC_PCT) / 100
    -- "first batch" (settings panel, FRV-71): the most of a commodity's C/24h a pick plans without sales of yours
    local firstPct = tonumber(s.tableFirstPct)
    P.firstShare = (firstPct and math_max(1, math_min(100, firstPct)) or FIRST_PCT) / 100
    -- the thresholds of "Exclude already listed items" in use (FRV-389, ListedOut): read once per plan
    P.listedOn = { count = s.tableListedCountOn ~= false, value = s.tableListedValueOn == true,
        share8 = s.tableListedShare8On ~= false, share24 = s.tableListedShare24On == true }
    -- Crafting diversity (FRV-364): your listed crafted items (FM.PostedCrafted), counted once per pass; nil while there
    -- is no limit (0) or the plan crafts nothing (Exclude crafting). new = the plan's own new craft items so far (used of
    -- them), set = the items your set picks craft new (reserved places: your edit wins), FM.ComputePicks keeps them
    local limit = tonumber(filters.craftDiversity) or 0
    if limit > 0 and not filters.noCraft then
        local counted, n, crafted = {}, 0, FM.CraftedKeys and FM.CraftedKeys() or EMPTY
        for key in pairs(type(P.listings) == "table" and P.listings or EMPTY) do
            if type(key) == "string" and Yours(key) > 0 and FM.PostedCrafted and FM.PostedCrafted(key, crafted) then
                counted[key] = true
                n = n + 1
            end
        end
        P.diversity = { limit = limit, counted = counted, n = n, new = {}, used = 0, set = {}, reserved = 0 }
    end
    return funds, gold
end

-- The share of the plan step a planning pass reports for the loader over the tables (FRV-479): pass (1 to 4, FRV-240)
-- fills its own slice of the step with fill (its places filled, 0 to 1). The first pass 0 to 0.7, each later one half
-- of what is left (0.7 to 0.85, 0.85 to 0.925, ...): a plan planned again goes on from where the pass before ended
function FM.PlanPassShare(pass, fill)
    pass = math_max(1, math_floor(tonumber(pass) or 1))
    fill = math_max(0, math_min(1, tonumber(fill) or 0))
    local from = pass == 1 and 0 or 1 - 0.3 * 0.5 ^ (pass - 2)
    local to = 1 - 0.3 * 0.5 ^ (pass - 1)
    return from + (to - from) * fill
end

-- A plan judges every candidate several times over (a few hundred evaluations, about 1 ms each in the game), so it is
-- spread over frames, candidate by candidate (FRV-570; until 1.178 a frame held a whole look at them, up to 0.4 s). Its
-- work (FM.PlanPass) is one coroutine: it stops between two candidates when the frame's time is up (FM.PlanBreak) and
-- goes on there in the next one. Lua 5.1 cannot leave a pcall like this, so an evaluation is never cut. What it reads,
-- it reads as of its start; where its frames end changes nothing of the plan:
--   * its state P is only there while it works: between its frames it waits here, untouched by what else judges a pick
--     meanwhile (an edit, FM.ReplanPicks; a tooltip)
--   * the gold, your listings and deposits are read at its start, the units you hold once per item (OwnedOf, ItemCount).
--     When your bags, bank or mail changed between two frames, those units are read again: one that came or left (not
--     bought since, a purchase is the picks' progress, OwnedOf) starts the plan again, at most FM.PLAN_RESTARTS times
--   * given up (ctx.alive says no, FRV-568; asked by FM.NextFrame) its coroutine is dropped. It writes into out alone,
--     which nothing shows before done(), and what it saves (R.dipWaits, the plan log) it saves in the piece that ends
--     with done()
FM.PLAN_RESTARTS = 3

-- Between two pieces of a plan's work: the rest waits for the next frame once this one's time is up. step: between two of
-- its steps, where it waits also without the client's clock (FM.FrameTimeLeft: nil), one step a frame
function FM.PlanBreak(step)
    local left = FM.FrameTimeLeft()
    if left == false or (step and not left) then coroutine.yield() end
end

-- Whether units the waiting plan (its state) has read are others now
function FM.PlanUnitsMoved(state)
    local outer, owned, counted, holder = P, state.owned, state.counted, state.holder
    P = state
    P.owned, P.counted, P.holder = {}, {}, nil
    local moved = false
    for key, was in pairs(owned) do
        -- (another character's own units, FM.PicksStockKey, do not change while you play this one)
        local now = not key:find("@", 1, true) and OwnedOf(key)
        for i = 1, now and 8 or 0 do moved = moved or now[i] ~= was[i] end
    end
    for key, was in pairs(counted) do moved = moved or ItemCount(key) ~= was end
    P.owned, P.counted, P.holder = owned, counted, holder
    P = outer
    return moved
end

-- Makes the plan into out, then done(): within the call when the frame has the time for it, else over the next frames.
-- An error in its first piece is the caller's; one in a later frame is reported and ends it with done(error). ctx as
-- FM.PlanPass takes it, with alive (whether the plan is still wanted), timing (its run, /ffm perf) and onStep
function FM.ComputePicks(out, ctx, done)
    local work, state, starts, own
    local bags, bank, mail -- the tables your units were read from (FM.StockTables: a change makes new ones)
    local function Tables()
        if FM.StockTables then return FM.StockTables() end
    end
    local function Start()
        work, state, starts = coroutine.create(FM.PlanPass), nil, (starts or 0) + 1
        own = setmetatable({}, { __index = ctx }) -- what it has read for its passes: another start reads it anew
        bags, bank, mail = Tables()
    end
    local function Moved()
        local nowBags, nowBank, nowMail = Tables()
        if nowBags == bags and nowBank == bank and nowMail == mail then return false end
        bags, bank, mail = nowBags, nowBank, nowMail
        return FM.PlanUnitsMoved(state)
    end
    local function Piece()
        local outer = P
        P = state
        local ok, err = coroutine.resume(work, out, own)
        state, P = P, outer
        if not ok then return err or "the plan stopped" end
        if coroutine.status(work) == "dead" then return nil, true end
    end
    local function Later()
        -- (between two planning passes there is no state: the next one looks)
        if state and starts <= FM.PLAN_RESTARTS and Moved() then Start() end
        local err, over = Piece()
        if err then
            if geterrorhandler then geterrorhandler()(err) end
            return done(err)
        end
        if over then return done() end
        FM.NextFrame(Later, ctx.timing, ctx.alive)
    end
    Start()
    local err, over = Piece()
    if err then error(err, 0) end
    if over then return done() end
    FM.NextFrame(Later, ctx.timing, ctx.alive)
end

-- The crafts whose finished units a later plan still lists (FRV-792, out.pickSoldBack, passed on as ctx.soldBack): { [key] =
-- { cost = what the materials of one unit brought sold back, units = of its whole pick, char = its crafter } } of the
-- picks made from held materials alone (one out of scope too: you may craft it all the same), and those of the plan
-- before while you hold or list units of them
function FM.PicksSoldBack(picks)
    local out = {}
    for key, e in pairs(P.soldBack) do
        FM.PicksHolder(e.char)
        if SellableOf(key) > 0 or Yours(key) > 0 then out[key] = e end
    end
    FM.PicksHolder(nil)
    for _, p in ipairs(picks) do
        if p.soldBack and p.unitCost then
            out[p.key] = { cost = p.unitCost, units = p.profitUnits or p.target or 0, char = p.char }
        end
    end
    return out
end

---------------------------------------------------------------- one camp station a character (FRV-952)
-- Every camp feature shares one cooldown of an hour (FM.CampCooldownLeft) and stands 15 minutes once placed, so what one
-- character crafts in one go can need at most one crafting station it has to place. The plan's own picks keep to that:
--   * each character that crafts places one station for the plan (P.camp.at): the one of your own picks there (accepted,
--     frozen, added or with your number, the first by its place), else the one whose picks together bring the most
--     (ChooseStations in FM.PlanPass), else the one the first pick that needs one brings with it
--   * a candidate that needs another one (campOut: why, FM.CampWhy) is no pick of the plan: "Also good, but out of scope"
--     says so, and only units of it you hold can be one, a Stock pick (FM.CampStock)
--   * while the character's cooldown runs none that needs a station it has not placed is one
--   * your own picks are never kept out; two of them that need different stations keep FRV-523's note (FM.AddCampNotes)
-- FRV-1003: a material the plan would craft itself at a camp station counts as a pick's own recipe does (FM.CampMats): its
-- station is the plan's one, or the material is bought. FRV-1004: what the picks craft at one station, their materials too,
-- fits into the time it stands (FM.StationSeconds): yours first, which are never made smaller, then the plan's own.
-- Functions of FM, not locals: the file's main chunk is at Lua 5.1's 200 locals.
-- P.camp = { at = { [character] = station }, by = { [character] = the item of your pick that decided it }, left = the
-- cooldowns read, chosen, options = { [character] = the station chosen, all that gave a pick } (kept by later passes),
-- secs, ahead = { ["character@station"] = the seconds of crafting there of the picks so far, of your set picks still to
-- come }, wanted = { [character] = { [station] = true } } what the candidates' own recipes need }

-- The character that crafts it and the stations it would have to place (trade/Sources.lua FM.CampToPlace)
function FM.CampNeeds(craft)
    if FM.CampToPlace then return FM.CampToPlace(craft) end
    return FM.PlayerName and FM.PlayerName() or "", EMPTY
end

-- The camp station a recipe is crafted at: the one of that name, else the first; nil for none (an entry of its stations)
function FM.CampStationOf(craft, name)
    for _, s in ipairs(type(craft) == "table" and type(craft.stations) == "table" and craft.stations or EMPTY) do
        if FM.IsCampStation and FM.IsCampStation(s) and (not name or s.name == name) then return s end
    end
    return nil
end

-- The recipe a plan can craft a material of a row by (its part), when that needs a camp station; else nil
function FM.CampPart(part)
    local made = part.src == "craft" and part or part.craftAlt
    return made and made.parts and FM.CampStationOf(made) and made or nil
end

-- The seconds of one craft: its cast and the gap after it, the usual cast where the client does not tell it
function FM.CampCast(craft) return FM.CraftSeconds and FM.CraftSeconds(craft) or COUNT.TIME.CAST end

function FM.CampCostText(name, price)
    return string_format("%s (%s) would cost more than it saves", FM.StationName(name), M(price))
end

-- The camp features' cooldown of a character in this plan: its seconds, false for none
function FM.CampCooldown(who)
    local left = P.camp.left
    if left[who] == nil then left[who] = FM.CampCooldownLeft and FM.CampCooldownLeft(who) or false end
    return left[who]
end

-- The camp stations a craft of the plan uses: its own recipe's and those of the materials it would craft itself (FRV-1003),
-- with the seconds left at each (FRV-1004). c: its candidate (nil: as the plan's own). A material is crafted at the station
-- its pick's own recipe needs, one that stands, or the plan's one; else it is bought, and only your own pick (soft) crafts
-- it all the same when nobody sells it. Returns { own = its recipe's station, of = { [material] = { name, cast } }, no =
-- { [material] = { station = why it is not crafted, gone = its character cannot place the station now } }, list = the
-- stations only its materials need: { s = FM.CraftStations' entry, craft, key = the first material, keys, more }, room = {
-- [station] = seconds } (nil: not limited, a pick that is held as it was planned), full = { [station] = how long it
-- stands }, others = { [station] = true } where other picks craft too, soft }
function FM.CampMats(row, c)
    local craft, camp, set = row.craft, P.camp, c and c.set
    local who, names = FM.CampNeeds(craft)
    local carry = not set and c and FM.PicksCarry(c)
    local out = { of = {}, no = {}, list = {}, full = {}, others = {}, soft = set and not set.pin or false,
        room = not (set and set.pin or carry and carry.keep) and {} or nil }
    local function Room(s)
        if out.full[s.name] then return end
        local id = who .. "@" .. s.name
        local others = (camp.secs[id] or 0) + (set and 0 or camp.ahead[id] or 0)
        out.full[s.name] = FM.StationStandsText and FM.StationStandsText(s, craft.other) or ""
        out.others[s.name] = others > 0 or nil
        if out.room then out.room[s.name] = (FM.StationSeconds and FM.StationSeconds(s, craft.other) or math.huge) - others end
    end
    local own = FM.CampStationOf(craft, names[1])
    if own then
        out.own = own.name
        Room(own)
    end
    local brings, at = names[1], {}
    for _, part in ipairs(row.parts or EMPTY) do
        local made = FM.CampPart(part)
        if made then
            local place = (select(2, FM.CampNeeds(made)))
            local s = FM.CampStationOf(made, place[1])
            local mine = place[1] ~= nil and place[1] == names[1] and not place[2]
            local why, other, gone
            if place[1] then
                why, other = FM.CampWhy(made)
                if mine and other then why, other = nil, nil end -- (your own pick: it goes to that station anyway)
                gone = why ~= nil or nil
                if not why and brings and place[1] ~= brings then
                    why = string_format("needs %s, this pick uses %s (1 hour shared cooldown)", FM.StationName(s.name),
                        FM.StationName(brings))
                end
                -- your number brings no station for a material while the plan's own picks need another
                for name in pairs(not why and out.soft and not mine and not camp.at[who] and camp.wanted[who] or EMPTY) do
                    if name ~= s.name and not camp.wanted[who][s.name] then
                        why = string_format("needs %s, the plan may use %s (1 hour shared cooldown)", FM.StationName(s.name),
                            FM.StationName(name))
                    end
                end
            end
            why = why or P.campNo and P.campNo[s.name]
            local forced = P.campYes and P.campYes[part.key] -- your own pick crafts it all the same
            if forced then why, gone = nil, nil end
            local m = at[s.name]
            if not why and not m and not (own and FM.CampStationOf(craft, s.name)) then
                m = { craft = made, key = part.key, keys = {} }
                for _, e in ipairs(FM.CraftStations(made, P.toolsBought, not P.ownStock)) do
                    if e.name == s.name then m.s = e end
                end
                local e = m.s
                if forced then
                    why = nil
                elseif e.gap > 0 and not e.learned then
                    why = "you miss the skill to place " .. FM.StationName(s.name)
                elseif e.own <= 0 and not e.placed and not P.toolsBought[s.name] then
                    local price = FM.PicksStationPrice(e, made)
                    if not price and not e.learned then
                        why = string_format("needs %s: none is to be had now", FM.StationName(s.name))
                    elseif price and P.campNo then
                        why = FM.CampCostText(s.name, price)
                    end
                end
                if not why then
                    at[s.name] = m
                    out.list[#out.list + 1] = m
                    if place[1] then brings = place[1] end
                end
            end
            if why then
                out.no[part.key] = { station = why, gone = gone }
            else
                out.of[part.key] = { name = s.name, cast = FM.CampCast(made) }
                if m then
                    m.more = next(m.keys) and true or nil
                    m.keys[part.key] = true
                end
                Room(s)
            end
        end
    end
    return out
end

-- The stations of a craft as its plan uses them: camp.secs = its crafting at each, in seconds ({ ["character@station"] },
-- pick.campSecs), and on the stations' entries, secs of its own crafts and crafts = { [material] = seconds }; one no
-- material is crafted at after all is taken out. Returns false when it would pay for such a one. Where its own crafts end with
-- the station's time and its materials took some of it, it is judged buying them too (P.campTry, EvaluateKind). Materials your
-- own pick crafted although their station does not fit: P.campForced
function FM.CampUsed(camp, plan, st, reasons, row)
    local trial, of = plan.trial, {}
    for key in pairs(camp.no) do
        if (trial.crafted[key] or 0) > 0 then
            P.campForced = P.campForced or {}
            P.campForced[key] = true
        end
    end
    for key, m in pairs(camp.of) do
        local n = trial.crafted[key] or 0
        if n > 0 then
            for _, part in ipairs(row.parts) do
                local made = part.key == key and FM.CampPart(part)
                if made then
                    of[m.name] = of[m.name] or {}
                    of[m.name][key] = n / (made.sure or made.makes or 1) * m.cast
                end
            end
        end
    end
    if plan.stop == "station" and camp.own and of[camp.own] then
        P.campTry = P.campTry or {}
        P.campTry[camp.own] = camp.full[camp.own] .. ": no more crafts fit"
    end
    -- (the entries of the materials' stations are the last ones, and so are their lines)
    local mats = {}
    while st.list[1] and st.list[#st.list].mat do
        table.insert(mats, 1, table.remove(st.list))
        table.remove(reasons)
    end
    local rides = false
    for _, e in ipairs(mats) do
        if of[e.name] then
            st.list[#st.list + 1] = e
            reasons[#reasons + 1] = { "t", #st.list }
            rides = rides or e.how == "ride"
        elseif e.paid then
            return false
        end
        e.paid = nil
    end
    st.matRide = rides or nil
    local who = FM.CampNeeds(row.craft)
    camp.secs = {}
    for _, e in ipairs(st.list) do
        if FM.IsCampStation(e) then
            local secs = not e.mat and plan.runs * FM.CampCast(row.craft) or 0
            e.secs, e.crafts = secs > 0 and secs or nil, of[e.name]
            for _, n in pairs(of[e.name] or EMPTY) do secs = secs + n end
            camp.secs[who .. "@" .. e.name] = secs
        end
    end
    return true
end

-- What a pick takes of a station's time (FRV-1004), nil for none: { id = its character's station, runs = its crafts, each =
-- the seconds of one with its materials', left = what the plan's picks so far and yours still to come leave of the time }
function FM.CampTime(craft, pick, name)
    local id, runs = FM.CampNeeds(craft) .. "@" .. name, tonumber(pick.runs) or 0
    local s, secs = FM.CampStationOf(craft, name), pick.campSecs and pick.campSecs[id] or 0
    if not s or secs <= 0 or runs <= 0 or not FM.StationSeconds then return nil end
    return { id = id, runs = runs, each = secs / runs,
        left = math_max(0, FM.StationSeconds(s, craft.other) - (P.camp.secs[id] or 0) - (P.camp.ahead[id] or 0)) }
end

-- A pick's crafting at the camp stations joins the plan's (secs as pick.campSecs)
function FM.CampAdd(secs)
    local all = P.camp.secs
    for id, n in pairs(type(secs) == "table" and secs or EMPTY) do all[id] = (all[id] or 0) + n end
end

-- The crafting a pick still needs at its camp stations: share = the part of its own crafts left to make, Left(material, the
-- units its plan crafts) = those it still crafts. mark: a station its materials need no more is marked done. One planned
-- before FRV-1004 says no seconds: its crafts at the usual cast
function FM.CampLeft(p, share, Left, mark)
    local craft, secs = FM.CampCraftOf(p), {}
    if not craft then return nil end
    local who = FM.CampNeeds(craft)
    for _, s in ipairs(type(p.stations) == "table" and p.stations or EMPTY) do
        local own = tonumber(s.secs)
            or not s.mat and not s.crafts and (tonumber(p.runs) or 0) * FM.CampCast(p.row and p.row.craft or EMPTY) or 0
        local left = 0
        for key, n in pairs(type(s.crafts) == "table" and s.crafts or EMPTY) do
            local m = type(p.mats) == "table" and type(p.mats[key]) == "table" and p.mats[key] or EMPTY
            local planned = tonumber(m.craft) or 0
            if planned > 0 then left = left + n * math_max(0, math_min(1, Left(key, planned) / planned)) end
        end
        if mark and s.mat then s.done = left <= 0 or nil end
        left = left + share * own
        if left > 0 and FM.IsCampStation and FM.IsCampStation(s) then secs[who .. "@" .. s.name] = left end
    end
    return next(secs) and secs or nil
end

-- The same of a pick of the plan shown, by its progress now
function FM.CampShown(p)
    local crafted, made = FM.PickProgress(p), tonumber(p.made) or 0
    local share = crafted and made > 0 and math_max(0, math_min(1, 1 - (crafted - (tonumber(p.base) or 0)) / made)) or 1
    return FM.CampLeft(p, share, function(key, planned) return FM.CraftsLeft and FM.CraftsLeft(p, key) or planned end)
end

-- What judging a craft reads of the plan's camp stations, in one text (FRV-770's kept looks)
function FM.CampState(row)
    local list = {}
    local function Add(craft)
        local s = FM.CampStationOf(craft)
        if not s then return end
        local who = FM.CampNeeds(craft)
        local id, left = who .. "@" .. s.name, FM.CampCooldown(who)
        list[#list + 1] = table_concat({ id, tostring(P.camp.at[who]), left and math_ceil(left / 60) or 0, P.camp.secs[id] or 0,
            P.camp.ahead[id] or 0, FM.StationSeconds and FM.StationSeconds(s, craft.other) or 0 }, ":")
    end
    if row.craft then
        Add(row.craft)
        for _, part in ipairs(row.parts or EMPTY) do Add(FM.CampPart(part)) end
    end
    return table_concat(list, " ")
end

-- Why a pick of a plan that is held stands no more (FRV-1003): it crafted a material at a camp station its character cannot
-- place now, and the units still missing would have to be bought. nil when it stands
function FM.CampLost(pick, was)
    for key, m in pairs(type(was) == "table" and type(was.mats) == "table" and was.mats or EMPTY) do
        local now = pick.mats and pick.mats[key]
        if type(m) == "table" and (tonumber(m.craft) or 0) > 0 and now and now.buyWhy and now.buyWhy.gone then
            return Name(key) .. " " .. now.buyWhy.station
        end
    end
    return nil
end

-- Whether a pick or a candidate crafts: what needs a station
function FM.CampCrafts(kind) return kind == "craft" or kind == "wait" or kind == "learn" end

-- The craft of a pick, being made (cand), shown (row) or frozen without a row now (its stations as saved), with the
-- stations of the materials it crafts (FRV-1003)
function FM.CampCraftOf(p)
    if not FM.CampCrafts(p.kind) then return nil end
    local row = p.cand and p.cand.row or p.row
    local craft = row and row.craft
    if not craft then
        if not p.stations then return nil end
        craft = { stations = {}, other = p.char ~= nil, char = p.char }
        for _, s in ipairs(p.stations) do
            if not s.mat then craft.stations[#craft.stations + 1] = s end
        end
    end
    return FM.CampWith and FM.CampWith(craft, p) or craft
end

-- Why a craft can be no pick of the plan's own for the station its character would have to place, nil when it can. The
-- second value: whether another station of the plan is why
function FM.CampWhy(craft)
    local who, names = FM.CampNeeds(craft)
    if not names[1] then return nil end
    local camp, need = P.camp, FM.StationName(names[1])
    local left = FM.CampCooldown(who)
    if left then
        return string_format("needs %s: %s camp features are on cooldown for %d min", need, who == P.me and "your" or who .. "'s",
            math_ceil(left / 60))
    end
    if names[2] then
        return string_format("needs %s and %s, one character can place one an hour (shared cooldown)", need, FM.StationName(names[2]))
    end
    local at = camp.at[who]
    if not at or at == names[1] then return nil end
    return string_format("needs %s, the plan uses %s (1 hour shared cooldown)", need, FM.StationName(at)), true
end

-- The same of a candidate: never of one that only lists units, a recipe to level for or your own pick (a plan that is held
-- has its picks as set ones, FM.PlanPin: those are the plan's)
function FM.CampOut(c)
    if not FM.CampCrafts(c.kind) or c.stockOnly or c.set and not c.set.pin then return nil end
    return FM.CampWhy(c.row.craft)
end

function FM.CampMark(candidates)
    for _, c in ipairs(candidates) do c.campOut, c.campOther = FM.CampOut(c) end
end

-- The stations the candidates' own recipes need (none of the taken): P.camp.wanted
function FM.CampWanted(candidates, taken)
    for i, c in ipairs(candidates) do
        if not taken[i] and FM.CampCrafts(c.kind) and not c.stockOnly and not c.campOut then
            local who, names = FM.CampNeeds(c.row.craft)
            if names[1] then
                P.camp.wanted[who] = P.camp.wanted[who] or {}
                P.camp.wanted[who][names[1]] = true
            end
        end
    end
end

-- Whether the station of the plan keeps a candidate of this character from crafting a material at another one (FRV-1003)
function FM.CampRefused(candidates, who)
    for _, c in ipairs(candidates) do
        if FM.CampCrafts(c.kind) and not c.stockOnly and not c.campOut then
            local char, names = FM.CampNeeds(c.row.craft)
            for _, part in ipairs(char == who and not names[1] and c.row.parts or EMPTY) do
                local made = FM.CampPart(part)
                if made and select(2, FM.CampWhy(made)) then return true end
            end
        end
    end
    return false
end

-- A pick that joins the plan brings the station its character places, when it has none yet. Returns whether it did
function FM.CampJoin(pick)
    local who, names = FM.CampNeeds(FM.CampCraftOf(pick))
    if not names[1] or P.camp.at[who] then return false end
    P.camp.at[who] = names[1]
    return true
end

-- The stations your own picks bring: the frozen ones and those with your number by their places (a plan that is held: then
-- its own by theirs), but those whose number ended in an earlier try (skip); then what the plan chose for the others
function FM.CampFix(frozen, set, skip)
    local list, camp = {}, P.camp
    for _, p in ipairs(frozen) do list[#list + 1] = { pos = p.frozenPos or 1, key = p.key, craft = FM.CampCraftOf(p) } end
    for _, c in ipairs(set) do
        if FM.CampCrafts(c.kind) and not (skip and skip[c.row.key]) and not (c.set.pin and FM.CampOut(c)) then
            -- (a plan that is held: with the stations its picks craft their materials at, FRV-1003)
            local craft = c.set.pin and FM.CampWith and FM.CampWith(c.row.craft, c.set.was) or c.row.craft
            list[#list + 1] = { pos = c.set.pos or 1, key = c.row.key, craft = craft, pin = c.set.pin }
        end
    end
    for i, e in ipairs(list) do e.i = i end
    table_sort(list, function(a, b)
        if (a.pin or false) ~= (b.pin or false) then return not a.pin end
        if a.pos ~= b.pos then return a.pos < b.pos end
        return a.i < b.i
    end)
    for _, e in ipairs(list) do
        local who, names = FM.CampNeeds(e.craft)
        if names[1] and not camp.at[who] then camp.at[who], camp.by[who] = names[1], e.key end
    end
    for who, name in pairs(camp.chosen) do camp.at[who] = camp.at[who] or name end
end

-- The characters whose station is still open and whose candidates (none of the taken) need different ones: { { who, names =
-- the stations in the candidates' order, of = { [name] = their indexes }, mats = the same of those that need it for a
-- material only (FRV-1003), craft = { [name] = a recipe that needs it } } }. tried: { [who] = { [name] = true } }, those that
-- gave no pick in an earlier try of this plan: what is left is the choice, also a single one
function FM.CampContest(candidates, taken, tried)
    local list, by = {}, {}
    local function Add(who, name, i, craft, field)
        if P.camp.at[who] or tried and tried[who] and tried[who][name] then return end
        if not by[who] then
            by[who] = { who = who, names = {}, of = {}, mats = {}, craft = {} }
            list[#list + 1] = by[who]
        end
        local w = by[who]
        if not w.craft[name] then
            w.craft[name], w.of[name], w.mats[name] = craft, {}, {}
            w.names[#w.names + 1] = name
        end
        local at = w[field][name]
        if at[#at] ~= i then at[#at + 1] = i end
    end
    for i, c in ipairs(candidates) do
        if not taken[i] and FM.CampCrafts(c.kind) and not c.stockOnly and not c.campOut then
            local who, names = FM.CampNeeds(c.row.craft)
            if names[1] then
                Add(who, names[1], i, c.row.craft, "of")
            else
                for _, part in ipairs(c.row.parts or EMPTY) do
                    local made = FM.CampPart(part)
                    local need = made and not FM.CampWhy(made) and select(2, FM.CampNeeds(made)) or EMPTY
                    if need[1] then Add(who, need[1], i, made, "mats") end
                end
            end
        end
    end
    local out = {}
    for _, w in ipairs(list) do
        if w.names[2] or tried and tried[w.who] then out[#out + 1] = w end
    end
    return out
end

-- What a station costs the plan once: nothing when the craft's character holds one, else the cheapest way to get one
-- (FM.PicksStationPrice, its Blueprint's charge, FRV-454)
function FM.CampCharge(craft, name)
    for _, s in ipairs(FM.CraftStations(craft, nil, not P.ownStock)) do
        if s.name == name then
            if s.own > 0 or s.placed then return 0 end
            local price, bp = FM.PicksStationPrice(s, craft), FM.PicksBlueprintOf(s, craft)
            return bp and math_min(price or math.huge, bp.cost) or price or 0
        end
    end
    return 0
end

-- The units held of a candidate that is kept out, as one that only lists them; nil when none are held
function FM.CampStock(c)
    local s = c.orStock or c.campStock
    if not s and c.holder then
        s = { kind = "craft", row = c.row, stockOnly = true, stockOf = c.holder }
        c.campStock = s
    end
    if s then s.of, s.stockWhy, s.hours = c, c.campOut, c.hours end
    return s
end

-- The stations of the picks of the plan shown (not key's): { [character] = the one of your own picks, else of the
-- plan's, the first by its place }, and whether a pick of the plan's own needs another one than that
function FM.CampTaken(picks, key)
    local at, clash = {}, false
    for _, yours in ipairs({ true, false }) do
        for _, p in ipairs(picks) do
            local own = (p.frozen or p.amountSet) and true or false
            if own == yours and not p.extra and not p.done and not p.hiddenNow and p.key ~= key then
                local who, names = FM.CampNeeds(FM.CampCraftOf(p))
                for _, name in ipairs(names) do
                    at[who] = at[who] or name
                    if at[who] ~= name and not yours then clash = true end
                end
            end
        end
    end
    return at, clash
end

-- The work of a plan (FM.ComputePicks runs it, as a coroutine).
-- ctx = { view, sources, now, nowMinutes, carry (FRV-104), set = FM.SetPickList() (FRV-188), soldBack = the pickSoldBack of
-- the plan before (FRV-792), and for a plan made again
-- after an edit asOf, owned, funds, removed; light: a plan that is held is read again (FRV-768, FM.PlanPin) }. A plan that fills fewer places than Y with gold left is planned again
-- (FRV-240): this function once more, as a step of its own, with ctx.again = { pass, places (the places it filled), keep
-- (its picks that could not use more), short (why the first pass had fewer picks than Y), camp (FRV-952) }; out has the last
-- pass's picks. A plan none of whose picks came to need the station chosen for a character is made anew with the next one
-- (FRV-952): ctx.root = the ctx it began with, ctx.campTried, ctx.campSkip = what is out of the choice, ctx.passes = the
-- passes before
function FM.PlanPass(out, ctx)
    local Break, light = FM.PlanBreak, ctx.light
    FM.VendorsNewPass() -- its steps name the vendors nearest to where you are now (FRV-650)
    -- FRV-282: the plan picks of the plan shown (FM.trade) before this plan is made, for out.pickLeft; read once, in the
    -- first pass (a later pass's ctx inherits it), and copied: a plan made again after an edit writes into FM.trade
    -- itself (review round 1 of PR 112)
    if ctx.beforePicks == nil then
        local shown = type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or nil
        local list = {}
        for _, p in ipairs(shown or EMPTY) do
            -- (a completed pick that leaves is no pick dropped, FRV-626)
            if type(p) == "table" and not p.extra and type(p.key) == "string" and not FM.PickDone(p) then list[#list + 1] = p.key end
        end
        ctx.beforePicks = shown and list or false
    end
    -- the plan's frames belong to the run of the pass that makes it (ctx.timing: core/Timing.lua, /ffm perf, FRV-564)
    if not light then FM.TimingCount(ctx.timing, "plans") end
    -- the next step in the same frame while it has time left (FRV-567)
    local function NextStep(fn)
        Break(true)
        return fn()
    end
    -- your listings' record and deposits are read from the logs: each a piece of its own, kept by the plan's later passes
    if not ctx.book then
        ctx.deposits = DepositShares()
        Break()
        ctx.book = FM.ListingsRecord(ctx.nowMinutes)
        Break()
    end
    local funds, gold = StartPass(ctx)
    Break()
    FM.HideTimer() -- a hidden pick's time ends: the plan is made again with it (FRV-627)
    out.pickGold = gold
    out.pickFunds = funds -- the summary line and its tooltip: which budget, whose gold
    out.pickProfit = P.profit -- and the minimum profit it planned with (FRV-126)
    -- what a plan made again after an edit starts from (FRV-188): this plan's moment, what it carried over, what you
    -- removed from it
    out.pickNow, out.pickCarry, out.pickRemoved = P.asOf or P.now, ctx.carry, P.removed
    out.pickListed = { listings = P.listings, info = P.listInfo, yours = P.yours } -- your listings as this plan read them
    -- the set picks this pass could not plan at all: their numbers end (trade/Calc.lua drops them and says why)
    out.pickSetDropped = {}
    if light then P.light, P.places = true, light.places or P.places end

    local why = {}
    -- a plan that is held judges its picks out of scope again only where what they read changed (FRV-770)
    local Judged = light and FM.PicksJudge or Evaluate
    local candidates, fresh = nil, {}
    if light then
        -- (FRV-769) those of the rows outside the plan whose units changed wait for the last look (SomethingNew)
        local asks = {}
        for _, keys in ipairs({ light.only, light.changed }) do
            for key in pairs(keys) do asks[key] = true end
        end
        candidates = {}
        for _, c in ipairs(Candidates(out, why, Break, asks)) do
            local list = light.only[c.row.key] and candidates or fresh
            list[#list + 1] = c
        end
    else
        candidates = Candidates(out, why, Break)
    end
    local cache, first = {}, {}
    local chosen, levels = {}, {}
    local taken = {}
    local judged = false -- the first readings are taken: each candidate on its own, with one pick's share of the gold
    local chosenKey = {} -- the items of this pass's picks so far
    local doneIn = {} -- your completed picks (FRV-626), by their places: shown between the plan's, part of none of it
    -- The number the plan's i-th pick shows: the completed picks before it count too
    local function ShownRank(i)
        local at, d = 0, 1
        for _ = 1, i do
            while doneIn[d] and doneIn[d].frozenPos <= at + 1 do at, d = at + 1, d + 1 end
            at = at + 1
        end
        return at
    end

    -- Crafting diversity (FRV-364, P.diversity): a pick that crafts (Craft and sell, Craft and wait, a recipe to learn)
    -- an item that is neither among your listed crafted items nor a new craft of the plan so far takes a place. Stock
    -- picks (they list what you hold), vendor resells and flips never do
    local function NewCraft(pick)
        local d = P.diversity
        if not (d and pick) then return false end
        if pick.kind ~= "craft" and pick.kind ~= "wait" and pick.kind ~= "learn" then return false end
        return not d.counted[pick.key] and not d.new[pick.key]
    end
    -- The places left for the plan's own new craft items: the limit less your listed crafted items, the places your set
    -- picks keep and the plan's own new ones so far
    local function FreePlaces()
        local d = P.diversity
        return d.limit - d.n - d.reserved - d.used
    end
    -- Why a pick of the plan's own is kept out by the limit (it would take a place, none is free), nil when it is not
    local function DiversityOut(pick)
        local d = P.diversity
        if not NewCraft(pick) or FreePlaces() > 0 then return nil end
        local new = d.reserved + d.used
        if new <= 0 then
            return string_format("you list %d crafted item%s already (Crafting diversity %d)", d.n, d.n == 1 and "" or "s", d.limit)
        end
        return string_format("you list %d crafted item%s and the plan crafts %d new one%s (Crafting diversity %d)", d.n,
            d.n == 1 and "" or "s", new, new == 1 and "" or "s", d.limit)
    end
    -- A craft of what you hold (FRV-453): a craft (Craft and sell, Craft and wait) that buys nothing, your bags, bank and
    -- mail covering its materials after the plan's picks so far took theirs (no double counting), is not kept out by
    -- Crafting diversity. Returns the pick itself when it buys nothing, else its candidate judged again crafting only
    -- what your materials cover (P.heldOnly: Buy buys nothing), nil when that is no pick. A recipe to learn never, nor
    -- anything with Exclude stock for crafting (your stock counts for no craft then)
    local function HeldCraft(c, pick)
        if c.campOut then -- (FRV-952) no craft of it now, only the units held
            local s, was = FM.CampStock(c), P.tried
            local ok, stock = true, nil
            if s then
                Break()
                ok, stock = pcall(Judged, s)
            end
            if not ok and geterrorhandler then geterrorhandler()(stock) end
            P.tried = was
            c.campHeld = ok and stock and true or nil
            return ok and stock or nil
        end
        if not pick or c.kind ~= "craft" or c.stockOnly or P.noStock then return nil end
        local held = pick.fromHeld and pick
        local tried = P.tried
        if not held then
            Break()
            P.heldOnly = true
            local ok, again = pcall(Judged, c)
            P.heldOnly = nil
            if not ok then
                if geterrorhandler then geterrorhandler()(again) end
                again = nil
            end
            P.tried = tried
            held = again and again.fromHeld and again or nil
        end
        -- its tooltip says why the limit let it in
        if held and type(held.reasons) == "table" then
            table.insert(held.reasons, 1, { "n", "Crafting diversity does not limit it: your bags, bank and mail hold its "
                .. "materials, it buys nothing.", GREY })
        end
        return held
    end
    -- Why a pick is none of the plan's own: the station its character would place (FRV-952), or Crafting diversity
    local function KeptOut(pick)
        return pick and FM.CampCrafts(pick.kind) and pick.cand and pick.cand.campOut or DiversityOut(pick)
    end
    -- A pick of the plan's own joined it: the station it brings keeps those out that need another (FRV-952)
    local function Joined(pick)
        if FM.CampJoin(pick) then FM.CampMark(candidates) end
    end
    -- A pick joins the plan: a new craft item takes its place (a set pick's was kept for it)
    local function TakePlace(pick)
        local d = P.diversity
        if not NewCraft(pick) then return end
        d.new[pick.key] = true
        if not d.set[pick.key] then d.used = d.used + 1 end
    end
    -- A set pick's kept place given back: it gives no pick, or one that crafts nothing new
    local function FreeSetPlace(key)
        local d = P.diversity
        if d and d.set[key] then
            d.set[key] = nil
            d.reserved = d.reserved - 1
        end
    end

    -- The next pick's share (P.perPick): the gold left, less what your set picks to come keep (gold, ahead: Ahead), over
    -- the places still open. A plan planned again (FRV-240) also keeps for each pick of the pass before that could not
    -- use more (P.keep) what it invested, until its place comes: the others share the rest, so what it leaves goes to
    -- them wherever it ranks. The order's floor (P.rateShare) counts the places of Y, as the first pass does
    local function Shares(gold, ahead)
        local open = P.places - #chosen - ahead
        local kept, keptN = 0, 0
        for key, invest in pairs(P.keep) do
            if not chosenKey[key] then kept, keptN = kept + invest, keptN + 1 end
        end
        if open > keptN then
            P.perPick = math_max(0, P.budgetLeft - gold - kept) / (open - keptN)
        else
            P.perPick = math_max(0, P.budgetLeft - gold) / math_max(1, open)
        end
        P.rateShare = math_max(0, P.budgetLeft - gold) / math_max(1, P.slots - #chosen - ahead)
    end

    -- Whether a pick the plan chose could use more gold than its share (FRV-240): judged again with all the gold left as
    -- its share. One that cannot (its batch, the room, the units listed, what you hold, its minimum profit) keeps its size
    -- when the plan is planned again
    local function CanUseMore(c, pick)
        if c.campOut then return false end -- (only the units held are listed)
        Break()
        local share, tried = P.perPick, P.tried
        P.perPick = P.budgetLeft
        local ok, more = pcall(Evaluate, c)
        P.perPick, P.tried = share, tried
        return ok and more ~= nil and (more.invest or 0) > (pick.invest or 0) + 1
    end
    -- FRV-407: the plan's state a pick changes (Apply, Commit, TakePlace), copied and put back: a group of picks that
    -- share a crafting station is judged one pick after another as the plan would take them, then undone
    local function Snap()
        local function Copy(t)
            local c = {}
            for k, v in pairs(t) do c[k] = v end
            return c
        end
        local counts = {}
        for k, list in pairs(P.taken) do counts[k] = #list end
        local d = P.diversity
        return { used = Copy(P.used), stock = Copy(P.stockLeft), tools = Copy(P.toolsBought), buyer = Copy(P.stationBuyer),
            cd = Copy(P.cooldownUsed), secs = Copy(P.camp.secs), counts = counts, budget = P.budgetLeft, gold = P.goldLeft,
            new = d and Copy(d.new), dused = d and d.used }
    end
    local function Back(snap)
        local function Refill(t, from)
            for k in pairs(t) do t[k] = nil end
            for k, v in pairs(from) do t[k] = v end
        end
        Refill(P.used, snap.used)
        Refill(P.stockLeft, snap.stock)
        Refill(P.toolsBought, snap.tools)
        Refill(P.stationBuyer, snap.buyer)
        Refill(P.cooldownUsed, snap.cd)
        Refill(P.camp.secs, snap.secs)
        for k, list in pairs(P.taken) do
            local n = snap.counts[k]
            if n then
                for j = #list, n + 1, -1 do list[j] = nil end
            else
                P.taken[k] = nil
            end
        end
        P.budgetLeft, P.goldLeft = snap.budget, snap.gold
        if snap.new then
            Refill(P.diversity.new, snap.new)
            P.diversity.used = snap.dused
        end
    end
    -- Picks that need the same crafting station you lack, one on the AH (FRV-407): together they buy it once. For each
    -- such station the candidates left that need it are judged with it bought (each on its own, the best of an item),
    -- best rate first; the group is the first of them, as many as give the best rate after the station's price once (2
    -- at least, `places` at most) while your minimum profit is passed, as one pick must. Its picks are then judged one
    -- after another as the plan would take them, each paying the part of the price its score is of the group's, none at
    -- a loss (P.stationGroup.share, Tools; the first buys it: the first
    -- that pays for it alone, else the group's first), and undone. A pick that pays for the station alone needs no other; one that
    -- does not is tied to the one that does, else to all the others (stationWith: "Only do with Pick #2."). The group is
    -- planned all or nothing, its rate (Rate of its whole profit, gold and time) its order in every Picks formula.
    -- The time a camp station stands (FRV-1004) is shared too: a pick counts with the crafts that fit after those before it.
    -- When not all fit, they are also taken in the order of what they earn a second at the station and in all, each time also
    -- without those that earn least a second, and the best group stands; one that gives no pick for want of time leaves it,
    -- the others go on without it.
    -- alone: the first look's, on their own, also those a station keeps out of the plan (FRV-952; not one listed as the
    -- units held of it).
    -- Returns the groups, { picks (in their order), rate }
    local function Groups(places, alone)
        local found = {}
        if not places or places < 2 then return found end
        local need, names = {}, {}
        for i, c in ipairs(candidates) do
            local s = c.buyStation
            if s and not taken[i] and c.kind ~= "level" and (not c.keptOut and not c.campOut or alone and c.campOut and not c.campHeld)
                and not P.toolsBought[s.name]
                and not P.want[c.row.key] then
                if not need[s.name] then
                    need[s.name] = {}
                    names[#names + 1] = s.name
                end
                table.insert(need[s.name], i)
            end
        end
        local tried = P.tried
        for _, name in ipairs(names) do
            -- the dearest of what it costs each of them (FRV-740: a character with its recipe learned crafts it for less)
            local price
            for _, i in ipairs(need[name]) do
                local own = FM.PicksStationPrice(candidates[i].buyStation, candidates[i].row.craft)
                if own and (not price or own > price) then price = own end
            end
            -- each on its own with the station bought: the best candidate of each item
            local members, at = {}, {}
            P.toolsBought[name] = true
            for _, i in ipairs(need[name]) do
                Break()
                local ok, pick = pcall(Judged, candidates[i])
                if not ok and geterrorhandler then geterrorhandler()(pick) end
                -- (only a pick that makes it: a Stock pick lists what you hold and needs no station, review round 1)
                if ok and pick and pick.kind ~= "stock" then
                    local m = { i = i, pick = pick, rate = Rate(pick) }
                    if not at[pick.key] then
                        members[#members + 1] = m
                        at[pick.key] = #members
                    elseif m.rate > members[at[pick.key]].rate then
                        members[at[pick.key]] = m
                    end
                end
            end
            P.toolsBought[name] = nil
            table_sort(members, function(a, b) return a.rate > b.rate end)
            for _, m in ipairs(members) do
                m.time, m.score = FM.CampTime(candidates[m.i].row.craft, m.pick, name), m.pick.score
                m.perSec = m.time and m.score / (m.time.each * m.time.runs) or math.huge
            end
            -- the part of its crafts, whole ones, that fits after those before it (left = { [station] = seconds })
            local function Part(m, left)
                local t = m.time
                if not t then return 1 end
                left[t.id] = left[t.id] or t.left
                local n = math_min(t.runs, math_floor(left[t.id] / t.each + 1e-9))
                left[t.id] = left[t.id] - n * t.each
                return n / t.runs
            end
            -- the first of a list that together give the best rate after the station's price once, { list, rate }; and when the
            -- station's time left out crafts of one: which of those looked at earns least a second there
            local function First(list)
                local group, left, cut, slow, size, best = {}, {}, false, nil, nil, nil
                local score, gold, secs = 0, price, 0
                for _, m in ipairs(list) do
                    if #group >= places then break end
                    local part = Part(m, left)
                    cut = cut or part < 1
                    if not slow or m.perSec < slow.perSec then slow = m end
                    if part > 0 then
                        group[#group + 1] = m
                        score, gold = score + m.pick.score * part, gold + (m.pick.invest or 0) * part
                        secs = secs + (m.pick.secs or 0) * part
                        if #group >= 2 and score - price >= P.minScore then
                            local rate = Rate({ score = score - price, invest = gold, secs = secs })
                            if not best or rate > best then size, best = #group, rate end
                        end
                    end
                end
                for k = #group, (size or 0) + 1, -1 do group[k] = nil end
                return size and { list = group, rate = best } or nil, cut and slow or nil
            end
            local function Without(list, one)
                local rest = {}
                for _, m in ipairs(list) do if m ~= one then rest[#rest + 1] = m end end
                return rest
            end
            while price and #members >= 2 do
                -- the best rate; with too little time for all also in the order of what they earn a second there and in all,
                -- and each time without the ones that earn least a second
                local best, short
                for _, by in ipairs({ "rate", "perSec", "score" }) do
                    local list = Without(members, nil)
                    if short then table_sort(list, function(a, b) return a[by] > b[by] end) end
                    while #list >= 2 do
                        local group, slow = First(list)
                        if group and (not best or group.rate > best.rate) then best = group end
                        if not slow then break end
                        list, short = Without(list, slow), true
                    end
                    if not short then break end
                end
                if not best then break end
                -- the first buys it: the first that pays for it alone, else the group's first. One whose crafts do not
                -- all fit after those before it is no such one: moved to the front it would take the time of the others
                local order, buyer, time = {}, nil, {}
                for _, m in ipairs(best.list) do
                    m.cut = Part(m, time) < 1
                    m.alone = not m.cut and m.pick.score - price >= P.minScore
                    if m.alone and not buyer then buyer = m end
                end
                buyer = buyer or best.list[1]
                order[1] = buyer
                for _, m in ipairs(best.list) do if m ~= buyer then order[#order + 1] = m end end
                -- each pays as much of the price as it brings of the group's profit (Tools); brings: by order
                local function Shares(brings)
                    local share, sum = {}, 0
                    for j in ipairs(order) do sum = sum + brings[j] end
                    for j, m in ipairs(order) do share[candidates[m.i].row.craft] = price * brings[j] / sum end
                    return share
                end
                -- judged one after another as the plan would take them, then undone; each must pay its part. Returns the
                -- picks, nil when one gives none, and the last one the others left too little time (with nil: that one)
                local function Try(share)
                    local snap = Snap()
                    P.stationGroup = { name = name, price = price, n = #order, share = share }
                    local picks, late = {}, nil
                    for j, m in ipairs(order) do
                        Break()
                        local t = FM.CampTime(candidates[m.i].row.craft, m.pick, name)
                        local short = t and t.left < t.each * t.runs - 1e-6
                        if short then late = m end
                        local ok, pick = pcall(function()
                            local pick = Evaluate(candidates[m.i])
                            if not pick or not pick.stationCost or DiversityOut(pick) then return nil end
                            Commit(pick, ShownRank(#chosen + j))
                            TakePlace(pick)
                            return pick
                        end)
                        if not ok and geterrorhandler then geterrorhandler()(pick) end
                        if not (ok and pick) then
                            picks, late = nil, short and m or nil
                            break
                        end
                        picks[j] = pick
                    end
                    P.stationGroup = nil
                    Back(snap)
                    return picks, late
                end
                local left, brings = {}, {}
                for j, m in ipairs(order) do brings[j] = m.pick.score * Part(m, left) end
                local picks, late = Try(Shares(brings))
                -- one that brings less than it was counted with would show a loss: again with what each brought
                local loss = false
                for j, pick in ipairs(picks or EMPTY) do
                    brings[j] = pick.score + pick.stationCost
                    loss = loss or pick.score < 0
                end
                if loss then picks, late = Try(Shares(brings)) end
                local total, invest, time = 0, 0, 0
                for _, pick in ipairs(picks or EMPTY) do
                    total, invest, time = total + pick.score, invest + (pick.invest or 0), time + (pick.secs or 0)
                end
                if picks and total >= P.minScore then
                    local rate = Rate({ score = total, invest = invest, secs = time })
                    for j, pick in ipairs(picks) do
                        pick.rate, pick.stationWith = rate, nil
                        -- (a cut one pays alone when the crafts it got do)
                        if not order[j].alone and not (order[j].cut and pick.score + pick.stationCost - price >= P.minScore) then
                            local keys = {}
                            for _, other in ipairs(order[1].alone and { picks[1] } or picks) do
                                if other ~= pick then keys[#keys + 1] = other.key end
                            end
                            pick.stationWith = keys
                        end
                    end
                    found[#found + 1] = { picks = picks, rate = rate }
                    break
                end
                -- without the one that had too little time: the others may pay for it all the same
                if not late then break end
                members = Without(members, late)
            end
        end
        P.tried = tried
        return found
    end
    -- the best group of the last look that beats its best pick (Step takes it), and the groups of the first look (the
    -- picks out of scope)
    local group, firstGroups = nil, {}

    -- the items you hid (Hide plan from Picks, FRV-627): none of them until their time is over
    for i, c in ipairs(candidates) do
        local hidden = P.hidden[c.row.key]
        if hidden then
            taken[i] = true
            why[c.row.key] = "hidden from Picks by you until " .. Clock(hidden.till)
        end
    end
    -- your frozen picks (FRV-404, FM.FrozenPassPick): each as you froze it, in its place; their items are no choice of
    -- the plan's, and a number you set on one waits until you unfreeze it
    -- (a completed one, FRV-626: shown in its place, but it takes no gold and no place; one you hid waits)
    local frozenIn, frozenItem, frozenNext = {}, {}, 1
    for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
        local p = not frozenItem[e.key] and not P.hidden[e.key] and FM.FrozenPassPick(e, candidates)
        if p then
            frozenItem[p.key] = true
            local list = p.done and doneIn or frozenIn
            list[#list + 1] = p
        end
    end
    FM.FrozenNeeds(frozenIn)
    -- the set picks (FRV-188): candidates of their own, your number in P.want; their items are no choice of the plan
    -- (one pick per item), whatever the tab's filters say. One the numbers now have no row for ends here (shown nowhere,
    -- it could be neither emptied nor removed): the plan may pick the item by its own numbers
    local setIn, setOut, setItem = {}, {}, {}
    for _, e in ipairs(type(ctx.set) == "table" and ctx.set or EMPTY) do
        -- (a flip as of a new plan's start too, FRV-608: what it bought since comes off in ShowSet)
        local c, left, doneSince, unitsSince = FM.SetPickFor(out, e, P.asOf or (e.from == "flip" and P.now or nil))
        if left >= 1 and not setItem[e.key] and not P.removed[e.key] and not P.hidden[e.key] and not frozenItem[e.key] then
            if not c then out.pickSetDropped[e.key] = "the numbers now have no such pick of it" end
            if c then
                setItem[e.key] = true
                c.set, c.left = e, left
                if e.pin and e.was.soldBack then c.heldOnly, c.heldLook = true, "you hold none of its materials" end -- (FRV-782)
                P.want[e.key] = left
                -- a craft's crafts since you set it count toward your number (FRV-104's carry: listed with it); what it
                -- carried before is kept for the plan's own pick of it, should your number give none (a recipe to learn
                -- first the same, FRV-381)
                if e.from == "craft" or e.from == "learn" then
                    P.carry = P.carry or {}
                    c.carryWas = P.carry[e.key]
                    P.carry[e.key] = { target = e.n, since = e.since, held = e.held, done = doneSince, units = unitsSince, char = e.char }
                end
                local list = e.extra and setOut or setIn
                list[#list + 1] = c
            end
        end
    end
    -- the Stock picks of a plan that is held (FRV-768)
    local keptIn, keptNext, keptOf = light and light.stock or EMPTY, 1, {}
    for _, e in ipairs(keptIn) do keptOf[e.key] = false end
    for i, c in ipairs(candidates) do
        if setItem[c.row.key] or frozenItem[c.row.key] then taken[i] = true end
        if keptOf[c.row.key] ~= nil then taken[i], keptOf[c.row.key] = true, keptOf[c.row.key] or c end
    end
    -- the station each of your picks brings its character, and what it keeps out (FRV-952)
    FM.CampFix(frozenIn, setIn, ctx.campSkip)
    FM.CampMark(candidates)
    FM.CampMark(fresh)
    FM.CampWanted(candidates, taken)
    -- recipe cooldowns (FRV-520): your set picks in the plan and your frozen picks keep the casts of theirs, no pick of
    -- the plan's own casts them (two of yours in one cooldown: the first keeps it, the other's number ends)
    for _, c in ipairs(setIn) do
        local owner = (c.kind == "craft" or c.kind == "learn") and FM.CooldownOwner and FM.CooldownOwner(c.row.craft)
        if owner and not P.cooldownUsed[owner] then
            P.cooldownUsed[owner] = { key = c.row.key, recipe = c.row.craft.recipe, set = true }
        end
    end
    for _, p in ipairs(frozenIn) do
        local craft = (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and p.row and p.row.craft
        local owner = craft and FM.CooldownOwner and FM.CooldownOwner(craft)
        if owner and not P.cooldownUsed[owner] then P.cooldownUsed[owner] = { key = p.key, recipe = craft.recipe, set = true } end
    end
    -- Crafting diversity (FRV-364): your set picks in the plan that craft an item new keep their places first (your
    -- edit wins: they stay also beyond the limit, and then no other new craft item gets in)
    if P.diversity then
        for _, c in ipairs(setIn) do
            local key = c.row.key
            if ((c.kind == "craft" and not c.stockOnly) or c.kind == "learn") and not P.diversity.counted[key]
                and not P.diversity.set[key] then
                P.diversity.set[key] = true
                P.diversity.reserved = P.diversity.reserved + 1
            end
        end
        -- and your frozen picks (FRV-404) the same
        for _, p in ipairs(frozenIn) do
            if (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and not P.diversity.counted[p.key]
                and not P.diversity.set[p.key] then
                P.diversity.set[p.key] = true
                P.diversity.reserved = P.diversity.reserved + 1
            end
        end
    end

    -- One look at every candidate left, in the plan's state now; returns the index of the best. The first look takes
    -- the readings (each on its own: the picks "Also good, but out of scope", why one is none, the recipes to level for);
    -- a later one keeps the step a good candidate dropped out at (FRV-133). Asks: only the candidates it says so of (a
    -- light pass, FRV-768)
    local function Look(open, Asks)
        local reading = not judged
        if reading then P.readShare = P.perPick end -- the share the picks out of scope are judged with
        local best
        -- every candidate judged first: of the recipes that share a cooldown only the best stays (FRV-521,
        -- FM.PicksCooldownChoice); tried: what each one's materials would cost (P.tried, FRV-133)
        local picks, reasons, tried, keptOut = {}, {}, {}, {}
        for i, c in ipairs(candidates) do
            if not taken[i] and (not Asks or Asks(c)) then
                Break()
                -- (each on its own: a light pass asks for it again, FRV-770)
                local ok, pick, reason = true, nil, nil
                if reading or not c.campOut then ok, pick, reason = pcall(reading and FM.PicksJudge or Judged, c) end
                if not ok then
                    if geterrorhandler then geterrorhandler()(pick) end
                    pick, reason = nil, nil
                end
                -- Crafting diversity (FRV-364): a new craft item with no place free is no pick of the plan; judged on its
                -- own it is still good ("Also good, but out of scope", its note says why). FRV-453: one your materials
                -- cover is a pick still, crafting what they cover. Judged before the cooldown choice: a pick it keeps
                -- out leaves a shared cooldown to the others
                -- FRV-952: the same of one whose station its character cannot place now
                c.keptOut = c.kind ~= "level" and (KeptOut(pick) or not reading and c.campOut) or nil
                if c.keptOut then
                    local held = HeldCraft(c, pick)
                    if held then pick, c.keptOut = held, nil end
                end
                picks[i], reasons[i], tried[i], keptOut[i] = pick, reason, P.tried, c.keptOut and true or nil
            end
        end
        FM.PicksCooldownChoice(candidates, picks, reasons, keptOut)
        for i, c in ipairs(candidates) do
            if not taken[i] and (not Asks or Asks(c)) then
                local pick, reason = picks[i], reasons[i]
                P.tried = tried[i]
                if c.keptOut then
                    if reading then
                        pick.rate = Rate(pick) -- the order of the picks out of scope
                        first[i] = pick
                        c.valid = true
                    end
                    -- its note names the limit alone: the picks before it took no place it could have had otherwise
                    if c.valid then c.drop = { why = c.keptOut, after = 0, tried = P.tried, gold = false } end
                    pick, reason = nil, c.keptOut
                end
                cache[i] = pick
                if reading then
                    if not c.keptOut then
                        first[i] = pick -- judged on its own, with one pick's share of the plan's gold
                        if pick then c.valid = true elseif reason then why[c.row.key] = reason end
                        c.shareShort = not pick and ShareRefused(reason) or nil -- Finished: what really stops it
                    end
                elseif c.valid and c.kind ~= "level" then
                    -- a good candidate that is no pick after the plan's picks so far (FRV-133): the step it dropped
                    -- out at (the last time it did), why, and what it would buy then
                    if pick then
                        c.drop = nil
                    elseif not c.drop then
                        c.drop = { why = reason, after = #chosen, tried = P.tried, gold = IsGoldShort(reason) }
                    end
                end
                if pick then pick.rate = Rate(pick) end
                if pick and c.kind ~= "level" and (not best or pick.rate > cache[best].rate) then best = i end
            end
        end
        if reading then
            judged = true
            -- info only: recipes worth leveling for (not in the gold plan)
            for i, c in ipairs(candidates) do
                -- (a recipe whose station is not on the AH, FRV-407, is no recipe to level for)
                if c.kind == "level" and first[i] and not c.none then levels[#levels + 1] = first[i] end
            end
            table_sort(levels, function(a, b) return a.score > b.score end)
            for i = #levels, MAX_LEVEL + 1, -1 do levels[i] = nil end
            -- picks that share a crafting station (FRV-407), judged on their own as one group: out of scope together
            firstGroups = Groups(MAX_SHOWN, true)
        end
        -- the best group that fits the places still open and beats the best single pick (FRV-407)
        group = nil
        if light then return nil end -- (nothing is chosen)
        for _, g in ipairs(Groups(open)) do
            if (not best or g.rate > cache[best].rate) and (not group or g.rate > group.rate) then group = g end
        end
        return best
    end

    -- A set pick that gives no pick ends (out.pickSetDropped: trade/Calc.lua drops your number and says why): its
    -- number and carry undone, its item's candidates back for the plan
    local function SetFailed(c, reason)
        out.pickSetDropped[c.set.key] = reason or "it is no pick now"
        FreeSetPlace(c.set.key)
        -- the recipe cooldown it kept (FRV-520) is the plan's again
        for owner, used in pairs(P.cooldownUsed) do
            if used.set and used.key == c.set.key then P.cooldownUsed[owner] = nil end
        end
        P.want[c.set.key] = nil
        if c.set.from == "craft" or c.set.from == "learn" then P.carry[c.set.key] = c.carryWas end
        for i, d in ipairs(candidates) do
            if d.row.key == c.set.key and not P.removed[d.row.key] and not P.hidden[d.row.key] then taken[i] = nil end
        end
    end

    -- A set pick for your number: nil and why when it is none (or only lists what you hold: nothing to set)
    local function SetPick(c)
        Break()
        -- a pick of a plan that is held pays its share of a station it buys with others, as its plan had it (FRV-768)
        for _, s in ipairs(c.set.pin and c.row.craft and c.set.was.stations or EMPTY) do
            if s.shared and s.part then
                P.stationGroup = { name = s.name, price = s.price, n = s.shared, share = { [c.row.craft] = s.part } }
            end
        end
        local ok, pick, reason = pcall(Evaluate, c)
        P.stationGroup = nil
        if not ok then
            if geterrorhandler then geterrorhandler()(pick) end
            return nil, "an error stopped it"
        end
        if not pick then return nil, reason or "it is no pick for that amount" end
        if not pick.amountEdit then return nil, "nothing more of it can be made or bought now" end
        pick.rate = Rate(pick)
        return pick
    end

    -- your set picks: the readings first (each candidate on its own, before your numbers take anything), those out of
    -- scope judged on their own, and what each one in the plan needs after the picks so far (reserved: the gold the plan keeps
    -- for it until its place comes, so a number you raise takes budget from every other pick, one you lower gives it back)
    local setChosen, setExtra, reserved, setNext = {}, {}, {}, 1
    local reservedGold = {} -- the same with its listing's deposit: the gold the plan's own picks leave it (FRV-250)
    local setSecs = {} -- and its crafting at a camp station, as last judged (FRV-1004)
    -- The crafting of your set picks still to come, which the plan's own picks leave them their time for; frozen: of your
    -- frozen picks too, before they took theirs (Begin)
    local function SecsAhead(frozen)
        local ahead = {}
        local function Add(secs)
            for id, n in pairs(secs or EMPTY) do ahead[id] = (ahead[id] or 0) + n end
        end
        for i = setNext, #setIn do Add(setSecs[i]) end
        for _, p in ipairs(frozen and frozenIn or EMPTY) do Add(p.campSecs) end
        P.camp.ahead = ahead
    end
    -- What the set picks still to come need, with and without their deposits, by their places in setIn (FRV-889): each judged
    -- after the ones before it, and after the picks in before (some the plan would take now), then all undone. Judged on its own
    -- each counted the same cheap units of a material they share, and the plan needed more than its budget
    local function SetsNeed(before)
        local need, needGold = {}, {}
        local share, rateShare, ahead, tried, snap = P.perPick, P.rateShare, P.goldAhead, P.tried, Snap()
        for _, pick in ipairs(before or EMPTY) do Commit(pick, #chosen + 1) end
        Shares(0, 0)
        P.goldAhead = 0 -- your number is not held to the gold (GoldFree)
        for i = setNext, #setIn do
            local pick = SetPick(setIn[i])
            need[i] = pick and math_max(0, pick.invest or 0) or 0
            needGold[i] = pick and math_max(0, (pick.invest or 0) + (pick.deposit or 0)) or 0
            setSecs[i] = pick and pick.campSecs or nil
            if pick then Commit(pick, #chosen + 1) end
        end
        Back(snap)
        P.perPick, P.rateShare, P.goldAhead, P.tried = share, rateShare, ahead, tried
        return need, needGold
    end
    local function Reserve()
        if not (setIn[1] or setOut[1] or light) then return end
        Shares(0, 0)
        if light then P.perPick = light.share or P.perPick end
        Look()
        for _, c in ipairs(setOut) do
            local pick, reason = SetPick(c)
            if pick then
                setExtra[#setExtra + 1] = pick
            else
                SetFailed(c, reason)
            end
        end
        if not light then reserved, reservedGold = SetsNeed() end
        for i, c in ipairs(light and setIn or EMPTY) do -- (of a plan that is held: as it was shown)
            local was = c.set.was or EMPTY
            reserved[i] = math_max(0, was.invest or 0)
            reservedGold[i] = math_max(0, (was.invest or 0) + (was.deposit or 0))
            setSecs[i] = FM.CampCrafts(was.kind) and FM.CampShown(was) or nil
        end
    end

    -- FRV-952: the station each character places when its candidates need different ones (FM.CampContest): the one whose
    -- picks together bring the most, never the one with the single best pick. Every candidate is judged on its own with the
    -- gold your own picks leave (own; the caller's state), one that needs a station as if it was there. Then for each
    -- station the plan is read as the count reads it (FM.PicksCount, COUNT.Simulate) from its candidates and those that
    -- need none: what its picks bring there, less what one station costs, decides; on a tie what all its picks would. A
    -- candidate that needs one for a material only (FRV-1003) brings what crafting it earns more than buying it, and the
    -- picks of a station count as far as their crafts fit into its time (FRV-1004).
    -- fixed: the places of your own picks; free: Crafting diversity's
    local function ChooseStations(own, fixed, free)
        local contest = FM.CampContest(candidates, taken, ctx.campTried)
        if not contest[1] then return end
        local camp, stationOf, matsOf = P.camp, {}, {}
        for _, w in ipairs(contest) do
            for _, name in ipairs(w.names) do
                for _, i in ipairs(w.of[name]) do stationOf[i] = { who = w.who, name = name } end
                for _, i in ipairs(w.mats[name]) do
                    matsOf[i] = matsOf[i] or { who = w.who, names = {} }
                    table.insert(matsOf[i].names, name)
                end
            end
        end
        local tried, picks, readings, with = P.tried, {}, {}, {}
        -- A candidate on its own, with a station there (name); its pick and reading, nil for none
        local function Read(c, name)
            Break()
            local was = name and P.toolsBought[name]
            if name then P.toolsBought[name] = true end
            local ok, pick = pcall(Evaluate, c)
            if name then P.toolsBought[name] = was end
            if not ok and geterrorhandler then geterrorhandler()(pick) end
            local place = ok and pick and NewCraft(pick)
            if not (ok and pick) or place and free <= 0 and not pick.fromHeld then return nil end
            local r = COUNT.Reading(c, pick)
            r.place, r.held = place or nil, place and pick.fromHeld and true or nil
            return pick, r
        end
        for i, c in ipairs(candidates) do
            local s, m = stationOf[i], matsOf[i]
            if not taken[i] and c.kind ~= "level" and not c.campOut then
                if m then
                    P.campNo = {} -- without any of them: the material bought
                    for _, name in ipairs(m.names) do P.campNo[name] = "" end
                    picks[i], readings[i] = Read(c)
                    P.campNo = nil
                    for _, name in ipairs(m.names) do
                        camp.at[m.who] = name
                        local pick, r = Read(c, name)
                        camp.at[m.who] = nil
                        local gain = r and pick.campSecs and pick.campSecs[m.who .. "@" .. name]
                            and r.score - (readings[i] and readings[i].score or 0) or 0
                        if gain > 0.5 then
                            r.gain, with[name] = gain, with[name] or {}
                            with[name][i] = { pick = pick, r = r }
                        end
                    end
                else
                    picks[i], readings[i] = Read(c, s and s.name)
                    if readings[i] then readings[i].station = s and FM.CampCrafts(picks[i].kind) or nil end
                end
            end
        end
        P.tried = tried
        for _, w in ipairs(contest) do
            local best
            local options = {}
            for _, name in ipairs(w.names) do
                Break()
                -- this station's candidates, those of the stations chosen so far and those that need none: one of an item
                local live, list, at, sum, read = {}, {}, {}, 0, {}
                for i in ipairs(candidates) do
                    local s, m = stationOf[i], matsOf[i]
                    if not s or s.who == w.who and s.name == name or camp.at[s.who] == s.name then
                        live[i], read[i] = picks[i], readings[i]
                    end
                    local e = m and with[m.who == w.who and name or camp.at[m.who]]
                    if e and e[i] then live[i], read[i] = e[i].pick, e[i].r end
                end
                FM.PicksCooldownChoice(candidates, live, {})
                local mine = {}
                for i, c in ipairs(candidates) do
                    local r = live[i] and read[i]
                    if r then
                        local n = at[c.row.key]
                        if not n then
                            n = #list + 1
                            at[c.row.key] = n
                        end
                        if not list[n] or r.score > list[n].score then list[n] = r end
                    end
                    if r and (r.station and stationOf[i].who == w.who or r.gain and matsOf[i].who == w.who) then
                        mine[r] = live[i].campSecs and live[i].campSecs[w.who .. "@" .. name] or 0
                    end
                end
                if next(mine) then
                    options[#options + 1] = name
                    local craft, id = w.craft[name], w.who .. "@" .. name
                    local price = FM.CampCharge(craft, name)
                    local room = (FM.StationSeconds and FM.StationSeconds(FM.CampStationOf(craft, name), craft.other) or math.huge)
                        - (camp.ahead[id] or 0)
                    local budget = math_max(0, own - price)
                    local n = math_max(1, P.slots - fixed)
                    if P.dynamic and not ctx.slots then n = FM.PicksCount(budget, list, MAX_PICKS - fixed, P.theta, free) end
                    local brings, plan = 0, {}
                    COUNT.Simulate(budget, list, n, P.theta, free, plan)
                    for _, p in ipairs(plan) do
                        if mine[p.r] then
                            local part = p.r.gold > 0 and p.take / p.r.gold or 1
                            local secs = mine[p.r] * part
                            if secs > room then part = part * math_max(0, room) / secs end
                            room = room - secs
                            brings = brings + (p.r.gain or p.r.score) * part
                        end
                    end
                    for _, r in ipairs(list) do sum = sum + (mine[r] and (r.gain or r.score) or 0) end
                    local value = brings - price
                    if not best or value > best.value + 0.5 or value > best.value - 0.5 and sum - price > best.sum then
                        best = { name = name, value = value, sum = sum - price }
                    end
                end
            end
            if best then camp.at[w.who], camp.chosen[w.who], camp.options[w.who] = best.name, best.name, options end
        end
        FM.CampMark(candidates)
    end
    -- The picks that have taken what they need so far: the completed and frozen ones, which do at the start, and those chosen
    local function Taking()
        local list = {}
        for _, p in ipairs(doneIn) do list[#list + 1] = p end
        for _, p in ipairs(frozenIn) do list[#list + 1] = p end
        for _, p in ipairs(chosen) do
            if not p.frozen then list[#list + 1] = p end
        end
        return list
    end
    -- What your set and frozen picks need of the budget, and the same with their deposits
    local function OwnGold()
        local kept, keptGold = 0, 0
        P.perPick = P.budget
        local taking = Taking()
        local links = FM.PickLinks(taking, P.noStock, P.ownStock ~= true)
        -- the set picks as Reserve will read them (FRV-889): after your frozen picks took what they still need, with the
        -- listings they buy again and the units other picks give them (FRV-1019), as Begin takes them
        if setIn[1] then
            local snap = Snap()
            for _, p in ipairs(frozenIn) do FM.FrozenTake(setmetatable({}, { __index = p })) end
            FM.ReserveLinks(links, frozenIn)
            local need, needGold = SetsNeed()
            Back(snap)
            for i = 1, #setIn do kept, keptGold = kept + need[i], keptGold + needGold[i] end
        end
        -- your frozen picks (FRV-404): the gold they still need
        for _, p in ipairs(frozenIn) do
            kept = kept + (p.frozenNeed or 0)
            keptGold = keptGold + (p.frozenNeed or 0) + math_max(0, p.deposit or 0)
        end
        -- with what the links save them and what they buy again (FRV-958), as Settle counts it once they took theirs
        local gold, deposits = FM.LinkSaved(links, taking)
        SecsAhead(true)
        return kept - gold, keptGold - gold - deposits
    end
    -- The stations of a plan whose number of picks is given (FRV-952; ChooseCount chooses them with a dynamic one). A later
    -- pass keeps them, and a plan that is held has its picks' own. Returns whether it read
    local function StationsAlone()
        if light or ctx.again or P.dynamic and not ctx.slots then return false end
        if not FM.CampContest(candidates, taken, ctx.campTried)[1] then return false end
        local perPick = P.perPick
        local kept, keptGold = OwnGold()
        local own = math_max(0, P.budget - kept)
        P.perPick, P.budgetLeft, P.goldAhead = own, own, keptGold
        ChooseStations(own, #setIn + #frozenIn, P.diversity and FreePlaces() or nil)
        P.perPick, P.budgetLeft, P.goldAhead, P.tried, P.camp.ahead = perPick, P.budget, 0, nil, {}
        return true
    end
    -- "Let the plan choose the number of picks" (FRV-268), the first pass of a new plan only: every candidate of the plan's own judged once
    -- on its own with the whole budget your set picks leave (nothing committed), then FM.PicksCount chooses the count of
    -- the plan's own picks for it; each set pick in the plan is one place more. A later pass and a plan made again after
    -- an edit keep the count (ctx.slots). Returns whether it read (the first look then waits a frame)
    local function ChooseCount()
        if not P.dynamic or ctx.slots then return false end
        local kept, keptGold = OwnGold()
        local own = math_max(0, P.budget - kept)
        P.perPick, P.budgetLeft, P.goldAhead = own, own, keptGold
        P.minScore = math_max(MIN_SCORE, 0.01 * own / MAX_PICKS) -- the lowest any count gives
        -- one reading per item (the plan has one pick per item): its candidate with the best score. Crafting diversity
        -- (FRV-364): a new craft item takes a place (r.place); with none free it gives no reading, so the count follows
        -- the limit (FM.PicksCount fills at most `free` places with them)
        local free = P.diversity and FreePlaces() or nil
        ChooseStations(own, #setIn + #frozenIn, free)
        local limited, stationless = false, false
        local readings, byKey = {}, {}
        -- judged first: of the recipes that share a cooldown only the best is a pick (FRV-521), of those the limit
        -- leaves in
        local picks, places, helds = {}, {}, {}
        for i, c in ipairs(candidates) do
            if not taken[i] and c.kind ~= "level" then
                Break()
                local ok, pick = pcall(Evaluate, c)
                if not ok and geterrorhandler then geterrorhandler()(pick) end
                pick = ok and pick or nil
                if c.campOut and pick and FM.CampCrafts(pick.kind) then -- (FRV-952)
                    pick, stationless = HeldCraft(c, pick), true
                end
                local place = NewCraft(pick)
                -- FRV-453: a craft of what you hold is no pick the limit keeps out (r.held: Simulate lets it take a place
                -- past the free ones)
                local held = place and pick.fromHeld
                if place and free <= 0 and not held then
                    held = HeldCraft(c, pick)
                    pick = held
                    if not held then limited = true end
                end
                picks[i], places[i], helds[i] = pick, place, held
            end
        end
        FM.PicksCooldownChoice(candidates, picks, {})
        for i, c in ipairs(candidates) do
            if not taken[i] and c.kind ~= "level" then
                local pick, place, held = picks[i], places[i], helds[i]
                if pick then
                    local r = COUNT.Reading(c, pick)
                    r.place = place or nil
                    r.held = held and true or nil
                    local at = byKey[c.row.key]
                    if not at then
                        readings[#readings + 1] = r
                        byKey[c.row.key] = #readings
                    elseif r.score > readings[at].score then
                        readings[at] = r
                    end
                end
            end
        end
        -- picks that share a crafting station they buy (FRV-407): each with its share of the station's price
        for _, g in ipairs(Groups(MAX_PICKS - #setIn - #frozenIn)) do
            for _, pick in ipairs(g.picks) do
                local place = NewCraft(pick)
                if place and free <= 0 then
                    limited = true
                else
                    local r = COUNT.Reading(pick.cand, pick)
                    r.place = place or nil
                    local at = byKey[pick.key]
                    if not at then
                        readings[#readings + 1] = r
                        byKey[pick.key] = #readings
                    elseif r.score > readings[at].score then
                        readings[at] = r
                    end
                end
            end
        end
        P.tried, P.budgetLeft, P.goldAhead, P.camp.ahead = nil, P.budget, 0, {}
        if free and free > 0 then
            local places = 0
            for _, r in ipairs(readings) do
                if r.place then places = places + 1 end
            end
            limited = limited or places > free
        end
        local fixed = #setIn + #frozenIn -- your set and frozen picks: one place each
        local n, why, floorN = FM.PicksCount(own, readings, MAX_PICKS - fixed, P.theta, free)
        -- every candidate it could take is in (or none is left), but the limit kept some out: the summary names the limit
        if limited and (why == "all" or why == "empty") then why = "diversity" end
        if stationless and (why == "all" or why == "empty") then why = "station" end -- (FRV-952)
        P.slots = math_max(1, math_min(MAX_PICKS, fixed + n))
        P.places = P.slots
        P.perPick = P.budget / P.places
        P.rateShare = P.budget / P.slots
        -- the minimum score over the places the count was judged with (FRV-282: more than its picks when none filled
        -- every place), kept by the plan's later passes and edits
        P.minSlots = math_max(P.slots, math_min(MAX_PICKS, fixed + (floorN or n)))
        P.minScore = math_max(MIN_SCORE, 0.01 * P.budget / P.minSlots)
        P.countWhy = why
        return true
    end
    -- the gold your set picks still to come keep, and how many they are with your frozen picks still to come (FRV-404:
    -- their gold is taken already, FM.FrozenTake)
    local function Ahead()
        local gold = 0
        for i = setNext, #setIn do gold = gold + reserved[i] end
        return gold, #setIn - setNext + 1 + #frozenIn - frozenNext + 1 + #keptIn - keptNext + 1
    end
    -- the gold they need with their deposits, which the plan's own picks before them leave (FRV-250)
    local function AheadGold()
        local gold = 0
        for i = setNext, #setIn do gold = gold + (reservedGold[i] or 0) end
        return gold
    end
    -- Whether the set picks still to come keep their gold when these picks of the plan's own take theirs first (FRV-889): they
    -- buy from the same listings and use the same units of yours, so your numbers can cost more after them. Returns it, what
    -- they need then (SetsNeed) and its two sums
    local function LeavesSets(picks)
        local need, needGold = SetsNeed(picks)
        local gold, all, invest, deposit = 0, 0, 0, 0
        for i = setNext, #setIn do gold, all = gold + need[i], all + needGold[i] end
        for _, pick in ipairs(picks) do invest, deposit = invest + (pick.invest or 0), deposit + (pick.deposit or 0) end
        -- (as much as before: the share the picks got left it already)
        return (gold <= Ahead() + 0.5 or invest + gold <= P.budgetLeft + 0.5)
            and (all <= AheadGold() + 0.5 or invest + deposit + all <= P.goldLeft + 0.5), need, needGold, gold, all
    end
    -- The best pick of a look that leaves your set picks still to come their gold (FRV-889): one that does not is judged again
    -- with the gold they leave it, and stays the best only if it still is; one that is none then waits until they have
    -- their places. What they need after it is reserved. Returns its index, nil for none
    local function BestBeside(best)
        local need, needGold, tries = {}, {}, {}
        while best and not need[best] do
            local c, pick = candidates[best], cache[best]
            local fits, after, afterGold, gold, all = LeavesSets({ pick })
            if fits or GoldFree(c, pick) then
                need[best], needGold[best] = after, afterGold
            else
                local again
                tries[best] = (tries[best] or 0) + 1
                if (pick.invest or 0) > 0 and tries[best] <= 3 then
                    Break()
                    local share, ahead, ok = P.perPick, P.goldAhead, nil
                    P.perPick, P.goldAhead = math_max(0, math_min(pick.invest - 1, P.budgetLeft - gold)), all
                    ok, again = pcall(Evaluate, c)
                    P.perPick, P.goldAhead = share, ahead
                    if not ok and geterrorhandler then geterrorhandler()(again) end
                    again = ok and again and not KeptOut(again) and again or nil
                    if again then again.rate, again.wideShare = Rate(again), pick.wideShare end
                end
                cache[best] = again
            end
            best = nil
            for i, c in ipairs(candidates) do
                if cache[i] and not taken[i] and c.kind ~= "level" and (not best or cache[i].rate > cache[best].rate) then best = i end
            end
        end
        if best then reserved, reservedGold = need[best], needGold[best] end
        return best
    end
    -- the next set pick in its place, after the picks before it: they keep the materials they take in the plan (FRV-154's
    -- rule; one may have crafted with them since), your number takes what is left of them
    local function PlaceSet()
        local c = setIn[setNext]
        setNext = setNext + 1
        -- a pick of the plan's own that needs another station than yours, or one while the cooldown runs, stands no more
        -- (FRV-952): the plan that is held ends in a new one
        local gone = c.set.pin and FM.CampOut(c)
        if gone then return SetFailed(c, gone) end
        Shares(0, 0)
        P.goldAhead = 0 -- your number is not held to the gold (GoldFree)
        local pick, reason = SetPick(c)
        local lost = pick and c.set.pin and FM.CampLost(pick, c.set.was)
        if lost then pick, reason = nil, lost end
        if pick then
            -- over what is left of the budget in its place (FRV-381): its Amount is red
            if (pick.invest or 0) > P.budgetLeft + 0.5 then pick.overBudget = true end
            Commit(pick, ShownRank(#chosen + 1))
            -- its kept place (FRV-364): taken when it crafts the item new, given back when it does not
            if NewCraft(pick) then TakePlace(pick) else FreeSetPlace(pick.key) end
            Joined(pick) -- (the station of a material it crafts, FRV-1003)
            chosen[#chosen + 1] = pick
            chosenKey[pick.key] = true
            setChosen[#setChosen + 1] = pick
        else
            -- your number gives no pick: the plan may pick the item by its own numbers
            SetFailed(c, reason)
        end
    end
    -- the next frozen pick in its place (FRV-404): as you froze it; what it needs it took first (Begin), what it took
    -- of your units is named with this place. It counts with your set picks (setChosen: not the plan's own)
    local function PlaceFrozen()
        local p = frozenIn[frozenNext]
        frozenNext = frozenNext + 1
        local rank = #chosen + 1
        for _, t in ipairs(p.frozenTaken or EMPTY) do t.rank = ShownRank(rank) end
        p.frozenTaken = nil
        TakePlace(p)
        chosen[rank] = p
        chosenKey[p.key] = true
        setChosen[#setChosen + 1] = p
    end
    -- the plan picks no more: the next of your set and frozen picks by their places (a frozen one first at one place)
    local function PlaceNext()
        local c, f = setIn[setNext], frozenIn[frozenNext]
        if f and (not c or f.frozenPos <= c.set.pos) then PlaceFrozen() else PlaceSet() end
    end
    -- the next Stock pick of a plan that is held (FRV-768): judged again while that gives its number, else as it was
    local function PlaceKept()
        local e = keptIn[keptNext]
        local c, rank = keptOf[e.key], ShownRank(#chosen + 1)
        keptNext = keptNext + 1
        Break()
        local ok, pick = true, nil
        if c then
            c.hours = e.was.listHours -- (its listing's length stays, FRV-830)
            if c.orStock then c.orStock.hours = c.hours end -- (also of units whose recipe is still to learn, EvaluateKind)
            ok, pick = pcall(Evaluate, c.campOut and FM.CampStock(c) or c)
        end
        if not ok and geterrorhandler then geterrorhandler()(pick) end
        if ok and pick and pick.kind == "stock" and pick.listUnits == e.was.listUnits and (pick.wait ~= nil) == (e.was.wait ~= nil) then
            pick.rate, pick.listPos = Rate(pick), e.was.listPos
            Commit(pick, rank)
        else
            pick = FM.PinStock(e.was, rank)
        end
        if not pick then
            out.pickSetDropped[e.key] = "you hold fewer units of it than it lists"
            return
        end
        chosen[#chosen + 1] = pick
        chosenKey[pick.key] = true
    end

    -- FRV-243: no candidate is a pick with one share while places are empty and gold is left. A candidate refused for its
    -- share (one craft, or a flip that must buy whole price levels, costs more) is judged again with the gold of all the
    -- empty places; the best score per gold takes the next place as before, but only over the plan's own picks that
    -- could still use that gold (FRV-240 plans again to give it to them when they earn more per gold). pickWide: what got
    -- its place this way, and what is no pick even with that gold (the summary says so). gold: the most gold the empty
    -- places had, look: the largest share a place was looked for with (FRV-786), an earlier pass's too (FRV-747, Finished)
    local before = ctx.again and ctx.again.wide
    -- refused, share: the candidates the first pass refused for its share, and that share (FRV-751, MorePicks)
    local wide = { got = {}, no = {}, gold = before and before.gold or 0, look = before and before.look or 0,
        refused = before and before.refused, share = before and before.share }
    local function WideLook(gold)
        local share = P.perPick
        local all = math_max(0, P.budgetLeft - gold)
        wide.gold = math_max(wide.gold, all)
        if all <= share + 0.5 then return nil end -- one place left: no larger share
        -- which were refused for their share, read with the share they were refused with (NoGold names it)
        local again, refused = {}, {}
        for i, c in ipairs(candidates) do
            local reason = why[c.row.key] or (c.drop and c.drop.why)
            -- one Crafting diversity keeps out (FRV-364) gets no place with more gold either
            if not taken[i] and c.kind ~= "level" and not cache[i] and not c.keptOut and not c.campOut then
                refused[i] = ShareRefused(reason)
                if c.valid or refused[i] then again[#again + 1] = i end
            end
        end
        -- the best score per gold of the plan's own picks that could use more (P.limited: those that could not)
        local isSet, bar = {}, 0
        for _, p in ipairs(setChosen) do isSet[p] = true end
        for _, p in ipairs(chosen) do
            if not isSet[p] and P.limited[p.key] == nil and (p.rate or 0) > bar then bar = p.rate end
        end
        P.perPick = all
        local best
        -- judged first: of the recipes that share a cooldown only the best stays (FRV-521)
        local picks, oks, tried, keptOut = {}, {}, {}, {}
        for _, i in ipairs(again) do
            local c = candidates[i]
            Break()
            local ok, pick = pcall(Evaluate, c)
            if not ok and geterrorhandler then geterrorhandler()(pick) end
            pick = ok and pick or nil
            -- with more gold it may craft an item new (FRV-364): no place free, it is no candidate here (FRV-453: unless
            -- your materials cover it, crafting what they cover); judged before the cooldown choice
            local kept = pick and KeptOut(pick)
            if kept then
                local held = HeldCraft(c, pick)
                if held then pick, kept = held, nil end
            end
            oks[i], picks[i], tried[i], keptOut[i] = ok, pick, P.tried, kept or nil
        end
        local lost = {}
        FM.PicksCooldownChoice(candidates, picks, lost, keptOut)
        for _, i in ipairs(again) do
            local c = candidates[i]
            local ok, pick, kept = oks[i], picks[i], keptOut[i]
            P.tried = tried[i]
            if kept then
                c.keptOut = kept
                if c.valid then c.drop = { why = kept, after = 0, tried = P.tried, gold = false } end
            elseif ok and pick then
                pick.rate = Rate(pick)
                if pick.rate > bar then
                    pick.wideShare = share
                    cache[i] = pick
                    if not best or pick.rate > cache[best].rate then best = i end
                end
            elseif refused[i] and not lost[i] and not wide.no[c.row.key] then
                wide.no[c.row.key] = all
            end
        end
        P.perPick = share
        return best
    end

    -- what the links of the picks so far save goes back to the gold left (FRV-722), what they buy again comes off it
    local function Settle() return FM.SettleLinks(Taking()) end

    -- A candidate in every pass of the plan (each pass makes its own list)
    local function CandId(c)
        return c.kind .. ":" .. c.row.key .. ":" .. tostring(c.row.craft and c.row.craft.recipe)
    end

    -- FRV-751: whether a candidate was refused for its share: in the first look of this pass (c.shareShort) or at a later
    -- step of it, or by the first pass (RefusedFirst)
    local function Refused(c)
        return c.shareShort or ShareRefused(c.drop and c.drop.why)
            or wide.refused ~= nil and wide.refused[CandId(c)] == true
    end

    -- What one piece of a candidate costs whatever the gold (FRV-751): its craft with its pattern and the station it
    -- needs, or one unit of it, judged as a pick of your number 1; nil when it is none
    local function PieceCost(c)
        if c.stockOnly then return nil end
        Break()
        local key, perPick, left, goldLeft, tried = c.row.key, P.perPick, P.budgetLeft, P.goldLeft, P.tried
        local want = P.want[key]
        P.want[key], P.perPick, P.budgetLeft, P.goldLeft = 1, math.huge, math.huge, math.huge
        local ok, pick = pcall(Evaluate, c)
        P.want[key], P.perPick, P.budgetLeft, P.goldLeft, P.tried = want, perPick, left, goldLeft, tried
        if not ok and geterrorhandler then geterrorhandler()(pick) end
        return ok and pick and pick.invest or nil
    end

    -- The first pass, before the plan is planned again: the candidates whose single piece is dearer than its share. The
    -- next pass gives all the gold its held picks leave to one place, so its first look may well pay for one of them,
    -- which then ranks behind the count's picks and would be forgotten. One the share only bought too few of had its say
    local function RefusedFirst()
        if wide.refused then return end
        wide.refused, wide.share = {}, P.readShare or P.perPick
        for _, c in ipairs(P.dynamic and candidates or EMPTY) do
            if c.kind ~= "level" and Refused(c) and (PieceCost(c) or 0) > wide.share then wide.refused[CandId(c)] = true end
        end
    end

    -- FRV-751: the plan has the picks its dynamic count chose and gold is left. A candidate refused for its share (Refused)
    -- is judged with that gold, at most COUNT.MORE_SHARE of the budget, by every rule a pick has; the best by the Picks
    -- formula (Rate, its floor one share of the count's places) takes one more place after the others, again while one
    -- passes, up to MAX_PICKS in all. It runs after the plan's last pass (FRV-240), so the picks before it keep their
    -- places and their gold. A count set by hand stays your number.
    -- Returns how many places it added, and whether it judged any candidate with that gold
    local function MorePicks()
        if not P.dynamic or #chosen < P.places then return 0, false end
        local share, rateShare, added, looked = P.perPick, P.rateShare, 0, false
        local first = wide.share or P.readShare or share -- the share they were refused for
        wide.gold = math_max(wide.gold, P.budgetLeft) -- why one is none is judged with the gold before these picks (FRV-747)
        local again = {}
        for i, c in ipairs(candidates) do
            if not taken[i] and c.kind ~= "level" and not c.campOut and Refused(c) then again[#again + 1] = i end
        end
        P.goldAhead, P.rateShare = 0, P.budget / P.slots
        while again[1] and #chosen < MAX_PICKS do
            P.perPick = math_min(P.budgetLeft, COUNT.MORE_SHARE * P.budget)
            if P.perPick <= first + 0.5 then break end -- no more than the share that did not pay for it
            looked = true
            local picks, lost, left, best = {}, {}, {}, nil
            for _, i in ipairs(again) do
                if not taken[i] then
                    Break()
                    local ok, pick = pcall(Evaluate, candidates[i])
                    if not ok and geterrorhandler then geterrorhandler()(pick) end
                    -- no pick with this gold is none with less, and Crafting diversity once full stays full (FRV-364)
                    if ok and pick and not KeptOut(pick) then
                        picks[i] = pick
                        left[#left + 1] = i
                    end
                end
            end
            FM.PicksCooldownChoice(candidates, picks, lost) -- of the recipes that share a cooldown only the best (FRV-521)
            for _, i in ipairs(left) do
                local pick = picks[i]
                if pick then
                    pick.rate = Rate(pick)
                    if pick.rate > 0 and (not best or pick.rate > picks[best].rate) then best = i end
                end
            end
            if not best then break end
            local pick = picks[best]
            for i, d in ipairs(candidates) do
                if d.row.key == pick.key then taken[i] = true end -- one pick per item
            end
            why[pick.key] = nil
            pick.wideShare, pick.moreGold = first, true -- the summary names it and the gold it got
            Commit(pick, ShownRank(#chosen + 1))
            TakePlace(pick)
            Joined(pick)
            chosen[#chosen + 1] = pick
            chosenKey[pick.key] = true
            added = added + 1
            Settle()
            again = left
        end
        P.perPick, P.rateShare = share, rateShare
        return added, looked
    end

    local Finished
    local function Step()
        -- how far the plan is, its places filled, for the loader over the tables (FRV-406, trade/Calc.lua): each planning
        -- pass in its own slice of the plan step, so the plan planned again (FRV-240) does not move the bar back (FRV-479)
        if ctx.onStep then ctx.onStep(FM.PlanPassShare((ctx.passes or 0) + P.pass, #chosen / math_max(1, tonumber(P.places) or 1))) end
        -- a frozen pick whose place it is takes it (FRV-404), then a set pick whose place it is
        while frozenIn[frozenNext] and frozenIn[frozenNext].frozenPos <= #chosen + 1 do PlaceFrozen() end
        local c = setIn[setNext]
        if c and c.set.pos <= #chosen + 1 then
            PlaceSet()
            Settle()
            return NextStep(Step)
        end
        -- the next pick's share: the gold left, less what your set picks to come keep, over the places still open for
        -- the plan's own picks (the first pass: one pick's share of all)
        local gold, ahead = Ahead()
        Shares(gold, ahead)
        P.goldAhead = AheadGold()
        SecsAhead()
        -- a later place's share can be larger than the first look's: gold the plan had for one pick (FRV-786, Finished)
        if #chosen + ahead < P.places then wide.look = math_max(wide.look, P.perPick) end
        local best = Look(P.places - #chosen - ahead)
        -- picks that share a crafting station take their places together (FRV-407)
        local g = group
        if g and setIn[setNext] and #chosen + ahead + #g.picks <= P.places and P.budgetLeft - gold > 0 then
            local fits, need, needGold = LeavesSets(g.picks)
            if fits then reserved, reservedGold = need, needGold else g = nil end -- (FRV-889)
        end
        if g and #chosen + ahead + #g.picks <= P.places and P.budgetLeft - gold > 0 then
            for _, pick in ipairs(g.picks) do
                for i, d in ipairs(candidates) do
                    if d.row.key == pick.key then taken[i] = true end
                end
                why[pick.key] = nil
                -- its size is the group's: it keeps it if the plan is planned again (FRV-240)
                P.limited[pick.key] = pick.invest or 0
                Commit(pick, ShownRank(#chosen + 1))
                TakePlace(pick)
                Joined(pick)
                chosen[#chosen + 1] = pick
                chosenKey[pick.key] = true
            end
            Settle()
            if #chosen < P.places and P.budgetLeft > 0 or setIn[setNext] or frozenIn[frozenNext] then
                return NextStep(Step)
            end
            Finished()
            return
        end
        if not best and #chosen + ahead < P.places and P.budgetLeft - gold > 0 then best = WideLook(gold) end
        if best and setIn[setNext] and #chosen + ahead < P.places and P.budgetLeft - gold > 0 then best = BestBeside(best) end
        if best and #chosen + ahead < P.places and P.budgetLeft - gold > 0 then
            -- one pick per item
            for i, d in ipairs(candidates) do
                if d.row.key == candidates[best].row.key then taken[i] = true end
            end
            local pick = cache[best]
            -- one that got the empty places' gold (FRV-243): the summary names it (its tooltip's note went with FRV-547)
            if pick.wideShare then
                wide.got[pick.key], wide.no[pick.key] = pick.wideShare, nil
                why[pick.key] = nil
            end
            -- one that could not use more keeps its size if the plan is planned again (FRV-240)
            if not CanUseMore(candidates[best], pick) then P.limited[pick.key] = pick.invest or 0 end
            Commit(pick, ShownRank(#chosen + 1))
            TakePlace(pick) -- a new craft item takes a place of Crafting diversity (FRV-364)
            Joined(pick)
            chosen[#chosen + 1] = pick
            chosenKey[pick.key] = true
            Settle()
            if #chosen < P.places and P.budgetLeft > 0 or setIn[setNext] or frozenIn[frozenNext] then
                return NextStep(Step)
            end
        elseif setIn[setNext] or frozenIn[frozenNext] then
            -- the plan picks no more here: your next set or frozen pick takes the next place
            PlaceNext()
            Settle()
            return NextStep(Step)
        end
        Finished()
    end

    -- The last look of a light pass (FRV-769): the rows outside the plan with units that came or left since the last pass, those
    -- shown out of scope too, each judged on its own after the plan's picks took theirs, with the gold they leave. One that
    -- is a pick goes into light.new when a place is free, or when it beats (by light.beats) the weakest pick of the plan's own
    -- choice: accepted and frozen picks and the numbers you set stay in every plan. Then a new plan is made
    local function SomethingNew()
        for i, c in ipairs(candidates) do
            if light.changed[c.row.key] and not taken[i] then fresh[#fresh + 1] = c end
        end
        if not fresh[1] then return end
        local share, rateShare, goldAhead, tried = P.perPick, P.rateShare, P.goldAhead, P.tried
        Shares(0, 0)
        P.goldAhead = 0
        P.rateShare = P.budget / P.slots -- (the order's floor of the first pick: the same for all of them)
        local weakest
        for _, p in ipairs(chosen) do
            local set = p.cand and p.cand.set
            if not p.frozen and (not set or set.pin) then weakest = math_min(weakest or math.huge, Rate(p)) end
        end
        local free = #chosen < P.slots
        for _, c in ipairs(fresh) do
            local key = c.row.key
            if c.kind ~= "level" and not (P.hidden[key] or P.removed[key] or P.want[key]) and (free or weakest) then
                Break()
                local ok, pick = pcall(Judged, c)
                if not ok then
                    if geterrorhandler then geterrorhandler()(pick) end
                    pick = nil
                end
                if KeptOut(pick) then pick = HeldCraft(c, pick) end
                if pick and (free or Rate(pick) > light.beats * weakest) then
                    light.new = key
                    break
                end
            end
        end
        P.perPick, P.rateShare, P.goldAhead, P.tried = share, rateShare, goldAhead, tried
    end

    -- The steps of a light pass (FRV-768): the picks of the plan in their order, and nothing is chosen. A pick out of scope is
    -- judged again after the pick its plan dropped it at, those that drop there no more after the last one (with a place and
    -- gold left; a full plan ends before it looks)
    local function LightStep()
        local c, f, k = setIn[setNext], frozenIn[frozenNext], keptIn[keptNext]
        if c or f or k then
            if k and not (c and c.set.pos < k.pos) and not (f and f.frozenPos < k.pos) then PlaceKept() else PlaceNext() end
            Settle()
            local gold, ahead = Ahead()
            Shares(gold, ahead)
            P.goldAhead = AheadGold()
            SecsAhead()
            Look(0, function(d) return d.valid and not d.drop and light.after[d.row.key] == #chosen end)
            return NextStep(LightStep)
        end
        if #chosen < P.places and P.budgetLeft > 0 then
            Shares(0, 0)
            P.goldAhead = 0
            Look(0, function(d) return d.valid and not d.drop end)
        end
        if not next(out.pickSetDropped) then SomethingNew() end
        Finished()
    end

    -- picks a and b merged: b's picks (your set picks out of scope, in their order) in their places pos, a's in the
    -- places between
    local function Placed(a, b)
        local list, ai, bi = {}, 1, 1
        while a[ai] or b[bi] do
            local s = b[bi]
            if s and (s.cand.set.pos <= #list + 1 or not a[ai]) then
                list[#list + 1] = s
                bi = bi + 1
            else
                list[#list + 1] = a[ai]
                ai = ai + 1
            end
        end
        return list
    end

    -- FRV-952: a character's station that none of the plan's picks came to need while candidates wait for another: the plan is
    -- made anew without it (the one chosen: the next best, or none when it only kept a material from being crafted, FRV-1003;
    -- your own pick's whose number ended: the choice is open again).
    -- Returns the context of that plan, nil when each had its say
    local function OtherStation()
        local used, tried, skip = {}, nil, nil
        for _, p in ipairs(chosen) do
            local who, names = FM.CampNeeds(FM.CampCraftOf(p))
            if names[1] then used[who] = true end
        end
        for who, name in pairs(P.camp.at) do
            local waits, by = false, P.camp.by[who]
            for i, c in ipairs(candidates) do
                if not taken[i] and c.campOther and FM.CampNeeds(c.row.craft) == who then waits = true end
            end
            local refused = not used[who] and FM.CampRefused(candidates, who) -- (a material, FRV-1003)
            waits = waits or refused
            if used[who] or not waits then
                -- it serves the plan, or keeps nothing out
            elseif by then
                if out.pickSetDropped[by] then
                    skip = skip or setmetatable({}, { __index = ctx.campSkip })
                    skip[by] = true
                end
            else
                local was = ctx.campTried and ctx.campTried[who] or EMPTY
                local anew = refused and not was[name]
                for _, other in ipairs(P.camp.options[who] or EMPTY) do anew = anew or other ~= name and not was[other] end
                if anew then
                    tried = tried or setmetatable({}, { __index = ctx.campTried })
                    tried[who] = setmetatable({ [name] = true }, { __index = was })
                end
            end
        end
        if not (tried or skip) then
            -- (kept out by a station the plan has no use for: it was no pick beside the others in its own try either)
            for i, c in ipairs(candidates) do
                if c.campOther and not taken[i] and not used[(FM.CampNeeds(c.row.craft))] then
                    c.campOut, c.campOther, c.keptOut = nil, nil, nil
                    c.drop = { why = "it is no pick once the plan's picks have what they need", after = 0, gold = false }
                end
            end
            return nil
        end
        return setmetatable({ funds = funds, owned = P.owned, counted = P.counted, listed = out.pickListed,
            campTried = tried or ctx.campTried, campSkip = skip or ctx.campSkip, passes = (ctx.passes or 0) + P.pass },
            { __index = ctx.root or ctx })
    end

    Finished = function()
        -- FRV-240: a pass that left places empty with gold unplanned is planned again with the places it filled, while one
        -- of its own picks could use more; its picks that could not keep their size (P.keep of the next pass). A later
        -- pass plans again when places stayed empty or another pick reached what it can use, at most 4 passes in all
        -- (each in frames of its own: done() follows the last one). Your set picks keep their numbers and places
        local isSet = {}
        for _, p in ipairs(setChosen) do isSet[p] = true end
        local own, more = 0, false
        for _, p in ipairs(chosen) do
            if not isSet[p] then
                own = own + 1
                if P.limited[p.key] == nil then more = true end
            end
        end
        local changed = #chosen < P.places
        if not changed and P.pass > 1 then
            for key in pairs(P.limited) do
                if P.keep[key] == nil then changed = true end
            end
        end
        -- while the count is dynamic (FRV-268) gold also flows back when every place is filled: one of its own picks
        -- could not use more (its gold stays its own) while another could; with the count set by hand it stays as it is
        if not changed and P.dynamic and P.pass == 1 and next(P.limited) ~= nil then changed = true end
        if not light and P.pass < 4 and own > 0 and more and changed and P.budgetLeft > 0 and P.budgetLeft >= 0.01 * P.budget then
            RefusedFirst()
            local short = ctx.again and ctx.again.short or ShortReason(candidates, taken, chosen, why)
            local again = setmetatable({ funds = funds, owned = P.owned, counted = P.counted, listed = out.pickListed,
                dynamic = P.dynamic == true, slots = P.slots, countWhy = P.countWhy, minSlots = P.minSlots, formula = P.formula,
                again = { pass = P.pass + 1, places = #chosen, keep = P.limited, short = short, wide = wide, camp = P.camp },
                root = ctx.root or ctx }, { __index = ctx })
            P = nil
            return NextStep(function() return FM.PlanPass(out, again) end)
        end
        -- the gold its picks leave goes to dearer ones, one more place each (FRV-751)
        local more, looked = 0, false
        if not light then
            more, looked = MorePicks()
            local other = OtherStation()
            if other then
                P = nil
                return NextStep(function() return FM.PlanPass(out, other) end)
            end
        end
        -- what a station keeps out says so, whenever it came into the plan (FRV-952); units held that are none for another
        -- reason keep theirs
        for i, c in ipairs(candidates) do
            if c.campOut and not taken[i] and not (first[i] and not FM.CampCrafts(first[i].kind)) then
                c.keptOut = c.campOut
                c.drop = { why = c.campOut, after = 0, tried = c.drop and c.drop.tried, gold = false }
            end
        end
        -- done: the plan (your set picks in their places), then further good picks outside it (each on its own);
        -- recipes to level for are kept apart (out.pickLevels), they are nothing to do now
        local plan = chosen
        for i, p in ipairs(plan) do p.rank = ShownRank(i) end
        local shown = {}
        for _, p in ipairs(plan) do shown[p.key] = true end
        for _, p in ipairs(doneIn) do shown[p.key] = true end
        for _, p in ipairs(setExtra) do shown[p.key] = true end
        -- FRV-453: a craft your materials covered on its own that the plan's picks left without them is kept out by
        -- Crafting diversity now, not by the places: its note names the picks that took them and the limit
        for i, c in ipairs(candidates) do
            local p = first[i]
            if p and p.fromHeld and not c.drop and not shown[p.key] then
                Break()
                local ok, now = pcall(Judged, c)
                local kept = ok and now and DiversityOut(now)
                if kept and not HeldCraft(c, now) then c.drop = { why = kept, after = #chosen, tried = P.tried, gold = false } end
            end
        end
        -- (picks that share a crafting station, FRV-407: one entry, all of them or none, none already shown)
        local extra = {}
        for i, c in ipairs(candidates) do
            local p = first[i]
            if p and c.kind ~= "level" and not shown[p.key] then extra[#extra + 1] = { rate = p.rate, picks = { p } } end
        end
        for _, g in ipairs(firstGroups) do extra[#extra + 1] = { rate = g.rate, picks = g.picks } end
        table_sort(extra, function(a, b) return a.rate > b.rate end)
        local outside = {}
        for _, e in ipairs(extra) do
            if #plan + #outside + #setExtra >= MAX_SHOWN then break end
            local fits = #plan + #outside + #setExtra + #e.picks <= MAX_SHOWN
            for _, p in ipairs(e.picks) do
                if shown[p.key] then fits = false end
            end
            for _, p in ipairs(fits and e.picks or EMPTY) do
                shown[p.key] = true
                why[p.key] = nil
                p.extra = true
                outside[#outside + 1] = p
                -- why it is not in the plan, and its use step marking your units the plan's picks take (FRV-133)
                local drop = p.cand and (p.cand.of or p.cand).drop
                local ok, note = pcall(OutsideNote, p, drop, chosen)
                p.outAfter = drop and drop.after or nil -- (a light pass looks there again, FRV-768)
                if not ok and geterrorhandler then geterrorhandler()(note) end
                -- (what out of scope means is the tooltip of the heading row "Also good, but out of scope", FRV-547)
                p.reasons = p.reasons or {}
                if ok and note then table.insert(p.reasons, 1, { "n", note, ORANGE }) end
                p.outNotes = ok and note and 1 or 0
                FM.PickRemark(p)
            end
        end
        -- your set picks out of scope keep their places there (FRV-188): they take nothing of the plan
        for _, p in ipairs(setExtra) do
            p.extra = true
            p.reasons = p.reasons or {}
            table.insert(p.reasons, 1, { "n", FM.PICK_AMOUNT_OUT, GREY })
            p.outNotes = 1
            FM.PickRemark(p)
        end
        -- the completed picks (FRV-626) in their places between the plan's
        local picks, nextDone = {}, 1
        for i = 1, #plan + 1 do
            while doneIn[nextDone] and (doneIn[nextDone].frozenPos <= #picks + 1 or i > #plan) do
                picks[#picks + 1] = doneIn[nextDone]
                nextDone = nextDone + 1
            end
            picks[#picks + 1] = plan[i]
        end
        for _, p in ipairs(Placed(outside, setExtra)) do picks[#picks + 1] = p end
        -- a set pick shows your number (FRV-188, ShowSet)
        for _, p in ipairs(picks) do
            local set = p.cand and p.cand.set
            if set then ShowSet(p, p.cand) end
            if set and set.was and FM.PinShown(p, set) then out.pickSetDropped[p.key] = "fewer units of it than the plan gave it" end
        end
        -- why the plan has fewer picks than Y: as its first pass found it (FRV-240: a pass planned again with the places
        -- the first one filled fills them, the reason stays)
        out.pickShort = ctx.again and ctx.again.short or ShortReason(candidates, taken, chosen, why)
        -- FRV-747: a candidate refused for its share in the first look names the rule that really stops it, where a
        -- bigger budget would not help: it is judged again after the plan's picks with all the gold left. Kept out by
        -- Crafting diversity: that (also while even that gold does not pay for it); refused for another reason: that one,
        -- with the gold it was judged with. All the gold left is also what the empty places had (wide.gold) when a later
        -- pick, or the plan made again, took it, and, where that is still too little, the largest share of a later place
        -- (wide.look, FRV-786: every place filled, so none was ever empty): judged in the finished plan, so what its picks
        -- took counts too (the limit's places, a cooldown, materials). The share stays the reason of one that would be a pick with that gold
        -- (one candidate of the item is enough), or that needs more than that; with the gold left offered to it (FRV-751),
        -- one whose single piece costs more than half of the budget, the most such a pick takes, says that
        local half = looked and COUNT.MORE_SHARE * P.budget or nil
        local function TooDear(c)
            local cost = half and PieceCost(c)
            return cost and cost > half and string_format("one piece costs %s: more than half your budget", M(cost)) or nil
        end
        local share, triedWas, left, goldLeft, real = P.perPick, P.tried, P.budgetLeft, P.goldLeft, {}
        local golds = { math_max(0, left, wide.gold) }
        if wide.look > golds[1] then golds[2] = wide.look end
        for i, c in ipairs(candidates) do
            local key = c.row.key
            if c.shareShort and not taken[i] and not shown[key] and real[key] ~= false and ShareRefused(why[key]) then
                local pick, reason = nil, why[key]
                for _, gold in ipairs(golds) do
                    if pick or not ShareRefused(reason) then break end
                    P.perPick, P.budgetLeft, P.goldLeft = gold, gold, goldLeft + gold - left
                    -- with no more gold left than its share it would only be refused for that again
                    if gold > (P.readShare or 0) + 0.5 then
                        Break()
                        local ok, now, whyNot = pcall(Judged, c)
                        if ok then
                            pick, reason = now, whyNot
                        elseif geterrorhandler then
                            geterrorhandler()(now)
                        end
                    end
                end
                -- the limit is about what the plan would craft new, never about units you hold whose deposit is too dear
                local kept
                if pick then
                    kept = KeptOut(pick)
                    if kept and HeldCraft(c, pick) then kept = nil end
                elseif ShareRefused(reason) and not c.stockOnly and string_sub(reason, 1, #DEPOSIT_SHORT) ~= DEPOSIT_SHORT then
                    kept = DiversityOut({ key = key, kind = c.kind })
                end
                if kept then
                    real[key] = kept
                elseif pick then
                    real[key] = TooDear(c) or false
                elseif reason and not ShareRefused(reason) then
                    real[key] = real[key] or string_format("with all %s left: %s", M(P.perPick), reason)
                elseif reason then
                    real[key] = real[key] or TooDear(c)
                end
            end
        end
        P.perPick, P.tried, P.budgetLeft, P.goldLeft = share, triedWas, left, goldLeft
        for key, reason in pairs(real) do
            if reason then why[key] = reason end
        end
        local levelTop = {}
        for _, p in ipairs(levels) do levelTop[p.key] = true end
        for _, c in ipairs(candidates) do
            if c.valid and not why[c.row.key] and not shown[c.row.key] then
                if c.kind == "level" then
                    -- what it needs that you do not have yet: the skill, your character level, or both (another
                    -- character's recipe: that character's, FRV-12)
                    local needs = {}
                    local who = FM.CraftOtherChar(c.row.craft)
                    if c.req and c.skill and c.req > c.skill then
                        needs[#needs + 1] = string_format("skill %d (%s %d)", c.req, who and (who .. " has") or "you have", c.skill)
                    end
                    if c.charLevel and (c.level or 0) > c.charLevel then
                        needs[#needs + 1] = string_format("level %d (%s %d)", c.level, who and (who .. " is") or "you are", c.charLevel)
                    end
                    -- a crafting station over your skill (FRV-362): "Leatherworking 300 for a Sewing Machine (you have 297)"
                    local s = c.station
                    if s and s.req then
                        needs[#needs + 1] = string_format("%s %d for %s (%s %d)", s.prof or "?", s.req, FM.StationName(s.name),
                            who and (who .. " has") or "you have", s.skill or 0)
                    end
                    -- a station you lack with none on the AH (FRV-407): "a Sewing Machine: none on the AH now"
                    if c.none then needs[#needs + 1] = FM.StationName(c.none.name) .. ": none on the AH now" end
                    why[c.row.key] = "needs " .. table_concat(needs, " and ")
                        .. (levelTop[c.row.key] and ", one of the best recipes to level for" or "")
                else
                    -- one Crafting diversity kept out says so (FRV-364)
                    why[c.row.key] = c.keptOut or "a good candidate, but others earn more"
                end
            end
        end
        if not light then FM.PicksKeepLooks(picks) end
        for i, p in ipairs(picks) do
            p.rank = i
            Finish(p)
        end
        FM.CampRemark(picks)
        FM.PicksOnlyWith(picks)
        for _, p in ipairs(levels) do Finish(p) end
        out.picks = picks
        out.pickSoldBack = FM.PicksSoldBack(picks)
        -- your bags and bank as this plan read them, for the plan made again after an edit (FRV-154, FRV-188)
        out.pickOwned = P.owned
        -- and what its frozen picks took of them and of the listings (FM.FrozenTake, FRV-1033)
        for _, e in pairs(P.frozenTook or EMPTY) do e.wants = nil end
        for _, p in ipairs(doneIn) do -- (completed before the plan: nothing)
            P.frozenTook = P.frozenTook or {}
            P.frozenTook[p.key] = { used = {}, stock = {}, done = true }
        end
        out.pickFrozenTook = P.frozenTook
        Totals(out) -- the plan's totals for the summary line: its picks, the gold it needs, the sum of its Expected
        out.pickLevels = levels
        out.pickBudget = P.budget
        out.pickSlots = P.slots
        out.pickMinSlots = P.minSlots ~= P.slots and P.minSlots or nil
        -- a dynamic count (FRV-268): why the plan has this many picks; fewer than the count chose = why the plan itself
        -- found fewer (each reading was on its own: FRV-133's reasons)
        out.pickDynamic = P.dynamic or nil
        -- (the count's own picks: without those of the gold left, FRV-751)
        out.pickCountWhy = P.dynamic and (#plan - more < P.slots and out.pickShort or P.countWhy) or nil
        -- the Picks formula it was made with (FRV-368): a plan made again after an edit keeps it
        out.pickFormula = P.formula
        -- the places the last pass shared the budget over and the share the picks out of scope were judged with (FRV-240:
        -- a pick out of scope made again on its own, FM.RemakePick, takes the same)
        out.pickPlaces, out.pickShare = P.places, P.readShare
        out.pickWhy = why
        -- FRV-282: the plan picks of the plan shown before (ctx.beforePicks, read at the first pass) that this plan no
        -- longer has, each with why (the summary says so: a plan made again, by Auto-refresh or an edit, never drops
        -- picks silently)
        local gone = {}
        if ctx.beforePicks then
            local inPlan, outScope, kept = {}, {}, {}
            for _, p in ipairs(picks) do
                if p.extra then outScope[p.key] = true else inPlan[p.key] = true end
            end
            for _, c in ipairs(candidates) do
                if c.keptOut then kept[c.row.key] = c.keptOut end
            end
            for _, key in ipairs(ctx.beforePicks) do
                if not inPlan[key] then
                    gone[#gone + 1] = { key = key, why = why[key] or kept[key]
                        or (outScope[key] and "out of scope now: other picks earn "
                            .. (COUNT.EARN[P.formula] or COUNT.EARN.ppg))
                        or "no candidate of the plan now (not on the Craft, Vendor or Flip tab)" }
                end
            end
        end
        out.pickLeft = gone[1] and gone or nil
        -- FRV-243: the picks that took the empty places' gold (by key: the share that did not pay for them), and the
        -- candidates refused for their share that are no pick with it either (the gold of the empty places); a later
        -- pass carries the first pass's on
        -- got: the plan's picks that took their place so in this pass (their tooltip says so); no: never a plan pick
        -- (review round 1 of PR 109: one judged so in an earlier pass can be an ordinary pick of this one)
        -- more: of those got the gold left once the count's places were filled (FRV-751), with the gold each got
        local got, no, moreGot = {}, {}, {}
        for key, g in pairs(wide.no) do no[key] = g end
        local carried = ctx.again and ctx.again.wide
        for key, g in pairs(carried and carried.no or EMPTY) do if not no[key] then no[key] = g end end
        for _, p in ipairs(plan) do
            no[p.key] = nil
            if p.wideShare then got[p.key] = p.wideShare end
            if p.moreGold then moreGot[p.key] = p.invest or 0 end
        end
        out.pickWide = (next(got) or next(no)) and { got = got, no = no, more = next(moreGot) and moreGot or nil } or nil
        out.pickRank, out.pickExtra = {}, {}
        for _, p in ipairs(picks) do
            out.pickRank[p.key] = p.rank
            if p.extra then out.pickExtra[p.key] = true end
        end
        -- FRV-248: the plan's Dip picks are remembered (R.dipWaits[key .. "@" .. character] = { k = key, c = character,
        -- one entry per item and character (review round 2 of PR 109), t = the plan's time, z = its
        -- target, p = the rule's chance, h = its hours, s = a commodity's shallow Dip (1.110, FRV-375: its own pair of
        -- FLIP.BACK; an entry without it counts by the commodity's), b = bought since: set at a buyout of an item,
        -- scan/Search.lua, whose count lasts only the session; a commodity's purchases are in R.buys }), so units bought
        -- for one still wait at its target once the item is no Flip row. A Dip pick again keeps the entry's time while
        -- units were bought since it; entries 48 hours old go
        local remembered, rememberErr = light and true or pcall(function()
            local r, me = FM.R(), FM.PlayerName()
            local dips = type(r.dipWaits) == "table" and r.dipWaits or {}
            FM.MendDipWaits(dips)
            for id, e in pairs(dips) do
                -- 48 hours old, or one that could not be mended: gone
                if type(e) ~= "table" or type(e.t) ~= "number" or type(e.k) ~= "string" or P.now - e.t >= 48 * 3600 then
                    dips[id] = nil
                end
            end
            for _, p in ipairs(plan) do
                if p.kind == "flip" and p.flipKind == "dip" and type(p.listAt) == "number" then
                    local id = p.key .. "@" .. me
                    local e = dips[id]
                    if not (e and (e.b or BoughtSince(p.key, e.t) > 0)) then e = { k = p.key, c = me, t = P.now } end
                    e.z, e.p, e.h, e.s = p.listAt, p.chance, p.waitHours, p.shallow
                    dips[id] = e
                end
            end
            r.dipWaits = next(dips) and dips or nil
        end)
        if not remembered and geterrorhandler then geterrorhandler()(rememberErr) end
        -- the plan log marks the picks planned around your set picks, your removals or an edit (FRV-188): a plan made
        -- again after one (P.asOf) is no choice of the formula's own
        -- (a plan read again, FRV-768, is the one logged)
        local ok, err = light and true or pcall(LogPlan, picks, P.asOf ~= nil or setChosen[1] ~= nil or next(P.removed) ~= nil)
        if not ok and geterrorhandler then geterrorhandler()(err) end
        P = nil
    end
    local function Begin()
        -- your frozen picks take what they still need first (FRV-404)
        for _, p in ipairs(frozenIn) do p.frozenTaken = FM.FrozenTake(p) end
        FM.ReserveLinks(Settle(), frozenIn)
        Reserve()
        if light then return LightStep() end
        Step()
    end
    if ChooseCount() or StationsAlone() then return NextStep(Begin) end
    Begin()
end

-- What the other picks of the plan shown take of the pass that makes one pick again alone (FM.RemakePick): they stay as
-- they are, so their gold, materials, stations and recipe cooldowns are theirs. A frozen one takes what it still needs
-- (FM.FrozenNeeds), any other what it took when it was planned (pick.took). key: the pick made again; last: only the
-- picks up to this number take it (nil: all). Returns the gold those after it need.
-- The units of yours and the listings are as of the plan's moment, whatever you bought, crafted or sold since (FRV-1033):
--   * their units, wherever they stand (FRV-1028; but after an added pick, ctx.place, which is priced as the plan's first)
--     and also once they are completed or unfrozen: of one that was frozen in the plan those it took there (P.planTook),
--     else those it was planned with; of one completed before the plan none
--   * of one with a new target since (moved: FM.PlaceFrozen) nobody knows which of the plan's units it has: FM.EditedAgain
--     leaves it its units. One that joined the plan since (out) has those it still needed then, which the plan gave others too
--   * the listings of one that was frozen in the plan come first, as there, any other's at its place
--   * the plan's own picks (not frozen since) after the one made again take theirs last, those they list too, and none that
--     this one was planned with: an added one was planned with units that those were planned with too
--   * spare units a pick crafts and uses itself are none of yours (FM.TookOwn)
function FM.ApplyShown(out, ctx, key, last)
    local frozen, own = {}, {}
    for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
        local p = not P.hidden[e.key] and FM.FrozenPassPick(e, nil)
        if p and not p.done then
            frozen[#frozen + 1] = p
            own[p.key] = p
        end
    end
    FM.FrozenNeeds(frozen)
    local after, there, late, moved, edited = 0, {}, {}, {}, nil
    -- planned: the units of yours the pick made again was planned with; rest: the plan's own picks after it
    -- leaves: the spare units the other picks' crafts leave over ({ p, key, sk = FM.PicksStockKey, n, cap = no more of them than
    -- its units of yours, late = they are there only after the one made again }; FM.SparesLeft)
    local mine, planned, rest, leaves = P.planTook and P.planTook[key] or EMPTY, {}, {}, {}
    for i, p in ipairs(out.picks) do
        if p.key == key then
            edited = not p.extra and p or nil
            FM.PicksHolder(edited and edited.char)
            for k, n in pairs(not mine.moved and (mine.stock or edited and FM.TookOwn(edited)) or EMPTY) do
                planned[FM.PicksStockKey(k)] = n
            end
            if edited and not mine.moved and type(edited.took) == "table" then -- and those of its own item it lists
                local sk = FM.PicksStockKey(key)
                planned[sk] = (planned[sk] or 0) + (edited.took.held or 0)
            end
        elseif not p.extra and not p.hiddenNow then
            local f, was = own[p.key], P.planTook and P.planTook[p.key] or EMPTY
            local took = type(p.took) == "table" and p.took or EMPTY
            -- (one planned before this plan by an earlier version, without an entry: what it still needs now)
            local yours, spare = FM.TookOwn(p)
            local at = tonumber(p.planAt) or tonumber(p.goalFrom) or 0 -- (a Stock pick and a flip have no planAt)
            local stock = was.stock or at >= (P.asOf or P.now) and yours or nil
            local held = took.held or 0
            FM.PicksHolder(p.char)
            if not p.done then -- (a completed one's are in your bags)
                for k, n in pairs(spare) do
                    leaves[#leaves + 1] = { p = p, key = k, sk = FM.PicksStockKey(k), n = n, late = was.moved or not f and edited,
                        cap = (f or was.stock) and (yours[k] or 0) or nil }
                end
            end
            if f or was.stock then
                -- (a frozen pick takes fewer of yours for the spare units it will have: FM.FrozenNeeds, its entry too)
                for k, n in pairs(not was.stock and stock or EMPTY) do stock[k] = math_max(0, n - (spare[k] or 0)) end
                spare = EMPTY
            end
            if was.moved then
                stock = {}
                for k, n in pairs(yours) do
                    local sk = FM.PicksStockKey(k)
                    stock[k] = math_min(n, was.stock and was.stock[k] or 0)
                    moved[sk] = (moved[sk] or 0) + n - stock[k]
                end
            elseif edited and stock and not (ctx.place or was.stock or f or p.frozen or p.done) then
                -- (p.frozen: also one completed since the plan, whose crafts used its units)
                rest[#rest + 1] = { p = p, rank = i, stock = stock, held = held }
                stock, held, spare = {}, 0, EMPTY -- (what its crafts will leave over is there after this one's)
            end
            local behind = last and i > last and (ctx.place or not was.used)
            local list = behind and late or there
            list[#list + 1] = f or p
            if behind and not p.done then
                after = after + (f and f.frozenNeed or p.invest or 0)
                if f then FM.CampAdd(f.campSecs) else FM.CampAdd(FM.CampShown(p)) end -- its time at the station too (FRV-1004)
            end
            if behind or p.done then
                -- (of a completed one its gold is spent, its station used)
                if not (ctx.place and behind or was.done) then
                    Apply({ used = not behind and not was.moved and (was.used or took.used) or EMPTY, stock = stock or EMPTY,
                        made = spare, held = held, invest = 0, deposit = 0 }, p.key, i, p.char)
                end
            elseif f then
                f.frozenPos = i
                FM.FrozenTake(f, not was.moved and was.used and was or nil, stock)
            else
                FM.KeepTaken(p, i, { used = was.used, stock = stock, made = stock and spare, held = held })
            end
            local craft = not p.done and (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and p.row and p.row.craft
            local owner = craft and FM.CooldownOwner and FM.CooldownOwner(craft)
            if owner and not P.cooldownUsed[owner] then P.cooldownUsed[owner] = { key = p.key, recipe = craft.recipe, set = true } end
        end
    end
    for _, r in ipairs(rest) do
        FM.PicksHolder(r.p.char)
        local function Share(k, n)
            local sk = FM.PicksStockKey(k)
            return math_min(n, math_max(0, (P.stockLeft[sk] or StockOf(k)) - (planned[sk] or 0)))
        end
        local stock = {}
        for k, n in pairs(r.stock) do stock[k] = Share(k, n) end
        Apply({ used = EMPTY, stock = stock, made = EMPTY, held = Share(r.p.key, r.held), invest = 0, deposit = 0 }, r.p.key, r.rank, r.p.char)
    end
    for _, list in pairs(rest[1] and P.taken or EMPTY) do -- (named in the plan's order)
        table_sort(list, function(x, y) return x.rank < y.rank end)
    end
    FM.SettleLinks(there) -- what their links save (FRV-722)
    if late[1] then -- with what links save those after it and what they buy again (FRV-958)
        for _, p in ipairs(late) do there[#there + 1] = p end
        after = after + P.linkSaved[1] - FM.LinkSaved(FM.PickLinks(there, P.noStock, P.ownStock ~= true), there)
    end
    if not ctx.place then
        P.edited = { stock = planned, leaves = leaves, moved = moved, asked = {}, picks = out.picks }
    end
    return after
end

-- The spare units of an item that the crafts the other picks still make will leave (those crafted already are in your bags):
-- for the pick made again alone (leaves: P.edited), and those that are there only after it. all: nothing but what that pick
-- counts on is missing, so none of what they crafted for themselves is made again (links.remade)
function FM.SparesLeft(leaves, sk, links, all)
    local now, late = 0, 0
    for _, l in ipairs(leaves) do
        if l.sk == sk then
            local m = type(l.p.mats) == "table" and type(l.p.mats[l.key]) == "table" and l.p.mats[l.key] or EMPTY
            local made = links.Uses and select(4, links.Uses(l.p, l.key)) or 0
            if all and links.remade[l.p] then made = made + (links.remade[l.p][l.key] or 0) end
            local n = math_max(0, math_min(l.n, (tonumber(m.craft) or 0) - made))
            local use = l.late and 0 or math_min(n, l.cap or n)
            now, late = now + use, late + n - use
        end
    end
    return now, late
end

-- What was bought of an item since the plan for picks that got a new target after it: it is in the materials of their new
-- plans (FM.SetFrozenAmount, trade.pickSpent), also what these do not need, and counts as no pick's purchase any more. 0
-- while "Exclude stock for crafting" is on, or while another character's pick uses the item: whether these are for it is
-- not known
function FM.BoughtBeforeTarget(key, picks)
    if P.noStock or not FM.BoughtSince then return 0 end
    local here = {}
    for _, q in ipairs(picks) do
        if (q.char or P.me) == P.me then
            here[q.key] = true
        elseif not q.extra and type(q.mats) == "table" and q.mats[key] then
            return 0
        end
    end
    local at, sum = P.asOf or P.now, 0
    for _, q in ipairs(type(FM.trade) == "table" and type(FM.trade.pickSpent) == "table" and FM.trade.pickSpent or EMPTY) do
        for _, e in ipairs(here[q.key] and type(q.purchases) == "table" and q.purchases or EMPTY) do
            for _, k in ipairs({ key, FM.VendorKey(key) }) do -- (at the AH, from a vendor)
                local units = FM.PurchaseUnits(e, k, FM.VendorItem(k))
                if units > 0 then
                    sum = sum + math_max(0, math_min(units, FM.UnitsBought(q, k, true)) - math_min(units, FM.UnitsBought(q, k, true, at)))
                end
            end
        end
    end
    return sum
end

-- The pick made again alone (FM.ApplyShown) finds the units of yours the plan left for it, of which others may be gone or
-- another pick's since. So it is made with those it was planned with, looked at beside the other picks as the table will show
-- it, and made again with what is there for it (FRV-1033, FM.EditedAgain): this notes an item it asks for, how many the plan
-- left and how many were bought since for a pick's earlier target (as the table was before the change). (Made with all of them
-- at once, a pick that lists the item would list fewer and one that is given units you crafted would get fewer, and nothing
-- would look missing.)
function FM.EditedStock(key, sk)
    local e = P.edited
    if e.asked[sk] then return end
    local all = math_max(0, P.stockLeft[sk] or StockOf(key))
    e.asked[sk] = { key = key, all = all, bought = FM.BoughtBeforeTarget(key, e.picks) }
    P.stockLeft[sk] = e.whole and all or math_min(all, e.stock[sk] or 0)
end

-- That pick is made with all units the plan left, those it was planned with alone made none: whether these are more
function FM.EditedWhole()
    local e, more = P.edited, false
    if not e or e.whole then return false end
    e.whole = true
    for sk, a in pairs(e.asked) do
        if P.stockLeft[sk] < a.all then P.stockLeft[sk], more = a.all, true end
    end
    return more
end

-- Whether that pick (p, just judged; list: the plan's picks with it in its place) is made again with other numbers of your
-- units (P.stockLeft): with what it counts on now and what is in your bags beyond every pick's claim (links.Free: fewer when
-- units are missing), and the spare units the others' crafts will leave (FM.SparesLeft; those that are there only after it make
-- up for missing ones alone). Never fewer than it was planned with (one of these that is gone is bought again, FM.PickLost),
-- never more than the plan left and what was bought for a pick before its new target (FM.BoughtBeforeTarget; what else reached
-- your bags waits for a new plan). While nobody knows what is there: those the plan left but for the units of the frozen picks
-- with a new target
function FM.EditedAgain(p, list)
    local e, again = P.edited, false
    local links = FM.PickLinks(list, P.noStock, P.ownStock ~= true)
    local yours, mine = FM.TookOwn(p), (p.char or P.me) == P.me
    for sk, a in pairs(e.asked) do
        local key, n = a.key, nil
        local has = yours[key] or 0
        -- (another character's pick has no claim on what is in your bags, nor on what you bought for it)
        local free, most = not P.holder and links.Free(key, mine and has or -FM.UnitsBought(p, key)) or nil, a.all
        if free then
            for _, l in ipairs(mine and links.list or EMPTY) do -- (units of no pick the table gives it now)
                if l.to == p and not l.from and l.key == key then free = free + l.free end
            end
            if mine then most = most + a.bought end
            local now, late = FM.SparesLeft(e.leaves, sk, links, free >= 0)
            -- (its crafts used some it had no claim on: they were there as of the plan, and are not to buy again)
            local _, need, made, others
            if links.Uses then _, need, _, made, others = links.Uses(p, key) end
            n = (free > 0 and free or math_min(0, free + late)) + now + (others or 0)
            -- (what was crafted since covers all it lacks: nothing is left to craft, so it uses them as units of yours)
            if (made or 0) > 0 and need <= n + made then n = n + made end
        else
            n = a.all - (e.moved[sk] or 0)
        end
        -- (what an earlier change gave it beyond the plan, FM.BoughtBeforeTarget, was not planned)
        n = math_min(most, math_max(math_min(a.all, e.stock[sk] or 0), n))
        local left = P.stockLeft[sk] or a.all
        -- (more a few times at most, fewer always: with more of them it buys or makes fewer, which can free units bought for it
        -- and change whose the units you crafted are)
        if n ~= left and (n < has or n > left and (a.more or 0) < 3) then
            if n > left then a.more = (a.more or 0) + 1 end
            P.stockLeft[sk], again = n, true
        end
    end
    return again
end

-- The plan shown keeps what its frozen picks took (out.pickFrozenTook) for the picks edited later: a pick planned again alone
-- took what its own plan says (e nil), one put in anew (FM.PlaceFrozen) is known to have moved or to be new
function FM.NoteTook(out, key, e)
    local all = {}
    for k, was in pairs(type(out.pickFrozenTook) == "table" and out.pickFrozenTook or EMPTY) do all[k] = was end
    all[key] = e
    out.pickFrozenTook = next(all) and all or nil
end

-- One pick of the plan shown made again alone, the others as they are: one out of scope (FRV-188, review round 1 of PR
-- 90) or one of the plan (FRV-646, with Auto-refresh on too since FRV-673). With your number (e, its set pick entry) or
-- by its own numbers (e nil: your number taken away), as of the plan's own moment and with its settings
-- (FM.WithPlanInputs), in its place.
--   * out of scope: judged as the plan judged it, on its own with one pick's share of the gold; a number set there takes
--     nothing and changes nothing, also when the scan or your listings moved since the plan
--   * in the plan: judged after the picks before it; for more units than it had after all the others, which keep the
--     cheap listings and the materials they were planned with. Your number may go over the budget, as in a plan. Without
--     it the pick has the gold the plan gave it (planInvest), also more than one pick's share; where the plan never had a
--     number of its own for it, one share, or all that is left when a share does not pay for it
--   * an item that is not shown joins the plan with your number ("Add item to Picks..."): at ctx.place, else its saved place
-- ctx as FM.ComputePicks takes it for a plan made again (FM.ReplanPicks builds it). Returns the new pick (already in
-- out.picks), or nil and why
function FM.RemakePick(out, ctx, key, e)
    local index, old, inPlan = nil, nil, 0
    for i, p in ipairs(type(out) == "table" and out.picks or EMPTY) do
        if p.key == key then index, old = i, p elseif not p.extra then inPlan = inPlan + 1 end
    end
    if not (old or e) then return nil, "it is not in the plan shown" end
    local extra = old ~= nil and old.extra == true
    if e and (e.added or not old) then extra = e.extra == true end
    local at = not ctx.place and old and (old.extra == true) == extra and index
        or extra and #out.picks + 1
        or math_max(1, math_min(ctx.place or tonumber(e.pos) or 1, inPlan + 1))
    StartPass(ctx)
    local ok, pick, reason = pcall(function()
        P.profit = out.pickProfit or P.profit -- the plan's Profit: a changed one waits for Refresh
        -- a station's Blueprint as the plan judges it (FRV-463): your number too, not only Candidates' own pick
        FM.PicksCampRows(out)
        -- on its own: one pick's share of the plan's gold, the one its plan judged its picks out of scope with (FRV-240:
        -- larger when the plan was planned again with the places it filled)
        P.perPick = tonumber(out.pickShare) or P.budget / math_max(1, P.slots)
        local after = 0
        -- the gold the plan gave it, before your number
        local own = not extra and old and not old.extra and (old.planInvest or not old.amountSet and old.invest) or nil
        if own then P.perPick = math_max(P.perPick, own + 0.5) end
        if not extra then
            local more = not ctx.place and (not e or old ~= nil and (tonumber(e.n) or 0) > (tonumber(old.amount) or 0))
            after = FM.ApplyShown(out, ctx, key, not more and at - 1 or nil)
            P.camp.at = FM.CampTaken(out.picks, key) -- (FRV-952; with your number a material it crafts keeps to it, FRV-1003)
        end
        local c
        if e then
            local left, doneSince, unitsSince
            c, left, doneSince, unitsSince = FM.SetPickFor(out, e, P.asOf)
            if left < 1 then return nil, "it is done already" end
            if not c then return nil, "the numbers now have no such pick of it" end
            c.set, c.left = e, left
            P.want[key] = left
            if e.from == "craft" or e.from == "learn" then
                P.carry = P.carry or {}
                P.carry[key] = { target = e.n, since = e.since, held = e.held, done = doneSince, units = unitsSince, char = e.char }
            end
        else
            for _, d in ipairs(Candidates(out, {})) do
                if d.row.key == key and d.kind == old.from then
                    c = d
                    break
                end
            end
            if not c then return nil, "the numbers now have no such pick of it" end
            -- without your number it is the plan's own again: it needs no other station than the rest, and none while
            -- the cooldown runs (FRV-952)
            if not extra then
                local campOut = FM.CampOut(c)
                if campOut then return nil, campOut end
            end
        end
        local share = P.perPick
        local function Judge()
            P.perPick = share
            local p, why = Evaluate(c)
            if not p and not (e or extra or own) and ShareRefused(why) then
                P.perPick = math_max(P.perPick, P.budgetLeft)
                p, why = Evaluate(c)
            end
            return p, why
        end
        local p, why = Judge()
        for _ = 1, 8 do
            if not (P.edited and next(P.edited.asked)) then break end
            local again
            if p then
                p.took = FM.TrialTook(p)
                -- (the plan shown has it in its place meanwhile: what was bought is shared by its picks)
                local picks, list, looked = out.picks, {}, nil
                for _, q in ipairs(picks) do
                    if q ~= old then list[#list + 1] = q end
                end
                table.insert(list, math_min(at, #list + 1), p)
                out.picks = list
                looked, again = pcall(FM.EditedAgain, p, list)
                out.picks = picks
                if not looked then error(again, 0) end
            else
                -- (none of it with these: with what is there beside the pick as it was, else with all the plan left)
                again = old and not old.extra and FM.EditedAgain(old, out.picks) or FM.EditedWhole()
            end
            if not again then break end
            p, why = Judge()
        end
        if not p then return nil, why end
        if e then
            p.planInvest = own
        end
        if e and not p.amountEdit then return nil, "nothing more of it can be made or bought now" end
        p.rate = Rate(p)
        p.rank = at
        if extra then
            FM.PickRemark(p)
            p.extra = true
        else
            if e and (p.invest or 0) > P.budgetLeft - after + 0.5 then p.overBudget = true end
            Commit(p, at)
        end
        if e then
            ShowSet(p, c)
            local logged, err = pcall(LogPlan, { p }, true) -- one line of it: the plan's own lines stay
            if not logged and geterrorhandler then geterrorhandler()(err) end
        end
        return p
    end)
    P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(pick) end
        return nil, "an error stopped it"
    end
    if not pick then return nil, reason or "it is no pick now" end
    if extra then
        -- why it is out of scope: the plan's own lines of it are kept for the pick it becomes again (ownNotes)
        local own = old and old.ownNotes
        if not own and old and not old.amountSet and old.outNotes and old.reasons then
            own = {}
            for i = 1, old.outNotes do own[i] = old.reasons[i] end
        end
        pick.reasons = pick.reasons or {}
        if e then
            table.insert(pick.reasons, 1, { "n", FM.PICK_AMOUNT_OUT, GREY })
            pick.outNotes, pick.ownNotes = 1, own
        else
            local lines = own or EMPTY
            for i = #lines, 1, -1 do table.insert(pick.reasons, 1, lines[i]) end
            pick.outNotes = #lines
        end
    end
    Finish(pick)
    pick.listPos = old and old.listPos
    if old then table.remove(out.picks, index) end
    table.insert(out.picks, math_min(at, #out.picks + 1), pick)
    FM.NoteTook(out, key, nil)
    FM.NumberPicks(out)
    return pick
end

-- A pick you froze or accepted put into the plan shown as its saved copy has it, the others as they are (FRV-646): one
-- from out of scope as the plan's last pick, one with a new target or hidden until now in its place. Returns the pick,
-- or nil when it has no saved copy
function FM.PlaceFrozen(out, ctx, key)
    local index, old, inPlan = nil, nil, 0
    for i, p in ipairs(out.picks) do
        if p.key == key then index, old = i, p elseif not p.extra then inPlan = inPlan + 1 end
    end
    StartPass(ctx)
    local ok, pick, needs = pcall(function()
        local all, mine = {}, nil
        for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
            local p = not P.hidden[e.key] and FM.FrozenPassPick(e, nil)
            if p and e.key == key then
                mine = p
                if p.done then p = FM.FrozenPassPick(e, nil) end -- (a copy, for what it needed at the plan's moment)
                all[#all + 1] = p
            elseif p and not p.done then
                all[#all + 1] = p
            end
        end
        if not mine then return nil end
        FM.FrozenNeeds(all)
        -- the frozen picks before it buy first, then it: whether the AH still has what it needs (frozenShort)
        for _, p in ipairs(all) do
            local still = p.key == key and (FM.FrozenCopy(p.frozenKeep) or {}) or nil
            for _, b in ipairs(still and p.frozenLeft or EMPTY) do still[b.key] = (still[b.key] or 0) + (b.keep or 0) end
            FM.FrozenTake(p)
            -- (all it still needs of yours, also what another frozen pick has now: that one can be unfrozen)
            if still then return mine, still end
        end
    end)
    P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(pick) end
        return nil
    end
    if not pick then return nil end
    pick.row = old and old.row or FM.PickRowOf and FM.PickRowOf(out, pick) or nil
    pick.listPos = old and old.listPos
    local at = old and not old.extra and index or math_min(pick.frozenPos or 1, inPlan + 1)
    if old then table.remove(out.picks, index) end
    table.insert(out.picks, at, pick)
    -- what the plan's entry says of it stays, also over a time it was hidden, until it gets a new target
    local was = type(out.pickFrozenTook) == "table" and out.pickFrozenTook[key] or nil
    local there = old and not old.extra
    if not (was or there) then
        FM.NoteTook(out, key, { out = true, stock = needs }) -- the plan did not count it: the units it still needed then
    elseif there and not (old.planAt == pick.planAt and old.amount == pick.amount)
        or not there and (tonumber(pick.planAt) or 0) > (ctx.asOf or math.huge) then
        -- (used: it still takes its listings before the plan's own picks)
        was = was or EMPTY
        FM.NoteTook(out, key, { moved = true, out = was.out, stock = was.out and was.stock or nil, used = not was.done and was.used or nil })
    end
    FM.NumberPicks(out)
    return pick
end

-- A frozen or accepted pick made again for a new target (FRV-626: Change amount, Reset amount): as of now, after the
-- other frozen picks took what they still need, for what is left of the target: n less what it has done already (done:
-- the units of its goal so far, 0 for a recipe to learn). n nil: the plan's own number, what the plan would do now on
-- top of it. own: n is the plan's own total, not your number (FRV-652). prices: your max prices of "Add item to
-- Picks...", they hold for your new number too. ctx as FM.ComputePicks takes it (trade/Calc.lua's FM.PicksNow builds
-- it, frozen = all frozen picks).
-- Returns the pick, its target and whether the number is yours; or nil and why
function FM.RemakeFrozen(out, ctx, old, done, n, prices, own)
    StartPass(ctx)
    local ok, pick, target = pcall(function()
        FM.PicksCampRows(out) -- a station's Blueprint as the plan judges it (FRV-463)
        local others, mine = {}, nil
        for _, e in ipairs(type(ctx.frozen) == "table" and ctx.frozen or EMPTY) do
            local p = not P.hidden[e.key] and FM.FrozenPassPick(e, nil)
            if p and e.key == old.key then mine = p end
            if p and not p.done then others[#others + 1] = p end
        end
        FM.FrozenNeeds(others) -- with its own: they share the purchases
        for _, p in ipairs(others) do
            if p ~= mine then FM.FrozenTake(p) end
        end
        -- the plan's other picks stay as they are (FRV-646): they keep what they were planned with
        for i, p in ipairs(out.picks or EMPTY) do
            if not p.extra and not p.frozen and not p.hiddenNow and p.key ~= old.key and type(p.took) == "table" then
                FM.KeepTaken(p, i)
            end
        end
        P.camp.at = FM.CampTaken(out.picks or EMPTY, old.key) -- the station the others need (FRV-1003)
        -- the materials it has for its crafts still to make are its own: at least those, also while a purchase is on its
        -- way and your bags and mail do not show it yet
        for _, b in ipairs(mine and not mine.done and mine.kind ~= "flip" and mine.frozenLeft or EMPTY) do
            local sk = FM.PicksStockKey(b.key)
            P.stockLeft[sk] = math_max(P.stockLeft[sk] or StockOf(b.key), math_floor(tonumber(b.keep) or 0))
        end
        P.perPick = tonumber(out.pickShare) or P.budget / math_max(1, P.slots)
        local e = { key = old.key, from = old.from, n = 1, since = tonumber(old.since) or P.now, at = P.now, held = tonumber(old.heldOwn) or 0,
            prices = n ~= nil and prices or nil, crafter = FM.PickMaker(old) or P.me }
        local c = SetCandidate(out, e)
        if not c then return nil, "the numbers now have no such pick of it" end
        local yours = n ~= nil and not own
        if n == nil then
            local free, reason = Evaluate(c)
            local more = free and math_floor(tonumber(free.amount) or 0) or 0
            if more < 1 then return nil, reason or "the plan has no number for it now" end
            n = done + more
        end
        local left = n - done
        e.n, c.set, c.left = n, e, left
        P.want[old.key] = left
        if e.from == "craft" or e.from == "learn" then
            local sure, char = FM.SureMakesOf(e.key), FM.CraftOtherChar(c.row.craft)
            P.carry = P.carry or {}
            P.carry[old.key] = { target = n, since = e.since, held = e.held, done = done, char = char,
                units = sure and FM.CraftedSince and FM.CraftedSince(e.key, e.since, nil, true, char) or done }
        end
        local p, reason = Evaluate(c)
        if not p then return nil, reason or "it is no pick for that amount" end
        if not p.amountEdit then return nil, "nothing more of it can be made or bought now" end
        p.rate = Rate(p)
        ShowSet(p, c)
        if not yours then p.amountSet, p.amountWant, p.amountNote, p.amountWhy, p.ownPrices = nil, nil, nil, nil, nil end
        Commit(p, tonumber(old.rank) or 1)
        return p, n
    end)
    P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(pick) end
        return nil, "an error stopped it"
    end
    if not pick then return nil, target end
    Finish(pick)
    return pick, target
end

-- The pick an item would be with your number (FRV-381, FRV-382: ui/AddPick.lua's "Add item to Picks..." and "Snipe
-- materials..."), judged as the first pick of a plan made now: nothing of the plan shown before it (the cheapest
-- listings, all your units), your number made whatever the filters say, as a set pick is. from: "craft", "learn",
-- "flip" or "vendor"; n nil: the number the plan gives it on its own (one pick's share of the gold, the plan's rules),
-- at least 1; prices: your max price by material ({ [key] = copper }, nil: the plan's own "up to"). ctx as
-- FM.ComputePicks takes it (trade/Calc.lua's FM.PickPreview builds it). Returns { pick, n, own = the plan's own number
-- (nil: it gives it none), row = its candidate's row, kind = its candidate's kind }, or nil and why
function FM.PreviewPick(out, ctx, key, from, n, prices)
    StartPass(ctx)
    local ok, res, why = pcall(function()
        FM.PicksCampRows(out) -- a station's Blueprint as the plan judges it (FRV-463)
        P.perPick = tonumber(out.pickShare) or P.budget / math_max(1, P.slots)
        local e = { key = key, from = from, n = 1 }
        local c = SetCandidate(out, e)
        if not c then
            return nil, from == "learn" and "you can't learn its recipe now (skill, level or reputation)"
                or "the numbers now have no such pick of it"
        end
        local own
        local first = Evaluate(c)
        if first and (tonumber(first.amount) or 0) >= 1 then own = math_floor(first.amount) end
        n = math_max(1, math_floor(tonumber(n) or own or 1))
        e.n, e.prices = n, type(prices) == "table" and next(prices) ~= nil and prices or nil
        c.set, c.left = e, n
        P.want[key] = n
        local pick, reason = Evaluate(c)
        if not pick then return nil, reason or "it is no pick for that amount" end
        return { pick = pick, n = n, own = own, row = c.row, kind = c.kind }
    end)
    P = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(res) end
        return nil, "an error stopped it"
    end
    if not res then return nil, why end
    return res
end

-- What judges one pick for the plan shown (out) reads the settings that plan was made with, whoever calls it: a change
-- that waits for the next plan is not half applied (FRV-646, FM.WithPlanInputs in trade/PickState.lua)
for _, name in ipairs({ "RemakePick", "PlaceFrozen", "RemakeFrozen", "PreviewPick" }) do
    local judge = FM[name]
    FM[name] = function(out, ...)
        if not FM.WithPlanInputs then return judge(out, ...) end
        return FM.WithPlanInputs(out, judge, out, ...)
    end
end

-- What the crafts of the plan shown leave a flip pick of the purchases of its item since it was planned (buysAt). A craft
-- out of scope comes after the plan's flip, as after the plan's crafts (BoughtFor), and before a flip out of scope: each
-- purchase counts for one pick; what a craft of an older plan got before the flip was planned is none of them, nor what
-- an accepted flip of the item got that left while this plan was made (trade.pickSpent). logged and upTo as in
-- FM.PickBuysLeft
function FM.FlipBoughtFor(pick, key, logged, upTo)
    local flight = not logged and FM.SnipeInFlight and FM.SnipeInFlight(key) or 0
    local later = upTo and FM.BoughtSince and FM.BoughtSince(key, upTo) or 0
    local bought = BoughtSince(key, pick.buysAt) - later + flight
    if bought <= 0 then return 0 end
    local crafts = 0
    for _, p in ipairs(FM.SharingPicks(FM.trade and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY)) do
        if type(p) == "table" and p.key ~= pick.key and type(p.planAt) == "number" and (pick.extra or p.frozen or not p.extra) then
            for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
                if b.key == key then
                    local n = math_min(b.ah or 0, BoughtFor(p, key, p.planAt, logged, upTo))
                    if p.planAt < pick.buysAt then
                        n = n - math_min(b.ah or 0, BoughtFor(p, key, p.planAt, true, pick.buysAt))
                    end
                    crafts = crafts + math_max(0, n)
                end
            end
        elseif type(p) == "table" and p.spent and p.kind == "flip" and p.key == pick.key then
            local picks = FM.trade.picks
            crafts = crafts + math_max(0, FM.FrozenBoughtFor(p, key, pick.buysAt, 0, picks, upTo)
                - FM.FrozenBoughtFor(p, key, pick.buysAt, 0, picks, pick.buysAt))
        end
    end
    return math_max(0, bought - crafts)
end

-- A pick's AH purchases with what is still to buy of each: its plan's units less what was bought for it since the plan
-- (BoughtFor, as FM.PickBuyStep counts it). The sniper follows the plan shown with these (FM.SnipeFollowPlan: after an
-- edit, and after a purchase by hand of an item it buys for a pick, FRV-189), and a Shift+click tops a pick up to them
-- (FRV-608). An AH flip has no plan time and no progress in its steps line, so its purchases are none of BoughtFor's
-- sharing (review round 6 of PR 69: a flip took purchases from a craft buying the same item). What the plan's crafts
-- leave of the purchases since it was planned (buysAt; a set one's since you set it, and what ShowSet took off its buys
-- already, buysOff) is the flip's (FRV-608, FM.FlipBoughtFor: its units stayed whole, so a Shift+click could not tell
-- what the sniper had bought for it). logged: without a purchase that waits for the server's answer (FM.SnipeInFlight),
-- for what is saved; upTo: as of that moment, without the purchases of the log since (FrozenOf in trade/PickState.lua).
-- What it takes from your other picks it does not buy (FRV-722), and the units of its own that are not there any more it
-- buys again (FRV-739: lost, part of ah; also an item its plan buys none of), but in those two. Last the crafting station
-- its plan buys (FRV-740: station = true, 1 unit or 0)
function FM.PickBuysLeft(pick, logged, upTo)
    local list = {}
    local done = type(pick) == "table" and FM.PickDone(pick) -- a completed pick buys nothing more (FRV-626)
    local lost = {}
    for _, e in ipairs(not (logged or upTo) and type(pick) == "table" and FM.PickLost(pick) or EMPTY) do
        if not e.vendor then lost[#lost + 1], lost[e.key] = e, e end
    end
    for _, b in ipairs(type(pick) == "table" and pick.buys or EMPTY) do
        local linked = not (done or logged or upTo) and FM.LinkedUnits(pick, b.key) or 0
        local again = lost[b.key] and lost[b.key].n or nil
        lost[b.key] = nil
        list[#list + 1] = { key = b.key, top = b.top, lost = again,
            ah = done and 0 or math_max(0, math_max(0, (b.ah or 0) - FM.UnitsBought(pick, b.key, logged, upTo)) + (again or 0) - linked) }
    end
    -- what its plan buys none of, but has to now
    for _, e in ipairs(lost) do
        if lost[e.key] then
            list[#list + 1] = { key = e.key, top = e.top, lost = e.n, ah = math_max(0, e.n - FM.LinkedUnits(pick, e.key)) }
        end
    end
    -- the crafting station its plan buys (FRV-740, trade/Stations.lua)
    for _, s in ipairs(type(pick) == "table" and pick.kind ~= "level" and type(pick.stations) == "table" and pick.stations or EMPTY) do
        if s.how == "buy" then
            list[#list + 1] = { key = s.key, top = s.price, station = true, ah = done and 0 or FM.StationToBuy(pick, s, logged, upTo) }
        end
    end
    return list
end

-- What was bought of an item for a pick's AH purchase of it (FM.PickBuysLeft)
function FM.UnitsBought(pick, key, logged, upTo)
    if type(pick.planAt) == "number" then return BoughtFor(pick, key, pick.planAt, logged, upTo) end
    if pick.kind == "flip" and (pick.frozen or pick.boughtAt) then
        -- a frozen flip (FRV-404) stays after you bought it: what you bought for it is its own, as its live check counts
        -- it (FM.FlipLiveState); also one you unfroze, in the plan held
        return FM.FrozenFlipBought(pick, key, upTo, nil, not logged and FM.SnipeInFlight and FM.SnipeInFlight(key) or 0)
    end
    if type(pick.buysAt) ~= "number" then return 0 end
    return math_max(0, FM.FlipBoughtFor(pick, key, logged, upTo) - (pick.buysOff or 0))
end

-- The units of an item bought for a frozen flip (FRV-404, FRV-626): what its plan had given it when it was frozen
-- (frozenBought, where the buyouts of an item sold per auction are added too, FM.PickBought: no log keeps those) and its
-- share of the purchases since (FM.FrozenBoughtFor, with the picks of the plan shown or those given: a craft of the plan
-- can buy the item too); one frozen before 1.167 counts all of them from the scan it came from. upTo: only those before
-- it; flight: units just bought that the purchase log does not have yet
function FM.FrozenFlipBought(p, key, upTo, picks, flight)
    local Since = FM.BoughtSince
    flight = flight or 0
    if not Since then return flight end
    if p.boughtAt or type(p.frozenAt) == "number" and p.goalBase then
        local from = tonumber(p.frozenAt) or p.boughtAt
        picks = picks or (type(FM.trade) == "table" and FM.trade.picks)
        for _, other in ipairs(type(picks) == "table" and picks or EMPTY) do
            if other == p or type(other) == "table" and p.frozen and other.frozen and other.kind == "flip" and other.key == p.key
                and other.goalBase and other.frozenAt == p.frozenAt then
                return FM.FrozenBoughtFor(p, key, from, 0, picks, upTo, flight)
            end
        end
        return FM.FrozenBoughtFor(p, key, from, 0, { p }, upTo, flight) -- not in that plan (yet)
    end
    local from = tonumber(p.seenAt)
    if not from then return flight end
    return math_max(0, flight + (Since(key, from) or 0) - (upTo and Since(key, upTo) or 0))
end

---------------------------------------------------------------- vendor flips of the Flip tab (FRV-327)

-- The Vendor tab's rows are Flip rows since 1.89 ("Vendor flip", FRV-327), and their units follow the demand rules of a
-- vendor pick (EvaluateVendor): the room (the settings panel's share of C/24h), one 8h listing's batch less what you list
-- already, at most 7 days of stock listed by others, the vendor's units at most 20% of what others list. Not the plan's:
-- no budget, gold, units you hold or minimum profit, as the tab's AH flips have none. A vendor's limited stock is the
-- row's own (FM.VendorFlipRow in trade/Calc.lua takes it at the vendor the row buys at). ctx = { view, now, nowMinutes }
-- of the pass. Returns a function(row) -> { max, dep, commodity }, or nil and why the item has no vendor flip. Each call
-- runs with its own pass state (P) and puts the one before back
function FM.VendorFlipSizer(ctx)
    local s = FM.GetSettings()
    local lag = ctx.view.source == "api" and FEED_LAG or SNAPSHOT_LAG
    local listings, listInfo = FM.OwnListings(ctx.view.t and ctx.view.t - lag or nil)
    local circPct, firstPct = tonumber(s.tableCircPct), tonumber(s.tableFirstPct)
    local state = { view = ctx.view, now = ctx.now, nowMinutes = ctx.nowMinutes, today = DayOf(ctx.now), demand = {},
        listings = listings, listInfo = listInfo, yours = {}, book = FM.ListingsRecord(ctx.nowMinutes),
        deposits = DepositShares(),
        circShare = (circPct and math_max(1, math_min(100, circPct)) or CIRC_PCT) / 100,
        firstShare = (firstPct and math_max(1, math_min(100, firstPct)) or FIRST_PCT) / 100 }
    local function Size(row)
        local d = Demand(row.key)
        local room, noRoom = Room(row, 1)
        if not room then return nil, noRoom end
        local others = (row.qty or 0) - (row.own or 0)
        local dep = Deposit8(row.key, row.sell)
        local b, noBatch = Batch(row, d, row.sell * (1 - AH_CUT) - row.vendorUnit, dep, room)
        if not b then return nil, noBatch end
        local buyers = BuyersPerDay(d, b)
        if (buyers > 0 and others / buyers or 99) > 7 then return nil, "over 7 days of stock listed by others" end
        local units = math_min(b.batch, math_max(1, math_floor(VENDOR_LISTED_SHARE * others)))
        if units < 1 then return nil, BatchShort(b, room, 1) end
        return { max = units, dep = dep, commodity = d.commodity and true or false }
    end
    return function(row)
        local saved = P
        P = state
        local ok, a, b = pcall(Size, row)
        P = saved
        if not ok then error(a, 0) end
        return a, b
    end
end
