local _, FM = ...

-- One search queue for the sniper, the Sell tab and the Buy tab (FRV-50, FRV-97; until 1.71 the sniper's own pacing in
-- scan/sniper/). Every search of any of them goes out through FM.SearchSend: C_AuctionHouse.SendSearchQuery of one
-- item (no HasRestrictions; an item sold per auction is searched as Blizzard's own pages search one, ItemForms below,
-- FRV-744, FRV-758), one at a time (the next waits for the answer, at most RESULT_TIMEOUT), at least GAP seconds apart (the
-- sniper's own follow each other at the pace of the AH's throttle, FRV-715), only while the AH's throttle is ready, never
-- in combat, never while a deep scan wants the AH or reads it (FRV-130), and never while a purchase is on its way: the
-- Buy tab's, the sniper's or one in Blizzard's buy window.
--   * the sniper asks from its own tick while it snipes; its searches come first
--   * Blizzard's documentation restricts search queries to 100 calls a minute (AuctionHouseDocumentation.lua). GAP keeps
--     the other askers under it; the sniper, which is faster in the hours the AH answers quickly, searches only while
--     FM.SearchAllowed says so (FRV-715): BURST searches in a row, then one every STEADY seconds, so at most 99 in any
--     minute and never a long pause. Every caller's searches count
--   * every other check is a request for one item in one list, never an item twice, and has one of two classes (FRV-728):
--     asked: somebody waits for this price (a row selected on Buying or Selling, Refresh). Asked requests go
--     first, the newest of them first; an asker's newer one replaces its older one that has not gone out. Background: the
--     rest, first in first out (the Buy tab's Check all, Undercut scan of ui/AuctionsCancel.lua, the flip check of
--     scan/Search.lua), only while no asked one waits and, for the clicks on Cancelling, no cancel is on its way
--     (FM.AuctionsCancelling, FRV-1007)
--   * Blizzard's pages: a background search waits while Blizzard shows a commodity's Sell page or Buy page, one of an
--     item sold per auction also while it shows an item's: their lists follow every search result
--     (FM.SnipePageInTheWay, scan/sniper/Search.lua). An asked one goes out (FRV-728); is the item the page's own and its last
--     answer under FM.PRICE_FRESH seconds old, that answer counts and nothing is sent
--   * the list goes out from this file's tick while the sniper does not snipe or pauses for a page of Blizzard's, and
--     while it snipes in the sniper's slot once the sniper has nothing to search or the request has waited REQUEST_WAIT
--     seconds since it was asked and since the last request went out (FM.SearchRequestTurn): the sniper and the list take
--     turns, and a price is never more than a few seconds away (while a sniped item is busy each request waits for it,
--     30 s at most, FRV-615)
--   * a request belongs to its askers ("sell", "buy", "undercut", "flips"): two that want the same item share one search.
--     FM.SearchRequestState(key, who) and how it ended (FM.SearchRequestEnded) answer for that asker's own request only,
--     so no bar shows another's check; a request that waits says what for (FM.SearchRequestText, the words of the bars)
--   * which search fits an item is one rule for every asker, FM.SearchKind (FRV-726): "c" a stackable good, "i" sold per
--     auction, nil not known. A request of an item of unknown kind asks the client for its data and waits for it, at
--     most KIND_WAIT seconds; then the item search goes out, and the plain search once when that one finds nothing
--   * gear with "of the ..." variants (FRV-759): the AH answers a search of a variant only by the variant's own key
--     (scan/VariantKeys.lua). A request may ask for one variant (bonus); it and a request of the whole item then take
--     several searches, one after another (NextSearch): the known key of the variant, else a browse search of the item's
--     name, which lists the key of every variant. A check of the whole item searches its cheapest PARTS variants and
--     knows the item's listings up to the price of the first one it left out
--   * a watched piece of gear with variants (FRV-778) is checked the same way while the sniper window is open, but outside
--     the list: each of its searches takes one turn of a watched item in the sniper's tick (FM.SearchWatchSend), so it waits
--     for hits and purchases as any watched item does and keeps the sniper's pace. Its browse search leaves the list of
--     Blizzard's Browse page alone for LIST_KEEP seconds after anybody else's browse query
--   * every request ends (FRV-726; FM.SearchRequestEnded): answered, nothing listed, no answer, or refused by the
--     client. One without an answer goes out once more by itself (TRIES). FM.SearchRequestState names where a running one
--     is. R.searchLog keeps the last LOG_MAX searches of the requests for looking into a problem (REFERENCE.md, Data
--     format); the sniper's are not in it
-- The answer is read where every search's is (scan/Search.lua, FM.live[key]), which tells this file what it found
-- (FM.SearchRead); its result event ends the wait for the next search.

local type = type
local next = next
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local pairs = pairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local table_concat = table.concat
local table_insert = table.insert
local table_remove = table.remove

local GAP = 0.65          -- at least this long between two searches (the sniper's own: its SEARCH_GAP and FM.SearchAllowed)
local STEADY = 0.63       -- the sniper may search once more after this long ...
local BURST = 4           -- ... and saves up at most this many searches: 60 / STEADY + BURST stays under 100 a minute
local RESULT_TIMEOUT = 3  -- a search without results in time is given up
local REQUEST_WAIT = 2    -- while sniping, a request takes the sniper's slot after waiting this long
local TICK = 0.2
local MAX_REQUESTS = 8    -- the list takes no more background requests than this (the Buy tab keeps at most a few in it)
local KIND_WAIT = 2       -- a request of an item whose kind is not known waits this long for the item's data
local TRIES = 2           -- the searches of one request: the second one when the first brought no answer
local READ_WAIT = 2       -- an answer whose rows could not be read in this time counts as none (scan/Search.lua reads
                          -- them 0.6 s after the event)
local LATE_WAIT = 30      -- an answer this long after the request's end is still logged as its own
local LOG_MAX = 100       -- R.searchLog keeps this many lines
local PARTS = 3           -- the variants one request searches at most, the cheapest first
local BROWSE_PAGES = 4    -- the batches of rows a browse search of a request asks for at most
local LIST_KEEP = 300     -- a watched item's browse search waits this long after anybody else's browse query (your list)
local WATCH_KEEP = 300    -- a watched item's check that took longer than this starts over: its first prices are old
local WATCH_AGAIN = 30    -- a watched item is checked again this long after its check ended (each fills that list anew) ...
local WATCH_REST = 120    -- ... and this long after one that got no answer

-- requests: the list, first to go first (the asked ones, then the background). A request: { key, call ("i" the item
-- search, "c" the plain one; nil while the item's data loads), unsure (its kind stayed unknown), told (what told the
-- kind), askers ([who] = true asked, false background; none left: nobody wants it any more), asked (one of them is), who
-- (the asker named in the log), at (when), anew (the item's last answer is known to be outdated), tries (its searches so
-- far), sent ([form] = true: the forms its searches took, ItemForms), form (the last one, "other": the answer read is that
-- of somebody else's search), levels ([the key's item level] =
-- the form sent with it), mark (the AH's traffic before the last send), sentAt, sentFirst (its first search), answeredAt, loadAt (when the item's data was asked for),
-- loading (gear that waits for it, NeedsLevel), itemEmpty (unsure: the item
-- search found nothing), bonus (one "of the ..." variant is asked for), id (key, with a bonus key|bonus), sig (what its
-- last search asked for, Sig), suffix (that search was of this suffix's key), past ([suffix] = true: searched), browsed
-- (when a browse search of its name was read to its end), seen (what that listed of the item), plain (no variant was among
-- it), union (a whole item's check of its variants: { rows, bids, bound (the price up to which every listing is in them),
-- read (how many parts) }), turn (a watched item's check, askers { watch = false }: never in the list, ready = its next
-- search waits for a turn, more = that search asks for the next rows of its browse answer, pages = how many batches) }.
-- watch: that check, one at a time; listAt: the last browse query of anybody but it; logged: [key] = a watched item whose
-- check is in the log already, this AH visit. requestSent: when the last of them went
-- out; reading: [sig] = an answered request whose rows are not read yet; ended: [id] = { [who] = { how, at } } of the
-- asker's last request of the item; worked: the form of an item sold per auction that brought listings last, this session;
-- over: [sig] = the request that ended without an answer, for one that comes later still (LATE_WAIT); parts: [sig] = the
-- searches of one variant for a check of the whole item that brought no answer yet: { of = the check, at = when the last one
-- went out, n = how many, suffix, level (of its key) }; lone: [sig] = { of = the check while it runs, else nil, suffix }: such
-- an answer came late, and its rows are not read yet (FRV-792)
local Q = { lastSent = 0, waiting = nil, requests = {}, requestSent = 0, ticker = nil, reading = {}, ended = {}, worked = nil, over = {},
    parts = {}, lone = {}, watch = nil, listAt = nil, logged = {}, credit = BURST, creditAt = 0 } -- credit: the searches saved up at creditAt (FM.SearchAllowed)
FM.searchQueue = Q -- for the tests

-- The searches saved up by now, under 0 after a row of other callers' searches
local function Credit()
    return math_min(BURST, Q.credit + (GetTime() - Q.creditAt) / STEADY)
end

local BROWSE_CALLS = { SendBrowseQuery = true, SearchForFavorites = true, SearchForItemKeys = true, RequestMoreBrowseResults = true }

-- Every search query counts, whoever sends it (the two calls whose documentation names the limit)
if FM.OnAHRequest then
    FM.OnAHRequest(function(_, call)
        if BROWSE_CALLS[call] and not Q.watchBrowses then Q.listAt = GetTime() end
        if call ~= "SendSearchQuery" and call ~= "SendSellSearchQuery" then return end
        Q.credit, Q.creditAt = Credit() - 1, GetTime()
    end)
end

-- Whether the sniper may search now without passing 100 searches a minute (FRV-715)
function FM.SearchAllowed()
    return Credit() >= 1 - 1e-6 -- (the sums of GetTime differences are not exact)
end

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
-- told yet (the Sell tab posts nothing then). What it told once counts for the session: a stack that was just split or moved
-- is "not loaded" for a moment (FRV-933)
local ahWord = {} -- [key] = "c" / "i"
function FM.SearchKind(key, loc, variant)
    local ah, waits = C_AuctionHouse, nil
    if FM.ahOpen and loc and ah and ah.GetItemCommodityStatus then
        local ok, status = pcall(ah.GetItemCommodityStatus, loc)
        if ok then
            local known = not FM.IsSecret(status)
            if known and status == 2 then ahWord[key] = "c" end
            if known and status == 1 then ahWord[key] = "i" end
            if ahWord[key] then return ahWord[key], "ah" end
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

-- The sorts Blizzard's pages of an item sold per auction send (Buyout, then Bid; Blizzard_AuctionHouseFrame.lua). Until
-- 1.191 the item search asked for Price, the sort of stackable goods and of browse searches: in the maintainer's log 54 of
-- its 55 searches got no answer at all, while Blizzard's Sell page was answered for the same items (FRV-744)
local ITEM_SORTS
function FM.ItemSearchSorts()
    if not ITEM_SORTS then
        local E = Enum and Enum.AuctionHouseSortOrder
        ITEM_SORTS = { { sortOrder = E and E.Buyout or 4, reverseSort = false }, { sortOrder = E and E.Bid or 3, reverseSort = false } }
    end
    return ITEM_SORTS
end

-- Whether an item sold per auction is a piece of gear, as Blizzard's Sell page asks before its search (isEquipment of its
-- item key), else by its item class; nil while nothing tells
local function Equipment(itemID, itemKey)
    local ah = C_AuctionHouse
    if ah.GetItemKeyInfo then
        local ok, info = pcall(ah.GetItemKeyInfo, itemKey)
        local is = ok and type(info) == "table" and info.isEquipment
        if not FM.IsSecret(is) and type(is) == "boolean" and info then return is end
    end
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not instant then return nil end
    local ok, id, _, _, _, _, classID = pcall(instant, itemID)
    if not ok or id == nil or type(classID) ~= "number" then return nil end
    return classID == 2 or classID == 4
end

-- The whole item keys the AH itself showed this session ([itemID] = { itemID, itemLevel, itemSuffix, battlePetSpeciesID };
-- browse rows, your auctions (scan/Ledger.lua), an answer's rows): what a search by key asks for. several: the AH showed
-- the item at more than one item level, so no one key finds all of its auctions
local itemKeys, several = {}, {}
-- bonus: the bonus IDs of the link beside it, for a key of one variant (scan/VariantKeys.lua)
function FM.LearnItemKey(itemKey, bonus)
    FM.LearnVariantKey(itemKey, bonus)
    if type(itemKey) ~= "table" or type(itemKey.itemID) ~= "number" or FM.IsSecret(itemKey.itemID) or FM.IsSecret(itemKey.itemLevel)
        or not FM.WholeItemKey(itemKey) then
        return
    end
    local id, level = itemKey.itemID, itemKey.itemLevel or 0
    local was = itemKeys[id]
    if was and was.itemLevel > 0 then
        if level == 0 then return end -- (a bare key tells less)
        if was.itemLevel ~= level then several[id] = true end
    end
    itemKeys[id] = { itemID = id, itemLevel = level, itemSuffix = 0,
        battlePetSpeciesID = not FM.IsSecret(itemKey.battlePetSpeciesID) and itemKey.battlePetSpeciesID or 0 }
end

-- The key the item's auctions most likely have while the AH showed none yet: its own item level; nil while the client
-- does not tell it
local function LevelKey(itemID)
    local levelOf = C_Item and C_Item.GetDetailedItemLevelInfo
    if not levelOf then return nil end
    local ok, level = pcall(levelOf, itemID)
    if not ok or type(level) ~= "number" or FM.IsSecret(level) or level <= 0 then return nil end
    local okKey, itemKey = pcall(C_AuctionHouse.MakeItemKey, itemID, level)
    return okKey and type(itemKey) == "table" and itemKey or nil
end

-- The item keys a browse search by item ID asks for (C_AuctionHouse.SearchForItemKeys): the bare one, and for gear beside
-- it the key its auctions have, the AH's own or one of its own item level (FRV-762: by the bare key alone the AH hardly
-- ever answered for gear, FRV-758). Empty when the client makes none
function FM.BrowseKeys(itemID)
    local ok, bare = pcall(C_AuctionHouse.MakeItemKey, itemID)
    if not ok or type(bare) ~= "table" then return {} end
    local own = itemKeys[itemID]
    if not (own and own.itemLevel > 0) then own = Equipment(itemID, bare) and LevelKey(itemID) or nil end
    return { bare, own }
end

-- The browse query of a text as Blizzard's own search box sends it on Enter with its filters untouched
-- (AuctionHouseSearchBarMixin:StartSearch, AUCTION_HOUSE_DEFAULT_FILTERS): no level range and every quality, each named.
-- Until 1.198 ours named neither, and a click's search of an item Enter found came back empty (FRV-762)
local QUALITIES = { "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact" }
function FM.BrowseQuery(text, sorts)
    local enum = Enum and Enum.AuctionHouseFilter or {}
    local filters = {}
    for i, name in ipairs(QUALITIES) do filters[i] = enum[name .. "Quality"] or 5 + i end
    return { searchString = text, sorts = sorts, minLevel = 0, maxLevel = 0, filters = filters }
end

-- The deep scan reads or saves its list, or its request waits for a free AH or the server's answer (FRV-130: the
-- searches hold back so that the AH gets free for it)
function FM.SearchDeepScanBusy()
    local state = FM.deep and FM.deep.state
    if state == "walking" or state == "saving" then return true end
    return FM.DeepScanWantsAH ~= nil and FM.DeepScanWantsAH()
end

-- What a search asks for: an item ID (a number or an item key without a suffix: the item as a whole), one variant's
-- "itemID:itemSuffix"
local function Sig(item)
    if type(item) ~= "table" then return item end
    return FM.WholeItemKey(item) and item.itemID or item.itemID .. ":" .. tostring(item.itemSuffix)
end

-- A request's name in the list: two that want the same share one
local function Id(key, bonus)
    return bonus and bonus ~= "" and key .. "|" .. bonus or key
end

-- One line of R.searchLog per search of a request: "<minute>,<key>,<asker>,<kind>,<told>,<call>,<end>,<rows>,<ms>,
-- <traffic>" (the requests of anybody since it went out and the AH's throttle events, scan/AHTraffic.lua)
local function Log(r, how, rows, full)
    if r.turn and not r.log then return end -- (a watched item's first check of the visit only: it is checked all the time)
    local data = FM.R and FM.R()
    if type(data) ~= "table" then return end
    if type(data.searchLog) ~= "table" then data.searchLog = {} end
    local log = data.searchLog
    local ms = r.answeredAt and r.sentAt and tostring(math_floor((r.answeredAt - r.sentAt) * 1000 + 0.5)) or ""
    log[#log + 1] = table_concat({ FM.Enc(math_floor((FM.Now() - FM.EPOCH) / 60)), r.key, r.who, r.unsure and "?" or r.call,
        r.told or "", r.form or (r.call == "i" and "item" or "plain"), how, rows and (rows .. (full and "" or "+")) or "", ms,
        r.mark and FM.AHTrafficRequests(r.mark) .. " " .. FM.AHTrafficEvents(r.mark) or "" }, ",")
    while #log > LOG_MAX do table_remove(log, 1) end
end
FM.SearchLog = Log -- a click's search in Blizzard's window (ui/AHButton.lua, FRV-762)

-- A request's class and the asker the log names, from the askers it has now
local function Settle(r)
    r.asked = false
    for who, asked in pairs(r.askers) do
        r.asked = r.asked or asked
        if r.askers[r.who] == nil then r.who = who end
    end
end

-- Into the list behind the asked ones: the last of those, or the first of the background
local function Place(r)
    local at = 1
    while Q.requests[at] and Q.requests[at].asked do at = at + 1 end
    table_insert(Q.requests, at, r)
end

-- The request ended this way for its askers (askedOnly: for those who asked, the background ones wait on)
local function EndFor(r, how, askedOnly)
    local ended = Q.ended[r.id] or {}
    Q.ended[r.id] = ended
    for who, asked in pairs(r.askers) do
        if asked or not askedOnly then ended[who] = { how = how, at = GetTime() } end
    end
end

-- Back into the list for its next search, right after the asked requests that wait (the rows looked at); a watched item's
-- waits for its next turn
local function Requeue(r)
    if r.turn then
        r.ready = true
        return
    end
    for i, other in ipairs(Q.requests) do
        if other.id == r.id then -- asked anew meanwhile: that request goes on, for these askers too
            for who, asked in pairs(r.askers) do other.askers[who] = other.askers[who] or asked end
            local was = other.asked
            Settle(other)
            if other.asked ~= was then
                table_remove(Q.requests, i)
                Place(other)
            end
            return
        end
    end
    Place(r)
end

-- The request is over
local function End(r, how)
    EndFor(r, how)
    if Q.watch == r then Q.watch = nil end
    if how == "silent" and r.sig then Q.over[r.sig] = r end
    if FM.BuyCheckEnded then FM.BuyCheckEnded(r.key, r.bonus) end -- the Buy tab's bar (ui/buy/Frames.lua)
    if FM.UpgradeCheckEnded then FM.UpgradeCheckEnded(r.key, r.bonus) end -- the Upgrades buy window (ui/UpgradeBuy.lua)
end

---------------------------------------------------------------- the searches of gear with variants (FRV-759)

-- Nobody else's browse query of the last LIST_KEEP seconds filled the list of Blizzard's Browse page
local function ListFree()
    return not Q.listAt or GetTime() - Q.listAt >= LIST_KEEP
end

-- A browse search replaces the list of Blizzard's Browse page: only for a price somebody waits for, the Buy tab's Check
-- all included, and for a watched item while that list is nobody's; never for the other checks that run by themselves
local function MayBrowse(r)
    local ah = C_AuctionHouse
    return (r.asked or r.askers.buy ~= nil or r.turn and ListFree()) and ah.SendBrowseQuery ~= nil and ah.GetBrowseResults ~= nil
end

-- Gear whose key nothing tells yet: not shown by the AH, no item level from the client. Only the search of the bare item ID
-- would be left, and the AH answers none of those (FRV-759): a browse search shows its keys
local function Keyless(itemID)
    if itemKeys[itemID] or LevelKey(itemID) then return false end
    local ok, itemKey = pcall(C_AuctionHouse.MakeItemKey, itemID)
    return ok and Equipment(itemID, itemKey) ~= false
end

-- The request is of gear whose variants have keys of their own, or whose keys are not known at all
local function Varied(r)
    if r.call ~= "i" or r.unsure or r.plain then return false end
    local itemID = FM.ItemIDFromKey(r.key)
    return r.bonus ~= nil or FM.HasVariants ~= nil and FM.HasVariants(r.key) or FM.VariantsKnown(itemID)
        or MayBrowse(r) and Keyless(itemID)
end

local function Tried(r)
    local n = 0
    for _ in pairs(r.past or {}) do n = n + 1 end
    return n
end

-- What such a request does next: "variant" and the key to search, "browse" (the item's name), "item" (the Sell page's
-- search of the bare item ID: nothing tells a key), "plain" (as any gear, ItemForms: no variant is listed), "wait" (the client
-- loads names); or its end: "none" (a browse search read to its end does not list it), "union" (the variants of a whole
-- item are read), "silent"
local function NextSearch(r)
    local itemID, now = FM.ItemIDFromKey(r.key), GetTime()
    if not r.browsed and not r.union and MayBrowse(r) and not (r.bonus and FM.VariantKeyOf(itemID, r.bonus)) then
        if FM.ItemBaseName(itemID) then return "browse" end
        if now - r.at < KIND_WAIT then
            if not r.named then FM.SearchLoadItem(r.key) end
            r.named = true
            return "wait"
        end
    end
    if r.bonus then
        local known, untold = FM.VariantKeyOf(itemID, r.bonus)
        if known then return "variant", known.itemKey end
        if r.browsed and untold[1] and now - r.browsed < KIND_WAIT then return "wait" end
        for _, e in ipairs(untold) do
            -- (the links of its answer tell which variant the key is)
            if not (r.past and r.past[e.suffix]) and Tried(r) < PARTS then return "variant", e.itemKey end
        end
        if r.browsed and not untold[1] then return "none" end
        return (r.browsed or r.past) and "silent" or "item"
    end
    -- (nobody waits for it; a watched item's check never ends in the search the AH leaves unanswered)
    if not r.browsed then return r.turn and "silent" or "plain" end
    if not r.seen[1] then return "none" end
    local variants = false
    for _, e in ipairs(r.seen) do variants = variants or e.suffix ~= 0 end
    if not variants then
        r.plain = true
        return "plain"
    end
    r.union = r.union or { rows = {}, bids = {}, read = 0 }
    for _, e in ipairs(r.seen) do
        if not (r.past and r.past[e.suffix]) and Tried(r) < PARTS then return "variant", e.itemKey end
    end
    return "union"
end

-- The listings of a whole item's variants together: up to the price of the cheapest variant that was not read
local function EndUnion(r)
    local u = r.union
    for _, e in ipairs(r.seen) do
        if r.past[e.suffix] ~= "read" and e.min then u.bound = math_min(u.bound or e.min - 1, e.min - 1) end
    end
    local n = u.read > 0 and FM.SearchUnion(r.key, u.rows, u.bids, u.bound, r.sentFirst) or 0
    if u.read == 0 or (u.bound and n == 0) then return End(r, "silent") end
    End(r, n > 0 and "answered" or "empty")
end

local ENDS = {
    silent = function(r) End(r, "silent") end,
    union = EndUnion,
    none = function(r)
        if r.bonus then FM.SearchVariantAbsent(r.key, r.bonus, r.sentFirst) else FM.SearchUnion(r.key, {}, {}, nil, r.sentFirst) end
        End(r, "empty")
    end,
}

-- On to the request's next search, or its end
local function Continue(r)
    if next(r.askers) == nil then return end -- dropped
    r.tries = 0
    local what = NextSearch(r)
    if ENDS[what] then return ENDS[what](r) end
    Requeue(r)
end

-- A search of a request is over: "answered" or "empty" (nothing listed) end the request; "silent" (no answer, or one that
-- told nothing) and "refused" send it once more, and end it the second time. An item of unknown kind is searched the plain
-- way then, also after an item search that found nothing. A variant's key that was one of several to search: the next one
local function SearchOver(r, how)
    if next(r.askers) == nil then return end -- dropped
    local failed = how == "silent" or how == "refused"
    if failed and r.tries < TRIES then
        if r.unsure then r.call = "c" end
        Requeue(r)
        return
    end
    if r.suffix then
        local known = r.bonus and FM.VariantKeyOf(FM.ItemIDFromKey(r.key), r.bonus)
        if not (known and known.suffix == r.suffix) then
            r.past = r.past or {}
            r.past[r.suffix] = r.past[r.suffix] or true
            return Continue(r)
        end
    end
    End(r, how)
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
    for sig, r in pairs(Q.reading) do
        if now - r.answeredAt >= READ_WAIT then
            Q.reading[sig] = nil
            Log(r, "unread")
            SearchOver(r, "silent")
        end
    end
end

-- A search of another asker than who is on its way or went out less than GAP seconds ago (the sniper checks its own
-- searches itself), or a click's search in Blizzard's window waits for its turn or its answer
function FM.SearchBusy(who)
    Expire()
    if FM.AHSearchWaits and FM.AHSearchWaits() then return true end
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

-- The item a page of Blizzard's shows, nil while it is closed or does not tell (only reads the page)
local function ItemOf(page)
    if not Shown(page) then return nil end
    local ok, itemID = pcall(function()
        if type(page.itemKey) == "table" then return page.itemKey.itemID end -- an item's Buy page
        if type(page.GetItemID) == "function" then -- a commodity's Buy page (its list's item until its link is known)
            return page:GetItemID() or type(page.ItemList) == "table" and page.ItemList.itemID or nil
        end
        local loc = type(page.GetItem) == "function" and page:GetItem() -- the two Sell pages: the bag item's place
        return loc and C_Item.DoesItemExist(loc) and C_Item.GetItemID(loc) or nil
    end)
    return ok and type(itemID) == "number" and not FM.IsSecret(itemID) and itemID or nil
end

local PAGES = { "CommoditiesBuyFrame", "CommoditiesSellFrame", "ItemBuyFrame", "ItemSellFrame" }

-- The item is the one a Buy or Sell page of Blizzard's shows
local function OnPage(key)
    local ahFrame, itemID = _G.AuctionHouseFrame, FM.ItemIDFromKey(key)
    if type(ahFrame) ~= "table" or not itemID then return false end
    for _, name in ipairs(PAGES) do
        if ItemOf(ahFrame[name]) == itemID then return true end
    end
    return false
end

-- A page of Blizzard's whose list a background search would replace (kind "i": of an item sold per auction): a
-- commodity's Sell page, any commodity's Buy page (the sniper's own pause lets the one of a sniped item be, where it
-- searches that item only; review round 1 of PR 100), and for an item sold per auction its Buy and Sell pages
local function PageHolds(kind)
    if FM.SnipePageInTheWay and FM.SnipePageInTheWay() then return true end
    local ahFrame = _G.AuctionHouseFrame
    if type(ahFrame) ~= "table" then return false end
    if Shown(ahFrame.CommoditiesBuyFrame) then return true end
    return kind == "i" and (Shown(ahFrame.ItemBuyFrame) or Shown(ahFrame.ItemSellFrame))
end

-- A purchase on its way keeps the AH to itself: the Buy tab's (its confirm goes first, FRV-496), the sniper's, or
-- Blizzard's buy window
local function Purchasing()
    return FM.PurchaseWaits ~= nil and FM.PurchaseWaits() or FM.SnipeBuying ~= nil and FM.SnipeBuying()
        or FM.BlizzardBuying ~= nil and FM.BlizzardBuying()
end

-- Why no search may go out now (nil = it may): "closed" (the AH), "combat", "scan" (a deep scan), "purchase", "answer"
-- (one is on its way, or went out less than gap seconds ago; a click's search in Blizzard's window), "throttle" (the AH's), "none" (no such call)
function FM.SearchHeld(gap)
    Expire()
    if not FM.ahOpen then return "closed" end
    if InCombatLockdown and InCombatLockdown() then return "combat" end
    if FM.SearchDeepScanBusy() then return "scan" end
    if Purchasing() then return "purchase" end
    if Q.waiting or GetTime() - Q.lastSent < (gap or GAP) then return "answer" end
    if FM.AHSearchWaits and FM.AHSearchWaits() then return "answer" end -- a click's (ui/AHButton.lua)
    local ah = C_AuctionHouse
    if not (ah and ah.SendSearchQuery and ah.MakeItemKey) then return "none" end
    if ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady() then return "throttle" end
    return nil
end

-- The sniper snipes: the list waits for its turn in the sniper's tick, which rests while a page of Blizzard's is in its
-- way (an asked request goes out from here then, FRV-728)
local function SniperHasAH()
    return FM.SnipeIsActive ~= nil and FM.SnipeIsActive() and not (FM.SnipePageInTheWay and FM.SnipePageInTheWay())
end

-- The forms a search of an item sold per auction can take (FRV-744, FRV-758), the first to try first:
--   * "key": SendSearchQuery of the item's own key with your auctions apart, as Blizzard's Buy page sends it: the key the
--     AH showed, else (no gear) the bare one
--   * "level": the same with a key made of the item's own item level, while the AH showed none (NeedsLevel: the request
--     waits for the item's data first); its empty answer proves nothing. For no gear it is the second try: the sell search
--     is gear's
--   * "item": the Sell page's SendSellSearchQuery of the bare item ID, every "of the ..." variant in one answer. In the
--     maintainer's log of 2026-12-17 to 19 one of 66 such searches got an answer, and that one may have been Blizzard's own
--     page's, while a search by key was answered for one of the items in the same minute (docs/forever-api-notes.md)
-- Gear with "of the ..." variants, and an item the AH shows at several item levels, has no one key: "item" only (a request
-- of the first takes other ways before it, NextSearch: "variant", the search by a variant's own key as "key" sends it, and
-- "browse"). The form that brought listings last (Q.worked) goes first. plain: no variant of the item is listed
local function ItemForms(itemID, itemKey, key, plain)
    local forms
    local known = itemKeys[itemID]
    if several[itemID] or not plain and FM.HasVariants and FM.HasVariants(key) then
        forms = { "item" }
    elseif known and known.itemLevel > 0 then
        forms = { "key", "item" }
    elseif Equipment(itemID, itemKey) == false then
        forms = { "key", LevelKey(itemID) and "level" or "item" }
    else
        forms = { LevelKey(itemID) and "level" or "item", "item" }
    end
    if #forms > 1 and forms[2] == Q.worked then forms[1], forms[2] = forms[2], forms[1] end
    return forms
end

-- A piece of gear whose own key the AH did not show and whose item level the client does not tell yet: its data is needed
-- for the search by key (an unloaded item has none; review round 1 of PR 285)
local function NeedsLevel(key)
    local itemID = FM.ItemIDFromKey(key)
    if not (itemID and C_Item and C_Item.GetDetailedItemLevelInfo) or itemKeys[itemID] or several[itemID]
        or FM.HasVariants and FM.HasVariants(key) or LevelKey(itemID) then
        return false
    end
    local ok, itemKey = pcall(C_AuctionHouse.MakeItemKey, itemID)
    return ok and Equipment(itemID, itemKey) ~= false
end

-- Sends the search of one item for who ("sniper", "sell", "buy", "undercut", "flips"; kind "i" = an item sold per auction,
-- "c" a stackable good; form: one of ItemForms', nil = the first of them, or "variant" with its key or "browse"); returns
-- its item ID and the time it went out, nil when the client refused it. Third value the form, fourth the item level of the
-- key sent. The caller has checked FM.SearchHeld (the sniper: its own checks of the same things)
function FM.SearchSend(key, who, kind, form, variantKey)
    local itemID = FM.ItemIDFromKey(key)
    local ah = C_AuctionHouse
    if not (itemID and ah and ah.MakeItemKey and ah.SendSearchQuery) then return nil end
    local ok, itemKey = pcall(ah.MakeItemKey, itemID)
    local now = GetTime()
    Q.lastSent, Q.by = now, who
    if not ok or type(itemKey) ~= "table" then return nil end
    form = kind == "i" and (form or ItemForms(itemID, itemKey, key)[1]) or "plain"
    if form == "browse" then
        if not pcall(ah.SendBrowseQuery, FM.BrowseQuery(FM.ItemBaseName(itemID), Sorts())) then return nil, nil, form end
        Q.waiting = { itemID = itemID, sig = "browse", number = FM.VariantAnswer(), pages = 1, key = key, sent = now, who = who }
        return itemID, now, form
    end
    if form == "item" and ah.SendSellSearchQuery then
        if not pcall(ah.SendSellSearchQuery, itemKey, FM.ItemSearchSorts(), false) then return nil, nil, form end
    elseif form == "plain" then
        if not pcall(ah.SendSearchQuery, itemKey, Sorts(), false) then return nil, nil, form end
    else
        -- (a key the AH showed itself finds the item: an empty answer to it means none listed, scan/Search.lua)
        local known = variantKey or form == "key" and itemKeys[itemID]
        if known and FM.SearchKeyKnown then FM.SearchKeyKnown(known) end
        itemKey = known or form == "level" and LevelKey(itemID) or itemKey
        if not pcall(ah.SendSearchQuery, itemKey, FM.ItemSearchSorts(), true) then return nil, nil, form end
    end
    Q.waiting = { itemID = itemID, sig = Sig(itemKey), key = key, sent = now, who = who }
    return itemID, now, form, itemKey.itemLevel or 0
end

-- The search of one variant for a check of the whole item that this answer is of: one that brought none yet, of the last
-- LATE_WAIT seconds; nil without one
local function PartOf(sig, level)
    local part = Q.parts[sig]
    if not part or GetTime() - part.at > LATE_WAIT or (level and part.level and level ~= part.level) then return nil end
    part.n = part.n - 1
    if part.n < 1 then Q.parts[sig] = nil end
    return part
end

-- Whether a check is not over: it waits for its turn, its search is on its way or an answer of it is read next
local function Goes(r)
    if r == Q.watch or Q.waiting and Q.waiting.request == r then return true end
    for _, waiting in ipairs(Q.requests) do
        if waiting == r then return true end
    end
    for _, read in pairs(Q.reading) do
        if read == r then return true end
    end
    return false
end

-- A result of this item came in: its wait is over, its rows are read next (scan/Search.lua). An answer that comes after
-- its time, while the request waits to go out once more, is taken too, also for a watched item's check, which waits for its
-- turn (FRV-792); one after the request's end is only logged ("late"). A check of the whole item that went on to another
-- variant meanwhile takes the listings of the late one all the same (Q.lone, FM.SearchRead)
-- item: its ID, or the item key of one variant's answer. level: the item level of the answer's key (an item sold per
-- auction), which tells the search it answers
function FM.SearchAnswered(item, level)
    local w, sig = Q.waiting, Sig(item)
    local part = PartOf(sig, level)
    local r
    if w and w.sig == sig then
        Q.waiting, r = nil, w.request
        part = nil
    else
        for i, waiting in ipairs(Q.requests) do
            if waiting.tries > 0 and waiting.sig == sig then
                r = table_remove(Q.requests, i)
                break
            end
        end
        local watch = Q.watch
        if not r and watch and watch.ready and watch.tries > 0 and watch.sig == sig then
            r = watch
            r.ready = nil
        end
    end
    -- (by itself it says nothing of the whole item: FM.SearchPart, FM.SearchPartOfItem)
    Q.lone[sig] = part and not r and { of = Goes(part.of) and part.of or nil, suffix = part.suffix } or nil
    local over = Q.over[sig]
    Q.over[sig] = nil
    if r then
        r.answeredAt = GetTime()
        -- (an item level no search of ours had: Blizzard's page or another AddOn asked; its listings count all the same)
        if level and r.levels then r.form = r.levels[level] or "other" end
        Q.reading[sig] = r
    elseif over and GetTime() - over.sentAt <= LATE_WAIT and not (level and over.levels and not over.levels[level]) then
        over.answeredAt = GetTime()
        if level and over.levels then over.form = over.levels[level] end
        Log(over, "late")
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

-- Whether an answer of this variant's key is one the queue asked for, and the bonus it asked for when the key is that
-- variant's (scan/Search.lua, before it keeps the answer)
function FM.SearchWants(itemKey)
    local r = Q.reading[Sig(itemKey)]
    if not r and Q.lone[Sig(itemKey)] then return Q.lone[Sig(itemKey)].of ~= nil, nil end
    if not (r and r.suffix) then return false, nil end
    local known = r.bonus and FM.VariantKeyOf(FM.ItemIDFromKey(r.key), r.bonus)
    return true, known and known.suffix == r.suffix and r.bonus or nil
end

-- Whether an answer of the item's key without a suffix is only one part of a check of its variants (FRV-759), also one that
-- came too late for that check (FRV-792)
function FM.SearchPart(itemID)
    local r = Q.reading[itemID]
    if not r then return Q.lone[itemID] ~= nil end
    return r.suffix == 0
end

-- Whether an answer of this variant's key is one part of a check of the item as a whole: its price watch waits for what the
-- check puts together (FM.SearchUnion), as the live entry may still hold listings of the variants not read yet (FRV-778);
-- one that came too late for its check tells the watch nothing either (FRV-792)
function FM.SearchPartOfItem(itemKey)
    local sig = Sig(itemKey)
    local r = Q.reading[sig]
    if not r then return Q.lone[sig] ~= nil end
    return r.union ~= nil
end

-- The listings of one variant's answer (item: its key or the item's ID, list, bids) join the check of the whole item
local function AddPart(r, suffix, item, list, bids)
    local u = r.union
    local bonus = type(item) == "table" and FM.VariantBonus(item) or ""
    for from, into in pairs({ [list or {}] = u.rows, [bids or {}] = u.bids }) do
        for _, row in ipairs(from) do
            row.bonus = row.bonus or bonus
            into[#into + 1] = row
        end
    end
    u.read = u.read + 1
    r.past = r.past or {}
    r.past[suffix] = "read"
end

-- What an answer of this item held (scan/Search.lua, once it is kept): rows, whether that is all of them, and whether
-- it is the item's newest live entry now (stored: an empty one counts only where it proves that nothing is listed).
-- item: its ID, or one variant's item key, then with the answer's rows and those without a buyout
function FM.SearchRead(item, rows, full, stored, list, bids)
    local sig = Sig(item)
    local r = Q.reading[sig]
    local lone = Q.lone[sig]
    Q.lone[sig] = nil
    if not r then
        -- (a late one, FRV-792: never twice in one check)
        local of = lone and lone.of
        if of and stored and not (of.past and of.past[lone.suffix] == "read") then AddPart(of, lone.suffix, item, list, bids) end
        return
    end
    Q.reading[sig] = nil
    Log(r, rows > 0 and "rows" or "empty", rows, full)
    if r.call == "i" and rows > 0 and r.form ~= "other" and not r.suffix then Q.worked = r.form end
    if rows == 0 and full and r.call == "i" then r.itemEmpty = true end
    if r.union and stored then AddPart(r, r.suffix, item, list, bids) end
    SearchOver(r, not stored and "silent" or rows > 0 and "answered" or "empty")
end

-- A browse answer came in and its keys are learned (scan/Search.lua): is it the one a request sent, its rows tell which
-- key to search next. The rest of a longer answer is asked for from the tick, unless the variant's key is among these
function FM.SearchBrowsed()
    local ah, w = C_AuctionHouse, Q.waiting
    local r = w and w.sig == "browse" and w.request or nil
    if r and w.number ~= FM.VariantAnswer() then return end -- somebody else's query took its place
    for i, waiting in ipairs(Q.requests) do -- (one that came after its time)
        if not r and waiting.tries > 0 and waiting.sig == "browse" and waiting.number == FM.VariantAnswer() then
            r, w = waiting, nil
            table_remove(Q.requests, i)
            break
        end
    end
    if not r then return end
    local ok, rows = pcall(ah.GetBrowseResults)
    rows = ok and type(rows) == "table" and #rows or 0
    local okFull, full = pcall(ah.HasFullBrowseResults)
    full = okFull and not FM.IsSecret(full) and full == true
    local itemID = FM.ItemIDFromKey(r.key)
    local found = r.bonus and FM.VariantKeyOf(itemID, r.bonus)
    if not (full or found) then
        if not w then return Requeue(r) end
        if rows == 0 then return end -- (its rows are still to come)
        w.sent = GetTime()
        if w.pages < BROWSE_PAGES and ah.RequestMoreBrowseResults then
            if r.turn then -- (its next rows take a turn of their own)
                Q.waiting, r.more, r.pages = nil, true, w.pages + 1
                return Requeue(r)
            end
            w.pages, w.more = w.pages + 1, true
            return
        end
    end
    if w then Q.waiting = nil end
    r.answeredAt = GetTime()
    Log(r, rows > 0 and "rows" or "empty", rows, full)
    if not (full or found) then return End(r, "silent") end
    if full then r.browsed, r.seen = GetTime(), FM.VariantsSeen(itemID, r.number) end
    Continue(r)
end

-- The place of a request in the list by its id, nil when it is not there
local function Find(id)
    for i, r in ipairs(Q.requests) do
        if r.id == id then return i end
    end
    return nil
end

-- Whether it is known how to search the request's item: its kind, or the item's data did not come in KIND_WAIT seconds
-- (the item search first then, never the plain one, which finds no piece of gear). Gear whose search by key needs its item
-- level waits for its data as long
local function CallKnown(r)
    local waited = GetTime() - r.at >= KIND_WAIT
    if not r.call then
        r.call, r.told = FM.SearchKind(r.key, nil, r.bonus ~= nil)
        if not r.call and waited then r.call, r.unsure = "i", true end
    end
    if r.call == "i" and not r.unsure and r.tries == 0 and not r.bonus and NeedsLevel(r.key) then
        if not r.loadAt then -- (a kind told only now)
            r.loadAt = GetTime()
            FM.SearchLoadItem(r.key)
        end
        if GetTime() - r.loadAt < KIND_WAIT then
            r.loading = true
            return false
        end
    end
    r.loading = Varied(r) and NextSearch(r) == "wait" or nil
    return r.call ~= nil and not r.loading
end

-- What keeps a background request of this kind waiting: "cancel" (one is on its way, or a click on Cancelling was a moment
-- ago and the next may follow: a search would keep the AH's throttle busy for it, FRV-1007) or "page" (one of Blizzard's)
local function BackgroundHeld(kind)
    if FM.AuctionsCancelling and FM.AuctionsCancelling() then return "cancel" end
    return PageHolds(kind) and "page" or nil
end

-- The first request that can go: its call is known, and for a background one no asked one waits and nothing holds it back;
-- nil without one
local function NextIndex()
    local asked = Q.requests[1] ~= nil and Q.requests[1].asked -- (they stand first)
    for i, r in ipairs(Q.requests) do
        if r.asked == asked and CallKnown(r) and (asked or not BackgroundHeld(r.call)) then return i end
    end
    return nil
end

-- An asked request of the item Blizzard's page shows, whose last answer is fresh: that answer counts, nothing is sent
-- (FRV-728). Not one asked anew because that answer is known to be outdated (what it listed could not be bought)
local function PageAnswers(r)
    return r.asked and not r.anew and r.tries == 0 and FM.FreshAnswer(r.key, r.bonus) ~= nil and OnPage(r.key)
end

local function AnswerFromPage()
    for i = #Q.requests, 1, -1 do
        local r = Q.requests[i]
        if PageAnswers(r) then
            EndFor(r, "answered", true)
            table_remove(Q.requests, i)
            for who, asked in pairs(r.askers) do
                if asked then r.askers[who] = nil end
            end
            Settle(r)
            if next(r.askers) ~= nil then Place(r) end -- (a background asker wants a new one)
            if FM.BuyCheckEnded then FM.BuyCheckEnded(r.key, r.bonus) end
            if FM.UpgradeCheckEnded then FM.UpgradeCheckEnded(r.key, r.bonus) end
        end
    end
end

local function Send(r)
    local form, variantKey
    if Varied(r) then
        form, variantKey = NextSearch(r)
        if ENDS[form] then return ENDS[form](r) end
        if form == "plain" then form = nil end
    end
    local now = GetTime()
    if not r.turn then Q.requestSent = now end -- (a watched item's turn takes none of the list's)
    r.tries, r.sentAt, r.answeredAt = r.tries + 1, now, nil
    r.sentFirst = r.sentFirst or now
    r.mark = FM.AHTrafficMark and FM.AHTrafficMark() or nil
    r.suffix = variantKey and variantKey.itemSuffix or nil
    if r.call == "i" and not form then
        if r.unsure then
            form = "item" -- (its two empty answers together prove that nothing is listed, FM.SearchEmpty)
        else
            local itemID = FM.ItemIDFromKey(r.key)
            local ok, itemKey = pcall(C_AuctionHouse.MakeItemKey, itemID)
            -- the first form not sent yet, judged anew each time: the item's key or data may have come meanwhile
            local forms = ok and ItemForms(itemID, itemKey, r.key, r.plain) or { "item" }
            r.sent = r.sent or {}
            for _, f in ipairs(forms) do
                if not form and not r.sent[f] then form = f end
            end
            form = form or forms[1]
            r.sent[form] = true
        end
    end
    local sent, _, went, level = FM.SearchSend(r.key, r.who, r.call, form, variantKey)
    r.form = went
    r.sig, r.number = sent and Q.waiting.sig or nil, sent and Q.waiting.number or nil
    if level then
        r.levels = r.levels or {}
        r.levels[level] = went
    end
    if sent and r.union then
        local part = Q.parts[r.sig]
        Q.parts[r.sig] = { of = r, at = now, n = (part and now - part.at <= LATE_WAIT and part.n or 0) + 1, suffix = r.suffix, level = level }
    end
    if sent then
        Q.waiting.request = r
    else
        Log(r, "refused")
        SearchOver(r, "refused")
    end
end

local function SendRequest(i)
    local r = table_remove(Q.requests, i)
    if r then Send(r) end
end

---------------------------------------------------------------- a watched item's check by its variants (FRV-778)

-- The next rows of the browse answer of a watched item's check; false when that answer is not the newest any more
local function SendMore(r)
    r.more = nil
    if r.number ~= FM.VariantAnswer() or not pcall(C_AuctionHouse.RequestMoreBrowseResults) then return false end
    local now = GetTime()
    Q.lastSent, Q.by, r.sentAt = now, r.who, now
    Q.waiting = { itemID = FM.ItemIDFromKey(r.key), sig = "browse", number = r.number, pages = r.pages, key = r.key, sent = now,
        who = r.who, request = r }
    return true
end

-- Whether a watched item sold per auction is checked by its variants' own keys, the only search the AH answers for it;
-- second value whether its check may start now: the list of Blizzard's Browse page is free, its name is loaded (else the
-- client loads it), nobody else's check of it runs (that answer reaches the watch too), and its last one is over for a
-- while
function FM.SearchWatchVaried(key)
    local itemID = FM.ItemIDFromKey(key)
    if not (FM.HasVariants and FM.HasVariants(key) or FM.VariantsKnown and FM.VariantsKnown(itemID)) then return false, false end
    local ended = FM.SearchRequestEnded(key, "watch")
    local rest = ended and (ended.how == "silent" or ended.how == "refused") and WATCH_REST or WATCH_AGAIN
    if ended and GetTime() - ended.at < rest or not ListFree() or FM.SearchRequestState(key) then return true, false end
    if not FM.ItemBaseName(itemID) then
        FM.SearchLoadItem(key)
        return true, false
    end
    return true, true
end

-- The watched item whose check by its variants is not over, and whether its next search waits for a turn; nil without one
function FM.SearchWatchGoing()
    local r = Q.watch
    if r and GetTime() - r.at >= WATCH_KEEP then r, Q.watch = nil, nil end
    if not r then return nil, false end
    return r.key, r.ready == true
end

-- The next search of a watched item's check by its variants, the first one of a new check when none of it runs: the
-- sniper's turn for watched items (its tick passed every check of its own). Returns the item ID and when it went out, nil
-- when nothing did
function FM.SearchWatchSend(key)
    local r = Q.watch
    if not (r and r.key == key) then
        r = { key = key, id = key, call = "i", told = "gear", askers = { watch = false }, asked = false, who = "watch",
            at = GetTime(), tries = 0, turn = true, log = not Q.logged[key] }
        Q.watch, Q.logged[key] = r, true
    end
    r.ready = nil
    Q.watchBrowses = true -- (its own browse query: the list stays nobody's)
    local ok, err = pcall(function()
        if not (r.more and SendMore(r)) then Send(r) end
    end)
    Q.watchBrowses = nil
    if not ok then error(err, 0) end
    local w = Q.waiting
    if not (w and w.request == r) then return nil end
    return w.itemID, w.sent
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
    -- the next rows of a browse answer, as soon as the AH takes the request
    local w, ah = Q.waiting, C_AuctionHouse
    if w and w.more and not (ah.IsThrottledMessageSystemReady and not ah.IsThrottledMessageSystemReady()) then
        w.more, w.sent = nil, GetTime()
        pcall(ah.RequestMoreBrowseResults)
    end
    AnswerFromPage()
    if not Q.requests[1] or SniperHasAH() or FM.SearchHeld(nil) then return end
    local i = NextIndex()
    if i then SendRequest(i) end
end

local function SafeTick()
    local ok, err = pcall(Tick)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- The request whose search is on its way, or whose answer's rows are read next, and which of the two
local function Running(id)
    local w = Q.waiting
    if w and w.request and w.request.id == id then return w.request, "sent" end
    for _, r in pairs(Q.reading) do
        if r.id == id then return r, "reading" end
    end
    return nil
end

-- Somebody else asks for the item whose check for its watch is not over (FRV-778): their check is the watch's too (its
-- answer reaches it) and takes no turn of the sniper's, which a hit, a page of Blizzard's or the window's end would stop.
-- running: the search on its way that becomes theirs, an ordinary request then
local function TakeFromWatch(id, running)
    local r = Q.watch
    if r and r.id == id then
        Q.watch = nil
        Q.ended[id] = Q.ended[id] or {}
        Q.ended[id].watch = { how = "answered", at = GetTime() }
    end
    if running and running.turn then running.turn, running.ready, running.askers.watch = nil, nil, nil end
end

-- who no longer waits for the list's i-th request: it goes when nobody else wants it, else it keeps their class
local function Leave(i, who)
    local r = Q.requests[i]
    r.askers[who] = nil
    if next(r.askers) == nil then
        table_remove(Q.requests, i)
        return
    end
    local was = r.asked
    Settle(r)
    if r.asked ~= was then
        table_remove(Q.requests, i)
        Place(r)
    end
end

-- A check of one item (kind, told: FM.SearchKind's answer, nil while it is not known) for who ("sell": the Sell tab, the
-- default; "buy": the Buy tab; "undercut": Undercut scan; "flips": the flip check). asked: somebody waits for it, it
-- goes first and replaces the older one who asked for that has not gone out; else it is background work. An item whose
-- search is on its way is not searched twice: its answer is who's too, unless who asks anew (its last answer is known to
-- be outdated). bonus: only that "of the ..." variant of gear (nil or "": the item as a whole, FRV-759). A full list takes
-- no more background requests (false); returns at once
function FM.SearchRequest(key, kind, who, asked, told, anew, bonus)
    if type(key) ~= "string" or not FM.ahOpen then return false end
    who, asked = who or "sell", asked and true or false
    if bonus == "" then bonus = nil end
    local list, id = Q.requests, Id(key, bonus)
    local running = not anew and Running(id)
    local at = Find(id)
    local was = at and list[at]
    if not (asked or running or was) and #list >= MAX_REQUESTS then return false end
    if Q.ended[id] then Q.ended[id][who] = nil end -- a new check: how the last one ended counts no more
    TakeFromWatch(id, running)
    if asked then
        for i = #list, 1, -1 do
            if list[i].id ~= id and list[i].askers[who] then Leave(i, who) end
        end
        -- one on its way stays who's, but nobody looks at that row any more: its second search is background work
        local function Past(r)
            if r and r.id ~= id and r.askers[who] then
                r.askers[who] = false
                Settle(r)
            end
        end
        Past(Q.waiting and Q.waiting.request)
        for _, r in pairs(Q.reading) do Past(r) end
        at = Find(id)
    end
    if running then
        running.askers[who] = running.askers[who] or asked
        if asked then running.who = who end
        Settle(running)
    elseif was and not asked then
        was.askers[who] = was.askers[who] or false
        if kind and not was.unsure then was.call, was.told = kind, told end
    else
        -- asked for now, not at its turn: the time in the list loads it (review round 2 of PR 285)
        local load = not kind or kind == "i" and not bonus and NeedsLevel(key)
        if load then FM.SearchLoadItem(key) end
        local r = { key = key, bonus = bonus, id = id, call = kind, told = told, askers = was and was.askers or {}, asked = asked, who = who,
            at = was and was.at or GetTime(), anew = anew or was and was.anew, tries = 0, loadAt = load and GetTime() or nil }
        r.askers[who] = asked
        if at then table_remove(list, at) end
        table_insert(list, asked and 1 or #list + 1, r)
    end
    if not Q.ticker and C_Timer and C_Timer.NewTicker then Q.ticker = C_Timer.NewTicker(TICK, SafeTick) end
    SafeTick()
    return true
end

-- Whether a request waits to go out (of who when given)
function FM.SearchRequestWaiting(who)
    for _, r in ipairs(Q.requests) do
        if not who or r.askers[who] ~= nil then return true end
    end
    return false
end

-- How many requests of who wait (the Buy tab keeps a few of its own in the list)
function FM.SearchRequestCount(who)
    local n = 0
    for _, r in ipairs(Q.requests) do
        if r.askers[who] ~= nil then n = n + 1 end
    end
    return n
end

-- who wants its requests no more (the Buy tab hidden or its list changed): those of nobody else leave the list; one on
-- its way goes out no second time for who. background: only those who did not ask for (Check all stopped, FRV-729)
function FM.SearchRequestDrop(who, background)
    local function Drops(r)
        return r.askers[who] ~= nil and not (background and r.askers[who])
    end
    for i = #Q.requests, 1, -1 do
        if Drops(Q.requests[i]) then Leave(i, who) end
    end
    local function Forget(r)
        if not Drops(r) then return end
        r.askers[who] = nil
        Settle(r)
    end
    if Q.waiting and Q.waiting.request then Forget(Q.waiting.request) end
    for _, r in pairs(Q.reading) do Forget(r) end
end

-- What the list's request waits for: "combat", "scan", "purchase", "cancel" or "page" (a background one, BackgroundHeld),
-- "sniper" (its turn while sniping), "throttle", or "answer" (the searches before it)
local function Reason(r)
    local held = FM.SearchHeld(nil)
    if held == "combat" or held == "scan" or held == "purchase" then return held end
    local back = not r.asked and BackgroundHeld(r.call)
    if back then return back end
    if SniperHasAH() then return "sniper" end
    return held == "throttle" and held or "answer"
end

-- Where who's request of the item is (who nil: anyone's; bonus: that variant's, also below), nil without a running one: "loading" (it waits for the item's
-- data), "queued" and why (Reason above), "sent" (its search is on its way), "reading" (answered, its rows are read next)
function FM.SearchRequestState(key, who, bonus)
    local id = Id(key, bonus)
    local i = Find(id)
    local r = i and Q.requests[i]
    if r and (not who or r.askers[who] ~= nil) then
        if not r.call or r.loading then return "loading" end
        return "queued", Reason(r)
    end
    local running, state = Running(id)
    if running and (not who or running.askers[who] ~= nil) then return state end
    return nil
end

-- Whether who asked for that request, not as background work
function FM.SearchRequestAsked(key, who, bonus)
    local id = Id(key, bonus)
    local i = Find(id)
    local r = i and Q.requests[i]
    if r and r.askers[who] ~= nil then return r.askers[who] end
    local running = Running(id)
    return running ~= nil and running.askers[who] == true
end

local CHECKING = "Checking the price at the AH..."
local REASON_TEXT = {
    scan = "A deep scan is reading the AH: the check follows it.",
    purchase = "A purchase is on its way: the check follows it.",
    throttle = "The AH is busy: a moment.",
    combat = "In combat: the check waits.",
    cancel = "A cancel is on its way: the check follows it.", -- (background work only)
    page = "The Auction House shows an item's own page or Selling, or you buy an auction: the check waits until you leave it.", -- (background work only)
    sniper = "The sniper has the AH: the check goes out in its turn.",
}

-- The bars' words for who's running check of the item, nil without one
function FM.SearchRequestText(key, who, bonus)
    local state, reason = FM.SearchRequestState(key, who, bonus)
    if not state then return nil end
    return state == "loading" and "Loading the item's data..." or REASON_TEXT[reason] or CHECKING
end

-- Whether the search of the item on its way, or its answer read now, is for who alone (the flip check's answers are
-- logged less often, scan/Search.lua)
function FM.SearchOnlyFor(key, who)
    local r = Running(key)
    return r ~= nil and r.askers[who] ~= nil and next(r.askers, next(r.askers)) == nil
end

-- How who's last request of the item in this AH visit ended, nil without one: { how, at = GetTime() }; how = "answered",
-- "empty" (nothing listed), "silent" (no answer, also not to its second search), "refused" (the client took neither)
function FM.SearchRequestEnded(key, who, bonus)
    local of = Q.ended[Id(key, bonus)]
    return of and of[who]
end

-- Whether that request failed (no answer, refused) and no answer of any search came since
function FM.SearchRequestFailed(key, who, bonus)
    local e = FM.SearchRequestEnded(key, who, bonus)
    if not (e and (e.how == "silent" or e.how == "refused")) then return false end
    local _, t = FM.LiveAnswer(key, bonus ~= "" and bonus or nil, 0, true)
    return not (t and FM.Now() - t < GetTime() - e.at)
end

FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
    if type(itemID) == "number" and not FM.IsSecret(itemID) then FM.SearchAnswered(itemID) end
end)

FM.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    local itemID = type(itemKey) == "table" and itemKey.itemID
    if type(itemID) == "number" and not FM.IsSecret(itemID) and not FM.IsSecret(itemKey.itemSuffix) then
        local level = itemKey.itemLevel
        FM.SearchAnswered(itemKey, type(level) == "number" and not FM.IsSecret(level) and level or nil)
    end
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    Q.requests, Q.waiting, Q.reading, Q.ended, Q.over = {}, nil, {}, {}, {}
    Q.watch, Q.listAt, Q.logged, Q.parts, Q.lone = nil, nil, {}, {}, {}
    if Q.ticker then
        Q.ticker:Cancel()
        Q.ticker = nil
    end
end)
