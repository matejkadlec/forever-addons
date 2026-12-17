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
--   * which search fits an item is one rule for every asker, FM.SearchKind (FRV-726): "c" a stackable good, "i" sold per
--     auction, nil not known. A request of an item of unknown kind asks the client for its data and waits for it, at
--     most KIND_WAIT seconds; then the item search goes out, and the plain search once when that one finds nothing
--   * every request ends (FRV-726; FM.SearchRequestEnded): answered, nothing listed, no answer, or refused by the
--     client. One without an answer goes out once more by itself (TRIES). FM.SearchRequestState names where a running one
--     is. R.searchLog keeps the last LOG_MAX searches of the requests for looking into a problem (REFERENCE.md, Data
--     format); the sniper's are not in it
-- The answer is read where every search's is (scan/Search.lua, FM.live[key]), which tells this file what it found
-- (FM.SearchRead); its result event ends the wait for the next search.

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local pairs = pairs
local math_floor = math.floor
local math_max = math.max
local table_concat = table.concat
local table_insert = table.insert
local table_remove = table.remove

local GAP = 0.65          -- at least this long between two searches
local RESULT_TIMEOUT = 3  -- a search without results in time is given up
local REQUEST_WAIT = 2    -- while sniping, a request takes the sniper's slot after waiting this long
local TICK = 0.2
local MAX_REQUESTS = 8    -- the list's length (the Buy tab keeps at most a few of its own in it)
local KIND_WAIT = 2       -- a request of an item whose kind is not known waits this long for the item's data
local TRIES = 2           -- the searches of one request: the second one when the first brought no answer
local READ_WAIT = 2       -- an answer whose rows could not be read in this time counts as none (scan/Search.lua reads
                          -- them 0.6 s after the event)
local LOG_MAX = 100       -- R.searchLog keeps this many lines

-- requests: the list, first to go first. A request: { key, call ("i" the item search, "c" the plain one; nil while the
-- item's data loads), unsure (its kind stayed unknown), told (what told the kind), who, at (asked), lead, tries (its
-- searches so far), sentAt, answeredAt, itemEmpty (unsure: the item search found nothing), dropped (its asker wants it
-- no more) }. requestSent: when the last of them went out; reading: [itemID] = an answered request whose rows are not
-- read yet; ended: [key] = { how, at } of the item's last request
local Q = { lastSent = 0, waiting = nil, requests = {}, requestSent = 0, ticker = nil, reading = {}, ended = {} }
FM.searchQueue = Q -- for the tests

---------------------------------------------------------------- which search fits an item (FRV-726)

-- The kind of an item's newest saved search record ("s<time>,<kind>,..."), nil without one
local function SavedKind(key)
    local r = FM.R and FM.R()
    local item = r and type(r.items) == "table" and r.items[key]
    local s = type(item) == "table" and item.s
    if type(s) ~= "string" then return nil end
    -- the newest record starts after the last ";" (matched from the end: no walk over every record)
    local kind = s:match("^s[^,;]*,(%a),", s:match(".*;()") or 1)
    return (kind == "c" or kind == "i") and kind or nil
end

-- What tells an item's kind without the item in your bags, and what told it
local function KindOf(key, variant)
    local stacks = FM.ItemStacks and FM.ItemStacks(key)
    if stacks ~= nil then return stacks and "c" or "i", "stack" end
    if variant or (FM.IsGear and FM.IsGear(key)) or (FM.HasVariants and FM.HasVariants(key)) then return "i", "gear" end
    local saved = SavedKind(key)
    if saved then return saved, "saved" end
    local itemID = FM.ItemIDFromKey(key)
    local ah = C_AuctionHouse
    if itemID and ah and ah.MakeItemKey and ah.GetItemKeyInfo then
        local ok, info = pcall(function() return ah.GetItemKeyInfo(ah.MakeItemKey(itemID)) end)
        if ok and type(info) == "table" then
            local commodity = info.isCommodity
            if not FM.IsSecret(commodity) and type(commodity) == "boolean" then return commodity and "c" or "i", "key" end
        end
    end
    return nil, nil
end

-- "c" a stackable good (SendSearchQuery), "i" sold per auction (SendSellSearchQuery of the bare item ID), nil while
-- nothing tells. loc: the item's place in your bags; variant: the row is one "of the ..." of it. Second value what told:
-- "ah" the AH itself for the bag item (2 commodity, 1 item, 0 its data is not loaded), "stack" the stack size, "gear"
-- weapons, armor and items with variants, "saved" the item's last search, "key" the AH's info of the item key (not yet
-- seen in game for a bare item ID, so it comes last). Third value true: the AH was asked for the bag item and has not
-- told yet (the Sell tab posts nothing then)
function FM.SearchKind(key, loc, variant)
    local ah, waits = C_AuctionHouse, nil
    if FM.ahOpen and loc and ah and ah.GetItemCommodityStatus then
        local ok, status = pcall(ah.GetItemCommodityStatus, loc)
        if ok then
            local known = not FM.IsSecret(status)
            if known and status == 2 then return "c", "ah" end
            if known and status == 1 then return "i", "ah" end
            waits = true
        end
    end
    local kind, told = KindOf(key, variant)
    return kind, told, waits
end

-- The client loads the item's data (its stack size tells the kind)
function FM.SearchLoadItem(key)
    local itemID = FM.ItemIDFromKey(key)
    local load = C_Item and C_Item.RequestLoadItemDataByID
    if itemID and load then pcall(load, itemID) end
end

---------------------------------------------------------------- the searches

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

-- One line of R.searchLog per search of a request: "<minute>,<key>,<asker>,<kind>,<told>,<call>,<end>,<rows>,<ms>"
local function Log(r, how, rows, full)
    local data = FM.R and FM.R()
    if type(data) ~= "table" then return end
    if type(data.searchLog) ~= "table" then data.searchLog = {} end
    local log = data.searchLog
    local ms = r.answeredAt and r.sentAt and tostring(math_floor((r.answeredAt - r.sentAt) * 1000 + 0.5)) or ""
    log[#log + 1] = table_concat({ FM.Enc(math_floor((FM.Now() - FM.EPOCH) / 60)), r.key, r.who, r.unsure and "?" or r.call,
        r.told or "", r.call == "i" and "item" or "plain", how, rows and (rows .. (full and "" or "+")) or "", ms }, ",")
    while #log > LOG_MAX do table_remove(log, 1) end
end

-- A search of a request is over: "answered" or "empty" (nothing listed) end the request; "silent" (no answer, or one that
-- told nothing) and "refused" send it once more, right after the lead requests that wait (the rows looked at), and end it
-- the second time. An item of unknown kind is searched the plain way then, also after an item search that found nothing
local function SearchOver(r, how)
    if r.dropped then return end
    if (how == "silent" or how == "refused") and r.tries < TRIES then
        for _, other in ipairs(Q.requests) do
            if other.key == r.key then return end -- asked anew meanwhile: that request goes on
        end
        if r.unsure then r.call = "c" end
        local at = 1
        while Q.requests[at] and Q.requests[at].lead do at = at + 1 end
        table_insert(Q.requests, at, r)
        return
    end
    Q.ended[r.key] = { how = how, at = GetTime() }
    if FM.BuyCheckEnded then FM.BuyCheckEnded(r.key) end -- the Buy tab's bar (ui/Buy.lua)
end

-- What ran out of time: a search without an answer, an answer whose rows nobody read
local function Expire()
    local now = GetTime()
    local w = Q.waiting
    if w and now - w.sent >= RESULT_TIMEOUT then
        Q.waiting = nil
        if w.request then
            Log(w.request, "no answer")
            SearchOver(w.request, "silent")
        end
    end
    for itemID, r in pairs(Q.reading) do
        if now - r.answeredAt >= READ_WAIT then
            Q.reading[itemID] = nil
            Log(r, "unread")
            SearchOver(r, "silent")
        end
    end
end

-- A search of another asker than who is on its way or went out less than GAP seconds ago (the sniper checks its own
-- searches itself)
function FM.SearchBusy(who)
    Expire()
    local now = GetTime()
    local w = Q.waiting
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
    Expire()
    local now = GetTime()
    if Q.waiting then return "waiting for an answer" end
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

-- Sends the search of one item for who ("sniper", "sell", "buy", "undercut"; kind "i" = an item sold per auction:
-- SendSellSearchQuery with your auctions apart); returns its item ID and the time it went out, nil when the client
-- refused it. The caller has checked FM.SearchHeld (the sniper: its own checks of the same things)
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

-- A result of this item came in: its wait is over, its rows are read next (scan/Search.lua). An answer that comes after
-- its time, while the request waits to go out once more, is taken too
function FM.SearchAnswered(itemID)
    local w = Q.waiting
    local r
    if w and (w.itemID == itemID or w.key == tostring(itemID)) then
        Q.waiting, r = nil, w.request
    else
        for i, waiting in ipairs(Q.requests) do
            if waiting.tries > 0 and FM.ItemIDFromKey(waiting.key) == itemID then
                r = table_remove(Q.requests, i)
                break
            end
        end
    end
    if r then
        r.answeredAt = GetTime()
        Q.reading[itemID] = r
    end
end

-- Whether an empty answer of this item means "none listed" (scan/Search.lua asks before it keeps one): nil = no request
-- of unknown kind waits for it, its own rules decide; "hold" = the other search of the item comes first; "both" = it
-- does: both searches found nothing, or the answer itself is a stackable good's (kind "c")
function FM.SearchEmpty(itemID, kind)
    local r = Q.reading[itemID]
    if not (r and r.unsure) then return nil end
    if r.call == "c" and (kind == "c" or r.itemEmpty) then return "both" end
    return "hold"
end

-- What an answer of this item held (scan/Search.lua, once it is kept): rows, whether that is all of them, and whether
-- it is the item's newest live entry now (stored: an empty one counts only where it proves that nothing is listed)
function FM.SearchRead(itemID, rows, full, stored)
    local r = Q.reading[itemID]
    if not r then return end
    Q.reading[itemID] = nil
    Log(r, rows > 0 and "rows" or "empty", rows, full)
    if rows == 0 and full and r.call == "i" then r.itemEmpty = true end
    SearchOver(r, not stored and "silent" or rows > 0 and "answered" or "empty")
end

-- The place of a key in the list, nil when it is not there
local function Find(key)
    for i, r in ipairs(Q.requests) do
        if r.key == key then return i end
    end
    return nil
end

-- Whether it is known how to search the request's item: its kind, or the item's data did not come in KIND_WAIT seconds
-- (the item search first then, never the plain one, which finds no piece of gear)
local function CallKnown(r)
    if r.call then return true end
    r.call, r.told = FM.SearchKind(r.key)
    if not r.call and GetTime() - r.at >= KIND_WAIT then r.call, r.unsure = "i", true end
    return r.call ~= nil
end

-- The first request that can go: its call is known and no Blizzard page holds it back; nil without one
local function NextIndex()
    for i, r in ipairs(Q.requests) do
        if CallKnown(r) and not RequestPageShown(r.call) then return i end
    end
    return nil
end

local function SendRequest(i)
    local r = table_remove(Q.requests, i)
    if not r then return end
    Q.requestSent = GetTime()
    r.tries, r.sentAt, r.answeredAt = r.tries + 1, Q.requestSent, nil
    if FM.SearchSend(r.key, r.who, r.call) then
        Q.waiting.request = r
    else
        Log(r, "refused")
        SearchOver(r, "refused")
    end
end

-- In the sniper's slot (its tick, every check of its own passed): the first request goes now when the sniper has
-- nothing to search (idle) or it waited REQUEST_WAIT seconds since it was asked and since the last request went out (so
-- a long list takes every other slot, not all of them); true = the slot is taken
function FM.SearchRequestTurn(idle)
    Expire()
    local i = NextIndex()
    if not i then return false end
    local r = Q.requests[i]
    if not idle and GetTime() - math_max(r.at, Q.requestSent) < REQUEST_WAIT then return false end
    if FM.SearchBusy("sniper") then return false end
    SendRequest(i)
    return true
end

local function Tick()
    if not FM.ahOpen then
        Q.requests = {}
        return
    end
    Expire()
    if not Q.requests[1] then return end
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

-- A search of one item (kind, told: FM.SearchKind's answer, nil while it is not known) for who ("sell": the Sell tab, the
-- default; "buy": the Buy tab; "undercut": Undercut scan). An item already in the list stays once, at its place; lead
-- puts it first and drops an older lead request of the same asker that has not gone out (the newest row looked at
-- replaces the one before). A full list takes no more plain requests (false); returns at once
function FM.SearchRequest(key, kind, who, lead, told)
    if type(key) ~= "string" or not FM.ahOpen then return false end
    who = who or "sell"
    local list = Q.requests
    local at = Find(key)
    if lead or not at then
        if not lead and #list >= MAX_REQUESTS then return false end
        if not kind then FM.SearchLoadItem(key) end
        Q.ended[key] = nil -- a new check: how the last one ended counts no more
        local r = { key = key, call = kind, told = told, who = who, at = GetTime(), lead = lead, tries = 0 }
        if lead then
            for i = #list, 1, -1 do
                if list[i].key == key or (list[i].lead and list[i].who == who) then table_remove(list, i) end
            end
            table_insert(list, 1, r)
            while #list > MAX_REQUESTS do table_remove(list) end
        else
            list[#list + 1] = r
        end
    elseif kind and not list[at].unsure then
        list[at].call, list[at].told = kind, told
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

-- The requests of who that have not gone out are dropped (the Buy tab hidden or its list changed); one on its way goes
-- out no second time
function FM.SearchRequestDrop(who)
    local list = Q.requests
    for i = #list, 1, -1 do
        if list[i].who == who then table_remove(list, i) end
    end
    local w = Q.waiting
    if w and w.request and w.who == who then w.request.dropped = true end
    for _, r in pairs(Q.reading) do
        if r.who == who then r.dropped = true end
    end
end

-- Where the item's request is (the post bar's and the Buy tab's words), nil without a running one: "loading" (it waits
-- for the item's data), "queued", "sent" (its search is on its way), "reading" (answered, its rows are read next)
function FM.SearchRequestState(key)
    local i = Find(key)
    if i then return Q.requests[i].call and "queued" or "loading" end
    local w = Q.waiting
    if w and w.request and w.key == key then return "sent" end
    local itemID = FM.ItemIDFromKey(key)
    local r = itemID and Q.reading[itemID]
    if r and r.key == key then return "reading" end
    return nil
end

-- How the item's last request of this AH visit ended, nil without one: { how, at = GetTime() }; how = "answered", "empty"
-- (nothing listed), "silent" (no answer, also not to its second search), "refused" (the client took neither)
function FM.SearchRequestEnded(key)
    return Q.ended[key]
end

-- Whether that request failed (no answer, refused) and no answer of any search came since
function FM.SearchRequestFailed(key)
    local e = Q.ended[key]
    if not (e and (e.how == "silent" or e.how == "refused")) then return false end
    for _, list in ipairs({ FM.live or {}, FM.livePartial or {} }) do
        local answer = list[key]
        local t = type(answer) == "table" and answer.t
        if type(t) == "number" and FM.Now() - t < GetTime() - e.at then return false end
    end
    return true
end

FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
    if type(itemID) == "number" and not FM.IsSecret(itemID) then FM.SearchAnswered(itemID) end
end)

FM.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    local itemID = type(itemKey) == "table" and itemKey.itemID
    if type(itemID) == "number" and not FM.IsSecret(itemID) then FM.SearchAnswered(itemID) end
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    Q.requests, Q.waiting, Q.reading, Q.ended = {}, nil, {}, {}
    if Q.ticker then
        Q.ticker:Cancel()
        Q.ticker = nil
    end
end)
