local _, FM = ...

-- What the sniper searches next, and when: Blizzard's AH pages it keeps out of the way of, the round over the sniped items,
-- the hot ones first (FRV-615), the pace (FRV-715), the watched items (FRV-151) and the tick that sends the search
local SN = FM.SniperScan

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local math_floor = math.floor
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort

local SEARCH_GAP, SLOW_GAP, PACE_SEARCHES = SN.SEARCH_GAP, SN.SLOW_GAP, SN.PACE_SEARCHES
local PAGE_SEARCH_GAP, RESULT_TIMEOUT, HIT_MAX_AGE = SN.PAGE_SEARCH_GAP, SN.RESULT_TIMEOUT, SN.HIT_MAX_AGE
local QUOTE_TIMEOUT, ORPHAN_HOLD, ORPHAN_KEEP = SN.QUOTE_TIMEOUT, SN.ORPHAN_HOLD, SN.ORPHAN_KEEP
local WATCH_IDLE_GAP, HIT_YIELD, WHEEL_RECENT = SN.WATCH_IDLE_GAP, SN.HIT_YIELD, SN.WHEEL_RECENT
local HOT_KEEP, HOT_HOLD, TIMES_MAX, NewPace, S = SN.HOT_KEEP, SN.HOT_HOLD, SN.TIMES_MAX, SN.NewPace, SN.S
local Refresh, IsNumber, AddLine, LogNumber = SN.Refresh, SN.IsNumber, SN.AddLine, SN.LogNumber
local ItemPrice, Left, Paused, NeedsUnits = SN.ItemPrice, SN.Left, SN.Paused, SN.NeedsUnits
local Budget, Room = SN.Budget, SN.Room
local Kind = SN.Kind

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
-- shows ("selling", FRV-933): every search keeps the AH busy for about half a second, and Post would go grey each time. You
-- are buying auctions of an item ("buying", FRV-1123, scan/ItemList.lua): the client sells only from its last item search
local function BlizzardPageInTheWay()
    if FM.AHPageShown and FM.AHPageShown() == "sell" then return "selling" end
    if FM.ListHeldBy and FM.ListHeldBy() then return "buying" end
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
    -- a click's call the client keeps would be dropped by another one (scan/AHClicks.lua, FRV-1041)
    if not S.buy and FM.AHClickWaits and FM.AHClickWaits() then return "the AH is sending your last click" end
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
    S.watchAgain = nil -- (that check is over, or its watch paused or removed: no turn in the middle of a round any more)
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
-- itself (FRV-778, FM.SearchBusy holds the sniper's next search meanwhile). False when such a check sent nothing and goes on (it
-- waits for its item, or the client ignored the search: scan/SearchTaken.lua): that turn counts as none, and the item takes
-- the next free one (S.watchAgain)
local function SendWatchSearch(key)
    local now, last, lastWatch = GetTime(), S.lastSent, S.watchSent
    S.lastSent, S.watchSent, S.watchAgain = now, now, nil
    if Kind(key) == "item" and FM.SearchWatchVaried(key) then
        local itemID, sent = FM.SearchWatchSend(key)
        if itemID then
            PaceSent(sent)
            S.watchAsked[itemID] = now
        elseif FM.SearchWatchGoing() == key then
            S.lastSent, S.watchSent, S.watchAgain = last, lastWatch, key
            return false
        end
        return true
    end
    local itemID, sent = FM.SearchSend(key, "sniper", Kind(key) == "item" and "i" or nil)
    if itemID then
        S.waiting = { itemID = itemID, key = key, sent = sent, watch = true }
        PaceSent(sent)
        S.watchAsked[itemID] = now
    end
    return true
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

-- A function of a later file (Buying.lua, the mouse wheel), under its own name
local function FollowShift() return SN.FollowShift() end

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
    local key, watch, round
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
        -- of a round that had its watched item already (it went in the middle, held back for a hot item, FRV-615, or because
        -- its last turn sent nothing, FRV-1267)
        local watches = CountWatches(b) > 0
        local may = watches and MayGo("watch", hot)
        if not watches then S.held.watch = nil end
        if may and (hot or S.watchAgain or (S.roundStart and S.roundDone == n and not S.roundSeen.watch)) then watch = NextWatch(b, hot ~= nil) end
        if not watch then key = NextSniped(b, hot) end
        S.lastKey, round = key, true
        if key then CountRound(n + (S.roundSeen.watch and 1 or 0), key) end
    end
    if watch then
        if SendWatchSearch(watch) and round then
            S.held.watch = nil
            CountRound(n + 1, "watch")
        end
    elseif key then
        SendSearch(key)
    end
end

local function SafeTick()
    local ok, err = pcall(Tick)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- Handed on to the files after this one
SN.BlizzardBuying, SN.BuyPageItem, SN.BlizzardPageInTheWay = BlizzardBuying, BuyPageItem, BlizzardPageInTheWay
SN.HoldReason, SN.DeepScanBusy, SN.Searchable, SN.WritePace = HoldReason, DeepScanBusy, Searchable, WritePace
SN.PaceAnswered, SN.AHObjects, SN.CountSearchable = PaceAnswered, AHObjects, CountSearchable
SN.CountWatches, SN.WatchPageShown, SN.AskedAsWatch = CountWatches, WatchPageShown, AskedAsWatch
SN.WatchedText, SN.Fresh, SN.SafeTick = WatchedText, Fresh, SafeTick
