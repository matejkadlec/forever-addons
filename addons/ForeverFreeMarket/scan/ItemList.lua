local _, FM = ...

-- Which item's auctions the client holds (FRV-1123). It takes a PlaceBid only for an auction of its last item search, whoever
-- sent it; after a search of another item the call does nothing, without an event or an error (docs/forever-api-notes.md).
-- So Buy and Bid ask here first, on the Buying tab (ui/buy/) and in the Upgrades tab's buy window (ui/UpgradeBuy.lua):
--   * FM.ListShows(key, bonus): the last item search was the item's and it is answered; an item with "of the ..." variants
--     has a key and a list for each of them and one for the item without a suffix (a check of the whole item searches them
--     one after another), so it must be the auction's own; only the Sell page's search of the bare item ID, where the AH
--     answers it, holds them all. No search seen yet: true, nothing is known against it
--   * FM.ListBonus(key, bonus): what a request of the search queue asks for to bring that list
--   * The hold: while one of the two shows an item sold per auction, for HOLD seconds after your last click there, no
--     background search goes out and the sniper rests (scan/sniper/Search.lua BlizzardPageInTheWay, which the search queue
--     asks too). The one you clicked last has it. After that the others go on: Buy then reads "Check"
--   * FM.OnListTaken: another item was searched, told in the next frame
--   * FM.ListLog: what R.buyLog keeps of all this per click (trade/Purchase.lua)
-- Being the item searched last is not enough (FRV-1265): while a deep scan's list still loads, for minutes after it came, the
-- client ignored every second click on an auction it knew, most likely because it had dropped the item's data again. So:
--   * FM.ItemReady: whether the client has all it needs of an item loaded; Buying asks for it again while it has not
--   * FM.AuctionKnown: whether the client knows an auction at all: a PlaceBid on another one does nothing
--   * FM.ScanListLoads: whether the deep scan's list is still loading
--   * FM.ReadNames: the listings whose link came without a name are read again from the client's list, FM.ListingLoads: one
--     whose "of the ..." is not known until then (FRV-1268)
--   * FM.ItemReadings, FM.AuctionReadings: these as the logs of clicks and searches keep them (FRV-1266)

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local string_format = string.format

local HOLD = 60 -- seconds after your last click before the searches in the background go on
local LIST_QUIET = 5 -- the deep scan's list has loaded once it did not change for this many seconds

-- last = the client's last item search ({ itemID, suffix, whole: of the bare item ID, shown: the suffix of the item's list it
-- has, "all" that of the bare item ID, nil before its first answer }); own[itemID] = when the item was searched last;
-- held = who has the hold and since which click ({ who, at }); holders[who] = whether it needs the list now
local L = { last = nil, own = {}, held = nil, holders = {}, told = {} }
FM.itemList = L -- for the tests

local function Parts(itemKey)
    if type(itemKey) ~= "table" then return nil end
    local id, suffix = itemKey.itemID, itemKey.itemSuffix
    if type(suffix) == "nil" then suffix = 0 end
    if type(id) ~= "number" or FM.IsSecret(id) or type(suffix) ~= "number" or FM.IsSecret(suffix) then return nil end
    return id, suffix
end

local function Taken()
    for _, fn in ipairs(L.told) do
        local ok, err = pcall(fn)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- An item search went out. Another one of the same item leaves its list in place until the answer, also when none comes: the
-- prices known can be bought at then (FRV-934)
local function Searched(itemKey, sell)
    local id, suffix = Parts(itemKey)
    if not id then return end
    local was = L.last
    local same = was ~= nil and was.itemID == id
    L.last = { itemID = id, suffix = suffix, whole = sell and suffix == 0, shown = same and was.shown or nil }
    L.own[id] = GetTime()
    if not (same and was.suffix == suffix) then C_Timer.After(0, Taken) end
end

local hooked = false
local function Hook()
    local ah = C_AuctionHouse
    if hooked or not (ah and hooksecurefunc) then return end
    hooked = true
    for _, name in ipairs({ "SendSearchQuery", "RefreshItemSearchResults" }) do
        if ah[name] then hooksecurefunc(ah, name, function(itemKey) Searched(itemKey, false) end) end
    end
    if ah.SendSellSearchQuery then hooksecurefunc(ah, "SendSellSearchQuery", function(itemKey) Searched(itemKey, true) end) end
end
FM.On("PLAYER_LOGIN", Hook)
FM.On("AUCTION_HOUSE_SHOW", Hook)

FM.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    local id, suffix = Parts(itemKey)
    local last = L.last
    if not (id and last and last.itemID == id) then return end
    -- (a search of the whole item is answered whatever key the AH names; beside variants a late answer may be one of theirs)
    local any = last.whole or last.suffix == 0 and not (FM.VariantsKnown and FM.VariantsKnown(id))
    if last.suffix == suffix or any then last.shown = last.whole and "all" or last.suffix end
end)

-- The key an auction of this bonus is listed under ("" the item without a suffix), nil while none is known
local function KeyOf(itemID, bonus)
    return bonus and FM.VariantKeyOf and FM.VariantKeyOf(itemID, bonus == "" and "s0" or bonus) or nil
end

-- Whether the client holds the list an auction of the item stands in (bonus: the auction's, nil when not told)
function FM.ListShows(key, bonus)
    local last = L.last
    if not last then return true end
    local itemID = FM.ItemIDFromKey(key)
    if last.itemID ~= itemID or not last.shown then return false end
    local own = KeyOf(itemID, bonus)
    return not own or (last.whole or own.suffix == last.suffix) and (last.shown == "all" or own.suffix == last.shown)
end

-- The bonus a request asks for so that its answer is the list of an auction of this bonus; nil: the item as a whole
function FM.ListBonus(key, bonus)
    if bonus ~= "" then return bonus end
    local itemID = FM.ItemIDFromKey(key)
    return FM.VariantsKnown and FM.VariantsKnown(itemID) and KeyOf(itemID, bonus) and "s0" or nil
end

-- fn runs after another item (or variant) was searched
function FM.OnListTaken(fn)
    L.told[#L.told + 1] = fn
end

---------------------------------------------------------------- the hold

-- needs() tells whether who ("buy", "upgrade") shows an item sold per auction that can be bought
function FM.ListHolder(who, needs)
    L.holders[who] = needs
end

-- You clicked something of who's
function FM.ListTouch(who)
    L.held = { who = who, at = GetTime() }
end

-- who lets go: you asked for other searches yourself
function FM.ListRelease(who)
    if L.held and L.held.who == who then L.held = nil end
end

-- Who keeps the list for itself now, nil for nobody
function FM.ListHeldBy()
    local held = L.held
    if not held or not FM.ahOpen or GetTime() - held.at >= HOLD then return nil end
    return L.holders[held.who] and L.holders[held.who]() and held.who or nil
end

---------------------------------------------------------------- what the client has loaded

-- Whether the client has the item's data (nil: it does not tell)
local function Cached(itemID)
    local fn = C_Item and C_Item.IsItemDataCachedByID
    if not (fn and itemID) then return nil end
    local ok, cached = pcall(fn, itemID)
    if not ok or FM.IsSecret(cached) or type(cached) ~= "boolean" then return nil end
    return cached
end

-- Whether it has what the Auction House shows of an item key (nil itemKey: the item's plain one); nil: it does not tell
local function KeyLoaded(itemID, itemKey)
    local ah = C_AuctionHouse
    if not (ah and ah.GetItemKeyInfo) then return nil end
    if type(itemKey) ~= "table" or FM.IsSecret(itemKey) or itemKey.itemLevel == nil then
        local ok, plain = pcall(function() return ah.MakeItemKey(itemID) end)
        if not ok or type(plain) ~= "table" then return nil end
        itemKey = plain
    end
    local ok, info = pcall(ah.GetItemKeyInfo, itemKey)
    if not ok or FM.IsSecret(info) then return nil end
    return info ~= nil
end

-- Whether the client knows the auction: true, false or nil (it does not tell); second what it says of it
function FM.AuctionKnown(auctionID)
    local ah = C_AuctionHouse
    if not (ah and ah.GetAuctionInfoByID) then return nil end
    local ok, info = pcall(ah.GetAuctionInfoByID, auctionID)
    if not ok or FM.IsSecret(info) then return nil end
    if type(info) ~= "table" then return false end
    return true, info
end

-- The item key and the link of an auction of the item (bonus: its variant's), each nil when not told
local function AuctionOf(key, auctionID, bonus)
    local known, info = FM.AuctionKnown(auctionID)
    local own = KeyOf(FM.ItemIDFromKey(key), bonus)
    return known, info and info.itemKey or own and own.itemKey, info and info.itemLink
end

-- Whether the client has the item loaded: its data, its item key's and, with a link, the link's name. What it does not tell
-- counts as loaded
function FM.ItemReady(itemID, itemKey, link)
    local cached, key = Cached(itemID), KeyLoaded(itemID, itemKey)
    return cached ~= false and key ~= false and not FM.LinkNameless(link)
end

-- The same of an auction of the item (nil: of the item, a commodity)
function FM.AuctionReady(key, auctionID, bonus)
    local itemKey, link
    if auctionID then _, itemKey, link = AuctionOf(key, auctionID, bonus) end
    return FM.ItemReady(FM.ItemIDFromKey(key), itemKey, link)
end

-- Whether a full scan's list changed a moment ago, whoever asked for it and whether it is still being read: it goes on for minutes
-- after it came (docs/forever-api-notes.md)
local updatedAt
FM.On("REPLICATE_ITEM_LIST_UPDATE", function() updatedAt = GetTime() end)
function FM.ScanListLoads()
    return updatedAt ~= nil and GetTime() - updatedAt < LIST_QUIET
end
FM.SCAN_LIST_LOADS = "The game is still loading the scan's list (3 to 6 minutes after a scan): a click on Buy may need a second try."

---------------------------------------------------------------- listings without a name (FRV-1268)

-- Whether it is not known yet which "of the ..." variant a listing of others (of entry.list or entry.bids) is: its link has no
-- name, no search of one variant told it, and the item can have variants. Buy takes it only when you click it
function FM.ListingLoads(e)
    if e.own or e.bonus ~= nil or not FM.LinkNameless(e.link) then return false end
    local key = FM.KeyFromLink(e.link)
    return key ~= nil and (FM.HasVariants(key) or FM.SuffixUnknown ~= nil and FM.SuffixUnknown(key))
end

-- The links with a name that the client's list of this item key has now, by auction ID; names: those seen of the item so far
local function NamedLinks(itemKey, key, names)
    local ah, links = C_AuctionHouse, {}
    local ok, n = pcall(ah.GetNumItemSearchResults, itemKey)
    if not ok or type(n) ~= "number" or FM.IsSecret(n) then return links end
    for i = 1, n do
        local r = ah.GetItemSearchResultInfo(itemKey, i)
        local id, link = type(r) == "table" and r.auctionID, type(r) == "table" and r.itemLink
        if type(id) == "number" and not FM.IsSecret(id) and type(link) == "string" and not FM.IsSecret(link) and not FM.LinkNameless(link) then
            links[id] = link
            if type(r.itemKey) == "table" then FM.LearnItemKey(r.itemKey, FM.GearBonusKey(FM.GearVariant(link))) end
            -- (different names under one item ID: variants, as scan/Search.lua marks them)
            local name = link:match("%[(.-)%]")
            if names.one and name ~= names.one then FM.MarkVariants(key) end
            names.one = names.one or name
        end
    end
    return links
end

-- The listings (nil: none) with the names there are by now: a new list, how many got theirs and how many have none yet
local function Named(list, key, lists, names)
    local out, read, left = {}, 0, 0
    for i, e in ipairs(list or {}) do
        out[i] = e
        if e.from and FM.LinkNameless(e.link) then
            lists[e.from] = lists[e.from] or NamedLinks(e.from, key, names)
            local link = lists[e.from][e.auctionID or e.ownID or 0]
            if link then
                local new = {}
                for k, v in pairs(e) do new[k] = v end
                new.link, new.from, read = link, nil, read + 1
                -- (the stand-in of a variant whose bonus IDs nobody knew stays, as in scan/Search.lua LiveVariant)
                if not e.own and not (e.bonus and e.bonus:find("^s")) then new.bonus = FM.GearBonusKey(FM.GearVariant(link)) end
                out[i] = new
            else
                left = left + 1
            end
        end
    end
    return out, read, left
end

-- Reads the item's listings without a name again from what the client holds, without a search. Returns whether one got its name
-- and whether one still has none
function FM.ReadNames(key)
    local lists, names, any, waits = {}, {}, false, false
    for _, store in ipairs({ FM.live or {}, FM.livePartial or {}, FM.liveVariant or {} }) do
        local entry = store[key]
        if type(entry) == "table" and entry.kind == "i" then
            local list, read, left = Named(entry.list, key, lists, names)
            local bids, bidsRead, bidsLeft = Named(entry.bids, key, lists, names)
            if read + bidsRead > 0 then store[key], any = FM.LiveEntryWith(entry, list, bids), true end
            waits = waits or left + bidsLeft > 0
        end
    end
    return any, waits
end

---------------------------------------------------------------- the logs

local updates = FM.RecentCounter and FM.RecentCounter(1) -- the full list's updates of the last second
if updates then FM.On("REPLICATE_ITEM_LIST_UPDATE", updates.Add) end

local function Flag(v)
    return v == nil and "" or v and "1" or "0"
end

-- What the client had loaded, for a line of a log: "<1 or 0: the item's data>,<its item key's>,<the auction's link has a
-- name>,<updates of the deep scan's list in the last second>,<items this AddOn asked for in the last 10 s>"; empty: not told
function FM.ItemReadings(itemID, itemKey, link)
    local cached = Cached(itemID) -- (read first: asking for the key's may load the item)
    local key = KeyLoaded(itemID, itemKey)
    local named = nil
    if type(link) == "string" and not FM.IsSecret(link) then named = not FM.LinkNameless(link) end
    return Flag(cached) .. "," .. Flag(key) .. "," .. Flag(named) .. "," .. (updates and updates.Count() or "") .. ","
        .. (FM.ItemsAsked and FM.ItemsAsked() or "")
end

-- The same of an auction, and before it whether the client knows it
function FM.AuctionReadings(key, auctionID, bonus)
    local known, itemKey, link = AuctionOf(key, auctionID, bonus)
    return known, FM.ItemReadings(FM.ItemIDFromKey(key), itemKey, link)
end

-- The three of them a search's line keeps: "<the item's data>,<its item key's>,<updates>"
function FM.SearchReadings(itemID, itemKey)
    local cached, key, _, n = FM.ItemReadings(itemID, itemKey):match("^(.-),(.-),(.-),(.-),")
    return cached .. "," .. key .. "," .. n
end

local function Seconds(n)
    return n and string_format("%.1f", n) or ""
end

-- Seconds since the last deep scan: since the client's full list changed last, after a /reload since your last saved one
local function SinceScan()
    if FM.deep and FM.deep.listAt then return GetTime() - FM.deep.listAt end
    local last = FM.HouseR and FM.HouseR().last
    return last and last.source == "fm" and type(last.t) == "number" and FM.Now() - last.t or nil
end

-- For a click on an auction: "<seconds since the item's own last search>,<the item searched last (":" its suffix)>,<seconds
-- since the last deep scan>,<1 when the client knows the auction, else 0>"; empty: not known
function FM.ListLog(key, auctionID)
    local last = L.last
    local known = Flag((FM.AuctionKnown(auctionID)))
    local own = L.own[FM.ItemIDFromKey(key) or 0]
    return Seconds(own and GetTime() - own) .. ","
        .. (last and tostring(last.itemID) .. (last.suffix ~= 0 and ":" .. last.suffix or "") or "") .. ","
        .. Seconds(SinceScan()) .. "," .. known
end
