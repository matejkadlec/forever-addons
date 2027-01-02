local _, FM = ...

-- Per item time series storage.
--
-- R.items[key] = {
--   d = detail records of recent scans, ";" separated, oldest first
--       "r<t>,..." deep (replicate) scan record, "b<t>,..." browse (Auctionator incremental) record
--   r = daily rollups of records older than LIMITS.detailHours, ";" separated
--   m = monthly rollups of daily rollups older than LIMITS.rollupDays (the price graph's Monthly view), ";" separated
--   s = targeted search records (commodity / item search results), ";" separated
--   a = auctions of the last targeted search, used to diff the next one
-- }
-- Field layout is documented in REFERENCE.md and parsed by tools/fm_analyze.py.

local Enc, Dec = FM.Enc, FM.Dec
local math_floor = math.floor
local math_min = math.min
local math_abs = math.abs
local ipairs = ipairs
local tonumber = tonumber
local string_find = string.find
local string_sub = string.sub
local table_concat = table.concat
local type = type
local pairs = pairs
local tostring = tostring
local RecordMinutes = FM.RecordMinutes

function FM.Item(key)
    local items = FM.R().items
    local item = items[key]
    if not item then
        item = {}
        items[key] = item
    end
    return item
end

-- Items with random suffixes ("Sorcerer Hat of Spirit", "... of the Whale") share one key, so their prices mix
-- variants of different value: items[key].v = 1 once two different names were seen for the key. An item that stacks
-- (a commodity: Heavy Leather, Silk Cloth) never has a suffix: it is never marked and never counts as marked (FRV-138:
-- an empty name of an item not loaded yet had marked 94% of all items, commodities included)
local function Stacks(key)
    return FM.ItemStacks ~= nil and FM.ItemStacks(key) == true
end

function FM.MarkVariants(key)
    if Stacks(key) then return end
    local item = FM.Item(key)
    if item.v ~= 1 then
        item.v = 1
        FM.dataVersion = FM.dataVersion + 1
    end
end

function FM.HasVariants(key)
    local item = FM.R().items[key]
    return item ~= nil and item.v == 1 and not Stacks(key)
end

-- The marks of FRV-138 mended once per bucket (r.variantsRepair = 1): every v = 1 goes, since nearly all of them came
-- from an empty name. The feed's list of variant items marks its items again at its next load (scan/Feed.lua), the
-- deep scan's link check looks at gear again (until then gear counts as not checked, which Flip and Picks skip);
-- v = 0 (checked, no variants) stays. Bump the mark when this logic changes after a build with it was synced
local VARIANTS_REPAIR = 1
FM.VARIANTS_REPAIR = VARIANTS_REPAIR

function FM.RepairVariants(r)
    if type(r) ~= "table" or (type(r.variantsRepair) == "number" and r.variantsRepair >= VARIANTS_REPAIR) then return end
    local dropped = 0
    for _, item in pairs(type(r.items) == "table" and r.items or {}) do
        if type(item) == "table" and item.v == 1 then
            item.v = nil
            dropped = dropped + 1
        end
    end
    r.variantsRepair = VARIANTS_REPAIR
    r.variantsRepaired = { t = FM.Now(), dropped = dropped }
    if dropped > 0 then FM.dataVersion = (FM.dataVersion or 0) + 1 end -- scan/Snapshot.lua starts it, it loads later
end

-- The scans of the Battle.net feed (source "api" in the scan log), by record stamp; built again when the log changes
local feedStamps, feedSig = {}, nil
function FM.FeedStamp(stamp)
    local scans = FM.R().scans
    local sig = #scans .. ":" .. tostring(scans[#scans])
    if feedSig ~= sig or feedStamps.list ~= scans then
        feedStamps, feedSig = { list = scans }, sig
        for _, line in ipairs(scans) do
            local st, source
            if type(line) == "string" then st, source = line:match("^([rb][^,]*),([^,]*)") end
            if source == "api" then feedStamps[st] = true end
        end
    end
    return feedStamps[stamp] == true
end

-- Targeted search records: keep the newest LIMITS.searchRecords within LIMITS.searchDays
function FM.AppendSearch(key, record, nowMinutes)
    local item = FM.Item(key)
    local parts = FM.Split(item.s or "", ";")
    parts[#parts + 1] = record
    local cutoff = nowMinutes - FM.LIMITS.searchDays * 1440
    local keepFrom = math.max(1, #parts - FM.LIMITS.searchRecords + 1)
    while keepFrom < #parts do
        local minutes = Dec(string_sub(parts[keepFrom], 2, (string_find(parts[keepFrom], ",", 1, true) or 0) - 1))
        if minutes and minutes >= cutoff then break end
        keepFrom = keepFrom + 1
    end
    item.s = table_concat(parts, ";", keepFrom, #parts)
end

-- Gear variants of the latest snapshot (FRV-200): the time of r.last when it holds them, else nil (a snapshot saved
-- before 1.53, a scan that read no gear, or a Battle.net feed import without them: an older feed or server, FRV-201)
function FM.GearSnapshot(of)
    local last = of or FM.R().last
    if type(last) == "table" and type(last.gear) == "table" and type(last.fp) == "table" then return last.t end
    return nil
end

-- One gear item's listings of others in the latest snapshot: { { variant, bonus, buyout, n, band, t }, ... } (buyout =
-- the cheapest of that variant, n = its auctions, band = the time left of the cheapest, t = FM.GearLast's). A key without
-- an entry in r.last.gear has one variant "" with the cheapest of its fingerprints not marked "@". nil without gear data
-- or when the snapshot has no auction of others of it. of: another snapshot than the latest (FM.OwnLast's)
function FM.GearListings(key, of)
    if not FM.GearSnapshot(of) then return nil end
    local last, t = FM.GearLast(key, of)
    local list = {}
    local entry = last.gear[key]
    if type(entry) == "string" then
        for variant, min, n, band in string.gmatch(entry, "([%d:]*)=(%w+):(%w+):(%d)") do
            list[#list + 1] = { variant = variant, bonus = FM.GearBonusKey(variant), buyout = Dec(min), n = Dec(n),
                band = tonumber(band), t = t }
        end
        return #list > 0 and list or nil
    end
    local fps = last.fp[key]
    if type(fps) ~= "string" then return nil end
    local best, n
    for tag, buyout, band in string.gmatch(fps, "([^:,]+):[^:,]*:([^:,]*):(%d*)") do
        buyout, band = Dec(buyout), tonumber(band) or 0
        if tag ~= "@" and buyout and buyout > 0 then
            n = (n or 0) + 1
            if not best or buyout < best.buyout or (buyout == best.buyout and band > best.band) then
                best = { variant = "", bonus = "", buyout = buyout, band = band, t = t }
            end
        end
    end
    if not best then return nil end
    best.n = n
    return { best }
end

-- Items you posted or searched (and those added by hand with /ffm watch until 1.80) keep full depth (the ladder, single
-- sales, new listings) in their records: R.depth[key] = the reason (FRV-144: R.watch until 1.80)
local DEPTH_PRIORITY = FM.DEPTH_PRIORITY
function FM.KeepsDepth(key)
    local r = FM.R()
    return r.depth[key] and true or false
end

-- flag: "p" posted by you, "s" searched ("m" by hand until 1.80); a stronger reason replaces a weaker one
local depthSession = {} -- the items given a reason this session: the sweep below keeps their flag (FRV-435)
function FM.KeepDepth(key, flag)
    local depth = FM.R().depth
    local current = depth[key]
    if not current or (DEPTH_PRIORITY[flag] or 0) > (DEPTH_PRIORITY[current] or 0) then
        depth[key] = flag
    end
    depthSession[key] = true
end

---------------------------------------------------------------- the sweep (FRV-435)
-- An item's records are pruned when the same item gets a new one (FM.AppendDetail, FM.AppendSearch), so what no later
-- write touches stayed for good: on the maintainer's file of 2026-12-07 (FRV-408) the records of 379 items that left
-- the AH (341 KB), the searches of 794 items not searched again (1.03 MB), 795 depth flags (their records 4.70 MB, a
-- flagged record about 2.4 times as large). Once per session after login the sweep applies to every item the limits
-- the writes apply: detail records older than LIMITS.detailHours folded into the daily rollups as FM.PruneDetail does
-- and the rollups aged as there; search records older than LIMITS.searchDays dropped, and the last search's auctions
-- with them; a depth flag "p" or "s" dropped when the item was neither posted nor searched within LIMITS.searchDays,
-- is not on your price watches, not in the sniper's list, not in a list of your auctions and got no reason this
-- session ("m", added by hand before 1.80, stays: the player's own); an entry with nothing left removed. It marks
-- only that it went through once with the daily rollups' 30 days (FM.DailyFoldDone, FRV-882), works a slice of items per frame and waits while a
-- scan is read or saved, the feed imports, Auctionator scans or a pass that reads the records runs
local SWEEP_PER_FRAME = 200
local SWEEP_FIRST = 20 -- while the daily rollups past their new length are folded for the first time (FM.DailyFoldDue)
local SWEEP_DELAY = 20 -- seconds after login: the feed import and the first passes start then
local SWEEP_WAIT = 2   -- seconds between looks while something else runs

-- Search records (oldest first) and the last search's auctions older than cutoff (minutes since FM.EPOCH) dropped
local function PruneSearches(item, cutoff)
    if type(item.s) == "string" then
        local parts = FM.Split(item.s, ";")
        local keepFrom = 1
        while keepFrom <= #parts do
            local minutes = RecordMinutes(parts[keepFrom])
            if minutes and minutes >= cutoff then break end
            keepFrom = keepFrom + 1
        end
        item.s = keepFrom <= #parts and table_concat(parts, ";", keepFrom, #parts) or nil
    end
    if type(item.a) == "string" then
        local minutes = Dec(string.match(item.a, "^([^|]*)|"))
        if minutes and minutes < cutoff then item.a = nil end
    end
end

-- The items whose depth flag stays whatever their searches say: posted within cutoff (minutes), in the last list of
-- your auctions of any character, in the sniper's list
local function DepthKept(r, cutoff)
    local keep = {}
    for _, line in ipairs(type(r.posts) == "table" and r.posts or {}) do
        if type(line) == "string" then
            local stamp, key = string.match(line, "^([^,]*),[^,]*,([^,]*)")
            local minutes = Dec(stamp)
            if key and minutes and minutes >= cutoff then keep[key] = true end
        end
    end
    for _, snap in pairs(type(r.owned) == "table" and r.owned or {}) do
        if type(snap) == "table" and type(snap.list) == "string" then
            for entry in string.gmatch(snap.list, "[^,]+") do
                local key = string.match(entry, "^[^:]*:([^:]+)")
                if key then keep[key] = true end
            end
        end
    end
    local list = type(r.snipe) == "table" and r.snipe.list
    for _, key in ipairs(type(list) == "table" and list or {}) do keep[key] = true end
    return keep
end

FM.DepthKept = DepthKept -- (core/OtherRealms.lua)

-- One key of the sweep; true when it changed something. away: the bucket is another realm's, which this session's own
-- reasons say nothing about
function FM.SweepKey(r, key, nowMinutes, cutoff, keep, away)
    local changed = false
    local item = r.items[key]
    if type(item) == "table" then
        local d, rolls, months, s, a = item.d, item.r, item.m, item.s, item.a
        FM.PruneDetail(item, nowMinutes, key)
        FM.PruneRollups(item, nowMinutes)
        PruneSearches(item, cutoff)
        changed = d ~= item.d or rolls ~= item.r or months ~= item.m or s ~= item.s or a ~= item.a
        -- no record, rollup, search or mark (v) left
        if next(item) == nil then
            r.items[key] = nil
            changed = true
        end
    end
    local flag = r.depth[key]
    if (flag == "p" or flag == "s") and not keep[key] and (away or not depthSession[key])
        and not (type(item) == "table" and item.s) and not (type(r.watchlist) == "table" and r.watchlist[key]) then
        r.depth[key] = nil
        changed = true
    end
    return changed
end

-- Something writes or reads the records right now: the sweep waits
function FM.DataBusy()
    if FM.feedImporting or FM.aucScanRunning or FM.aucReplicateRunning then return true end
    local state = FM.deep and FM.deep.state
    if state == "walking" or state == "saving" then return true end
    for _, busy in ipairs({ FM.TradeBusy, FM.DatabaseBusy, FM.FarmBusy }) do
        if type(busy) == "function" and busy() then return true end
    end
    return false
end

-- The sweep over the realm's items and depth flags; onDone(changed) once it is through (changed: the keys it changed,
-- nil when it did not run: no realm yet, or data a newer build saved, FM.SavedDataNewer, which this build leaves alone)
function FM.SweepItems(onDone)
    local r = FM.R()
    if type(r) ~= "table" or type(r.items) ~= "table" or (FM.SavedDataNewer and FM.SavedDataNewer()) then
        if onDone then onDone(nil) end
        return
    end
    if type(r.depth) ~= "table" then r.depth = {} end
    local keys, listed = {}, {}
    for key in pairs(r.items) do
        keys[#keys + 1] = key
        listed[key] = true
    end
    for key in pairs(r.depth) do
        if not listed[key] then keys[#keys + 1] = key end
    end
    local keep
    local index, changed = 1, 0
    local Step
    local again = FM.KeepHouse(function() Step() end) -- (the neutral house's bucket: every step there)
    function Step()
        if FM.DataBusy() then
            C_Timer.After(SWEEP_WAIT, again)
            return
        end
        local nowMinutes = math_floor((FM.Now() - FM.EPOCH) / 60)
        local cutoff = nowMinutes - FM.LIMITS.searchDays * 1440
        keep = keep or DepthKept(r, cutoff)
        local stop = math_min(#keys, index + (FM.DailyFoldDue(r) and SWEEP_FIRST or SWEEP_PER_FRAME) - 1)
        for i = index, stop do
            if FM.SweepKey(r, keys[i], nowMinutes, cutoff, keep) then changed = changed + 1 end
        end
        index = stop + 1
        if index <= #keys then
            C_Timer.After(0, again)
            return
        end
        FM.DailyFoldDone(r)
        -- the rows and caches read the data again (the Items tab, the tooltips, the last prices)
        if changed > 0 then FM.dataVersion = (FM.dataVersion or 0) + 1 end
        if onDone then onDone(changed) end
    end
    Step()
end

local swept = false
FM.On("PLAYER_LOGIN", function()
    if swept or not (C_Timer and C_Timer.After) then return end
    swept = true
    C_Timer.After(SWEEP_DELAY, function()
        FM.SweepItems(function()
            -- then what was read at a neutral Auction House (FRV-896)
            local function Others() if FM.SweepOthers then FM.SweepOthers() end end -- and the other realms' data (FRV-881, core/OtherRealms.lua)
            if FM.NeutralBucket() then FM.InHouse(FM.NEUTRAL_HOUSE, FM.SweepItems, Others) else Others() end
        end)
    end)
end)

function FM.SetName(key, name)
    if type(name) ~= "string" or name == "" or FM.IsSecret(name) then return end
    local names = FM.R().names
    if names[key] ~= name then
        names[key] = name
    end
end

-- Names of items that were not cached yet: requested a few at a time, stored when they arrive
local nameQueue, nameRequested, namePending = {}, {}, {}
local namePumping = false
local NAME_REQUESTS_PER_TICK = 20
local NAME_TICK_SECONDS = 0.5

local function BaseName(itemID)
    if not (itemID and C_Item and C_Item.GetItemNameByID) then return nil end
    local name = C_Item.GetItemNameByID(itemID)
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
    return nil
end

local function PumpNames()
    local sent = 0
    while sent < NAME_REQUESTS_PER_TICK and #nameQueue > 0 do
        local itemID = table.remove(nameQueue)
        namePending[itemID] = true
        FM.LoadItemData(itemID)
        sent = sent + 1
    end
    if #nameQueue > 0 then
        C_Timer.After(NAME_TICK_SECONDS, PumpNames)
    else
        namePumping = false
    end
end

local function QueueName(itemID)
    if not itemID or nameRequested[itemID] or not (C_Item and C_Item.RequestLoadItemDataByID and C_Timer) then return end
    nameRequested[itemID] = true
    nameQueue[#nameQueue + 1] = itemID
    if not namePumping then
        namePumping = true
        C_Timer.After(NAME_TICK_SECONDS, PumpNames)
    end
end

-- An item's quality from the client, nil while it has not loaded the item
local function ClientQuality(itemID)
    if not (itemID and C_Item and C_Item.GetItemQualityByID) then return nil end
    local ok, quality = pcall(C_Item.GetItemQualityByID, itemID)
    if ok and not FM.IsSecret(quality) and type(quality) == "number" then return quality end
    return nil
end

-- An item's quality kept with its name (R.quality[itemID], FRV-275): it never changes, so a later session draws the
-- name in its color before the client has loaded the item
local function SaveQuality(r, itemID, quality)
    if type(r) ~= "table" or not quality then return end
    if type(r.quality) ~= "table" then r.quality = {} end
    local key = tostring(itemID)
    if r.quality[key] ~= quality then r.quality[key] = quality end
end

-- Items drawn while no quality of theirs was known (FM.ItemQuality): their arrival tells FM.QualityArrived
local qualityWaiting = {}

local function OnItemData(itemID, success)
    local named, waited = namePending[itemID], qualityWaiting[itemID]
    if not (named or waited) then return end
    namePending[itemID], qualityWaiting[itemID] = nil, nil
    if success == false then return end
    if named then
        local name = BaseName(itemID)
        if name and FM.realm then FM.realm.names[tostring(itemID)] = name end
    end
    local quality = ClientQuality(itemID)
    SaveQuality(FM.realm, itemID, quality)
    if waited and quality and FM.QualityArrived then FM.QualityArrived(itemID) end
end
FM.On("ITEM_DATA_LOAD_RESULT", OnItemData)
FM.On("GET_ITEM_INFO_RECEIVED", OnItemData)

-- The quality of an item for its name's color (FRV-275): the client's (saved when it is new), else the one saved
-- when it was last known, else nil; then the item is asked for through the name queue, and its arrival calls
-- FM.QualityArrived(itemID) so whatever drew it white draws it again
function FM.ItemQuality(key)
    local itemID = key and FM.ItemIDFromKey(key)
    if not itemID then return nil end
    local r = FM.R()
    local quality = ClientQuality(itemID)
    if quality then
        SaveQuality(r, itemID, quality)
        return quality
    end
    local saved = r and type(r.quality) == "table" and r.quality[tostring(itemID)]
    if type(saved) == "number" then return saved end
    qualityWaiting[itemID] = true
    QueueName(itemID)
    return nil
end

-- Name of a scanned item: the client's base name wins over an auction's own name (which can carry
-- a random suffix like "of the Wolf"); items the client does not know yet are loaded in the background.
-- Its quality is kept with it (FRV-275)
function FM.LearnName(key, auctionName)
    local r = FM.R()
    local names = r.names
    local itemID = FM.ItemIDFromKey(key)
    local base = BaseName(itemID)
    if base then
        if names[key] ~= base then names[key] = base end
        SaveQuality(r, itemID, ClientQuality(itemID))
        return
    end
    if not names[key] and type(auctionName) == "string" and auctionName ~= "" and not FM.IsSecret(auctionName) then
        names[key] = auctionName
    end
    QueueName(itemID)
end

function FM.GetName(key)
    local name = FM.R().names[key]
    if name then return name end
    local id = FM.ItemIDFromKey(key)
    if id and C_Item and C_Item.GetItemNameByID then
        name = C_Item.GetItemNameByID(id)
        if type(name) == "string" then return name end
    end
    return "item:" .. tostring(key)
end

-- Item name -> key, from the saved names; an AH mail's name is read with FM.MailKey
function FM.NameKeys(r)
    local map = {}
    for key, name in pairs(type(r.names) == "table" and r.names or {}) do
        if type(name) == "string" and not map[name] then map[name] = key end
    end
    return map
end

-- Whether an item can carry a random suffix: a weapon (item class 2) or armor (4). An item the client tells nothing of
-- counts as one
local function CanVary(key)
    local id = FM.ItemIDFromKey(key)
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not (id and instant) then return true end
    local ok, _, _, _, _, _, class = pcall(instant, id)
    if not ok or type(class) ~= "number" or FM.IsSecret(class) then return true end
    return class == 2 or class == 4
end

-- The key of the item an AH mail names (FRV-929). The mail of gear with a random suffix has the variant's name ("Wild
-- Leather Helmet of the Owl"), the saved names the item's ("Wild Leather Helmet", FM.LearnName). keys = name -> key
-- (FM.NameKeys). An item's own name comes first, so no item is taken for a variant of another; else the longest saved name
-- the mail's name goes on from after a space, of an item that can have a suffix ("Runecloth Bag", not saved yet, is no
-- Runecloth). The suffix is told by no word of it: it is in the client's language. nil without an item
function FM.MailKey(keys, name)
    if type(name) ~= "string" then return nil end
    if keys[name] then return keys[name] end
    for at = #name, 2, -1 do
        if name:byte(at) == 32 then
            local key = keys[name:sub(1, at - 1)]
            if key and CanVary(key) then return key end
        end
    end
    return nil
end

-- An AH search's answer this young tells the item's price: a click on a row of Buying or Selling checks an older one first
-- (seconds). Checked once, the price is good for as long as the row stays selected, as on Blizzard's pages (FRV-933, FRV-934)
FM.PRICE_FRESH = 60
-- Seconds such a check keeps Post or Buy waiting for its answer: a search and its second try. Then the last price known counts
FM.CHECK_WAIT = 8

-- The newest answer of an AH search that tells an item's listings and its time (scan/Search.lua), nil without one. The
-- item as a whole: the last full one (FM.live) or, partSince given, the first batch of a longer one (FM.livePartial) that
-- came at partSince or later. bonus: the listings of that "of the ..." variant, which a search of the variant alone tells
-- too (FRV-727: entry.bonusAt, FM.liveVariant); entry.bonus[bonus] without listings then means none listed.
-- listed: a part of a longer answer that lists nothing of the variant does not count (it may be listed further on); without
-- it the reader looks at entry.partial itself
function FM.LiveAnswer(key, bonus, partSince, listed)
    local best, bestAt
    local function Try(e, since)
        if type(e) ~= "table" then return end
        local at = not e.only and e.t or nil
        local alone = bonus and type(e.bonusAt) == "table" and e.bonusAt[bonus]
        if alone and (not at or alone > at) then at = alone end
        if type(at) ~= "number" or (since and at < since) or (bestAt and at <= bestAt) then return end
        best, bestAt = e, at
    end
    Try(FM.live and FM.live[key])
    local part = partSince and FM.livePartial and FM.livePartial[key]
    if part and listed and bonus and not (type(part.bonus) == "table" and part.bonus[bonus] and part.bonus[bonus][1])
        and not (type(part.bonusAt) == "table" and part.bonusAt[bonus]) then part = nil end
    if part then Try(part, partSince) end
    if bonus then Try(FM.liveVariant and FM.liveVariant[key]) end
    return best, bestAt
end

-- The item's last full answer while it is fresh (not from before what you did to it) and no snapshot came after it, and its time; bonus: of that variant
function FM.FreshAnswer(key, bonus)
    local live, t = FM.LiveAnswer(key, bonus)
    local last = FM.HouseR().last
    if not live or FM.Now() - t >= FM.PRICE_FRESH or FM.ListingsOld(key, bonus, live) or (last and last.t and last.t > t) then return nil end
    return live, t
end

---------------------------------------------------------------- what is kept between plans (FRV-770)
-- What a plan reads that a change of your bags, mail or gold leaves as it was is kept from one plan to the next, each piece
-- with what it was made of, and made again only once that is another one: the lines of the auction logs (FM.LogLines), your
-- auction lists (FM.KeptOf), the record of your listings (trade/Listings.lua), the deposits, the candidates and the picks
-- judged on their own (trade/picks/Kept.lua). Never saved. Without a piece a plan makes it: FM.kept = {} forgets them all
FM.kept = {}

-- What fn makes of a text, kept by name and id while the text stays the same. Shared: nobody writes into it
function FM.KeptOf(name, id, text, fn)
    local of = FM.kept[name] or {}
    FM.kept[name] = of
    local k = of[id]
    if not k or k.text ~= text then
        k = { text = text, made = fn(text) }
        of[id] = k
    end
    return k.made
end

-- The lines of a log newer than `from` (a minute), read and split: { i = its place, t = its minute, f = its fields } each, in
-- the log's order. The minute is read first: most lines of the logs are older and need no split (FRV-570)
function FM.ReadLog(list, from)
    local lines = {}
    for i, line in ipairs(type(list) == "table" and list or {}) do
        local t = FM.Dec(line:match("^[^,]*"))
        if t and t > from then lines[#lines + 1] = { i = i, t = t, f = FM.Split(line, ",") } end
    end
    return lines
end

-- The same of one of the realm's auction logs ("posts", "events", "invoices"), kept until the log changes: a line more, the
-- oldest gone, or one written again in its place (FM.postsVersion, FM.listingsVersion). Lines of an earlier `from` can be
-- among them: the caller asks each for its minute. Shared: nobody writes into them
function FM.LogLines(r, name, from)
    local list = type(r[name]) == "table" and r[name] or nil
    if not list then return {} end
    local logs = FM.kept.logs or {}
    FM.kept.logs = logs
    local k = logs[name]
    if not (k and k.list == list and k.n == #list and k.first == list[1] and k.last == list[#list]
        and k.posts == FM.postsVersion and k.listings == FM.listingsVersion and k.from <= from) then
        k = { list = list, n = #list, first = list[1], last = list[#list], posts = FM.postsVersion,
            listings = FM.listingsVersion, from = from, lines = FM.ReadLog(list, from) }
        logs[name] = k
    end
    return k.lines
end

-- The mails of one purchase (FRV-113). A mail holds at most ATTACHMENTS_MAX_RECEIVE (16, Blizzard_MailFrame) stacks:
-- a commodity purchase of more units arrives as several "buyer" mails sent together, the first ones full, each with
-- its part of the total (seen in the maintainer's mail of 2026-11-20 and 21: 480 Ruined Leather Scraps as 320 + 160,
-- 403 Medium Leather as 320 + 83, 407 Light Leather as 320 + 87; 16 stacks of 20). The purchase log has one line for
-- such a purchase and no mail of its units. The Profit tab (trade/Performance.lua) and what sets the purchase log by your
-- mail (trade/PurchaseMail.lua) give a line those mails
local SPLIT_WINDOW = 2 * 60 -- the mails of one purchase are sent within this of its line

-- Of `candidates` ({ qty, sent }, the caller's mails not taken yet), the mails of a purchase of qty units logged at t
-- that came as several: two or more sent within SPLIT_WINDOW of t whose units add up to qty, the largest first (the
-- full mails), or nil
function FM.SplitMails(candidates, qty, t)
    local near = {}
    for _, m in ipairs(candidates or {}) do
        if type(m.qty) == "number" and m.qty > 0 and m.qty < qty and type(m.sent) == "number"
            and math_abs(m.sent - t) <= SPLIT_WINDOW then
            near[#near + 1] = m
        end
    end
    if #near < 2 then return nil end
    table.sort(near, function(a, b)
        if a.qty ~= b.qty then return a.qty > b.qty end
        return math_abs(a.sent - t) < math_abs(b.sent - t)
    end)
    local out, sum = {}, 0
    for _, m in ipairs(near) do
        if sum + m.qty <= qty then
            out[#out + 1] = m
            sum = sum + m.qty
            if sum == qty then return #out >= 2 and out or nil end
        end
    end
    return nil
end

-- 1.1.1: every source keys items by plain item ID. Older Auctionator browse records were keyed
-- "itemID:suffixID" (one key per random suffix variant): fold their "b" records into the item ID key,
-- merging records of the same scan (lowest price, summed quantity). Runs once per realm bucket.
local KEY_VERSION = 2
FM.KEY_VERSION = KEY_VERSION -- the test of FRV-437 marks a bucket one above it

local function RecordTime(f)
    return Dec(string_sub(f[1], 2)) or 0
end

function FM.MigrateRealm(r)
    if type(r.keyVersion) == "number" and r.keyVersion >= KEY_VERSION then return end
    local suffixed = {}
    for key in pairs(r.items) do
        if type(key) == "string" and string_find(key, ":", 1, true) then
            suffixed[#suffixed + 1] = key
        end
    end
    local folded = {}
    for _, key in ipairs(suffixed) do
        local base = key:match("^(%d+)")
        local old = r.items[key]
        r.items[key] = nil
        r.names[key] = nil
        if base and r.depth[key] then
            local flag, current = r.depth[key], r.depth[base]
            if not current or (DEPTH_PRIORITY[flag] or 0) > (DEPTH_PRIORITY[current] or 0) then
                r.depth[base] = flag
            end
        end
        r.depth[key] = nil
        if base and type(old) == "table" and type(old.d) == "string" and old.d ~= "" then
            local target = folded[base]
            if not target then
                target = { list = {}, browse = {} }
                local item = r.items[base]
                for _, record in ipairs(FM.Split(item and item.d or "", ";")) do
                    local f = FM.Split(record, ",")
                    target.list[#target.list + 1] = f
                    if string_sub(record, 1, 1) == "b" then target.browse[f[1]] = f end
                end
                folded[base] = target
            end
            for _, record in ipairs(FM.Split(old.d, ";")) do
                if string_sub(record, 1, 1) == "b" then
                    local f = FM.Split(record, ",")
                    local into = target.browse[f[1]]
                    if into then
                        local a, b = Dec(into[2]), Dec(f[2])
                        if b and (not a or b < a) then into[2] = f[2] end
                        into[3] = Enc((Dec(into[3]) or 0) + (Dec(f[3]) or 0))
                        if f[4] == "1" then into[4] = "1" end
                    else
                        target.list[#target.list + 1] = f
                        target.browse[f[1]] = f
                    end
                end
            end
        end
    end
    for base, target in pairs(folded) do
        -- stable time order: deep records keep their order, so "=" records still follow their full record
        local list, rank = target.list, {}
        for i, f in ipairs(list) do rank[f] = i end
        table.sort(list, function(a, b)
            local ta, tb = RecordTime(a), RecordTime(b)
            if ta ~= tb then return ta < tb end
            return rank[a] < rank[b]
        end)
        local out = {}
        for i, f in ipairs(list) do out[i] = table_concat(f, ",") end
        local item = r.items[base]
        if not item then
            item = {}
            r.items[base] = item
        end
        item.d = table_concat(out, ";")
    end
    r.keyVersion = KEY_VERSION
end

---------------------------------------------------------------- whose line (FRV-230)
-- A purchase line written before 1.15.5 names no character ("t,key,qty,total,"). Until 1.63 such a line counted for
-- every character: a character made later got the first one's old purchases in its Profit tab, without what they
-- became. The line belongs to the character that wrote it, which the data cannot say, so it is read as the line of
-- the character whose own log line is nearest to it in time: the gold records, posts, AH mails, purchases and crafts
-- that name their character (a tie goes to the earlier line). With one character known at that time, that is the one.
-- Nothing is rewritten: the rule is applied at every read (trade/Performance.lua, scan/worth/, trade/Crafts.lua,
-- trade/Cost.lua, trade/PriceHistory.lua). The answers are kept while the logs' oldest lines stay (a new line at their
-- end is nowhere near an old one): r -> { sig, list = { { t, who }, ... } by time, memo[t] = who or false }
local ownerIndex = setmetatable({}, { __mode = "k" })
local OWNER_LOGS = { "gold", "posts", "invoices", "buys", "crafts" }

local function OwnerIndex(r, pause)
    local parts = {}
    for i, name in ipairs(OWNER_LOGS) do
        local list = r[name]
        parts[i] = type(list) == "table" and (tostring(list) .. tostring(list[1])) or "-"
    end
    local sig = table_concat(parts, "|")
    local index = ownerIndex[r]
    if index and index.sig == sig then return index end
    local list = {}
    local function Add(t, who)
        if t and who and who ~= "" then list[#list + 1] = { t, who, #list } end
    end
    local function Each(name, fn)
        for _, line in ipairs(type(r[name]) == "table" and r[name] or {}) do
            if type(line) == "string" then fn(line) end
            if pause then pause() end
        end
    end
    -- "stamp,char,..." (gold records, posts, AH mails by when they were sent)
    for _, name in ipairs({ "gold", "posts", "invoices" }) do
        Each(name, function(line)
            local stamp, who = line:match("^(%w+),([^,]*),")
            if stamp then Add(FM.Unstamp(stamp), who) end
        end)
    end
    -- "t,key,qty,total,char" and "t,key,units,made,char,..."
    Each("buys", function(line)
        local t, who = line:match("^(%d+),[^,]+,%d+,%d+,([^,]+)$")
        Add(tonumber(t), who)
    end)
    Each("crafts", function(line)
        local t, who = line:match("^(%d+),[^,]*,[^,]*,[^,]*,([^,]*)")
        Add(tonumber(t), who)
    end)
    table.sort(list, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[3] < b[3]
    end)
    index = { sig = sig, list = list, memo = {} }
    ownerIndex[r] = index
    return index
end

-- The character a log line of time t (epoch seconds) without a character belongs to; nil while no log names one.
-- pause (FRV-1217): called between two lines of the logs when they are read for it (FM.PieceBreak)
function FM.LineOwner(r, t, pause)
    if type(r) ~= "table" or type(t) ~= "number" then return nil end
    local index = OwnerIndex(r, pause)
    local known = index.memo[t]
    if known ~= nil then return known or nil end
    local list = index.list
    -- the last line of a character at or before t, and the first after it
    local lo, hi, at = 1, #list, 0
    while lo <= hi do
        local mid = math_floor((lo + hi) / 2)
        if list[mid][1] <= t then
            at = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    local before, after = list[at], list[at + 1]
    local who
    if before and after then
        who = (t - before[1] <= after[1] - t) and before[2] or after[2]
    elseif before or after then
        who = (before or after)[2]
    end
    index.memo[t] = who or false
    return who
end

-- The character of a purchase line: the one it names, else the rule above; "" while no log names any character
-- (then the line counts for every character, as all such lines did until 1.63)
function FM.BuyOwner(r, t, who)
    if type(who) == "string" and who ~= "" then return who end
    return FM.LineOwner(r, tonumber(t)) or ""
end

---------------------------------------------------------------- required level and rarity of gear (FRV-571)

-- The client tells an item's required level and rarity only once it has loaded the item, so the Upgrades tab loaded
-- every gear item of a snapshot to find the few inside its Level and Rarities. They belong to the item, not to a
-- character: ForeverMarketDB.gearInfo = { build = the client's version and build, items = { [itemID] = level * 10 +
-- rarity } }, account-wide, learned whenever the client has the item (trade/Upgrades.lua, trade/Database.lua). -1 = the
-- item's "of the ..." variants differ in one of the two: each is read from its own link
local VARIES = -1

-- At load (FM.InitializeSavedData): what another build said goes, so do the items no realm stores any more
function FM.GearInfoInit(db)
    local info, build = db.gearInfo, FM.ClientBuild()
    if type(info) ~= "table" or type(info.items) ~= "table" or info.build ~= build then
        db.gearInfo = { build = build, items = {} }
        return
    end
    for itemID, value in pairs(info.items) do
        local stored = false
        for _, r in pairs(type(value) == "number" and db.realms or {}) do
            if type(r) == "table" and type(r.items) == "table" and r.items[tostring(itemID)] then stored = true end
        end
        if not stored then info.items[itemID] = nil end
    end
end

-- A gear item's required level and rarity as kept; nil while they are not known or its variants differ
function FM.GearInfo(itemID)
    local info = FM.db and FM.db.gearInfo
    local value = info and info.items[itemID]
    if not value or value == VARIES then return nil end
    return math_floor(value / 10), value % 10
end

-- Keeps what the client says of a gear item or of one variant of it; true when its variants differ
function FM.GearInfoLearn(itemID, minLevel, quality)
    local info = FM.db and FM.db.gearInfo
    if not info or type(itemID) ~= "number" or type(minLevel) ~= "number" or type(quality) ~= "number" then return false end
    local value, kept = minLevel * 10 + quality, info.items[itemID]
    if kept == nil then
        info.items[itemID] = value
    elseif kept ~= value then
        info.items[itemID] = VARIES
        return true
    end
    return false
end
