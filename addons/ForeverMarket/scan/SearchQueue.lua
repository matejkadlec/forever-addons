local _, FM = ...

-- One search queue for the sniper, the Sell tab and the Buy tab (FRV-50, FRV-97; until 1.71 the sniper's own pacing in
-- scan/Sniper.lua). Every search of any of them goes out through FM.SearchSend: C_AuctionHouse.SendSearchQuery of one
-- item (no HasRestrictions; the search of an item sold per auction is SendSellSearchQuery with your auctions apart, the
-- call of the Upgrades buy window, seen in game, FRV-204), one at a time (the next waits for the answer, at most
-- RESULT_TIMEOUT), at least GAP seconds apart (the AH allows 100 a minute), only while the AH's throttle is ready, never
-- in combat, never while a deep scan wants the AH or reads it (FRV-130), and never while Blizzard shows a commodity's
-- Sell page or the Buy page of an item that is not sniped: their lists follow every search result
-- (FM.SnipePageInTheWay, scan/Sniper.lua); a search of an item sold per auction also waits while Blizzard shows an
-- item's Buy or Sell page.
--   * the sniper asks from its own tick while it snipes; its searches come first
--   * the Sell tab, Undercut scan (ui/AuctionsCancel.lua) and the Buy tab (ui/Buy.lua) ask for one item at a time with
--     FM.SearchRequest: a short first-in first-out list (FRV-97; one waiting request until 1.147), never an item twice.
--     A lead request (the Sell tab's row, the Buy tab's selected row) goes to the front and replaces its asker's older
--     lead request. The list goes out from this file's tick while the sniper does not snipe, and while it snipes in
--     the sniper's slot once the sniper has nothing to search or the request has waited REQUEST_WAIT seconds since it
--     was asked and since the last request went out (FM.SearchRequestTurn): the sniper and the list take turns, and a
--     price is never more than a few seconds away (while a sniped item is busy each request waits for it, 30 s at
--     most, FRV-615)
-- The answer is read where every search's is (scan/Search.lua, FM.live[key]); its result event ends the wait.

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_max = math.max
local table_insert = table.insert
local table_remove = table.remove

local GAP = 0.65          -- at least this long between two searches
local RESULT_TIMEOUT = 3  -- a search without results in time is given up
local REQUEST_WAIT = 2    -- while sniping, a request takes the sniper's slot after waiting this long
local TICK = 0.2
local MAX_REQUESTS = 8    -- the list's length (the Buy tab keeps at most a few of its own in it)

-- requests: the list, first to go first ({ key, kind, who, at, lead }); requestSent: when the last of them went out
local Q = { lastSent = 0, waiting = nil, requests = {}, requestSent = 0, ticker = nil }
FM.searchQueue = Q -- for the tests

local SORTS
local function Sorts()
    if not SORTS then
        local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
        SORTS = { { sortOrder = order, reverseSort = false } }
    end
    return SORTS
end

-- The deep scan reads or saves its list, or its request waits for a free AH or the server's answer (FRV-130: the
-- searches hold back so that the AH gets free for it)
function FM.SearchDeepScanBusy()
    local state = FM.deep and FM.deep.state
    if state == "walking" or state == "saving" then return true end
    return FM.DeepScanWantsAH ~= nil and FM.DeepScanWantsAH()
end

-- A search of another asker than who is on its way or went out less than GAP seconds ago (the sniper checks its own
-- searches itself)
function FM.SearchBusy(who)
    local now = GetTime()
    local w = Q.waiting
    if w and now - w.sent >= RESULT_TIMEOUT then
        Q.waiting = nil
        w = nil
    end
    if w and w.who ~= who then return true end
    return Q.by ~= who and now - Q.lastSent < GAP
end

local function Shown(frame)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and not FM.IsSecret(shown) and shown == true
end

-- Blizzard shows an item's Buy or Sell page, whose list a search of an item sold per auction would replace
local function ItemPageShown()
    local ahFrame = _G.AuctionHouseFrame
    return type(ahFrame) == "table" and (Shown(ahFrame.ItemBuyFrame) or Shown(ahFrame.ItemSellFrame))
end

-- A page that holds a Sell tab request back on top of the sniper's pause: any commodity Buy page (the sniper's own
-- pause lets the Buy page of a sniped item be, where it searches that item only; review round 1 of PR 100), and for
-- an item sold per auction its Buy and Sell pages
local function RequestPageShown(kind)
    local ahFrame = _G.AuctionHouseFrame
    if type(ahFrame) == "table" and Shown(ahFrame.CommoditiesBuyFrame) then return true end
    return kind == "i" and ItemPageShown()
end

-- Why no search may go out now (nil = it may); gap: the pause since the last search of anyone; kind "i": a search of
-- an item sold per auction
function FM.SearchHeld(gap, kind)
    local now = GetTime()
    if Q.waiting and now - Q.waiting.sent < RESULT_TIMEOUT then return "waiting for an answer" end
    Q.waiting = nil
    if now - Q.lastSent < (gap or GAP) then return "too soon" end
    if not FM.ahOpen then return "the AH is closed" end
    if InCombatLockdown and InCombatLockdown() then return "in combat" end
    if FM.SearchDeepScanBusy() then return "a deep scan" end
    if FM.PurchaseWaits and FM.PurchaseWaits() then return "a purchase" end -- its confirm goes first (FRV-496)
    if FM.SnipePageInTheWay and FM.SnipePageInTheWay() then return "a Blizzard page" end
    if kind == "i" and ItemPageShown() then return "a Blizzard page" end
    local ah = C_AuctionHouse
    if not (ah and ah.SendSearchQuery and ah.MakeItemKey) then return "no search" end
    if ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then return "the AH's throttle" end
    return nil
end

-- Sends the search of one item for who ("sniper", "sell", "buy"; kind "i" = an item sold per auction: SendSellSearchQuery with
-- your auctions apart); returns its item ID and the time it went out, nil when the client refused it. The caller has
-- checked FM.SearchHeld (the sniper: its own checks of the same things)
function FM.SearchSend(key, who, kind)
    local itemID = FM.ItemIDFromKey(key)
    local ah = C_AuctionHouse
    if not (itemID and ah and ah.MakeItemKey and ah.SendSearchQuery) then return nil end
    local ok, itemKey = pcall(ah.MakeItemKey, itemID)
    local now = GetTime()
    Q.lastSent, Q.by = now, who
    if not ok or type(itemKey) ~= "table" then return nil end
    if kind == "i" and ah.SendSellSearchQuery then
        if not pcall(ah.SendSellSearchQuery, itemKey, Sorts(), true) then return nil end
    elseif not pcall(ah.SendSearchQuery, itemKey, Sorts(), false) then
        return nil
    end
    Q.waiting = { itemID = itemID, key = key, sent = now, who = who }
    return itemID, now
end

-- A result of this item came in: its wait is over (scan/Search.lua, and the sniper's own result handler)
function FM.SearchAnswered(itemID)
    local w = Q.waiting
    if w and (w.itemID == itemID or w.key == tostring(itemID)) then Q.waiting = nil end
end

-- The place of a key in the list, nil when it is not there
local function Find(key)
    for i, r in ipairs(Q.requests) do
        if r.key == key then return i end
    end
    return nil
end

-- The first request no Blizzard page holds back, nil without one
local function NextIndex()
    for i, r in ipairs(Q.requests) do
        if not RequestPageShown(r.kind) then return i end
    end
    return nil
end

local function SendRequest(i)
    local r = table_remove(Q.requests, i)
    if not r then return nil end
    Q.requestSent = GetTime()
    if FM.SearchSend(r.key, r.who, r.kind) then r.sentAt = Q.requestSent end
    return r
end

-- In the sniper's slot (its tick, every check of its own passed): the first request goes now when the sniper has
-- nothing to search (idle) or it waited REQUEST_WAIT seconds since it was asked and since the last request went out (so
-- a long list takes every other slot, not all of them); true = the slot is taken
function FM.SearchRequestTurn(idle)
    local i = NextIndex()
    if not i then return false end
    local r = Q.requests[i]
    if not idle and GetTime() - math_max(r.at, Q.requestSent) < REQUEST_WAIT then return false end
    if FM.SearchBusy("sniper") then return false end
    SendRequest(i)
    return true
end

local function Tick()
    if not Q.requests[1] then return end
    if not FM.ahOpen then
        Q.requests = {}
        return
    end
    -- the sniper snipes: the list waits for its turn in the sniper's tick
    if FM.SnipeIsActive and FM.SnipeIsActive() then return end
    if FM.SearchHeld(nil) then return end
    local i = NextIndex()
    if i then SendRequest(i) end
end

local function SafeTick()
    local ok, err = pcall(Tick)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- A search of one item (kind "i": sold per auction) for who ("sell": the Sell tab and Undercut scan, the default;
-- "buy": the Buy tab). An item already in the list stays once, at its place; lead puts it first and drops an older
-- lead request of the same asker that has not gone out (the newest row looked at replaces the one before). A full list
-- takes no more plain requests (false); returns at once
function FM.SearchRequest(key, kind, who, lead)
    if type(key) ~= "string" or not FM.ahOpen then return false end
    who = who or "sell"
    local list = Q.requests
    local at = Find(key)
    if lead then
        for i = #list, 1, -1 do
            if list[i].lead and list[i].who == who and list[i].key ~= key then table_remove(list, i) end
        end
        at = Find(key)
        local r = at and table_remove(list, at) or {}
        r.key, r.kind, r.who, r.at, r.lead = key, kind, who, GetTime(), true
        table_insert(list, 1, r)
        while #list > MAX_REQUESTS do table_remove(list) end
    elseif at then
        list[at].kind = kind
    else
        if #list >= MAX_REQUESTS then return false end
        list[#list + 1] = { key = key, kind = kind, who = who, at = GetTime() }
    end
    if not Q.ticker and C_Timer and C_Timer.NewTicker then Q.ticker = C_Timer.NewTicker(TICK, SafeTick) end
    SafeTick()
    return true
end

-- Whether a request waits to go out (of who when given): Undercut scan (ui/AuctionsCancel.lua) asks only while none of
-- the Sell tab's waits, so it never pushes the Sell tab's row back
function FM.SearchRequestWaiting(who)
    for _, r in ipairs(Q.requests) do
        if not who or r.who == who then return true end
    end
    return false
end

-- How many requests of who wait (the Buy tab keeps a few of its own in the list)
function FM.SearchRequestCount(who)
    local n = 0
    for _, r in ipairs(Q.requests) do
        if r.who == who then n = n + 1 end
    end
    return n
end

-- The requests of who that have not gone out are dropped (the Buy tab hidden or its list changed)
function FM.SearchRequestDrop(who)
    local list = Q.requests
    for i = #list, 1, -1 do
        if list[i].who == who then table_remove(list, i) end
    end
end

-- Whether the item's request waits ("queued") or its search for the Sell or the Buy tab is on its way ("sent"; the
-- post bar's and the Buy tab's words)
function FM.SearchRequestState(key)
    if Find(key) then return "queued" end
    local w = Q.waiting
    if w and w.who ~= "sniper" and w.key == key and GetTime() - w.sent < RESULT_TIMEOUT then return "sent" end
    return nil
end

FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
    if type(itemID) == "number" and not FM.IsSecret(itemID) then FM.SearchAnswered(itemID) end
end)

FM.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    local itemID = type(itemKey) == "table" and itemKey.itemID
    if type(itemID) == "number" and not FM.IsSecret(itemID) then FM.SearchAnswered(itemID) end
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    Q.requests, Q.waiting = {}, nil
    if Q.ticker then
        Q.ticker:Cancel()
        Q.ticker = nil
    end
end)
