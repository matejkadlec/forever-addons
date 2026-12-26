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

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local string_format = string.format

local HOLD = 60 -- seconds after your last click before the searches in the background go on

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

---------------------------------------------------------------- the log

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
    local last, ah = L.last, C_AuctionHouse
    local known = ""
    if ah and ah.GetAuctionInfoByID then
        local ok, info = pcall(ah.GetAuctionInfoByID, auctionID)
        if ok and not FM.IsSecret(info) then known = type(info) == "table" and "1" or "0" end
    end
    local own = L.own[FM.ItemIDFromKey(key) or 0]
    return Seconds(own and GetTime() - own) .. ","
        .. (last and tostring(last.itemID) .. (last.suffix ~= 0 and ":" .. last.suffix or "") or "") .. ","
        .. Seconds(SinceScan()) .. "," .. known
end
