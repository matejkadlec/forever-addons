local _, FM = ...

-- A purchase at the AH by your own click (FRV-496): the Buy tab's commodities and single auctions (ui/Buy.lua) and the
-- auctions of the Upgrades tab's buy window (ui/UpgradeBuy.lua). The sniper keeps its own steps (scan/Sniper.lua); the
-- two tell each other when a purchase waits, so only one is on its way at a time.
--   * A commodity (FM.PurchaseCommodity): StartCommoditiesPurchase(itemID, units) from the click, then the quote
--     (COMMODITY_PRICE_UPDATED) is judged (FM.PurchaseJudge): at or under the total you were shown it is confirmed at
--     once; above it, but still within your "Up to", it waits for a second click (stage "click", FM.PurchaseConfirm) as
--     long as the quote lasts (GetQuoteDurationRemaining), one that counts only once the new total showed for CLICK_GUARD
--     seconds (FM.PurchaseReady: a double click never takes it); anything else is cancelled and nothing is bought
--   * An item sold per auction (FM.PurchaseAuction): PlaceBid(auctionID, buyout), one auction per click. Its answer is
--     AUCTION_HOUSE_PURCHASE_COMPLETED of that ID, or AUCTION_HOUSE_SHOW_ERROR; ItemNotFound: the server no longer has
--     it while the AH's list may go on showing it (FRV-610), so its ID is remembered as gone for the session
--   * A bid on such an auction (FM.PurchaseBid, FRV-735): PlaceBid(auctionID, bid) with less than its buyout, or on one
--     without a buyout, one per click. It is no purchase: nothing is booked, the gold is bound until you are outbid or
--     win. Its answer is the AH's notification BidPlaced, your bid in the client's list of your bids, or
--     AUCTION_HOUSE_SHOW_ERROR. Until a newer answer lists the auction it counts as bid on (FM.BidState)
--   * StartCommoditiesPurchase and PlaceBid have HasRestrictions: only from a click, never in combat. A call the game
--     blocks (ADDON_ACTION_BLOCKED) ends buying from here until /reload, or only the action key's when its press made it
--   * The quote and the answers name no item. They are ours while no other caller starts a purchase (FM.OnAHRequest
--     hears every start): then ours is let go without a cancel, which would end the other one
--   * What was just bought and what is gone leaves the listings shown before the next search says so (FM.PurchaseView)
--   * The purchase log needs nothing from here: trade/Cost.lua hears a commodity's confirm, scan/Search.lua a PlaceBid.
--     R.buyLog keeps the last LOG_MAX attempts for looking into a problem (the units, the total shown, the quote, the
--     auction IDs), not for any number
-- A caller gives a table { key, owner, on, ... } and gets it back in on(purchase): stage = "quote", "click", "confirm" or
-- "bid" while it runs; result once it ended (RESULTS below).

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_find = string.find
local table_concat = table.concat
local table_remove = table.remove

local QUOTE_WAIT = 5     -- seconds for the server's quote
local QUOTE_HOLD = 30    -- a purchase given up before its quote came: no new one until it comes or this passed
local CLICK_WAIT = 10    -- how long a quote waits for the second click when the client does not tell how long it lasts
local CLICK_GUARD = 0.5  -- a new total shows this long before a click may take it
local CONFIRM_WAIT = 15  -- seconds for the answer to a confirm
local LATE_HOLD = 60     -- no new purchase this long after a confirm without an answer: its late one could be taken for it; an
                         -- auction's late answer is heard this long
local BID_WAIT = 10      -- seconds for the answer to a PlaceBid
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
--     "left" (dearer than shown, and its row is not the one you see any more)
--   auction: "gone" (ItemNotFound), "refused" (another error, detail = its number)
--   both: "noanswer", "combat", "closed", "stopped" (you chose something else), "blocked", "error"

-- pending = the purchase on its way; calling = the call on the stack; late = a commodity whose confirm got no answer
-- ({ p, at }); bids[auctionID] = an auction's purchase that ended without its own answer; quoteHold = until when a late
-- quote may come; gone[auctionID] = "gone" or "noanswer"; bought[auctionID] =
-- { n (auctions bought of the row), listed (its quantity then) }; taken[key] = { info, n }: the units of a commodity
-- bought since the answer info; version counts the changes of the last three; watch[key]: the next answer's auction IDs go
-- into the log; bidOn[auctionID] = { t, state }: your bid on it ended at t, "placed" or "unsure", newer than any answer up
-- to then
local P = { pending = nil, calling = nil, late = nil, quoteHold = 0, blocked = false, gone = {}, bought = {}, taken = {},
    bids = {}, bidOn = {}, version = 0, watch = {}, id = 0 }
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
-- "<time>,b,<key>,<auction ID>,<bid>,<lowest bid>,<buyout>,<result>,<error>,<ms>"
local function LogEnd(p)
    local now = GetTime()
    if p.kind == "c" then
        AddLine(table_concat({ Num(FM.Now()), "c", p.key, Num(p.units), Num(p.shown), Num(p.cap), Num(p.quote), Num(p.unit),
            p.result, Ms(p.at, p.quoteAt), Ms(p.confirmAt, now) }, ","))
    elseif p.bid then
        AddLine(table_concat({ Num(FM.Now()), "b", p.key, Num(p.auctionID), Num(p.bid), Num(p.minBid), Num(p.buyout), p.result,
            Num(p.detail), Ms(p.at, now) }, ","))
    else
        AddLine(table_concat({ Num(FM.Now()), "i", p.key, Num(p.auctionID), Num(p.buyout), Num(p.listed), p.result,
            Num(p.detail), Ms(p.at, now) }, ","))
        P.watch[p.key] = true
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
-- next search back, which would take the confirm's turn at the AH (scan/SearchQueue.lua, scan/Sniper.lua). The Upgrades
-- buy window's holds neither, as before
function FM.PurchaseWaits()
    local p = P.pending
    return p ~= nil and p.owner == "buy" and p.stage ~= "click"
end

function FM.PurchaseBlocked()
    return P.blocked
end

-- A commodity purchase from here is at its confirm, or one whose answer is late: the next answer is its own (the
-- sniper's handlers leave it)
function FM.PurchaseAnswers()
    local p = P.pending
    if p and p.kind == "c" then return p.stage == "confirm" end
    return P.late ~= nil and GetTime() - P.late.at <= LATE_HOLD
end

-- What is left of an earlier commodity purchase from here that keeps the next one waiting
local function Leftover()
    local now = GetTime()
    if P.late and now - P.late.at > LATE_HOLD then P.late = nil end
    if P.late then return "the answer to an earlier purchase is late" end
    if now < P.quoteHold then return "the price of a cancelled purchase may still come" end
    return nil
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

local function Ended(p, result, detail)
    if P.pending == p then P.pending = nil end
    p.result, p.detail = result, detail
    if result == "bought" then
        P.version = P.version + 1
        if p.kind == "i" then
            local was = P.bought[p.auctionID]
            local listed = p.listed or 1
            P.bought[p.auctionID] = { n = (was and was.listed == listed and was.n or 0) + 1, listed = listed }
            P.gone[p.auctionID] = nil -- an answer after "gone" or none at all
        elseif p.info then
            local was = P.taken[p.key]
            P.taken[p.key] = { info = p.info, n = (was and was.info == p.info and was.n or 0) + p.units }
        end
    elseif p.bid then
        -- (not taken: an answer of this second may tell already)
        P.bidOn[p.auctionID] = { t = FM.Now() - (result == "placed" and 0 or 1), state = result == "placed" and "placed" or "unsure" }
        if result == "gone" then P.gone[p.auctionID] = result end
        P.version = P.version + 1
    elseif p.kind == "i" and (result == "gone" or result == "noanswer") then
        P.gone[p.auctionID] = result
        P.version = P.version + 1
    end
    LogEnd(p)
    Tell(p)
end

-- Ends a commodity purchase that is not confirmed: the server's quote is given back
local function Cancel(p, result)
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
    P.pending = p
end

local function MayStart(p)
    if P.pending or P.blocked or not FM.ahOpen or InCombat() then return false end
    return p.owner ~= "buy" or FM.PurchaseHeld() == nil
end

local function Confirm(p)
    p.stage, p.confirmAt = "confirm", GetTime()
    local ok = Call("confirm", C_AuctionHouse.ConfirmCommoditiesPurchase, p.itemID, p.units)
    if p.result then return end -- it ended during the call
    if not ok then return Cancel(p, "error") end
    After(CONFIRM_WAIT, p, "confirm", function()
        P.late = { p = p, at = GetTime() }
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
    Begin(p, "c", "quote")
    local ok = Call("start", ah.StartCommoditiesPurchase, p.itemID, p.units)
    if p.result then return p.result ~= "blocked" end -- it ended during the call
    if not ok then
        Ended(p, "error")
        return false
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

-- The PlaceBid of a purchase or a bid
local function PlaceBid(p, amount)
    Begin(p, "i", "bid")
    local ok = Call("bid", C_AuctionHouse.PlaceBid, p.auctionID, amount)
    if p.result then return p.result ~= "blocked" end -- it ended during the call
    if not ok then
        Ended(p, "error")
        return false
    end
    After(BID_WAIT, p, "bid", function()
        P.bids[p.auctionID] = p -- its late answer is still heard
        Ended(p, "noanswer")
    end)
    Tell(p)
    return true
end

-- Buys one auction of an item sold per auction, from a click: p = { key, auctionID, buyout (the price of one), listed (the
-- auctions its row groups), owner, on }. true when the call went out
function FM.PurchaseAuction(p)
    local ah = C_AuctionHouse
    if not (MayStart(p) and ah and ah.PlaceBid and IsNumber(p.auctionID) and IsNumber(p.buyout) and p.buyout > 0) then
        return false
    end
    return PlaceBid(p, p.buyout)
end

-- Bids on one auction, from a click: p = { key, auctionID, bid, minBid (the lowest that counts), buyout (nil without one),
-- owner, on }. true when the call went out
function FM.PurchaseBid(p)
    local ah = C_AuctionHouse
    if not (MayStart(p) and ah and ah.PlaceBid and IsNumber(p.auctionID) and IsNumber(p.bid) and p.bid > 0) then return false end
    if p.buyout and p.bid >= p.buyout then return false end -- that would buy it
    return PlaceBid(p, p.bid)
end

---------------------------------------------------------------- the server's answers

if FM.OnAHRequest then
    FM.OnAHRequest(function(_, call)
        local p = P.pending
        if call == "StartCommoditiesPurchase" and P.calling ~= "start" and p and p.kind == "c" and p.stage ~= "confirm" then
            LetGo(p)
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
    if p and p.kind == "c" and p.stage == "confirm" then return Ended(p, "bought") end
    if not (p and p.kind == "c") and P.late then
        p = P.late.p
        P.late = nil
        Ended(p, "bought")
    end
end)

FM.On("COMMODITY_PURCHASE_FAILED", function()
    local p = P.pending
    if p and p.kind == "c" then
        if p.stage == "confirm" then return Ended(p, "failed") end
        return Cancel(p, "failed")
    end
    P.late = nil
end)

FM.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
    if not IsNumber(auctionID) then return end
    local p, late = P.pending, P.bids[auctionID]
    P.bids[auctionID] = nil
    if not (p and p.kind == "i" and p.auctionID == auctionID) then
        if not late or GetTime() - late.at > LATE_HOLD then return end
        p = late
    end
    Ended(p, p.bid and "placed" or "bought")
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

-- The error names no auction: while a PlaceBid waits it is taken for its answer, as Blizzard's own buyout popup does.
-- DatabaseError is not: it also answers a cancelled commodity purchase, the sniper's (FRV-617)
FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    local p = P.pending
    if not (p and p.kind == "i") or not IsNumber(err) or err == DATABASE_ERROR then return end
    P.bids[p.auctionID] = p -- the error may have been another action's: its own answer is still heard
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
end)

---------------------------------------------------------------- the listings after a purchase

-- The auctions of a listing (an entry of a search answer's list: { unit, qty, own, auctionID }) that can still be bought: none
-- of yours and of an ID that is gone; of one bought from, the rest of its row while the AH still shows the row as it was
-- (listed: the row's quantity, kept by an entry of a view, whose qty is that rest)
function FM.AuctionLeft(e)
    if e.own or not e.auctionID or P.gone[e.auctionID] then return 0 end
    if e.listed then return e.qty end
    local was = P.bought[e.auctionID]
    if was and was.listed == e.qty then return math_max(0, e.qty - was.n) end
    return e.qty
end

-- Whether a PlaceBid on the auction ended without it: the server no longer has it, or gave no answer
function FM.AuctionGone(auctionID)
    return P.gone[auctionID] ~= nil
end

-- What became of your bid on an auction that the listings from time at (a price's) do not show yet: "placed", "unsure" (no
-- answer, or refused), nil when there is none
function FM.BidState(auctionID, at)
    local on = auctionID and P.bidOn[auctionID]
    return on and at and at <= on.t and on.state or nil
end

-- The auctions of others without a buyout of a price info, of the row's variant (bonus; nil: any), that can be bid on
function FM.PurchaseBids(p, bonus)
    local out = {}
    for _, e in ipairs(type(p) == "table" and type(p.bids) == "table" and p.bids or {}) do
        if not e.own and e.auctionID and not P.gone[e.auctionID] and (bonus == nil or e.bonus == bonus) then out[#out + 1] = e end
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
        if left > 0 then
            list[#list + 1] = left == e.qty and e or Copy(e, { qty = left, listed = e.qty })
            if not e.own then
                levels[e.unit] = (levels[e.unit] or 0) + left
                qty = qty + left
                if e.bonus then
                    byBonus[e.bonus] = byBonus[e.bonus] or {}
                    byBonus[e.bonus][e.unit] = (byBonus[e.bonus][e.unit] or 0) + left
                end
            end
        elseif P.gone[e.auctionID] then
            list[#list + 1] = Copy(e, { gone = true }) -- the AH still lists it: grey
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

-- The price info of an item (a search answer, FM.live or FM.livePartial) without what you bought of it since and
-- without the auctions that are gone; the same table when nothing changed
function FM.PurchaseView(key, p)
    if type(p) ~= "table" then return p end
    local taken = P.taken[key]
    if taken and taken.info ~= p then taken = nil end -- a newer answer knows of it
    if not taken and not (p.kind == "i" and type(p.list) == "table") then return p end
    local cached = views[p]
    if cached and cached.version == P.version then return cached.view end
    local view
    if p.kind == "i" then view = AuctionView(p) else view = CommodityView(p, taken.n) end
    views[p] = { version = P.version, view = view }
    return view
end

-- The auctions of others that can be bought, as the AH lists them: at or under upTo (nil: any price), of the row's variant
-- (bonus: its bonus IDs, nil: any), never one that is gone. p: a price info (FM.PurchaseView)
function FM.PurchaseAuctions(p, bonus, upTo)
    local out = {}
    for _, e in ipairs(type(p) == "table" and type(p.list) == "table" and p.list or {}) do
        if not e.gone and FM.AuctionLeft(e) > 0 and IsNumber(e.unit) and e.unit > 0 and (not upTo or e.unit <= upTo)
            and (bonus == nil or e.bonus == bonus) then
            out[#out + 1] = e
        end
    end
    return out
end

-- The auction a click buys when you selected none: the cheapest of them; nil without one
function FM.PurchaseNext(p, upTo, bonus)
    local first
    for _, e in ipairs(FM.PurchaseAuctions(p, bonus, upTo)) do
        if not first or e.unit < first.unit then first = e end
    end
    return first
end
