local _, FM = ...

-- What things cost you, for the item tooltip (ui/Tooltip.lua):
--   * your AH purchases of commodities, from any window (Blizzard's, Auctionator, the sniper), each with its own price
--     (FRV-102): the sniper logs its purchases itself with the quote it confirmed (FM.LogPurchase from scan/sniper/Buying.lua);
--     for every other window the start and the confirm calls are hooked, a quote belongs to the purchase started last
--     and prices a confirm of that item and units only, also when it comes after the confirm (an AddOn that confirms
--     in its own handler of the quote event); COMMODITY_PURCHASE_SUCCEEDED makes it real. Until 1.36 the confirm took
--     the latest quote seen, and the sniper confirms inside its own handler of that event, before this file had seen
--     it: sniper purchases were logged with the quote before (or not at all), FM.RepairBuys mends the saved log.
--     The AH can take less than the quote: then the purchase's won mail sets its total (FM.BuysPaid, FRV-914; both in
--     trade/PurchaseMail.lua)
--   * the deposit of an auction, share 20% of the vendor sell price for 8h and 60% for 24h. A commodity (an item
--     that stacks) pays max(1c, share x price x quantity) for the whole post; a post made before 2026-11-18 06:11 CET
--     paid at least 1s (FRV-242: the AH stopped taking that floor overnight, its mails show it; Medium Leather sold to
--     vendors for 50c and paid 1s up to 10 units then, as measured in game); an item that does not stack goes up one
--     auction per unit and each pays the share of its price, at least 1c and without the 1s floor (FRV-216: the
--     maintainer's sale mails of 2026-11-27, 288 of 308 Light Leather Reagent Bags at 20c each, Fine Leather Pants
--     at 1s 65c of a 8s 29c price). Blizzard's deposit calculator gives the rate of the stackable items in your
--     bags when the AH opens. The vendor price and the stack size come from the client, which only answers for
--     items it has loaded: both are kept in the saved data once known (R.facts), so a deposit no longer changes
--     with what the client happens to have loaded (FRV-216: the Profit tab moved by 57g across a /reload)
--   * per item, the item tooltip's cost section (FRV-396, FM.CostInfo; its lines are ui/Tooltip.lua's FM.CostLines):
--     the units you have (bags, bank and your auctions) by where they came from, from your pool (trade/Pool.lua: a
--     unit costs the gold spent on it, looted units nothing, FRV-395), and "Sell at least": the least one unit must
--     bring so that after the AH's cut you have what it cost (the average of your units that cost gold), or what a
--     vendor pays when that is more. No deposit is in it (the bare floor, the maintainer's decision of 2026-12-07; how
--     often a listing does not sell is the analysis FRV-399). An item you do not have: your last purchase, a vendor's
--     price and the materials of one craft today, where they apply
--
-- R.buys     { "t,key,qty,total,char", ... }  newest last, a year (the Profit tab holds bought items);
--             lines before 1.15.5 have no character: each is read as its writer's (FM.BuyOwner, core/Store.lua,
--             FRV-230; for every character until 1.63); total = the quote, or the won mail's total when that is less
--             (FRV-914); mended once from your AH mail (1.36.3, FRV-102: r.buysRepair, r.buysRepaired)
-- R.deposits [key] = { t = seconds, [1] = { rate, floor }, [2] = ..., [3] = ... }  (duration 1 = 2h, 2 = 8h, 3 = 24h;
--             an entry measured before 1.216 has no [1]; rate = the calculator's answer per unit, floor = its answer
--             for one unit: the least a post of the item pays, the share of one unit and never the AH's old 1s, which
--             the calculator never added)
-- R.facts    what a vendor pays for one unit and how many stack (FRV-216): core/ItemAnswers.lua

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local table_remove = table.remove

local AH_CUT = 0.05
local KEEP_DAYS = 365
local MAX_BUYS = 10000
FM.BUYS_KEEP_DAYS, FM.BUYS_MAX = KEEP_DAYS, MAX_BUYS
local PAID_DAYS = 30 -- your latest purchases (FM.BoughtUnit, FM.LastBought) look at this many days
local PENDING_AGE = 60     -- a confirm without the server's answer after this is dropped
local MEASURE_AGE = 7 * 86400 -- deposits are measured again after a week
local PROBE = 1000         -- units for the per unit rate (far above any floor)
local DURATIONS = { 1, 2, 3 } -- 2h, 8h, 24h on Forever
local DEPOSIT_PERCENT = { 5, 20, 60 } -- of the vendor sell price per unit and duration (2h: FRV-827)
local DEPOSIT_FLOOR = 100 -- 1s: the least a commodity post paid before FLOOR_UNTIL
local DEPOSIT_LEAST = 1 -- 1c: the least a commodity post pays since
-- 2026-11-18 06:11 CET (05:11 UTC): the first post seen without the 1s floor (FRV-242; the last one seen with it was
-- made on 2026-11-17 at 22:29 CET). The cut is the post's own time: a mail of 11-18 can belong to an older post
local FLOOR_UNTIL = 1794978660
local FACTS_WAIT = 10 -- seconds a post's deposit waits for its item's data before it counts as unknown
local FACTS_SETTLE = 0.5 -- item data arrives in bursts: one refresh after this long without more
local OUTLIER_DROP = FM.OUTLIER_DROP -- 75% (core/Store.lua: the merge of records keeps such a drop apart, FRV-436)
local CONFIRM_GAP = 5 * 60 -- a confirming scan is at least 5 min older than the one it confirms
local CONFIRM_AGE = 2 * 86400 -- scans older than 2 days confirm nothing (prices move)

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

---------------------------------------------------------------- purchases

local function Buys()
    local r = FM.R()
    if type(r.buys) ~= "table" then r.buys = {} end
    return r.buys
end

local started -- the purchase started last (StartCommoditiesPurchase): { key, qty }; its quote is { total, start }
local quote
local pending = {} -- confirmed purchases waiting for the server, oldest first

local function Prune()
    local buys = Buys()
    local since = FM.Now() - KEEP_DAYS * 86400
    local drop = 0
    for i, line in ipairs(buys) do
        local t = tonumber(line:match("^(%d+),"))
        if t and t >= since and #buys - drop <= MAX_BUYS then break end
        drop = i
    end
    if drop > 0 then
        for _ = 1, drop do table_remove(buys, 1) end
    end
end

-- A purchase into the log: "t,key,qty,total,char" (the sniper's from its own confirmed quote, FRV-102). vendor: the units of it
-- the sniper bought for what picks need from a vendor (FRV-1319), which count as bought there (trade/VendorSnipe.lua)
function FM.LogPurchase(key, qty, total, vendor)
    if type(key) ~= "string" or not IsNumber(qty) or qty <= 0 or not IsNumber(total) or total <= 0 then return end
    local mark = FM.PickMark and FM.PickMark(key) -- what the picks still had to buy of it (FRV-626)
    local buys = Buys()
    buys[#buys + 1] = string.format("%d,%s,%d,%d,%s", FM.Now(), key, qty, math_floor(total + 0.5), FM.PlayerName())
    Prune()
    vendor = FM.LogVendorSnipe and (vendor or 0) > 0 and vendor or nil
    if vendor then FM.LogVendorSnipe(key, vendor) end
    if FM.StockBought then FM.StockBought(key, qty) end -- on its way to you: no second change when it arrives
    if FM.ListingsTouched then FM.ListingsTouched(key, "purchase") end -- the lists asked for before it are old (FRV-1040)
    if FM.DataMoved then FM.DataMoved("buy") end -- (FRV-673)
    -- its units enter your pool of the item when they reach your bags (trade/Pool.lua, FRV-88)
    if FM.PoolBought then FM.PoolBought(key, qty, math_floor(total + 0.5), "c") end
    if FM.PickBought then FM.PickBought(key, mark) end -- the picks it was for are accepted (FRV-626, trade/PickState.lua)
    if vendor then
        if FM.PickVendorBought then FM.PickVendorBought(key) end
        FM.SnipeVendorBought(key)
    end
end

-- Units of an item this character bought on the AH since `since` (time()): what a Picks plan made then has bought of
-- its purchases since (FRV-104, review round 1); a line without a character (before 1.15.5) is its writer's
-- (FM.BuyOwner, FRV-230)
-- Of a key FM.VendorKey made (trade/picks/Progress.lua), the units bought from a vendor (FRV-634), with those the sniper bought
-- in a vendor's place, which are none of the item's own key (FRV-1319)
function FM.BoughtSince(key, since)
    if type(key) ~= "string" or type(since) ~= "number" then return 0 end
    local item = FM.VendorItem and FM.VendorItem(key)
    local sniped = FM.SnipedVendorSince and FM.SnipedVendorSince(item or key, since) or 0
    if item then return (FM.VendorBoughtSince and FM.VendorBoughtSince(item, since) or 0) + sniped end
    local r = FM.R()
    local buys = r and type(r.buys) == "table" and r.buys or nil
    if not buys then return 0 end
    local me = FM.PlayerName()
    local n = 0
    -- newest last: the walk ends at the first purchase before `since`
    for i = #buys, 1, -1 do
        local t, k, qty, who = buys[i]:match("^(%d+),([^,]+),(%d+),%d+,?([^,]*)")
        t = tonumber(t)
        if t and t < since then break end
        if t and k == key then
            who = FM.BuyOwner(r, t, who)
            if who == "" or who == me then n = n + (tonumber(qty) or 0) end
        end
    end
    return n > sniped and n - sniped or 0
end

-- The same purchases from `since` on and before `upTo` as price levels, { price per unit, units } each, with this
-- session's buyouts of an item sold per auction (FM.ItemBoughtLevels): what a plan puts back on a flip's listings (FRV-608)
function FM.BoughtLevels(key, since, upTo)
    local out = FM.ItemBoughtLevels and FM.ItemBoughtLevels(key, since, upTo) or {}
    local r = FM.R()
    local buys = r and type(r.buys) == "table" and r.buys or {}
    local me = FM.PlayerName()
    for i = #buys, 1, -1 do
        local t, k, qty, total, who = buys[i]:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)")
        t, qty, total = tonumber(t), tonumber(qty), tonumber(total)
        if t and t < since then break end
        if t and t < upTo and k == key and qty > 0 then
            who = FM.BuyOwner(r, t, who)
            if who == "" or who == me then out[#out + 1] = { math_floor(total / qty), qty } end
        end
    end
    return out
end

-- What this character paid at the AH since `since`: the purchase log and this session's buyouts of items sold per auction
-- (FM.ItemSpentSince). A new plan adds it back to your gold from its pass's start on (trade/picks/Count.lua, FRV-608)
function FM.SpentSince(since)
    local spent = FM.ItemSpentSince and FM.ItemSpentSince(since) or 0
    local r = FM.R()
    local buys = r and type(r.buys) == "table" and r.buys or {}
    local me = FM.PlayerName()
    for i = #buys, 1, -1 do
        local t, total, who = buys[i]:match("^(%d+),[^,]+,%d+,(%d+),?([^,]*)")
        t = tonumber(t)
        if t and t < since then break end
        if t then
            who = FM.BuyOwner(r, t, who)
            if who == "" or who == me then spent = spent + (tonumber(total) or 0) end
        end
    end
    return spent
end

local function Guarded(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

local function HookPurchases()
    local ah = C_AuctionHouse
    if FM.purchasesHooked or not (ah and ah.ConfirmCommoditiesPurchase and ah.StartCommoditiesPurchase) then return end
    FM.purchasesHooked = true
    hooksecurefunc(ah, "StartCommoditiesPurchase", Guarded(function(itemID, quantity)
        if not (IsNumber(itemID) and IsNumber(quantity)) then return end
        started = { key = tostring(itemID), qty = quantity }
    end))
    hooksecurefunc(ah, "ConfirmCommoditiesPurchase", Guarded(function(itemID, quantity)
        if not (IsNumber(itemID) and IsNumber(quantity) and quantity > 0) then return end
        -- the sniper's own: it logs it with the quote it checked (its answer still takes its place in the queue)
        if FM.SnipeConfirming and FM.SnipeConfirming() then
            pending[#pending + 1] = { sniper = true, at = GetTime() }
            return
        end
        local key = tostring(itemID)
        local p = { key = key, qty = quantity, at = GetTime() }
        if started and started.key == key and started.qty == quantity then
            if quote and quote.start == started then
                p.total = quote.total
            else
                p.wait = started -- its quote has not come yet: the next one prices it
            end
        end
        pending[#pending + 1] = p
    end))
end

FM.On("PLAYER_LOGIN", HookPurchases)

FM.On("COMMODITY_PRICE_UPDATED", function(_, totalPrice)
    if not (IsNumber(totalPrice) and totalPrice > 0 and started) then return end
    quote = { total = totalPrice, start = started }
    -- a confirm that came before this quote (one in another handler of this event, called first)
    for _, p in ipairs(pending) do
        if p.wait == started and not p.total then p.total, p.wait = totalPrice, nil end
    end
end)

-- the server's answer belongs to the oldest confirm still waiting (answers come in order); over: one that ended without
-- its answer (trade/Purchase.lua, FRV-1041) comes last
local function NextPending()
    local now, at = GetTime(), 1
    while pending[1] and now - pending[1].at > PENDING_AGE do table_remove(pending, 1) end
    for i = #pending, 1, -1 do if not pending[i].over then at = i end end
    return table_remove(pending, at)
end

-- The waiting confirm of an item that was called at that time (GetTime)
function FM.ConfirmSent(key, at)
    for _, p in ipairs(pending) do if p.key == key and p.at == at then return p end end
end

FM.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    local p = NextPending()
    if not (p and p.total) or p.sniper then return end -- a sniper purchase: scan/sniper/Buying.lua logs it
    FM.LogPurchase(p.key, p.qty, p.total)
    -- bought by hand: the sniper's traced picks of the plan shown follow it at once (FRV-189, trade/calc/Light.lua)
    if FM.SnipeFollowShown then
        local ok, err = pcall(FM.SnipeFollowShown, p.key)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end)

FM.On("COMMODITY_PURCHASE_FAILED", function()
    NextPending()
end)

-- What your latest purchases of an item cost per unit: newest first until they cover n units (the ones you
-- most likely still hold), or all of the last 30 days when you bought fewer. nil = never bought.
function FM.BoughtUnit(key, n)
    local buys = Buys()
    local qty, total = 0, 0
    local since = FM.Now() - PAID_DAYS * 86400
    local char = FM.PlayerName()
    for i = #buys, 1, -1 do
        local t, k, q, cost, who = buys[i]:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
        if tonumber(t) and tonumber(t) < since then break end
        -- a line without a character is its writer's (FM.BuyOwner, FRV-230)
        if k == key then who = FM.BuyOwner(FM.R(), t, who) end
        if k == key and (who == "" or who == char) then
            q, cost = tonumber(q), tonumber(cost)
            qty, total = qty + q, total + cost
            if n and qty >= n then break end
        end
    end
    if qty == 0 then return nil end
    return total / qty, qty
end

-- Your newest purchase of an item in the last 30 days (this character's; a line without a character is its writer's,
-- FM.BuyOwner, FRV-230): its price per unit, its units and its time, nil without one (the item tooltip's "You last
-- bought it at", FRV-396). Read from the log once per change of it (FRV-1226: the log's table, its length and newest line tell,
-- and FM.buysVersion of lines set in place, trade/PurchaseMail.lua), for all items:
-- newest = { buys, n, line, char, set, of = { [key] = { unit, qty, t } } }
local newest
function FM.LastBought(key)
    local buys, char = Buys(), FM.PlayerName()
    local since = FM.Now() - PAID_DAYS * 86400
    local n = #buys
    if not newest or newest.buys ~= buys or newest.n ~= n or newest.line ~= buys[n] or newest.char ~= char
        or newest.set ~= FM.buysVersion then
        local r, of = FM.R(), {}
        for i = n, 1, -1 do
            local t, k, q, cost, who = buys[i]:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
            t, q, cost = tonumber(t), tonumber(q), tonumber(cost)
            if t and t < since then break end
            if k and not of[k] and q > 0 then
                who = FM.BuyOwner(r, t, who)
                if who == "" or who == char then of[k] = { cost / q, q, t } end
            end
        end
        newest = { buys = buys, n = n, line = buys[n], char = char, set = FM.buysVersion, of = of }
    end
    local last = newest.of[key]
    if not last or last[3] < since then return nil end
    return last[1], last[2], last[3]
end

---------------------------------------------------------------- deposits

local function Deposits()
    local r = FM.R()
    if type(r.deposits) ~= "table" then r.deposits = {} end
    return r.deposits
end

local function Measure(id)
    local api = C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit
    if not api then return nil end
    local entry = { t = FM.Now() }
    for _, d in ipairs(DURATIONS) do
        local ok1, one = pcall(api, id, d, 1)
        local ok2, many = pcall(api, id, d, PROBE)
        if not (ok1 and ok2 and IsNumber(one) and IsNumber(many)) then return nil end
        entry[d] = { many / PROBE, one }
    end
    return entry
end

-- Whether two measured entries give the same deposits
local function SameRates(a, b)
    if type(a) ~= "table" then return false end
    for _, d in ipairs(DURATIONS) do
        if type(a[d]) ~= "table" or a[d][1] ~= b[d][1] or a[d][2] ~= b[d][2] then return false end
    end
    return true
end

-- At the AH: measure the deposits of the stackable items in your bags (once a week per item); your faction's, a neutral
-- Auction House may take others (FRV-896)
local function MeasureBags()
    if not FM.ahOpen or FM.openHouse or not FM.BagIndex then return end
    local deposits = Deposits()
    local now = FM.Now()
    local ids = {}
    for id in pairs(FM.BagIndex()) do
        local key = tostring(id)
        local old = deposits[key]
        local stack = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
        if IsNumber(stack) and stack > 1 and not (type(old) == "table" and (old.t or 0) > now - MEASURE_AGE) then
            ids[#ids + 1] = id
        end
    end
    FM.RunSliced(ids, 10, function(id)
        if not FM.ahOpen or FM.openHouse then return end
        local ok, entry = pcall(Measure, id)
        if ok and entry then
            local old = deposits[tostring(id)]
            deposits[tostring(id)] = entry
            -- the rows' deposits (FRV-565), when they are others than before (FRV-1216)
            if not SameRates(old, entry) then FM.itemsVersion = (FM.itemsVersion or 0) + 1 end
        end
    end)
end

FM.On("AUCTION_HOUSE_SHOW", function()
    C_Timer.After(1, function()
        local ok, err = pcall(MeasureBags)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end)

-- The items a post's deposit could not be worked out for yet (itemID -> { key, at, done }): the client was asked
-- and has not answered. While one of them is younger than FACTS_WAIT the Profit tab's numbers are not final
-- (FM.DepositsPending, trade/Performance.lua shows the last finished ones and scan/worth/ takes no reading); the
-- answer makes everything that used a deposit count again. An answer ends an item's wait for good (done), also one
-- that brought no price (an item the client can no longer load): asking for it again must not start a new wait,
-- or the numbers would never be final
local waiting = {}
local settling = false

local function FactsChanged()
    settling = false
    FM.dataVersion = (FM.dataVersion or 0) + 1
    if FM.PerfChanged then FM.PerfChanged() end
end

local function OnFacts(itemID, success)
    if FM.IsSecret(itemID) then return end
    local w = waiting[itemID]
    if not w or w.done then return end
    w.done, w.at = true, 0
    -- (the answer itself is kept by then: core/ItemAnswers.lua)
    -- also an item that turned out not to exist ends its wait: the numbers that waited for it are final now
    if not settling and C_Timer and C_Timer.After then
        settling = true
        C_Timer.After(FACTS_SETTLE, FactsChanged)
    end
end
FM.On("GET_ITEM_INFO_RECEIVED", OnFacts)
FM.On("ITEM_DATA_LOAD_RESULT", OnFacts)

-- Whether a post's deposit still waits for its item's data (asked less than FACTS_WAIT ago)
function FM.DepositsPending()
    local now = FM.Now()
    for _, w in pairs(waiting) do
        if now - w.at < FACTS_WAIT then return true end
    end
    return false
end

-- Deposit of one post of n units for a duration index (1 = 2h, 2 = 8h, 3 = 24h); nil while the item's vendor price is
-- not known (the client is asked then). kind = the post's kind when it is known ("c" a commodity, "i" or "b" single
-- auctions; R.posts keeps it), else the item's stack size decides. t = when the post was made (nil: a post now).
--   * single auctions (an item that does not stack): each unit pays its share of the vendor price, at least 1c
--   * a commodity: its rate as measured at the AH, else its share of the vendor price, times n, at least 1c for the
--     post and at least what the calculator said for one unit; a post made before FLOOR_UNTIL at least 1s (FRV-216:
--     Mageweave Cloth 1 unit 50c from the calculator against the 1s of its sale mail; FRV-242: gone since)
function FM.Deposit(key, n, duration, kind, t)
    local id = FM.ItemIDFromKey(key)
    local percent = DEPOSIT_PERCENT[duration]
    if not percent then return nil end
    local sell, stack, coming = FM.ItemFacts(key, id)
    local single
    if kind == "c" then
        single = false
    elseif kind == "i" or kind == "b" then
        single = true
    else
        single = stack == 1
    end
    -- the least a commodity post pays: the old 1s for a post made before the AH stopped taking it, else 1c
    local least = (t and t < FLOOR_UNTIL) and DEPOSIT_FLOOR or DEPOSIT_LEAST
    local entry = Deposits()[key]
    local d = type(entry) == "table" and entry[duration]
    if not single and type(d) == "table" and IsNumber(d[1]) then
        -- d[2] = what the calculator said for one unit: no post of the item pays less
        return math_max(least, IsNumber(d[2]) and d[2] or 0, math_floor(d[1] * n + 1e-6))
    end
    if not sell then
        -- asked just now (FM.ItemFacts): the answer comes with an event. Only a post's deposit waits for it (kind): the
        -- table's rows ask for thousands of items and take what is known. An item the client has no price for (coming
        -- false: it said so) starts no wait
        if kind and coming and not waiting[id] then waiting[id] = { key = key, at = FM.Now() } end
        return nil
    end
    if id then waiting[id] = nil end
    if single then return n * math_max(1, math_floor(sell * percent / 100)) end
    return math_max(least, math_floor(sell * percent * n / 100))
end

---------------------------------------------------------------- what a post's deposit was (FRV-226)
-- The deposit of each post of R.posts where more than the rule above is known, by the line's index:
--   * the post's own fields (scan/Ledger.lua, from 1.70): paid, the gold that left at the post, else calc, what the
--     client's calculator said then
--   * an older post, or one without them: from your sale mails, which name the real deposit of what sold. Each mail
--     takes the units of the oldest post of its character and item that it can be of (posted before the mail, not
--     ended more than 2 hours before it: the same rule as the Profit tab's lots, trade/Basis.lua). A post's sold units
--     count at what their mails gave back; its units that did not sell at the same deposit per unit; a post none of
--     whose units sold at the rate of the item's other posts of the same duration: for a commodity the lowest rate
--     per unit any of them shows (a small post made before FLOOR_UNTIL paid the 1s floor, which is no rate) with the
--     least of the post's own time (1s before FLOOR_UNTIL, 1c since: FRV-242), for single auctions the deposit most of
--     their mails name
--   * nothing of all that: nil, and the rule (FM.Deposit) stands
-- Built once per state of the two logs; nothing is saved.
local POST_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
local MAIL_LATE = 2 * 3600
local knownDeposits = setmetatable({}, { __mode = "k" }) -- r -> { sig, list }

-- pause (FM.PostDepositKnown, FRV-1217): called between two lines; a log that changes meanwhile makes it an old state, which
-- the next caller builds anew
local function BuildKnownDeposits(r, pause)
    local out = {}
    local posts = type(r.posts) == "table" and r.posts or {}
    local nameKeys = (FM.KeptNameKeys or FM.NameKeys)(r)
    local byOwner = {} -- "char|key" -> its posts in log order
    local all = {}
    for i, line in ipairs(posts) do
        if pause then pause() end
        local f = FM.Split(line, ",")
        local t = FM.Unstamp(f[1])
        if t and f[2] and f[3] then
            local qty = FM.Dec(f[4]) or 1
            local duration = tonumber(f[6])
            local post = { i = i, t = t, key = f[3], qty = qty, left = qty, sold = 0, back = 0, duration = duration,
                single = f[7] ~= "c", ends = t + (POST_HOURS[duration or 3] or 24) * 3600,
                paid = f[9] and f[9] ~= "" and FM.Dec(f[9]) or nil, calc = f[10] and f[10] ~= "" and FM.Dec(f[10]) or nil }
            local id = f[2] .. "|" .. f[3]
            byOwner[id] = byOwner[id] or {}
            table.insert(byOwner[id], post)
            all[#all + 1] = post
        end
    end
    -- the sale mails, in the order they were sent
    local sales = {}
    for n, line in ipairs(type(r.invoices) == "table" and r.invoices or {}) do
        if pause then pause() end
        if line:find(",seller,", 1, true) then
            local f = FM.Split(line, ",")
            local sent, key = FM.Unstamp(f[1]), FM.MailKey(nameKeys, f[4]) -- (a variant's mail too, FRV-929)
            local qty = FM.Dec(f[6]) or 1
            if f[3] == "seller" and sent and key and qty > 0 then
                sales[#sales + 1] = { sent = sent, n = n, id = f[2] .. "|" .. key, qty = qty, deposit = FM.Dec(f[9]) or 0 }
            end
        end
    end
    table.sort(sales, function(a, b)
        if a.sent ~= b.sent then return a.sent < b.sent end
        return a.n < b.n
    end)
    for _, sale in ipairs(sales) do
        local need = sale.qty
        for _, post in ipairs(byOwner[sale.id] or {}) do
            if need <= 0 then break end
            if post.left > 0 and post.t <= sale.sent and post.ends + MAIL_LATE >= sale.sent then
                local take = math.min(post.left, need)
                post.left, need = post.left - take, need - take
                post.sold, post.back = post.sold + take, post.back + sale.deposit * take / sale.qty
                -- what each mail gave back per unit, for the deposit single auctions usually pay
                local whole = math_floor(sale.deposit / sale.qty + 0.5)
                post.units = post.units or {}
                post.units[whole] = (post.units[whole] or 0) + take
            end
        end
    end
    -- what the item's posts of a duration show: a commodity's lowest deposit per unit, single auctions' usual one
    local rates = {}
    for _, post in ipairs(all) do
        if post.sold > 0 then
            local id = post.key .. "|" .. tostring(post.duration) .. (post.single and "|i" or "|c")
            local e = rates[id] or { counts = {} }
            rates[id] = e
            local unit = post.back / post.sold
            if not e.low or unit < e.low then e.low = unit end
            for whole, n in pairs(post.units) do e.counts[whole] = (e.counts[whole] or 0) + n end
        end
    end
    for _, e in pairs(rates) do
        local best, most
        for unit, n in pairs(e.counts) do
            if not most or n > most or (n == most and unit < best) then best, most = unit, n end
        end
        e.usual = best
    end
    for _, post in ipairs(all) do
        if post.paid then
            out[post.i] = post.paid
        elseif post.calc then
            out[post.i] = post.calc
        elseif post.sold > 0 then
            out[post.i] = math_floor(post.back + (post.qty - post.sold) * post.back / post.sold + 0.5)
        else
            local e = rates[post.key .. "|" .. tostring(post.duration) .. (post.single and "|i" or "|c")]
            if e and post.single then
                out[post.i] = e.usual * post.qty
            elseif e then
                local least = post.t < FLOOR_UNTIL and DEPOSIT_FLOOR or DEPOSIT_LEAST
                out[post.i] = math_max(least, math_floor(e.low * post.qty + 0.5))
            end
        end
    end
    return out
end

-- The deposit of the post at R.posts[index] where it is known (see above), nil where only the rule can say
-- pause: the work may wait for the next frame between two lines (FM.PieceBreak)
function FM.PostDepositKnown(r, index, pause)
    if type(r) ~= "table" or type(r.posts) ~= "table" then return nil end
    local posts, invoices = r.posts, type(r.invoices) == "table" and r.invoices or {}
    local sig = table.concat({ tostring(posts), #posts, tostring(posts[#posts]), tostring(invoices), #invoices,
        tostring(invoices[#invoices]), tostring(FM.postsVersion) }, "\1")
    local e = knownDeposits[r]
    if not e or e.sig ~= sig then
        e = { sig = sig, list = BuildKnownDeposits(r, pause) }
        knownDeposits[r] = e
    end
    return e.list[index]
end

---------------------------------------------------------------- tooltip numbers

local viewT, view
local function View()
    local r = FM.R()
    if not (r.last and r.last.fp) then return nil end
    if viewT ~= r.last.t or not view then
        viewT, view = r.last.t, FM.FpView(r.last)
    end
    return view
end

-- Others' auctions of the item's last AH search (item.a, saved whenever the AH shows that item) and its time
local function SearchLadder(key)
    local items = FM.R().items
    local a = items and items[key] and items[key].a
    if type(a) ~= "string" or a == "" then return nil end
    local stamp, list = a:match("^([^|]*)|[^|]*|(.*)$")
    local at = stamp and FM.Unstamp(stamp)
    if not at then return nil end
    local levels = {}
    for entry in list:gmatch("[^,]+") do
        local _, q, b, _, owner = entry:match("^([^:]*):([^:]*):([^:]*):([^:]*):(.*)$")
        local qty, buyout = FM.Dec(q) or 1, FM.Dec(b) or 0
        if owner and owner ~= "@" and qty > 0 and buyout > 0 then
            local unit = FM.UnitPrice(qty, buyout)
            levels[unit] = (levels[unit] or 0) + qty
        end
    end
    local ladder = FM.SortedLevels(levels)
    if not ladder[1] then return nil end
    return ladder, at
end

-- Cheapest price of others in the last record of a scan before time t, and the time it stands for; nil without one
local function RecordMin(records, before)
    local bestT, bestMin
    for i = #records, 1, -1 do -- (the newest last)
        local f = records[i]
        if f[1] and f[1]:sub(1, 1) == "r" then
            local t = FM.Unstamp(f[1]:sub(2))
            local m = FM.Dec(f[21]) or FM.Dec(f[2]) -- others' cheapest when the record has it
            -- a merged record (FRV-436) whose older scans lie before t: its state stands for them (each of its scans
            -- was at least OUTLIER_DROP of the one before, or they would not have merged)
            local at = t
            if t and t > before and FM.RecordScans(f) > 1 and t - (FM.Dec(f[9]) or 0) * 60 < before then at = before end
            if at and at <= before then
                if bestT and at < bestT then break end
                if m then bestT, bestMin = at, m end -- (of two at one time the older)
            end
        end
    end
    return bestMin, bestT
end

-- The records' part of what confirms a price of the time `at` (Confirmed), for a reader that keeps no records
-- (trade/calc/Reading.lua, FRV-869): handed back to FM.FreshUnitPrice as known = { at, min, t }
function FM.ConfirmingMin(records, at)
    return RecordMin(records, at - CONFIRM_GAP)
end

-- Cheapest price of others in the item's last scan before time t (deep / feed records, AH searches), or nil.
-- records: FM.DetailRecords of the item when the caller has them already (the Items tab, FRV-77); known: what they say
local function PreviousMin(key, before, records, known)
    local items = FM.R().items
    local item = items and items[key]
    if not item then return nil end
    local bestT, bestMin
    if known then
        bestT, bestMin = known.t, known.min
    else
        bestMin, bestT = RecordMin(records or FM.DetailRecords(item), before)
    end
    for record in (type(item.s) == "string" and item.s or ""):gmatch("[^;]+") do
        local stamp, kind, ladder = record:match("^s([^,]*),([^,]*),[^,]*,[^,]*,([^,]*)")
        local t = stamp and FM.Unstamp(stamp)
        local m = ladder and FM.Dec(ladder:match("^([^:/]+)"))
        -- an item search from before FRV-276's repair: its cheapest only when a single auction of one made it
        if m and FM.OldItemSearch and FM.OldItemSearch(kind, t) and FM.SearchLevelQty(ladder, m) ~= 1 then m = nil end
        if t and m and t <= before and (not bestT or t > bestT) then bestT, bestMin = t, m end
    end
    return bestMin, bestT
end

-- One scan is no fact: price levels far under the scan before (8-10c for hours, then 2c once) are left out
-- until a later scan shows them too; when every level is that cheap, the whole market moved and counts
local function Confirmed(key, ladder, at, records, known)
    if known and known.at ~= at then known = nil end -- (of another moment: the records are read)
    local prev, prevT = PreviousMin(key, at - CONFIRM_GAP, records, known)
    if not prev or at - prevT > CONFIRM_AGE then return ladder end
    local floor = prev * OUTLIER_DROP
    if ladder[1][1] >= floor then return ladder end
    local kept = {}
    for _, level in ipairs(ladder) do
        if level[1] >= floor then kept[#kept + 1] = level end
    end
    return kept[1] and kept or ladder
end

-- The freshest ladder of others' auctions: your last AH search of the item when it is newer than the
-- latest snapshot (cheap units in an hour old snapshot are often long gone), else the snapshot; outliers out
local function FreshLadder(key, records, known)
    local v = View()
    local p = v and v.Get(key)
    local snapshot = p and p.ladder[1] and p.ladder or nil
    local searched, at = SearchLadder(key)
    if searched and (not snapshot or at > (FM.R().last.t or 0)) then return Confirmed(key, searched, at, records, known) end
    return snapshot and Confirmed(key, snapshot, FM.R().last.t or FM.Now(), records, known) or nil
end

-- The cheapest unit price of others from the freshest source, the same ladder "now" is walked on, so
-- the AH price at the top of the tooltip and the Cost section below it can never disagree. nil without data.
-- records: FM.DetailRecords of the item when the caller has them already (the Items tab, FRV-77: one parse per item);
-- known: what they say to confirm the snapshot's price (FM.ConfirmingMin, FRV-869)
function FM.FreshUnitPrice(key, records, known)
    local ladder = FreshLadder(key, records, known)
    local level = ladder and ladder[1]
    return level and level[1] or nil
end

-- What a vendor pays for one unit of the item (FRV-77, the Items tab's Vendor): the saved one (R.facts), else the
-- client's answer; nil while neither knows it. Keeps nothing (FM.ItemFacts does)
function FM.VendorPays(key)
    local sell, _, old = FM.SavedFacts(key)
    if sell and not old then return sell end
    local id = FM.ItemIDFromKey(key)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if id and getInfo then
        local ok, _, _, _, _, _, _, _, _, _, _, price = pcall(getInfo, id)
        if ok and IsNumber(price) then return price end
    end
    return sell
end

-- The freshest ladders as a market view, for the market table's material pricing (FM.MaterialUnit)
local freshView = {}
function freshView.Get(key)
    local ladder = FreshLadder(key)
    if not ladder then return nil end
    local qty = 0
    for _, level in ipairs(ladder) do qty = qty + level[2] end
    return { ladder = ladder, qty = qty, own = 0 }
end

-- Recipes by product for FM.MaterialUnit: the ones this character can make (trade/Crafts.lua, FM.RecipeOf)
local recipes = setmetatable({}, { __index = function(_, key) return FM.RecipeOf and FM.RecipeOf(key) or nil end })

-- Materials of n crafted units now, per unit: each material the way the market table prices it (vendor or AH
-- ladder, whichever is cheaper, or an intermediate you make yourself, up to 2 levels deep, unless buying it costs
-- at most the allowance of the crafting time it saves, FM.CraftBeatsBuying), here on the freshest ladders; nil when
-- a material has no price
local function CraftNow(recipe, n)
    if not FM.MaterialUnit then return nil end
    -- per unit at what one craft makes on average (FRV-412: Master Chef's extra results)
    local makes = FM.CraftYield(recipe)
    local runs = FM.CraftRunsFor(recipe, n)
    local sum = 0
    for _, g in ipairs(recipe.reagents) do
        local m = FM.MaterialUnit(g.key, g.n * runs, freshView, 0, recipes)
        if not m then return nil end
        sum = sum + m.unit * g.n
    end
    return sum / makes
end

-- the tooltip's order: bought, crafted, from a vendor, from earlier, held before the pool started (FRV-423), looted
local ORIGINS = { "b", "c", "v", "o", "h", "l" }
local KNOWN_ORIGIN = { b = true, c = true, v = true, o = true, h = true, l = true }
local NO_COST = { h = true, l = true } -- origins that cost no gold (FRV-395): looted, held before the pool started
local EPS = 0.0005

-- Whole counts that add up to `total` from the fractional units of each origin: each the floor of its share, the
-- units left to the largest remainders (the pool's parts are shares: 9.107 bought and 1.895 looted show 9 and 2)
local function WholeCounts(list, total)
    local sum = 0
    for _, o in ipairs(list) do sum = sum + o.units end
    if sum <= 0 then return end
    local given = 0
    for i, o in ipairs(list) do
        local q = o.units * total / sum
        o.n, o.rest, o.i = math_floor(q + 1e-9), q - math_floor(q + 1e-9), i
        given = given + o.n
    end
    local order = {}
    for i, o in ipairs(list) do order[i] = o end
    table.sort(order, function(a, b)
        if a.rest ~= b.rest then return a.rest > b.rest end
        return a.i < b.i
    end)
    for i = 1, total - given do
        if order[i] then order[i].n = order[i].n + 1 end
    end
end

-- What n units of an item you hold cost you (FRV-134, FRV-395), the basis of Picks' held units and of the Sell and
-- Auctions tabs' Profit: your pool of the item (trade/Pool.lua) scaled to the n units. Returns the units of the n that
-- cost gold, their copper, and the units counted at no cost (looted or the like, held before the pool started);
-- units beyond the pool are in neither. 0, 0, 0 while the pool has not started or holds none of the item. Until 1.104
-- a vendor item had none and looted units counted at their AH price of the moment they came. The pool's parts are
-- saved with at most 3 decimals, so parts that miss the pool's units by no more than PARTS_ROUNDING are the whole
-- pool: their units add up to the units asked for (at most the pool's), each origin its share, and their copper is
-- the pool's share as before (FRV-401: three bought parts of 7.333 read as 21.999 of 22 units, "you paid for 22, one
-- more now for <1"). char: another character whose units they are (FRV-892), by its own pool
local PARTS_ROUNDING = 0.01
function FM.PaidBasis(key, n, char)
    n = tonumber(n) or 0
    if n <= 0 or not FM.ItemIDFromKey(key) then return 0, 0, 0 end
    local p = FM.PoolActive and FM.PoolActive(char) and FM.PoolOf and FM.PoolOf(key, char)
    if not p then return 0, 0, 0 end
    local f = math.min(1, n / p.n)
    local parts = p.goldN + p.freeN
    if parts > 0 and math.abs(parts - p.n) <= PARTS_ROUNDING then
        local whole = math.min(n, p.n)
        -- the units that cost gold exactly whole when none came at no cost, so "you paid" reads for all of them
        local goldN = p.freeN > 0 and p.goldN * whole / parts or whole
        return goldN, p.gold * f, whole - goldN
    end
    return p.goldN * f, p.gold * f, p.freeN * f
end

-- The item tooltip's cost section of an item (FRV-396; ui/Tooltip.lua's FM.CostLines draws it), nil for an item that
-- can never go to the AH (FM.NeverSellable):
--   held, away  your sellable units in bags and bank; those out for the AH and still yours: out.ah + out.mail + out.ended
--   out    what became of the units you posted and what you sold (FM.UnitsOut, trade/Units.lua, FRV-1010: a sold unit is
--          yours no more); n = held + away; owned = n > 0 and your pool has started (until then: an item you do not have)
--   origins  { { kind, n, units, cost, unit } }: where they came from in the order b bought, c crafted, v from a
--          vendor, o from earlier, h held before the pool started (FRV-423), l looted; the pool's parts scaled to the
--          held units plus the ones away, n whole (largest remainder, adding up to the units the pool knows), unit =
--          cost / units each; origins without a whole unit left out
--   goldN, gold  the units that cost gold (every origin but h and l) and their copper; basisN = goldN (Picks)
--   costUnit   gold / goldN; vendorPays  what a vendor pays for one unit (FM.VendorPays, nil for nothing)
--   disenchant  what disenchanting one gives (an estimate, FM.DisenchantFor, FRV-550), only while one of your
--          characters can and it is more than a vendor pays
--   floor, floorKind  "Sell at least" per unit, the bare floor: "cost" = costUnit / 0.95, "vendor" = vendorPays /
--          0.95, "disenchant" = disenchant / 0.95 in its place, the higher of the two; nil without any (looted units of
--          an item no vendor buys). No deposit
--   market   the item's AH price (FM.FreshUnitPrice; PriceOf(key): the caller's, who has asked for it already, FRV-1226)
--   recipe, craft  the item has a recipe (FM.RecipeOf); the materials of one craft at today's prices per unit made
--   vendor   what a vendor asks for one unit (one that sells it without limit)
--   last     { unit, qty, t } your newest purchase of the last 30 days (an item you do not have only)
--   (up to floorKind: FM.HeldCost, for a caller that needs no more, as Selling)
function FM.HeldCost(key)
    if not FM.ItemIDFromKey(key) then return nil end
    if FM.NeverSellable and FM.NeverSellable(key) then return nil end
    local info = { held = 0, away = 0, n = 0, owned = false, origins = {}, goldN = 0, gold = 0, basisN = 0 }
    if FM.PoolActive and FM.PoolActive() then
        local _, sellable = FM.Owned(key)
        info.held = (IsNumber(sellable) and sellable > 0) and sellable or 0
        info.out = FM.UnitsOut and FM.UnitsOut(key)
        info.away = info.out and info.out.ah + info.out.mail + info.out.ended or 0
        info.n = info.held + info.away
        info.owned = info.n > 0
    end
    if info.owned then
        local sums = {}
        local function Add(parts, f)
            for _, part in ipairs(parts or {}) do
                local kind = KNOWN_ORIGIN[part.kind] and part.kind or "o"
                local s = sums[kind] or { kind = kind, units = 0, cost = 0 }
                sums[kind] = s
                s.units, s.cost = s.units + part.n * f, s.cost + part.cost * f
            end
        end
        local p = info.held > 0 and FM.PoolOf and FM.PoolOf(key)
        if p then Add(p.parts, info.held / p.n) end
        local posted = info.away > 0 and FM.PoolPosted(key)
        if posted then Add(posted.parts, info.away / posted.n) end
        local list, known = {}, 0
        for _, kind in ipairs(ORIGINS) do
            local s = sums[kind]
            if s and s.units >= EPS then
                list[#list + 1] = s
                known = known + s.units
                if not NO_COST[kind] then info.goldN, info.gold = info.goldN + s.units, info.gold + s.cost end
            end
        end
        WholeCounts(list, math_floor(known + 0.5))
        for _, s in ipairs(list) do
            s.unit = s.cost / s.units
            if s.n >= 1 then info.origins[#info.origins + 1] = s end
        end
        info.basisN = info.goldN
        if info.goldN >= EPS then info.costUnit = info.gold / info.goldN end
        local pays = FM.VendorPays and FM.VendorPays(key)
        if IsNumber(pays) and pays > 0 then info.vendorPays = pays end
        local costFloor = info.costUnit and info.costUnit / (1 - AH_CUT)
        -- what one you do not sell is still worth: a vendor's price, or what disenchanting it gives when that is more
        local gives = FM.DisenchantFor and FM.DisenchantFor(key)
        if gives and gives > (info.vendorPays or 0) then info.disenchant = gives end
        local unsold = info.disenchant or info.vendorPays
        local unsoldFloor = unsold and unsold / (1 - AH_CUT)
        if costFloor and (not unsoldFloor or costFloor >= unsoldFloor) then
            info.floor, info.floorKind = costFloor, "cost"
        elseif unsoldFloor then
            info.floor, info.floorKind = unsoldFloor, info.disenchant and "disenchant" or "vendor"
        end
    end
    return info
end
function FM.CostInfo(key, PriceOf)
    local info = FM.HeldCost(key)
    if not info then return nil end
    if not info.owned then
        local unit, qty, t = FM.LastBought(key)
        if unit then info.last = { unit = unit, qty = qty, t = t } end
    end
    info.market = (PriceOf or FM.FreshUnitPrice)(key)
    local recipe = FM.RecipeOf and FM.RecipeOf(key)
    if recipe then
        info.recipe = true
        info.craft = CraftNow(recipe, 1)
        -- the Legacy perk Master Chef in that price (FRV-412): its grey line under the craft row
        info.chef = FM.MasterChefText and FM.MasterChefText(recipe) or nil
    end
    -- the offer too: its notes (reputation, Bartering: FM.VendorPriceNotes, FRV-409, FRV-411)
    if FM.VendorUnit then info.vendor, info.vendorOffer = FM.VendorUnit(key, false) end
    return info
end
