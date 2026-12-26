local _, FM = ...

-- Auctionator integration (an optional dependency), both ways:
--   * it listens to Auctionator's own event bus:
--       incremental (browse) full scan finished -> light "b" records, then our deep scan may run
--       replicate full scan finished             -> Auctionator already loaded every auction with its
--                                                   link and time left, saved as a deep snapshot
--   * it writes prices into Auctionator's price database (Auctionator.Database:SetPrice, below): after
--     every deep scan, feed import and item search of ours, the lowest unit price and the quantity of
--     each item, the way Auctionator's own full scan stores them. On by default ("Feed Auctionator from
--     Forever Free Market", feedAuctionator; the maintainer's decision on FRV-434, which the setting's
--     tooltip and the READMEs tell the player), off with that setting or /ffm auctionator off
--   * a search another AddOn sends to its public API (Auctionator.API.v1.MultiSearch, MultiSearchExact and
--     MultiSearchAdvanced) shows on Buying while its own tabs are hidden (FRV-812, FM.BuyShowSent in ui/buy/Frames.lua)
-- If Auctionator is missing or its internals change, this module just stays silent.

local type = type
local tostring = tostring

-- Whether Auctionator is loaded (## OptionalDeps: it loads before ForeverFreeMarket). Without it the setting that feeds
-- its prices is greyed and says why, and /ffm auctionator says the same (FRV-432)
FM.AUCTIONATOR_MISSING = "Auctionator is not installed."
function FM.AuctionatorInstalled()
    return type(_G.Auctionator) == "table"
end

FM.aucScanRunning = false
FM.aucReplicateRunning = false

local listener = {}

local function ProcessReplicateData(scanData)
    if type(scanData) ~= "table" or #scanData == 0 then return end
    if FM.deep.state ~= "idle" then return end -- our own deep scan of the same moment wins
    local snap = FM.NewSnapshot("aucr")
    FM.deep.snap = snap
    FM.deep.state = "saving"
    if FM.UpdateAHButton then FM.UpdateAHButton() end
    local isGear, variantOf = {}, {} -- per item and per link, for this scan
    FM.RunSliced(scanData, 2000, function(entry)
        local info = type(entry) == "table" and entry.replicateInfo
        if type(info) ~= "table" then return end
        local itemID = info[17]
        if not itemID or FM.IsSecret(itemID) then return end
        local key = tostring(itemID)
        -- gear: the variant of the auction's link (FRV-200; Auctionator keeps it in entry.itemLink)
        local variant
        if isGear[key] == nil then isGear[key] = FM.IsGear ~= nil and FM.IsGear(key) and true or false end
        if isGear[key] then
            local link = entry.itemLink
            if type(link) == "string" and not FM.IsSecret(link) then
                variant = variantOf[link]
                if not variant then
                    variant = FM.GearVariant(link)
                    variantOf[link] = variant
                end
            else
                variant = ""
            end
        end
        FM.SnapshotAdd(snap, key, info[1], info[3], info[10], info[15] or info[14], entry.timeLeft, variant)
    end, function()
        FM.FinalizeSnapshot(snap, function()
            FM.deep.snap = nil
            FM.deep.state = "idle"
            if FM.UpdateAHButton then FM.UpdateAHButton() end
        end)
    end)
end

function listener:ReceiveEvent(eventName, ...)
    local full = Auctionator.FullScan and Auctionator.FullScan.Events
    local incremental = Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events
    if incremental and eventName == incremental.ScanStart then
        FM.aucScanRunning = true
    elseif incremental and eventName == incremental.ScanComplete then
        FM.aucScanRunning = false
        local ok, err = pcall(FM.ProcessBrowseScan, ..., "aucb")
        if not ok and geterrorhandler then geterrorhandler()(err) end
    elseif incremental and eventName == incremental.ScanFailed then
        FM.aucScanRunning = false -- a queued deep scan waited for it (scan/DeepScan.lua, FRV-130)
    elseif full and eventName == full.ScanStart then
        FM.aucReplicateRunning = true
        local r = FM.R()
        r.lastReplicateT, r.lastReplicateBy = FM.Now(), "aucr" -- Auctionator used the 15 minute replicate window
    elseif full and eventName == full.ScanComplete then
        FM.aucReplicateRunning = false
        local ok, err = pcall(ProcessReplicateData, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    elseif full and eventName == full.ScanFailed then
        FM.aucReplicateRunning = false
    end
end

-- Write our prices into Auctionator's price database, exactly like Auctionator's own full scan does
-- (lowest unit price + quantity per item ID), so its "Auction" tooltip line, selling tab and price
-- history stay current without running Auctionator's slow full scan. Every refresh of our own data
-- feeds it (deep scans, Battle.net feed imports, item searches), so Auctionator never shows a stale
-- price next to ours. Auctionator's own scans are left alone: it already stored them itself.
-- SetPrice is called directly (not Database:ProcessScan, whose shared ticker another search could cancel).
-- Not at a neutral Auction House: its database knows one market per realm and faction, yours (FRV-896)
local function PriceDB()
    if FM.houseScope or FM.openHouse or not FM.GetSettings().feedAuctionator then return nil end
    local auctionator = _G.Auctionator
    local db = type(auctionator) == "table" and auctionator.Database
    if type(db) ~= "table" or type(db.SetPrice) ~= "function" then return nil end
    return db
end

-- merged[dbKey] = { min, qty }, order = the dbKeys in the order they were collected
local function Write(merged, order, onDone)
    local db = PriceDB()
    if not db then
        if onDone then onDone(0) end
        return
    end
    local written = 0
    FM.RunSliced(order, 500, function(dbKey)
        local m = merged[dbKey]
        if pcall(db.SetPrice, db, dbKey, m.min, m.qty) then
            written = written + 1
        end
    end, function()
        if onDone then onDone(written) end
    end)
end

-- Auctionator keys every item by its item ID on Forever, like ForeverFreeMarket (merge is a safety net)
local function Add(merged, order, key, minPrice, qty)
    local id = FM.ItemIDFromKey(key)
    if not id or type(minPrice) ~= "number" or minPrice <= 0 then return end
    local dbKey = tostring(id)
    local m = merged[dbKey]
    if not m then
        m = { min = minPrice, qty = 0 }
        merged[dbKey] = m
        order[#order + 1] = dbKey
    end
    if minPrice < m.min then m.min = minPrice end
    m.qty = m.qty + (qty or 0)
end

-- A finished deep scan of our own
function FM.FeedAuctionator(snap, onDone)
    -- ours and another AddOn's list read by the deep scan ("rep", FRV-130); Auctionator stored its own scans itself
    if (snap.source ~= "fm" and snap.source ~= "rep") or snap.house or not PriceDB() then -- checked before the merge pass
        onDone(0)
        return
    end
    local merged, order = {}, {}
    for _, key in ipairs(snap.order) do
        local agg = snap.keys[key]
        if agg then Add(merged, order, key, agg.min, agg.qty) end
    end
    Write(merged, order, onDone)
end

-- Item keys whose records a Battle.net feed import just moved on: their newest stored state.
-- Reading them back is sliced too, an import can touch thousands of items.
function FM.FeedAuctionatorKeys(keys, onDone)
    if not PriceDB() then
        if onDone then onDone(0) end
        return
    end
    local merged, order = {}, {}
    FM.RunSliced(keys, 500, function(key)
        local f = FM.LatestRecord(key)
        if f then Add(merged, order, key, FM.Dec(f[2]), FM.Dec(f[3]) or 0) end
    end, function()
        Write(merged, order, onDone)
    end)
end

-- One item, written right away: a full AH search of it is the freshest price we have. Auctionator
-- keeps the largest quantity it saw that day, so a smaller one here never lowers what it has.
function FM.FeedAuctionatorItem(key, minPrice, qty)
    local db = PriceDB()
    local id = db and FM.ItemIDFromKey(key)
    if not id or type(minPrice) ~= "number" or minPrice <= 0 then return end
    pcall(db.SetPrice, db, tostring(id), minPrice, qty)
end

function FM.HookAuctionator()
    if FM.auctionatorHooked then return true end
    local auctionator = _G.Auctionator
    if type(auctionator) ~= "table" or type(auctionator.EventBus) ~= "table" or not auctionator.EventBus.Register then
        return false
    end
    local names = {}
    for _, group in ipairs({ auctionator.IncrementalScan, auctionator.FullScan }) do
        local events = type(group) == "table" and group.Events
        if type(events) == "table" then
            for _, field in ipairs({ "ScanStart", "ScanComplete", "ScanFailed" }) do
                if type(events[field]) == "string" then names[#names + 1] = events[field] end
            end
        end
    end
    if #names == 0 then return false end
    local ok = pcall(auctionator.EventBus.Register, auctionator.EventBus, listener, names)
    FM.auctionatorHooked = ok
    return ok
end

-- The three searches of its API, each hooked once: Buying decides whether it shows what was sent
local searches = {}
local function HookSearches()
    local api = type(_G.Auctionator) == "table" and _G.Auctionator.API
    local v1 = type(api) == "table" and api.v1
    if type(v1) ~= "table" or not hooksecurefunc then return end
    for _, name in ipairs({ "MultiSearch", "MultiSearchExact", "MultiSearchAdvanced" }) do
        if not searches[name] and type(v1[name]) == "function" then
            searches[name] = true
            hooksecurefunc(v1, name, function(caller, terms) FM.BuyShowSent(caller, terms) end)
        end
    end
end

FM.On("PLAYER_LOGIN", function()
    FM.HookAuctionator()
    HookSearches()
end)

-- Auctionator may be load on demand in some setups: retry when the AH opens
FM.On("AUCTION_HOUSE_SHOW", function()
    FM.HookAuctionator()
    HookSearches()
end)
