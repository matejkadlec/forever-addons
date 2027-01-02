local _, FM = ...

-- A purchase at the AH by your own click (FRV-496): the Buy tab's commodities and single auctions (ui/buy/) and the
-- auctions of the Upgrades tab's buy window (ui/UpgradeBuy.lua). The sniper keeps its own steps (scan/sniper/Buying.lua); the
-- two tell each other when a purchase waits, so only one is on its way at a time.
--   * A commodity (FM.PurchaseCommodity): StartCommoditiesPurchase(itemID, units) from the click, then the quote
--     (COMMODITY_PRICE_UPDATED) is judged (FM.PurchaseJudge): at or under the total you were shown it is confirmed at
--     once; above it, but still within your "Up to", it waits for a second click (stage "click", FM.PurchaseConfirm) as
--     long as the quote lasts (GetQuoteDurationRemaining), one that counts only once the new total showed for CLICK_GUARD
--     seconds (FM.PurchaseReady: a double click never takes it); anything else is cancelled and nothing is bought
--   * An item sold per auction (FM.PurchaseAuction): PlaceBid(auctionID, buyout), one auction per click. Its own answer is
--     AUCTION_HOUSE_PURCHASE_COMPLETED of that ID. An error names no auction and may be another action's, and no answer in
--     BID_WAIT seconds says nothing at all: both leave the auction undecided (P.tried, FRV-1034), and no other auction of
--     the item is bought until it is clear: its own answer, your gold less by its price, or an answer of the AH's list
--     whose search went out after it (FM.PurchaseSearched). One still listed there can be bought again; one the server
--     did not find GHOST_FAILS times while the list goes on showing it (FRV-610) is no longer the next one by itself. Its late
--     answer can still come for LATE_HOLD seconds after the click: until then Buy offers this one again before any other of the
--     item (FM.PurchaseAgain, FRV-1178), so that answer never makes two of one
--   * A PlaceBid the AH dropped was never asked: that ends the wait at once, and the same auction can be clicked again
--     (FRV-1034). One the client did not take (no throttle event in the frame of the call, measured in FRV-1035) ends the
--     wait too. While the client knows the auction, nothing is wrong with the list: it ignored the call, as it does for minutes
--     after a deep scan, and another click is all it needs (p.known, FRV-1265; FM.PurchaseIgnored counts them)
--   * An auction the client does not know is never clicked (result "unknown"): after one of a row of equal auctions was bought
--     the rest has another ID, which only a new search tells (FRV-1265)
--   * A client that does not say what it knows: the call not taken is undecided until the item was searched again (FRV-1123).
--     After DEAF clicks in a row like that, or on auctions it does not know, the item's button opens it in the AH's own window
--     (FM.PurchaseDeaf)
--   * A bid on such an auction (FM.PurchaseBid, FRV-735): PlaceBid(auctionID, bid) with less than its buyout, or on one
--     without a buyout, one per click. It is no purchase: nothing is booked, the gold is bound until you are outbid or
--     win. Its answer is the AH's notification BidPlaced or your bid in the client's list of your bids; an error or none
--     leaves it undecided as a purchase. Until a newer answer lists the auction a placed one counts as bid on (FM.BidState)
--   * StartCommoditiesPurchase and PlaceBid have HasRestrictions: only from a click, never in combat. A call the game
--     blocks (ADDON_ACTION_BLOCKED) ends buying from here until /reload, or only the action key's when its press made it
--   * The quote and the answers name no item. They are ours while no other caller starts a purchase (FM.OnAHRequest
--     hears every start): then ours is let go without a cancel, which would end the other one. A success is our confirm's
--     while no other caller confirmed one since; after CONFIRM_WAIT seconds without an answer for LATE_ANSWER more, and only
--     while none was even started (FRV-1039)
--   * What an earlier commodity purchase left open holds the next one back by time, and the hold says how long (FRV-1041). It
--     ends as soon as the outcome shows: its answer, your gold less by exactly the quote (bought), or the item's list asked for
--     after the confirm with your gold still there (not bought). One the client dropped (AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED)
--     was never asked: nothing waits for it
--   * No purchase is started while the client keeps the message of your last click (FM.AHClickWaits, scan/AHClicks.lua): it
--     keeps one, and this call would drop it
--   * What was just bought leaves the listings shown before the next search says so (FM.PurchaseView)
--   * The purchase log hears a commodity's confirm and its answer by itself (trade/Cost.lua), scan/Search.lua a PlaceBid. Only
--     a confirm that ends without its answer is told to it (ConfirmOver): the next answer is then the next purchase's
--     R.buyLog keeps the last LOG_MAX attempts for looking into a problem (the units, the total shown, the quote, the
--     auction IDs), not for any number
-- A caller gives a table { key, owner, on, ... } and gets it back in on(purchase): stage = "quote", "click", "confirm" or
-- "bid" while it runs; result once it ended (RESULTS below).

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local next = next
local string_find = string.find
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove

local QUOTE_WAIT = 5     -- seconds for the server's quote
local QUOTE_HOLD = 30    -- a purchase given up before its quote came: no new one until it comes or this passed
local CLICK_WAIT = 10    -- how long a quote waits for the second click when the client does not tell how long it lasts
local CLICK_GUARD = 0.5  -- a new total shows this long before a click may take it
local CONFIRM_WAIT = 15  -- seconds for the answer to a confirm
local LATE_ANSWER = 30   -- no new purchase this long after a confirm without an answer: its late one could be taken for it
local LATE_HOLD = 60     -- an auction's late answer is heard this long
local BID_WAIT = 10      -- seconds for the answer to a PlaceBid
local SETTLE = 1         -- a search sent this long after a PlaceBid finds the list as it left it (measured purchases were
                         -- answered in 0.22 to 0.99 s, FRV-1035)
local PAID_WAIT = 2      -- your gold is less by the price: this long for the purchase's own answer, then that counts
local DEAF = 2           -- so many clicks in a row that a new search did not help: no more of the item until you ask for it again
local GHOST_FAILS = 2    -- "Item not found" this often for an auction the list goes on showing: Buy goes on to the next one
local TAKEN_KEPT = 20    -- the last purchases of an item kept for the lists asked for before them
local LOG_MAX = 100      -- R.buyLog keeps this many lines
local LOG_ROWS = 12      -- the auctions of an answer a log line keeps
local NOT_FOUND, DATABASE_ERROR = 4, 10 -- Enum.AuctionHouseError.ItemNotFound, DatabaseError
local BID_PLACED = 0     -- Enum.AuctionHouseNotification.BidPlaced
local BIDS_READ = 200    -- of the client's list of your bids

-- result of a purchase that ended:
--   "bought"
--   bid: "placed"; "gone", "refused", "noanswer", ... as an auction
--   commodity: "dearer" (above Up to), "gold", "noquote", "stray" (not this purchase's quote), "unavailable", "expired"
--     (no second click in time), "failed" (the server refused the confirm), "other" (another purchase took its place),
--     "dropped" (the client dropped the call: nothing was asked); after "noanswer" once it is clear "bought" or "lost" (not bought),
--     "left" (dearer than shown, and its row is not the one you see any more)
--   auction, bid: "dropped" (the AH dropped the request): nothing was asked;
--     "nottaken" with p.known (the client ignored the call on an auction it knows): nothing was asked, click again;
--     undecided: "gone" (ItemNotFound), "refused" (another error, detail = its number), "noanswer", "nottaken" (the client
--     did not take the call: nothing was asked, and a new search of the item comes first), "unknown" (the client does not
--     know the auction: no call was made, a new search comes first); one of these gets a
--     second result once it is clear (p.first = the undecided one): "bought", "placed", "again" (a newer answer still
--     lists it), "lost" (a newer answer does not; p.sure: and your gold is still there)
--   both: "noanswer", "combat", "closed", "stopped" (you chose something else), "blocked", "error"

-- pending = the purchase on its way; calling = the call on the stack; late = a commodity whose confirm got no answer
-- ({ p, at }; read with Late), p.other: the next answer may be another caller's; lost = the last one that ended "lost" ({ p, at }), until
-- another is started; bids[auctionID] = an auction's purchase that ended without its own answer; quoteHold = until when a late
-- quote may come; tried[auctionID] = { p, key, bonus, how, at, fails }: a PlaceBid on it that did not end with it, how
-- "gone", "refused", "noanswer", "nottaken" or "unknown" while undecided (an answer decides whose search went out at at or later,
-- GetTime), then "again"; fails: how often the server did not find it; bought[auctionID] =
-- { n (auctions bought of the row), listed (its quantity then), at (GetTime of the last) }; taken[key] = { info, n }: the units of a commodity
-- bought since the answer info; bidOn[auctionID] = { key, bonus, at }: your bid on it was placed at at, and no newer answer
-- came yet; version counts the changes of the last four; watch[key]: the next answer's auction IDs go into the log; gold =
-- your gold at the last PlaceBid or change of it; owed = the purchases and bids whose own answer came before their gold
-- left, each { amount, at }; deaf[key] = the clicks in a row the client did not take or on auctions it did not know;
-- ignored[key] = the clicks in a row it ignored although it knew the auction; otherBuy = when a purchase that
-- is no PlaceBid of ours was asked and your gold did not change yet
local P = { pending = nil, calling = nil, late = nil, quoteHold = 0, blocked = false, tried = {}, bought = {}, taken = {},
    bids = {}, bidOn = {}, version = 0, watch = {}, id = 0, gold = nil, owed = {}, deaf = {}, ignored = {}, otherBuy = nil }
FM.purchase = P -- for the tests

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

-- Your gold, nil when the client does not tell
function FM.PlayerGold()
    local money = GetMoney and GetMoney()
    return IsNumber(money) and money or nil
end

local function InCombat()
    local yes = InCombatLockdown and InCombatLockdown()
    return yes and not FM.IsSecret(yes) and true or false
end

local function BlizzardBuying()
    return FM.BlizzardBuying ~= nil and FM.BlizzardBuying()
end

---------------------------------------------------------------- the log

local function AddLine(line)
    local r = FM.R and FM.R()
    if type(r) ~= "table" then return end
    if type(r.buyLog) ~= "table" then r.buyLog = {} end
    local log = r.buyLog
    log[#log + 1] = line
    while #log > LOG_MAX do table_remove(log, 1) end
end

local function Num(v)
    return IsNumber(v) and tostring(math_floor(v)) or ""
end

local function Ms(from, to)
    return from and to and tostring(math_floor((to - from) * 1000 + 0.5)) or ""
end

-- "<time>,c,<key>,<units>,<total shown>,<cap>,<quote>,<its unit price>,<result>,<ms to the quote>,<ms from the confirm>" or
-- "<time>,i,<key>,<auction ID>,<buyout>,<auctions in its row>,<result>,<error>,<ms>", a bid
-- "<time>,b,<key>,<auction ID>,<bid>,<lowest bid>,<buyout>,<result>,<error>,<ms>"; both end with what the client's item list
-- was at the click (FM.ListLog, FRV-1123): the seconds since the item's own last search, the item searched last, the seconds
-- since the last deep scan, whether the client knew the auction. Each of the three ends with what the client had loaded right
-- before the call (FM.ItemReadings, FRV-1266): <cached>,<keyinfo>,<named>,<updates>,<asked>
local function LogEnd(p)
    local now = GetTime()
    if p.kind == "c" then
        AddLine(table_concat({ Num(FM.Now()), "c", p.key, Num(p.units), Num(p.shown), Num(p.cap), Num(p.quote), Num(p.unit),
            p.result, Ms(p.at, p.quoteAt), Ms(p.confirmAt, now), p.readings }, ","))
    elseif p.bid then
        AddLine(table_concat({ Num(FM.Now()), "b", p.key, Num(p.auctionID), Num(p.bid), Num(p.minBid), Num(p.buyout), p.result,
            Num(p.detail), Ms(p.at, now), p.list, p.readings }, ","))
    else
        AddLine(table_concat({ Num(FM.Now()), "i", p.key, Num(p.auctionID), Num(p.buyout), Num(p.listed), p.result,
            Num(p.detail), Ms(p.at, now), p.list, p.readings }, ","))
        if not p.first then P.watch[p.key] = true end -- (the answer that decided it is in the log already)
    end
end

-- The next answer of an item after a PlaceBid of it ended: "<time>,l,<key>,<auction ID>:<buyout>:<auctions>/...", the
-- cheapest LOG_ROWS of others. It tells whether a refused auction stays listed and which ID the rest of a row gets
function FM.PurchaseListed(key)
    if not P.watch[key] then return end
    local live, part = FM.live and FM.live[key], FM.livePartial and FM.livePartial[key]
    local e = part and (not live or part.t > live.t) and part or live
    if type(e) ~= "table" or type(e.list) ~= "table" then return end
    P.watch[key] = nil
    local parts = {}
    for _, a in ipairs(e.list) do
        if not a.own and #parts < LOG_ROWS then parts[#parts + 1] = Num(a.auctionID) .. ":" .. Num(a.unit) .. ":" .. Num(a.qty) end
    end
    AddLine(table_concat({ Num(FM.Now()), "l", key, table_concat(parts, "/") }, ","))
end

---------------------------------------------------------------- the rules

-- The most units of a purchase may cost while every one of them can be at or under upTo: what they cost when the server
-- takes the dearest listings at or under it (FM.SnipeCap, FRV-612); nil without an upTo (any price)
function FM.PurchaseCap(ladder, units, upTo)
    if not upTo then return nil end
    local rows = {}
    for _, level in ipairs(type(ladder) == "table" and ladder or {}) do
        if level[1] > upTo then break end
        rows[#rows + 1] = level
    end
    if not (rows[1] and FM.SnipeCap) then return upTo * units end
    return math_min(upTo * units, FM.SnipeCap(rows, units))
end

-- What to do with a quote (its unit price and total) of the purchase p ({ units, shown, cap, upTo }) with this gold:
--   "confirm"   at or under the total shown: bought at once
--   "click"     dearer, but every unit can be at or under Up to: your second click buys at the new total
--   nil, why    "stray": not this purchase's (the unit price is the total divided by the units, rounded down);
--               "dearer": units above Up to are in it (a total of one price for all units at or under Up to is none,
--               FRV-620: the AH's list lags behind what the server sells); "gold"; "noquote": no readable number
function FM.PurchaseJudge(p, unit, total, gold)
    if not (IsNumber(unit) and IsNumber(total) and unit > 0 and total > 0) then return nil, "noquote" end
    if math_floor(total / p.units) ~= math_floor(unit) then return nil, "stray" end
    if p.upTo and total > (p.cap or p.upTo * p.units) and not (total == unit * p.units and unit <= p.upTo) then
        return nil, "dearer"
    end
    if gold and total > gold then return nil, "gold" end
    if total <= p.shown then return "confirm" end
    return "click"
end

---------------------------------------------------------------- one at a time

-- The purchase on its way (nil without one)
function FM.PurchasePending()
    return P.pending
end

-- A purchase of the Buy tab waits for the server (not for your second click): the search queue and the sniper hold their
-- next search back, which would take the confirm's turn at the AH (scan/SearchQueue.lua, scan/sniper/Search.lua). The Upgrades
-- buy window's holds neither, as before
function FM.PurchaseWaits()
    local p = P.pending
    return p ~= nil and p.owner == "buy" and p.stage ~= "click"
end

function FM.PurchaseBlocked()
    return P.blocked
end

-- A commodity's confirm ended without its own answer: in the purchase log's queue (trade/Cost.lua) the next answer belongs to
-- the next purchase first. bought (your gold told): logged now. asked false: the client dropped it, no answer can come
local function ConfirmOver(p, bought, asked)
    local sent = FM.ConfirmSent and p.confirmAt and FM.ConfirmSent(tostring(p.itemID), p.confirmAt)
    if not sent or sent.over then return end
    sent.over = true
    if bought or asked == false then sent.total, sent.wait = nil, nil end -- (an answer after all logs nothing more)
    if not bought then return end
    FM.LogPurchase(sent.key, sent.qty, p.quote)
    if FM.SnipeFollowShown then
        local ok, err = pcall(FM.SnipeFollowShown, sent.key) -- (as trade/Cost.lua does after an answer)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- The commodity whose confirm got no answer, for LATE_ANSWER seconds
local function Late()
    local late = P.late
    if late and GetTime() - late.at >= LATE_ANSWER then
        P.late = nil
        ConfirmOver(late.p)
    end
    return P.late
end

-- A commodity purchase from here is at its confirm, or one whose answer is late: the next answer is its own (the
-- sniper's handlers leave it)
function FM.PurchaseAnswers()
    local p = P.pending
    if p and p.kind == "c" then return p.stage == "confirm" and not p.other end
    local late = Late()
    return late ~= nil and not late.p.other
end

-- What is left of an earlier commodity purchase from here that keeps the next one waiting, and for how long at most
local function Leftover()
    local why, left
    if Late() then
        why, left = "the answer to an earlier purchase is late", LATE_ANSWER - (GetTime() - P.late.at)
    elseif GetTime() < P.quoteHold then
        why, left = "the price of a cancelled purchase may still come", P.quoteHold - GetTime()
    end
    return why and string_format("%s, at most %d s more", why, math_ceil(left)) or nil
end

-- Why the sniper may start none now because of the Buy tab (nil = it may)
function FM.PurchaseHoldsSniper()
    local p = P.pending
    if p and p.owner == "buy" then return "a purchase of the Buying tab waits for its answer" end
    return Leftover()
end

-- Why the Buy tab may start none now (nil = it may): one from here, the sniper's, Blizzard's buy window
function FM.PurchaseHeld()
    if P.blocked then return "the game blocked a purchase of this AddOn" end
    if P.pending then return "another purchase waits for its answer" end
    return Leftover() or (FM.SnipeBusyReason and FM.SnipeBusyReason()) or nil
end

---------------------------------------------------------------- the steps

local function Tell(p)
    if not p.on then return end
    local ok, err = pcall(p.on, p)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- a PlaceBid's results that say nothing for sure ("nottaken" only without p.known), and those of a click nothing was asked by
local UNDECIDED = { gone = true, refused = true, noanswer = true, nottaken = true, unknown = true }
local UNASKED = { nottaken = true, unknown = true }

-- The variant of the listing of p: its bonus IDs, nil when it has none or nobody told
local function VariantOf(p)
    local bonus = p.variant or p.bonus
    return bonus ~= "" and bonus or nil
end

local function Ended(p, result, detail)
    if P.pending == p then P.pending = nil end
    if UNDECIDED[p.result] and p.kind == "i" then p.first = p.result end
    local ignored = result == "nottaken" and p.known == true -- (nothing to find out: the next click tries it again)
    p.result, p.detail = result, detail or p.detail
    FM.RecordWait(p.bid and "bid" or "buy", result, p.key, p.auctionID, detail)
    if p.kind == "i" then
        local was = P.tried[p.auctionID]
        if ignored then
            P.ignored[p.key] = (P.ignored[p.key] or 0) + 1
        elseif UNASKED[result] then
            P.deaf[p.key] = (P.deaf[p.key] or 0) + 1
        elseif not (result == "dropped" or UNASKED[p.first] and (result == "again" or result == "lost")) then
            P.deaf[p.key], P.ignored[p.key] = nil, nil -- (the client took this one)
        end
        if result == "unknown" then
            -- (no call was made: any list newer than the last purchase of its row tells)
            local bought = P.bought[p.auctionID]
            P.tried[p.auctionID] = { p = p, key = p.key, bonus = VariantOf(p), how = result, at = bought and bought.at or GetTime(),
                fails = was and was.fails or 0 }
        elseif UNDECIDED[result] and not ignored then
            -- the wait for its answer is over by now, or an error came maybe before it: the server may still be at it. A call
            -- that never went out needs no such time, unless its row has another auction a second click would buy
            local at = result == "nottaken" and (p.listed or 1) <= 1 and GetTime() or math_max(GetTime(), p.at + SETTLE)
            P.tried[p.auctionID] = { p = p, key = p.key, bonus = VariantOf(p), how = result, at = at,
                fails = (was and was.fails or 0) + (result == "gone" and 1 or 0) }
        elseif result == "again" and p.first ~= "unknown" and was then
            was.how = result
        elseif result == "bought" or result == "placed" or result == "lost" or result == "again" then
            P.tried[p.auctionID] = nil
        end
        if result == "bought" or result == "placed" then
            if P.bids[p.auctionID] == p then P.bids[p.auctionID] = nil end
            if p.amount and not (p.paid or p.unclear) then P.owed[#P.owed + 1] = { amount = p.amount, at = GetTime() } end
        end
        if result == "placed" then P.bidOn[p.auctionID] = { key = p.key, bonus = VariantOf(p), at = GetTime(), plain = p.variant == "" } end
        if result == "bought" then
            local bought, listed = P.bought[p.auctionID], p.listed or 1
            P.bought[p.auctionID] = { n = (bought and bought.listed == listed and bought.n or 0) + 1, listed = listed,
                at = GetTime() }
        end
        P.version = P.version + 1
    end
    if result == "bought" and p.kind == "c" and p.quote and not (p.paid or p.unclear) then
        P.owed[#P.owed + 1] = { amount = p.quote, at = GetTime() }
    end
    if result == "bought" and p.kind == "c" and p.info then
        local list = P.taken[p.key] or {}
        P.taken[p.key] = list
        list[#list + 1] = { at = GetTime(), n = p.units }
        if #list > TAKEN_KEPT then table.remove(list, 1) end
        P.version = P.version + 1
    end
    LogEnd(p)
    Tell(p)
end

-- Ends a commodity purchase that is not confirmed: the server's quote is given back
local function Cancel(p, result)
    if p.stage == "confirm" then ConfirmOver(p, false, result ~= "dropped" and result ~= "error" and result ~= "blocked") end
    if not p.answered or result == "stray" then P.quoteHold = GetTime() + QUOTE_HOLD end
    local ah = C_AuctionHouse
    if ah and ah.CancelCommoditiesPurchase then pcall(ah.CancelCommoditiesPurchase) end
    Ended(p, result)
end

-- Another caller's purchase took its place at the server: no cancel, which would end that one
local function LetGo(p)
    if not p.answered then P.quoteHold = GetTime() + QUOTE_HOLD end
    Ended(p, "other")
end

-- fn after seconds, when the purchase is still on its way at that stage
local function After(seconds, p, stage, fn)
    C_Timer.After(seconds, function()
        if P.pending == p and p.stage == stage then fn(p) end
    end)
end

-- A purchase call: while it runs, a block is ours (OnBlocked)
local function Call(which, fn, ...)
    P.calling = which
    local ok = pcall(fn, ...)
    P.calling = nil
    return ok
end

local function Begin(p, kind, stage)
    P.id = P.id + 1
    p.id, p.kind, p.stage, p.at, p.result = P.id, kind, stage, GetTime(), nil
    p.took, p.paid, p.unclear, p.mark = nil, nil, nil, FM.AHTrafficMark and FM.AHTrafficMark() or nil
    P.pending = p
    FM.RecordWait(p.bid and "bid" or "buy", "begin", p.key, p.auctionID)
end

-- Whether the last DEAF clicks for auctions of the item came to nothing although it was searched again: another one would do as
-- little (FRV-1123)
function FM.PurchaseDeaf(key)
    return (P.deaf[key] or 0) >= DEAF
end

-- How many clicks in a row the client ignored for auctions of the item it knows (FRV-1265)
function FM.PurchaseIgnored(key)
    return P.ignored[key] or 0
end

-- You asked for the item (nil: for another one) again: a click may be tried
function FM.PurchaseHear(key)
    if key then P.deaf[key], P.ignored[key] = nil, nil else P.deaf, P.ignored = {}, {} end
end

-- The PlaceBid of an item whose outcome is not known yet: { p, how = "gone", "refused", "noanswer", "nottaken"
-- or "unknown", at (GetTime: a search from then on tells) }, nil without one. Nothing else of the item is bought meanwhile: it may be yours already
function FM.PurchaseUndecided(key)
    for _, m in pairs(P.tried) do
        if m.key == key and UNDECIDED[m.how] then return m end
    end
    return nil
end

-- The start of a commodity's purchase the client dropped: no price comes, for the sniper neither
local function NotStarted(p)
    if FM.SnipeForeignOver then FM.SnipeForeignOver() end
    Ended(p, "dropped")
end

local function MayStart(p)
    if P.pending or P.blocked or not FM.ahOpen or InCombat() then return false end
    if FM.PurchaseUndecided(p.key) or FM.AHClickWaits and FM.AHClickWaits() then return false end
    return p.owner ~= "buy" or FM.PurchaseHeld() == nil
end

local function Confirm(p)
    p.stage, p.confirmAt, p.gold = "confirm", GetTime(), FM.PlayerGold()
    P.gold = P.gold or p.gold
    p.took, p.mark = nil, FM.AHTrafficMark and FM.AHTrafficMark() or nil
    local ok = Call("confirm", C_AuctionHouse.ConfirmCommoditiesPurchase, p.itemID, p.units)
    if p.result then return end -- it ended during the call
    if not ok then return Cancel(p, "error") end
    if p.took == "dropped" then return Cancel(p, "dropped") end
    After(CONFIRM_WAIT, p, "confirm", function()
        if p.paid then -- (its gold left in the last PAID_WAIT seconds: bought, FRV-1194)
            ConfirmOver(p, true)
            return Ended(p, "bought")
        end
        P.late = { p = p, at = GetTime() }
        C_Timer.After(LATE_ANSWER + 0.1, Late) -- (its time is over also when nobody looks)
        Ended(p, "noanswer")
    end)
    Tell(p)
end

-- The quote waits for the second click: given up when it runs out
local function WatchQuote(p)
    After(0.5, p, "click", function()
        local ah = C_AuctionHouse
        local left = ah and ah.GetQuoteDurationRemaining and ah.GetQuoteDurationRemaining()
        if IsNumber(left) and left <= 0 or not IsNumber(left) and GetTime() - p.quoteAt >= CLICK_WAIT then
            return Cancel(p, "expired")
        end
        WatchQuote(p)
    end)
end

-- Buys units of a commodity, from a click: p = { key, itemID, units, shown (the total the click was made on), cap
-- (FM.PurchaseCap), upTo, info (the price info shown), owner, on }. true when the call went out
function FM.PurchaseCommodity(p)
    local ah = C_AuctionHouse
    if not (MayStart(p) and ah and ah.StartCommoditiesPurchase and ah.ConfirmCommoditiesPurchase) then return false end
    if not (IsNumber(p.itemID) and IsNumber(p.units) and p.units >= 1 and IsNumber(p.shown)) then return false end
    p.readings = FM.ItemReadings and FM.ItemReadings(p.itemID) or nil
    Begin(p, "c", "quote")
    local ok = Call("start", ah.StartCommoditiesPurchase, p.itemID, p.units)
    if p.result then return p.result ~= "blocked" end -- it ended during the call
    if not ok then
        Ended(p, "error")
        return false
    end
    if p.took == "dropped" then
        NotStarted(p)
        return true
    end
    if p.stage == "quote" then
        After(QUOTE_WAIT, p, "quote", function() Cancel(p, "noquote") end)
        Tell(p)
    end
    return true
end

-- Whether the purchase on its way takes your second click now: its total showed for CLICK_GUARD seconds, so a click meant
-- for the first total never accepts the new one
function FM.PurchaseReady()
    local p = P.pending
    return p ~= nil and p.stage == "click" and GetTime() - p.clickAt >= CLICK_GUARD
end

-- The second click: the quote that waits for it is confirmed. true when the call went out
function FM.PurchaseConfirm()
    local p = P.pending
    if not (p and p.kind == "c" and FM.PurchaseReady()) then return false end
    local ah = C_AuctionHouse
    local left = ah.GetQuoteDurationRemaining and ah.GetQuoteDurationRemaining()
    local gold = FM.PlayerGold()
    if BlizzardBuying() then
        LetGo(p)
    elseif InCombat() then
        Cancel(p, "combat")
    elseif IsNumber(left) and left <= 0 then
        Cancel(p, "expired")
    elseif gold and p.quote > gold then
        Cancel(p, "gold")
    else
        Confirm(p)
        return p.result ~= "blocked" and p.result ~= "error"
    end
    return false
end

-- The quote that waits for the second click is given up (another row chosen, the tab hidden: "stopped"; result "left": that
-- happened before the quote came). One still on its way goes on: at the total shown it is what you clicked
function FM.PurchaseStop(result)
    local p = P.pending
    if p and p.stage == "click" then Cancel(p, result or "stopped") end
end

-- How many purchase calls went out this session, whoever made them
local function BuyCalls()
    return FM.AHTrafficCount and FM.AHTrafficCount("buy") or 0
end

-- The request never reached the AH. (Its own answer is still heard, should one come)
local function NotAsked(p, result)
    P.bids[p.auctionID] = p
    if FM.AHBidAnswered then FM.AHBidAnswered() end
    Ended(p, result)
end

-- Whether the own answer of a PlaceBid that ended without it still counts: for LATE_HOLD seconds, and while it is undecided
local function Heard(p)
    local m = P.tried[p.auctionID]
    return GetTime() - p.at <= LATE_HOLD or (m ~= nil and m.p == p and UNDECIDED[m.how] == true)
end

-- What the auction of p costs was taken from your gold: it counts as its answer
local function PaidFor(p)
    p.paid = true
    P.bids[p.auctionID] = nil
    if FM.AHBidAnswered then FM.AHBidAnswered() end
    if not p.bid and FM.BookBuyout then FM.BookBuyout(p.auctionID) end
    Ended(p, p.bid and "placed" or "bought")
end

-- Whether gold that left was that of a purchase whose own answer came before it: each is taken off once, one that left
-- with more in one go too
local function Owed(spent)
    for i = #P.owed, 1, -1 do
        if GetTime() - P.owed[i].at >= BID_WAIT then table_remove(P.owed, i) end
    end
    for i, owed in ipairs(P.owed) do
        if owed.amount == spent then
            table_remove(P.owed, i)
            return true
        end
    end
    for i = #P.owed, 1, -1 do
        if P.owed[i].amount < spent then table_remove(P.owed, i) end
    end
    return false
end

-- Your gold went down while a commodity's confirm waits for its answer, or while that is late: less by exactly the quote,
-- it was bought. Whether it was; other gold that left makes yours no witness of it any more
local function CommodityPaid(spent)
    local late, p = Late(), P.pending
    if not (p and p.kind == "c" and p.stage == "confirm") then p = late and late.p or nil end
    if not p or p.other or p.paid then return false end
    if spent ~= p.quote then
        p.unclear = true
        return false
    end
    p.paid = true
    if p == P.pending then
        After(PAID_WAIT, p, "confirm", function()
            ConfirmOver(p, true)
            Ended(p, "bought")
        end)
    else
        P.late = nil
        ConfirmOver(p, true)
        Ended(p, "bought")
    end
    return true
end

-- Your gold changed: less by exactly what one PlaceBid costs, it was taken, when nothing else can have cost that: no other
-- one of the same price without an answer, no purchase of another caller since or just before (p.buys), and for one that
-- ended before, at the AH and within LATE_HOLD. Else that gold tells nothing, also not that you did not buy (p.unclear)
local function GoldChanged()
    local now, was = FM.PlayerGold(), P.gold
    P.gold = now
    local spent = now and was and was - now or 0
    if spent <= 0 then return end
    P.otherBuy = nil
    if Owed(spent) then return end
    local open, exact = {}, {}
    local function Open(p)
        if p.paid or p.amount > spent then return end
        open[#open + 1] = p
        if p.amount == spent then exact[#exact + 1] = p end
    end
    local pending = P.pending and P.pending.kind == "i" and P.pending or nil
    if pending then Open(pending) end
    for id, late in pairs(P.bids) do
        if Heard(late) and not (pending and pending.auctionID == id) then Open(late) end
    end
    local p = exact[1]
    if p and not exact[2] and p.buys == BuyCalls() then
        if p == pending then
            p.paid = true
            return After(PAID_WAIT, p, "bid", PaidFor)
        elseif FM.ahOpen and GetTime() - p.at <= LATE_HOLD then
            return PaidFor(p)
        end
    end
    if not p and CommodityPaid(spent) then return end
    for _, one in ipairs(open) do one.unclear = true end
end
FM.On("PLAYER_MONEY", GoldChanged)

-- The PlaceBid of a purchase or a bid
local function PlaceBid(p, amount)
    GoldChanged() -- (gold that left before the call and was not told yet)
    Begin(p, "i", "bid")
    p.list = FM.ListLog and FM.ListLog(p.key, p.auctionID) or nil
    p.amount, p.first, p.detail = amount, nil, nil
    p.known, p.readings = nil, nil
    if FM.AuctionReadings then p.known, p.readings = FM.AuctionReadings(p.key, p.auctionID, p.variant or p.bonus) end
    if p.known == false then -- (a call would do nothing, FRV-1265)
        Ended(p, "unknown")
        return false
    end
    -- the client tells what it does with a request while the call runs (the throttle events): one it did before tells that
    -- it does
    local mark = p.mark
    local ok = Call("bid", C_AuctionHouse.PlaceBid, p.auctionID, amount)
    -- (nil: the gold of a purchase asked just before may leave now)
    p.buys = not (P.otherBuy and GetTime() - P.otherBuy < BID_WAIT) and BuyCalls() or nil
    if p.result then return p.result ~= "blocked" end -- it ended during the call
    if not ok then
        Ended(p, "error")
        return false
    end
    if p.took == "dropped" then
        NotAsked(p, "dropped")
        return true
    end
    if not p.took and mark and mark.events > 0 then
        After(0, p, "bid", function()
            if not p.took then NotAsked(p, "nottaken") end
        end)
    end
    After(BID_WAIT, p, "bid", function()
        if p.paid then return PaidFor(p) end
        P.bids[p.auctionID] = p -- its late answer is still heard
        Ended(p, "noanswer")
    end)
    Tell(p)
    return true
end

-- Buys one auction of an item sold per auction, from a click: p = { key, auctionID, buyout (the price of one), listed (the
-- auctions its row groups), variant (the listing's bonus IDs, else bonus), owner, on }. true when the call went out
function FM.PurchaseAuction(p)
    local ah = C_AuctionHouse
    if not (MayStart(p) and ah and ah.PlaceBid and IsNumber(p.auctionID) and IsNumber(p.buyout) and p.buyout > 0) then
        return false
    end
    return PlaceBid(p, p.buyout)
end

-- Bids on one auction, from a click: p = { key, auctionID, bid, minBid (the lowest that counts), buyout (nil without one),
-- variant, owner, on }. true when the call went out
function FM.PurchaseBid(p)
    local ah = C_AuctionHouse
    if not (MayStart(p) and ah and ah.PlaceBid and IsNumber(p.auctionID) and IsNumber(p.bid) and p.bid > 0) then return false end
    if p.buyout and p.bid >= p.buyout then return false end -- that would buy it
    return PlaceBid(p, p.bid)
end

---------------------------------------------------------------- the server's answers

if FM.OnAHRequest then
    FM.OnAHRequest(function(kind, call)
        local p = P.pending
        if kind == "buy" and P.calling ~= "bid" then P.otherBuy = GetTime() end
        if call == "StartCommoditiesPurchase" or call == "ConfirmCommoditiesPurchase" then P.lost = nil end
        if call == "StartCommoditiesPurchase" and P.calling ~= "start" and p and p.kind == "c" and p.stage ~= "confirm" then
            LetGo(p)
        elseif call == "ConfirmCommoditiesPurchase" and P.calling ~= "confirm" and p and p.kind == "c" then
            p.other = true -- (one only started cannot be answered as bought yet)
        elseif P.late and (call == "StartCommoditiesPurchase" or call == "ConfirmCommoditiesPurchase") and not P.calling then
            P.late.p.other = true
        end
    end)
end

FM.On("COMMODITY_PRICE_UPDATED", function(unit, total)
    local p = P.pending
    if not (p and p.kind == "c") then
        P.quoteHold = 0 -- the late quote of one given up
        return
    end
    if p.stage == "confirm" then return end
    if BlizzardBuying() then return LetGo(p) end
    local before = p.quote
    p.answered, p.quoteAt = true, GetTime()
    p.quote, p.unit = IsNumber(total) and total or nil, IsNumber(unit) and unit or nil
    if InCombat() then return Cancel(p, "combat") end
    local verdict, why = FM.PurchaseJudge(p, unit, total, FM.PlayerGold())
    if not verdict then return Cancel(p, why) end
    -- a quote that already waits for your click never confirms itself
    if verdict == "confirm" and p.stage == "quote" then return Confirm(p) end
    local first = p.stage ~= "click"
    p.stage = "click"
    if first then WatchQuote(p) end
    if first or p.quote ~= before then
        p.clickAt = GetTime()
        After(CLICK_GUARD + 0.05, p, "click", Tell) -- the button comes on
    end
    Tell(p)
end)

FM.On("COMMODITY_PRICE_UNAVAILABLE", function()
    local p = P.pending
    if not (p and p.kind == "c") then
        P.quoteHold = 0
        return
    end
    if p.stage == "confirm" then return end
    p.answered = true
    Cancel(p, "unavailable")
end)

FM.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    local p = P.pending
    if p and p.kind == "c" and p.stage == "confirm" and not p.other then return Ended(p, "bought") end
    local late = not (p and p.kind == "c") and Late()
    if late and not late.p.other then
        P.late = nil
        Ended(late.p, "bought")
    end
    -- its list and your gold said that it was not bought, and here is its answer after all: nobody asked for another since
    local lost = P.lost
    if lost and not late and GetTime() - lost.at < LATE_ANSWER then
        P.lost = nil
        local gold = FM.PlayerGold()
        lost.p.paid = gold and lost.p.gold and gold < lost.p.gold or nil -- (else its gold still leaves)
        Ended(lost.p, "bought")
    end
end)

FM.On("COMMODITY_PURCHASE_FAILED", function()
    local p = P.pending
    if p and p.kind == "c" then
        if p.stage ~= "confirm" then return Cancel(p, "failed") end
        return not p.other and Ended(p, "failed") or nil
    end
    if P.late and not P.late.p.other then P.late = nil end
end)

FM.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
    if not IsNumber(auctionID) then return end
    local p, late = P.pending, P.bids[auctionID]
    P.bids[auctionID] = nil
    if not (p and p.kind == "i" and p.auctionID == auctionID) then
        if not (late and Heard(late)) then return end
        p = late
    end
    Ended(p, p.bid and "placed" or "bought")
end)

-- What the client did with the request on its way (no event names one): the last of these events while the call runs
-- is its own. After it a DROPPED is, while it is not known as sent or when nothing else was asked since
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function()
    local p = P.pending
    if p and p.stage ~= "click" then p.took = "sent" end
end)
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", function()
    local p = P.pending
    if p and p.stage ~= "click" and p.took ~= "sent" then p.took = "queued" end
end)
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    local p = P.pending
    if not p or p.stage == "click" or p.paid then return end
    if P.calling then
        p.took = "dropped" -- (an older request may have made room for it: then QUEUED or SENT follows)
    elseif p.took ~= "sent" or p.kind == "i" and FM.AHTrafficRequests and FM.AHTrafficRequests(p.mark) == "buy:1" then
        if p.kind == "i" then return NotAsked(p, "dropped") end
        if p.stage == "confirm" then return Cancel(p, "dropped") end
        NotStarted(p)
    end
end)

-- The bid that waits for its answer, or whose answer is late; auctionID: the one the AH named, nil when it named none
local function WaitingBid(auctionID)
    local p = P.pending
    if p and p.kind == "i" then return p.bid and (auctionID == nil or auctionID == p.auctionID) and p or nil end
    local found
    for id, late in pairs(P.bids) do
        if late.bid and GetTime() - late.at <= LATE_HOLD and (auctionID == nil or auctionID == id) then
            if found then return nil end
            found = late
        end
    end
    return found
end

local function Placed(p)
    P.bids[p.auctionID] = nil
    if FM.AHBidAnswered then FM.AHBidAnswered() end
    Ended(p, "placed")
end

local function OnNotification(notification, _, auctionID)
    if not IsNumber(notification) or notification ~= BID_PLACED then return end
    local id = IsNumber(auctionID) and auctionID or nil
    local p = WaitingBid(id)
    -- one that names no auction is the waiting bid's only: after a refused or unanswered one it may be a bid you placed on
    -- Blizzard's page, or the second answer to a later bid
    if p and (id or p == P.pending) then Placed(p) end
end
FM.On("AUCTION_HOUSE_SHOW_NOTIFICATION", OnNotification)
FM.On("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", OnNotification)

-- The client's list of your bids changed: the bid on its way is in it
local function OnBids()
    local p, ah, me = WaitingBid(), C_AuctionHouse, UnitGUID and UnitGUID("player")
    if not (p and ah and ah.GetNumBids and ah.GetBidInfo) or type(me) ~= "string" or FM.IsSecret(me) then return end
    local ok, n = pcall(ah.GetNumBids)
    for i = 1, ok and IsNumber(n) and math_min(n, BIDS_READ) or 0 do
        local read, info = pcall(ah.GetBidInfo, i)
        if read and type(info) == "table" and not FM.IsSecret(info.auctionID) and info.auctionID == p.auctionID
            and not FM.IsSecret(info.bidder) and info.bidder == me and IsNumber(info.bidAmount) and info.bidAmount >= p.bid then
            return Placed(p)
        end
    end
end
FM.On("BIDS_UPDATED", OnBids)
FM.On("BID_ADDED", OnBids)

-- The error names no auction: while a PlaceBid waits it ends the wait, as in Blizzard's own buyout popup, but it may be
-- another action's, so it leaves the auction undecided (P.tried). DatabaseError is not heard: it also answers a cancelled
-- commodity purchase, the sniper's (FRV-617); nor is any once your gold paid for the auction
FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    local p = P.pending
    if not (p and p.kind == "i") or p.paid or not IsNumber(err) or err == DATABASE_ERROR then return end
    P.bids[p.auctionID] = p -- its own answer is still heard
    if p.bid and FM.AHBidAnswered then FM.AHBidAnswered() end
    if err == NOT_FOUND then return Ended(p, "gone", err) end
    Ended(p, "refused", err)
end)

local CALLS = { quote = "StartCommoditiesPurchase", confirm = "ConfirmCommoditiesPurchase", bid = "PlaceBid" }

-- The game blocked a purchase call of this AddOn: ours when it runs now, or names the call the purchase waits on
local function OnBlocked(addon, func)
    if addon ~= FM.ADDON_FULL_NAME then return end
    local p = P.pending
    local call = p and CALLS[p.stage]
    if not (P.calling or (call and type(func) == "string" and string_find(func, call, 1, true))) then return end
    -- a press of the action key: the key goes off (ui/ah/ActionKey.lua), a click still buys (FRV-505)
    if not (FM.AHKeyBlocked and FM.AHKeyBlocked(func)) then P.blocked = true end
    if not p then return end
    if p.kind == "c" then
        p.answered = true -- no quote can come of a start that was blocked
        Cancel(p, "blocked")
    else
        Ended(p, "blocked")
    end
end
FM.On("ADDON_ACTION_BLOCKED", OnBlocked)
FM.On("ADDON_ACTION_FORBIDDEN", OnBlocked)

-- A call of ours is being blocked, not the sniper's (its handler would stop the sniping)
function FM.PurchaseCalling()
    return P.calling ~= nil or (P.pending ~= nil and P.pending.kind == "c")
end

local function GiveUp(result)
    local p = P.pending
    if p and p.kind == "c" and p.stage ~= "confirm" then Cancel(p, result) end
end
FM.On("PLAYER_REGEN_DISABLED", function() GiveUp("combat") end)
FM.On("AUCTION_HOUSE_CLOSED", function()
    GiveUp("closed")
    P.quoteHold = 0 -- no quote follows a closed AH
    -- the next visit starts without the failed tries; one still undecided waits for its answer or a newer list, one whose
    -- late answer can still come stays the next one
    for id, m in pairs(P.tried) do
        if m.how == "again" and not FM.PurchaseAgain(id) then P.tried[id] = nil end
    end
    P.deaf, P.ignored = {}, {}
    P.version = P.version + 1
end)

---------------------------------------------------------------- what a newer answer decides

-- The item's newest answer: of the variant bonus, or (nil) of the whole item; a first batch is newer than the full one
-- beside it, which ends it (scan/Search.lua)
local function NewestAnswer(key, bonus)
    local live = FM.live and FM.live[key]
    if bonus then return type(live) == "table" and live.kind == "i" and live or FM.liveVariant and FM.liveVariant[key] or nil end
    local part = FM.livePartial and FM.livePartial[key]
    if part and (not live or part.t >= live.t) then return part end
    return live
end

-- Whether an answer tells that an auction it does not show is not listed: a first batch shows every listing under upTo only
local function Covers(answer, p)
    return not answer.partial or IsNumber(p.buyout) and IsNumber(answer.upTo) and p.buyout < answer.upTo
end

-- The auction in an answer; bonus: only in the rows of that variant, which the answer is about: the others stand in the
-- item's entry from before (scan/Search.lua WithVariant)
local function Listing(answer, auctionID, bonus)
    for _, of in ipairs({ answer.list or {}, answer.bids or {} }) do
        for _, e in ipairs(of) do
            if e.auctionID == auctionID and (bonus == nil or FM.ListingBonus(e) == bonus) then return e end
        end
    end
    return nil
end

-- A commodity's confirm got no answer, and an answer to a search sent after it did: the server is past it. Your gold still
-- there, it did not buy
local function LateDecided(key, sent)
    local late = Late()
    local p = late and late.p
    if not p or p.key ~= key or p.other or p.unclear or sent < p.confirmAt + SETTLE then return end
    local gold = FM.PlayerGold()
    if not (gold and p.gold and gold >= p.gold) then return end
    P.late, P.lost = nil, { p = p, at = late.at }
    ConfirmOver(p)
    Ended(p, "lost")
end

-- An answer of the item came in (ui/buy/Frames.lua FM.BuySearched): bonus: of that variant only; sent: when its search went out
-- (GetTime; nil: now). It decides the PlaceBids that ended before without telling: still listed there, the auction was not
-- bought and can be clicked again; not listed, it is not to be had, and gold that is still there tells that you did not buy
-- it. An answer to an older search says nothing: its list was made before the purchase. Nor does a first batch that ends
-- before the auction's price; when the next one does too, your gold alone tells (p.unseen)
function FM.PurchaseSearched(key, bonus, sent)
    sent = sent or GetTime()
    LateDecided(key, sent)
    if next(P.tried) == nil and next(P.bidOn) == nil then return end
    local answer = NewestAnswer(key, bonus)
    if type(answer) ~= "table" then return end
    local ended = {}
    for id, m in pairs(P.tried) do
        if m.key == key and sent >= m.at then
            local e = Listing(answer, id, bonus)
            local told = e or bonus == nil or m.bonus == bonus or bonus == "" and m.p.variant == "" -- (one variant's answer says nothing of another's)
            if told and not e and not Covers(answer, m.p) then
                told = UNDECIDED[m.how] and m.unseen
                m.unseen = true
                m.p.unseen = told
            end
            -- (gone from a list asked for at once after a click the client did not take: its answer may still be on its way)
            if m.how == "nottaken" and not e and sent < m.p.at + SETTLE then told = nil end
            if UNDECIDED[m.how] and told then
                -- (gold that another purchase may have taken tells nothing)
                m.p.sure = P.gold ~= nil and m.p.buys == BuyCalls() and not m.p.unclear
                ended[#ended + 1] = { m.p, not e and not (m.p.unseen and m.p.sure) and "lost" or e and m.p.bid and e.myBid and "placed" or "again" }
            elseif told and not e then
                P.tried[id] = nil
                P.version = P.version + 1
            end
        end
    end
    for id, on in pairs(P.bidOn) do
        if on.key == key and sent >= on.at and (bonus == nil or on.bonus == bonus or bonus == "" and on.plain or Listing(answer, id, bonus)) then
            P.bidOn[id] = nil
            P.version = P.version + 1
        end
    end
    for _, of in ipairs(ended) do Ended(of[1], of[2]) end
end

---------------------------------------------------------------- the listings after a purchase

-- The auctions of a listing (an entry of a search answer's list: { unit, qty, own, auctionID }) that can still be bought: none
-- of yours; of one bought from, the rest of its row while the AH still shows the row as it was
-- (listed: the row's quantity, kept by an entry of a view, whose qty is that rest)
function FM.AuctionLeft(e)
    if e.own or not e.auctionID then return 0 end
    if e.listed then return e.qty end
    local was = P.bought[e.auctionID]
    if was and was.listed == e.qty then return math_max(0, e.qty - was.n) end
    return e.qty
end

-- The auctions left of the row you bought this one from, which the next list shows under another ID; nil when you bought none
function FM.AuctionRest(auctionID)
    local was = P.bought[auctionID]
    return was and was.listed - was.n or nil
end

-- What became of the last PlaceBid on an auction that did not end with it: "gone", "refused", "noanswer", "nottaken" or "unknown"
-- (undecided: Buy waits), "again" (a newer answer still lists it: it can be clicked), nil without one; second value whether it is a ghost,
-- which the server did not find GHOST_FAILS times: Buy takes it only when you click it
function FM.AuctionTried(auctionID)
    local m = auctionID and P.tried[auctionID]
    if not m then return nil, false end
    return m.how, m.how == "again" and m.fails >= GHOST_FAILS
end

-- Whether an auction's purchase had no clear answer and is still listed, and its late answer can come yet: it is bought again
-- before any other of the item. Not one the client never took: nothing was asked
function FM.PurchaseAgain(auctionID)
    local how, ghost = FM.AuctionTried(auctionID)
    if how ~= "again" or ghost then return false end
    local p = P.tried[auctionID].p
    return not p.bid and p.first ~= "nottaken" and GetTime() - p.at <= LATE_HOLD
end

-- "placed" while the listings do not show yet that you bid on the auction, else nil
function FM.BidState(auctionID)
    return auctionID and P.bidOn[auctionID] and "placed" or nil
end

-- The auctions of others without a buyout of a price info, of the row's variant (bonus; nil: any), that can be bid on
function FM.PurchaseBids(p, bonus)
    local out = {}
    for _, e in ipairs(type(p) == "table" and type(p.bids) == "table" and p.bids or {}) do
        if not e.own and e.auctionID and (bonus == nil or e.bonus == bonus) then out[#out + 1] = e end
    end
    return out
end

-- A copy of a table with some fields changed: every other reader of an answer keeps it as it came
local function Copy(from, with)
    local out = {}
    for k, v in pairs(from) do out[k] = v end
    for k, v in pairs(with or {}) do out[k] = v end
    return out
end

local function AuctionView(p)
    local list, levels, byBonus, qty, changed = {}, {}, {}, 0, false
    for _, e in ipairs(p.list) do
        local left = e.own and e.qty or FM.AuctionLeft(e)
        if e.own or not e.auctionID then
            left = e.qty
        elseif left ~= e.qty then
            changed = true
        end
        local _, ghost = FM.AuctionTried(e.auctionID)
        if left > 0 and ghost then
            -- the list shows it, the server does not find it: it counts in no price
            list[#list + 1] = Copy(e, { qty = left, listed = e.qty, ghost = true })
            changed = true
        elseif left > 0 then
            list[#list + 1] = left == e.qty and e or Copy(e, { qty = left, listed = e.qty })
            if not e.own then
                levels[e.unit] = (levels[e.unit] or 0) + left
                qty = qty + left
                if e.bonus then
                    byBonus[e.bonus] = byBonus[e.bonus] or {}
                    byBonus[e.bonus][e.unit] = (byBonus[e.bonus][e.unit] or 0) + left
                end
            end
        end
    end
    if not changed then return p end
    local bonus = {}
    for id, of in pairs(byBonus) do bonus[id] = FM.SortedLevels(of) end
    return Copy(p, { list = list, ladder = FM.SortedLevels(levels), qty = qty, bonus = bonus })
end

-- A commodity's answer less the n cheapest units of others
local function CommodityView(p, n)
    local ladder, list, left = {}, {}, n
    for _, level in ipairs(p.ladder or {}) do
        local take = math_min(left, level[2])
        left = left - take
        if level[2] > take then ladder[#ladder + 1] = { level[1], level[2] - take } end
    end
    left = n
    for _, e in ipairs(p.list or {}) do
        local take = e.own and 0 or math_min(left, e.qty)
        left = left - take
        if e.qty > take then list[#list + 1] = take == 0 and e or Copy(e, { qty = e.qty - take }) end
    end
    return Copy(p, { ladder = ladder, list = p.list and list or nil, qty = math_max(0, (p.qty or 0) - n) })
end

local views = setmetatable({}, { __mode = "k" }) -- [price info] = { version, view }

-- The price info of an item (a search answer, FM.live or FM.livePartial) without what you bought of it since, ghosts
-- (FM.AuctionTried) in its list only (ghost = true), not in its prices; the same table when nothing changed
function FM.PurchaseView(key, p)
    if type(p) ~= "table" then return p end
    -- (a list asked for after the purchase knows of it, however late one from before it is read, FRV-1040)
    local taken = P.taken[key] and p.kind ~= "i" and FM.BoughtAfter(P.taken[key], FM.AnswerSent(p)) or 0
    if taken < 1 and not (p.kind == "i" and type(p.list) == "table") then return p end
    local cached = views[p]
    if cached and cached.version == P.version then return cached.view end
    local view
    if p.kind == "i" then view = AuctionView(p) else view = CommodityView(p, taken) end
    views[p] = { version = P.version, view = view }
    return view
end

-- The auctions of others that can be bought, as the AH lists them: at or under upTo (nil: any price), of the row's variant
-- (bonus: its bonus IDs, nil: any), ghosts too. p: a price info (FM.PurchaseView)
function FM.PurchaseAuctions(p, bonus, upTo)
    local out = {}
    for _, e in ipairs(type(p) == "table" and type(p.list) == "table" and p.list or {}) do
        if FM.AuctionLeft(e) > 0 and IsNumber(e.unit) and e.unit > 0 and (not upTo or e.unit <= upTo)
            and (bonus == nil or e.bonus == bonus) then
            out[#out + 1] = e
        end
    end
    return out
end

-- The auction a click buys when you selected none: one whose late answer can still come (FM.PurchaseAgain), else the cheapest
-- of them, never a ghost nor one whose variant is still loading (FM.ListingLoads); nil without one
function FM.PurchaseNext(p, upTo, bonus)
    local first
    for _, e in ipairs(FM.PurchaseAuctions(p, bonus, upTo)) do
        if FM.PurchaseAgain(e.auctionID) then return e end
        if not e.ghost and (not first or e.unit < first.unit) and not (FM.ListingLoads and FM.ListingLoads(e)) then first = e end
    end
    return first
end
