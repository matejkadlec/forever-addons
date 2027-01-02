local _, FM = ...

-- What the Auction House is busy with (FRV-130). The deep scan's request (C_AuctionHouse.ReplicateItems) went out
-- among posts, searches and the owned-auctions query and often got no answer at all, so it now waits until the AH is
-- free (scan/DeepScan.lua). Every C_AuctionHouse function in KINDS (each request Blizzard's AH window sends, and the
-- ones AddOns use) is followed here, whoever calls it, ForeverFreeMarket, Blizzard or another AddOn: hooksecurefunc runs
-- after the call and changes nothing, and the request counts as in flight until one of its answer events arrives or
-- its time runs out. ReplicateItems itself is hooked by scan/DeepScan.lua.
-- FM.AHBusyReason says what keeps the AH busy (nil = free). The AH's throttle events and errors are only counted for
-- the deep scan's attempt log (/ffm scanlog): what they mean for ReplicateItems on Forever is not yet verified in game.
-- A kind without answer events (cancelBuy, FRV-716: CancelCommoditiesPurchase) is only counted and named: it never waits
-- for an answer and never makes the AH count as busy.
-- The sniper reads more of them (FRV-611, its timing log): the throttle events and the requests between two marks
-- (FM.AHTrafficMark, FM.AHTrafficEvents, FM.AHTrafficRequests), the last request (FM.AHTrafficLast); and it hears of
-- every request as it goes out (FM.OnAHRequest), to know another caller's purchase from its own (FRV-612). A click on Buy
-- reads from them whether the client took its call at all (trade/Purchase.lua, FRV-1034), as one on Post or on a cancel icon
-- does (scan/AHClicks.lua, FRV-1041).
-- Every function and event here is documented on the forever branch (AuctionHouseDocumentation.lua). Seen in game
-- (docs/forever-api-notes.md): the hooks on PostItem / PostCommodity and on StartCommoditiesPurchase /
-- ConfirmCommoditiesPurchase; those on the other request functions are not yet verified in game.

local GetTime = GetTime
local ipairs = ipairs
local pairs = pairs
local string_format = string.format
local table_concat = table.concat

local QUIET = 1           -- seconds after the last request before the AH counts as free
local RECENT = 10         -- the attempt log names the requests of this many seconds before a deep scan's request
local MULTISELL_WAIT = 10 -- a post of several auctions without a step for this long counts as over
local EVENTS_KEPT = 200   -- the throttle events kept with their time (a purchase of the sniper spans a few of them)

-- Each kind of request: the functions that send it, the events that answer it, how long it may wait for them
local KINDS = {
    -- the Refresh calls: Blizzard's refresh buttons, and its buy dialog as it closes after a purchase
    { id = "search", label = "an item search", timeout = 5,
      calls = { "SendSearchQuery", "SendSellSearchQuery", "RequestMoreCommoditySearchResults", "RequestMoreItemSearchResults",
          "RefreshCommoditySearchResults", "RefreshItemSearchResults" },
      answers = { "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "ITEM_SEARCH_RESULTS_UPDATED",
          "ITEM_SEARCH_RESULTS_ADDED" } },
    { id = "browse", label = "a browse search", timeout = 5,
      calls = { "SendBrowseQuery", "SearchForFavorites", "SearchForItemKeys", "RequestMoreBrowseResults" },
      answers = { "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE" } },
    { id = "owned", label = "the list of your auctions", timeout = 8,
      calls = { "QueryOwnedAuctions" }, answers = { "OWNED_AUCTIONS_UPDATED" } },
    { id = "bids", label = "the list of your bids", timeout = 8,
      calls = { "QueryBids" }, answers = { "BIDS_UPDATED" } },
    -- Blizzard's Auctions tab asks for a bidder's name it does not know yet (Blizzard_AuctionHouseTableBuilder.lua)
    { id = "bidder", label = "a bidder's name", timeout = 5,
      calls = { "RequestOwnedAuctionBidderInfo" }, answers = { "OWNED_AUCTION_BIDDER_INFO_RECEIVED" } },
    { id = "post", label = "a post", timeout = 10,
      calls = { "PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity" },
      answers = { "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_POST_WARNING",
          "AUCTION_MULTISELL_FAILURE" } },
    { id = "buy", label = "a purchase", timeout = 10,
      calls = { "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "PlaceBid" },
      answers = { "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED",
          "COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_PURCHASE_COMPLETED" } },
    { id = "cancel", label = "a cancel", timeout = 10, calls = { "CancelAuction" }, answers = { "AUCTION_CANCELED" } },
    -- a commodity purchase given up before its confirm (FRV-716): no event answers it
    { id = "cancelBuy", calls = { "CancelCommoditiesPurchase" } },
}

-- The AH's throttle events, counted for the attempt log (short names in it); code = its letter in the sniper's timing
-- log (FRV-611)
local THROTTLE_EVENTS = {
    { event = "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", name = "sent", code = "s" },
    { event = "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", name = "queued", code = "q" },
    { event = "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", name = "dropped", code = "d" },
    { event = "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", name = "response", code = "r" },
    { event = "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", name = "ready", code = "y" },
}

-- kind id -> { sent = GetTime of its last request, at = FM.Now of it, answered = GetTime of its last answer,
-- n = requests this session }
local state = {}
for _, kind in ipairs(KINDS) do state[kind.id] = { n = 0 } end
local throttle = {}  -- throttle event name -> count this session
local events = {}    -- the last EVENTS_KEPT throttle events, oldest first: { n = its number, at = GetTime(), code }
local eventCount = 0 -- throttle events this session (the number of the newest)
local listeners = {} -- functions called after every request (FM.OnAHRequest)
local errors = {}    -- the AH's errors this session: { at = GetTime(), code }, the last 20
local lastRequest    -- GetTime of the last request of any kind
local lastKind       -- and its kind's id
local lastAsked      -- GetTime of the last request that gets an answer (FM.AHBusyReason's quiet second)
local multisell      -- { at = GetTime of its last step } while a post of several auctions runs

local function Sent(kind, call, ...)
    local now = GetTime()
    local s = state[kind.id]
    s.sent, s.at, s.n = now, FM.Now(), s.n + 1
    lastRequest, lastKind = now, kind.id
    if kind.answers then lastAsked = now end
    for _, fn in ipairs(listeners) do
        local ok, err = pcall(fn, kind.id, call, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- fn(kind id, function name, the call's arguments) runs right after every followed request, whoever sent it (the sniper: a
-- purchase another caller starts, FRV-612)
function FM.OnAHRequest(fn)
    listeners[#listeners + 1] = fn
end

FM.OnAHRequest(FM.RecordCall) -- (the record of the last minutes at the AH, core/Record.lua)

local function Answered(kind)
    state[kind.id].answered = GetTime()
end

-- Still waiting for the answer to this kind's last request (never for a kind that gets none)
local function Pending(kind, now)
    local s = state[kind.id]
    if not kind.answers or not s.sent or now - s.sent >= kind.timeout then return false end
    return not (s.answered and s.answered >= s.sent)
end

-- A bid was taken or refused (trade/Purchase.lua, FRV-735): no event of the "buy" kind names it
function FM.AHBidAnswered()
    state.buy.answered = GetTime()
end

for _, kind in ipairs(KINDS) do
    for _, event in ipairs(kind.answers or {}) do
        FM.On(event, function() Answered(kind) end)
    end
end

-- A post of several auctions (an item that does not stack): created one by one, the AH is busy until the last
FM.On("AUCTION_MULTISELL_START", function()
    multisell = { at = GetTime() }
end)
FM.On("AUCTION_MULTISELL_UPDATE", function(created, total)
    if type(created) == "number" and type(total) == "number" and not FM.IsSecret(created) and not FM.IsSecret(total)
        and created >= total then
        multisell = nil
    else
        multisell = { at = GetTime() }
    end
end)
FM.On("AUCTION_MULTISELL_FAILURE", function() multisell = nil end)

-- While a post of several auctions runs: the seconds until it counts as over without another step (Selling's Post waits for
-- it); nil without one
function FM.PostingSeveral()
    local left = multisell and MULTISELL_WAIT - (GetTime() - multisell.at) or 0
    if left <= 0 then multisell = nil end
    return left > 0 and left or nil
end

-- Your bags told that it is over (ui/sell/Sent.lua): all its units left them, or no more of them do
function FM.PostingSeveralOver()
    multisell = nil
end

for _, t in ipairs(THROTTLE_EVENTS) do
    FM.On(t.event, function()
        throttle[t.name] = (throttle[t.name] or 0) + 1
        eventCount = eventCount + 1
        events[#events + 1] = { n = eventCount, at = GetTime(), code = t.code }
        if #events > EVENTS_KEPT then table.remove(events, 1) end
    end)
end

FM.On("AUCTION_HOUSE_SHOW_ERROR", function(code)
    if FM.IsSecret(code) then code = nil end
    errors[#errors + 1] = { at = GetTime(), code = code }
    if #errors > 20 then table.remove(errors, 1) end
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    multisell = nil
end)

---------------------------------------------------------------- hooks

local hooked = {}

-- Installs the hooks once per function (C_AuctionHouse exists when the AddOn loads; again at the AH, harmless)
function FM.HookAHTraffic()
    local ah = C_AuctionHouse
    if not ah or not hooksecurefunc then return end
    for _, kind in ipairs(KINDS) do
        for _, name in ipairs(kind.calls) do
            if not hooked[name] and type(ah[name]) == "function" then
                hooked[name] = true
                hooksecurefunc(ah, name, function(...) Sent(kind, name, ...) end)
            end
        end
    end
end

FM.On("AUCTION_HOUSE_SHOW", FM.HookAHTraffic)
FM.HookAHTraffic()

---------------------------------------------------------------- readers

-- "ready", "busy" or "?" (no such function, or a secret answer)
function FM.AHThrottleState()
    local ah = C_AuctionHouse
    if not (ah and ah.IsThrottledMessageSystemReady) then return "?" end
    local ok, ready = pcall(ah.IsThrottledMessageSystemReady)
    if not ok or FM.IsSecret(ready) or type(ready) ~= "boolean" then return "?" end
    return ready and "ready" or "busy"
end

-- Why the AH is not free for a deep scan's request, nil when it is: the throttle, a request waiting for its answer,
-- a post of several auctions, the owned-auctions list still loading (scan/Ledger.lua), a request sent a moment ago
function FM.AHBusyReason()
    FM.HookAHTraffic()
    local throttleState = FM.AHThrottleState()
    if throttleState == "busy" then return "the AH's message throttle is busy" end
    local now = GetTime()
    for _, kind in ipairs(KINDS) do
        if Pending(kind, now) then return "waiting for the answer to " .. kind.label end
    end
    if FM.PostingSeveral() then return "posting several auctions" end
    if FM.OwnedListLoading and FM.OwnedListLoading() then return "the list of your auctions is still loading" end
    if lastAsked and now - lastAsked < QUIET then return "a request went out a moment ago" end
    return nil
end

-- How many requests of a kind went out this session ("post", "buy", "cancel", ...): scan/Ledger.lua stops giving a
-- post the gold that leaves once a purchase was asked for (FRV-226)
function FM.AHTrafficCount(id)
    local s = state[id]
    return s and s.n or 0
end

-- When the last request of a kind went out this session (FM.Now seconds), nil without one: scan/Ledger.lua keeps the
-- owned-auctions query's time with the list it brings (FRV-470), Blizzard's Auctions tab's queries counted too
function FM.AHTrafficSentAt(id)
    local s = state[id]
    return s and s.at or nil
end

-- What has happened so far, for FM.AHTrafficSince, FM.AHTrafficEvents and FM.AHTrafficRequests
function FM.AHTrafficMark()
    local counts, seen = {}, {}
    for id, s in pairs(state) do counts[id] = s.n end
    for name, n in pairs(throttle) do seen[name] = n end
    return { counts = counts, throttle = seen, errors = #errors, at = GetTime(), events = eventCount }
end

-- The letter of the newest throttle event (THROTTLE_EVENTS), nil before the first
function FM.AHLastEvent()
    local e = events[#events]
    return e and e.code or nil
end

-- Whether the AH may have answered a message that went out at this time (GetTime): it left the client and a response came
-- after that. False while it still waits; true where the throttle told nothing of it (FRV-1223, scan/Search.lua)
function FM.AHAnsweredSince(at)
    local told, left = false, false
    for _, e in ipairs(events) do
        if e.at >= at then
            told = told or e.code == "s" or e.code == "q"
            left = left or e.code == "s"
            if left and e.code == "r" then return true end
        end
    end
    return not told
end

-- Whether a throttle event of this letter came since a mark
function FM.AHEventSince(mark, code)
    for _, e in ipairs(events) do
        if e.n > mark.events and e.code == code then return true end
    end
    return false
end

-- Whether the client sent or kept a message in this frame: for a call of another window, heard only once it is over (FRV-1266)
function FM.AHTakenNow()
    local now = GetTime()
    for i = #events, 1, -1 do
        local e = events[i]
        if e.at ~= now then return false end
        if e.code == "s" or e.code == "q" then return true end
    end
    return false
end

-- The throttle events between two marks (to nil = until now) for the sniper's timing log (FRV-611): "q0/s310/r880",
-- each its letter (THROTTLE_EVENTS) and the milliseconds since the first mark; "" without any. Told by their number,
-- not by their time: GetTime() is the same for all of one frame
function FM.AHTrafficEvents(from, to)
    if type(from) ~= "table" then return "" end
    local last = to and to.events or eventCount
    local out = {}
    for _, e in ipairs(events) do
        if e.n > from.events and e.n <= last then
            out[#out + 1] = string_format("%s%d", e.code, math.floor((e.at - from.at) * 1000 + 0.5))
        end
    end
    return table_concat(out, "/")
end

-- The requests of any caller between two marks (to nil = until now), by kind, for the same log: "search:1/buy:2"; ""
-- without any
function FM.AHTrafficRequests(from, to)
    if type(from) ~= "table" then return "" end
    local out = {}
    for _, kind in ipairs(KINDS) do
        local n = (to and to.counts[kind.id] or state[kind.id].n) - (from.counts[kind.id] or 0)
        if n > 0 then out[#out + 1] = kind.id .. ":" .. n end
    end
    return table_concat(out, "/")
end

-- The kind of the last request of any caller and how many seconds ago it went out, nil before the first
function FM.AHTrafficLast()
    if not lastRequest then return nil, nil end
    return lastKind, GetTime() - lastRequest
end

-- Since a mark: the requests sent ("search x2, post x1"), the throttle events ("sent 1, response 0") and the AH's
-- errors ("IsBusy"), each nil when there was none
function FM.AHTrafficSince(mark)
    if type(mark) ~= "table" then return nil, nil, nil end
    local sent = {}
    for _, kind in ipairs(KINDS) do
        local n = state[kind.id].n - (mark.counts[kind.id] or 0)
        if n > 0 then sent[#sent + 1] = string_format("%s x%d", kind.id, n) end
    end
    local seen = {}
    for _, t in ipairs(THROTTLE_EVENTS) do
        local n = (throttle[t.name] or 0) - (mark.throttle[t.name] or 0)
        if n > 0 then seen[#seen + 1] = string_format("%s %d", t.name, n) end
    end
    local errs = {}
    local names = Enum and Enum.AuctionHouseError
    for _, e in ipairs(errors) do
        if e.at >= mark.at then
            local name
            if names and e.code ~= nil then
                for key, value in pairs(names) do
                    if value == e.code then name = key end
                end
            end
            errs[#errs + 1] = name or tostring(e.code)
        end
    end
    return #sent > 0 and table_concat(sent, ", ") or nil,
        #seen > 0 and table_concat(seen, ", ") or nil,
        #errs > 0 and table_concat(errs, ", ") or nil
end

-- The requests of the last RECENT seconds with their age, "search 1.4s, owned 3.0s (no answer)"; nil without any
function FM.AHTrafficRecent()
    local now = GetTime()
    local list = {}
    for _, kind in ipairs(KINDS) do
        local s = state[kind.id]
        if s.sent and now - s.sent <= RECENT then
            local answered = not kind.answers or (s.answered and s.answered >= s.sent)
            list[#list + 1] = string_format("%s %.1fs%s", kind.id, now - s.sent, answered and "" or " (no answer)")
        end
    end
    return #list > 0 and table_concat(list, ", ") or nil
end
