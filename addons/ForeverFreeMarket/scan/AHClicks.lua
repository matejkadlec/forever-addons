local _, FM = ...

-- What the client does with the call of your click at the Auction House (FRV-1041): a purchase, a bid, a post, a cancel. The
-- client tells it with the throttle's events, which come while the call runs (docs/forever-api-notes.md, Throttle):
--   * MESSAGE_SENT: it is on its way. MESSAGE_QUEUED: the throttle is busy, the client keeps the message and sends it in its
--     turn. It keeps one: a second call drops the first (MESSAGE_DROPPED). So while a click's call waits (FM.AHClickWaits), no
--     other click of ours calls: it says FM.AH_LAST_CLICK instead. Every caller's call counts, Blizzard's window too
--   * none of them: the client did not take the call, nothing was asked (FM.AHCallTaken)
-- A purchase's own part of this is in trade/Purchase.lua. Loaded after scan/AHTraffic.lua, which hears the calls.
-- R.clickLog keeps the last CLICKS_KEPT clicks the purchase log (R.buyLog) does not: on Post and Cancel, and a PlaceBid of another
-- window, with what the client had loaded then (FM.LogClick, FRV-1266): for looking into clicks the game ignores, not for any number

local GetTime = GetTime
local tostring = tostring
local type = type

-- What a tab says to a click that sent nothing (each in the frame of the click)
FM.AH_LAST_CLICK = "The AH is sending your last click: again in a moment."
FM.AH_NOT_TAKEN = "The AH did not take the click: click again."
FM.AH_BUSY_CLICK = "The AH was busy this instant: click again."

local WAIT_MOST = 15 -- seconds a kept message holds the next click back, should no event ever tell that it left
local CLICKS_KEPT = 100 -- lines of R.clickLog
local CLICKS = { post = true, buy = true, cancel = true } -- the kinds of scan/AHTraffic.lua a click calls

local waiting -- since when the client keeps the message of a click's call (GetTime), nil: it keeps none

FM.OnAHRequest(function(kind)
    -- (right after the call: its own events are the last ones)
    if CLICKS[kind] and FM.AHLastEvent() == "q" then waiting = GetTime() end
end)

local function Over() waiting = nil end
for _, event in ipairs({ "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_CLOSED" }) do
    FM.On(event, Over)
end

-- Whether the client keeps the message of an earlier click, which another call would drop
function FM.AHClickWaits()
    -- (the throttle never reads as ready while a message waits)
    if waiting and (GetTime() - waiting >= WAIT_MOST or FM.AHThrottleState() == "ready") then waiting = nil end
    return waiting ~= nil
end

-- Whether the client took a call: it sent or kept a message since the mark (FM.AHTrafficMark, made right before the call). Ask
-- in the frame of the call, once the call is over. Without any throttle event this session nothing can be told: true
function FM.AHCallTaken(mark)
    return FM.AHEventSince(mark, "s") or FM.AHEventSince(mark, "q") or FM.AHTrafficMark().events == 0
end

---------------------------------------------------------------- the click log

local function Number(v)
    return type(v) == "number" and not FM.IsSecret(v)
end

-- What the client has loaded of the item of a click now, right before its call: the fields FM.LogClick keeps
function FM.ClickReadings(key, link)
    return FM.ItemReadings and FM.ItemReadings(FM.ItemIDFromKey(key), nil, link) or ",,,,"
end

-- One line of R.clickLog: "<time>,<kind>,<item>,<auction ID>,<1 when the client took the call, else 0>,<cached>,<keyinfo>,
-- <named>,<updates>,<asked>"; kind "p" a post, "x" a cancel, "o" a PlaceBid another window made; the last five: FM.ItemReadings
function FM.LogClick(kind, key, auctionID, taken, readings)
    local r = FM.R and FM.R()
    if type(r) ~= "table" then return end
    if type(r.clickLog) ~= "table" then r.clickLog = {} end
    local log = r.clickLog
    log[#log + 1] = table.concat({ tostring(FM.Now()), kind, key or "", Number(auctionID) and tostring(auctionID) or "", taken and "1" or "0",
        readings }, ",")
    while #log > CLICKS_KEPT do table.remove(log, 1) end
end

-- A purchase or a bid made in Blizzard's window or by another AddOn (read right after its call: a hook runs only then)
FM.OnAHRequest(function(_, call, auctionID)
    if call ~= "PlaceBid" or FM.purchase and FM.purchase.calling == "bid" or not (FM.AuctionKnown and Number(auctionID)) then return end
    local _, info = FM.AuctionKnown(auctionID)
    local itemID = info and type(info.itemKey) == "table" and info.itemKey.itemID
    local key = Number(itemID) and tostring(itemID) or nil
    FM.LogClick("o", key, auctionID, FM.AHTakenNow(), FM.ItemReadings(key and itemID, info and info.itemKey, info and info.itemLink))
end)
