local _, FM = ...

-- The Items tab's data (FRV-77, "Database" until 1.88; the tab itself, its columns and filters are ui/Database.lua):
-- one row per item ForeverFreeMarket has data for (R.items: deep scans, the Battle.net feed, AH searches), whatever its
-- profit, so any item can be looked up by name.
--   * the rows are made once per change of the item set or of the realm's data (FM.dataVersion), cheaply: key, name,
--     type and slot (C_Item.GetItemInfoInstant, no server query), the required level and vendor price once the client
--     has the item (C_Item.GetItemInfo; the rest is asked for by the pass, LOADS_PER_SLICE per frame). For the pass in
--     the background they are made in pieces over the frames before it (StartInPieces, FRV-1312: one frame of 0.1 s for
--     8,000 items until then); whoever reads the rows meanwhile gets all of them at once
--   * the numbers of a row (the cheapest price now, the usual price and its trend over 7 days, On AH, C/8h, C/24h,
--     when it was last seen) come from the trade pass's parse of the item's records when it noted them (FM.NotedNumbers,
--     FRV-869), else from one parse (FM.DetailRecords) with the functions the other tabs use (FM.FreshUnitPrice,
--     FM.UsualPrice, FM.SoldPer12h): about 3 s for 7,800 items on the maintainer's data of 2026-12-10, so they are worked out by a pass of at most SLICE_MS per frame, again for every row when the latest
--     snapshot or the day changes (the pass's sig); a row shown on screen is worked out at once when its numbers are
--     older than the data (FM.DatabaseFresh), so what you look at is always current
--   * with a ticked trigger of Auto-refresh (a deep scan, a feed import, the login; FRV-721) the pass runs in the background
--     (FRV-485), so the tab opens on numbers already worked out: after the saved scan or import (FM.DatabaseStartPass from
--     trade/calc/Pass.lua's FM.OnDeepScanSaved) and LOGIN_DELAY seconds after login. Else it runs at the session's first view
--     of the tab and on Refresh (FM.DatabaseRefresh). It waits (Held) in combat and while a deep scan is read or saved,
--     the feed is imported or another pass works (the trade pass, after login the session's first one before it, FRV-569;
--     Farm's, Pawn's scoring), so it never adds to their work in a frame; nothing runs while the marketplace is off
--     (FRV-253). The numbers stay in memory only: never in the saved variables (FRV-436 bounds their size)
--   * no incremental pass (FRV-485 measured it on the maintainer's data of 2026-12-10: 7,265 of 7,795 items were
--     listed in the latest snapshot, so their price and On AH change with every snapshot, and C/8h, C/24h count records
--     up to now, so every item with a record in the last 3 days changes with time; the rows that could be skipped
--     exactly took 0.2% of the pass's 3.25 s)
--   * FM.DatabaseVersion() goes up when the rows changed and when the pass has worked out all numbers, so the tab sorts
--     again only then: while the pass runs the rows in view get their numbers where they stand (FRV-1219)

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_floor = math.floor
local math_huge = math.huge
local math_max = math.max
local string_lower = string.lower
local string_gmatch = string.gmatch

local SLICE_MS = 6 -- work of the pass per frame (as the Upgrades tab's)
local LOADS_PER_SLICE = 25 -- items whose data the pass asks the client for per frame (as the Upgrades tab's)
local REFRESH_SECONDS = 1 -- the rows in view are drawn again at most this often while the pass runs, the table while item data arrives
local LOGIN_DELAY = 5 -- seconds after login before the pass may run: the login and its first frames stay its own
FM.BACKGROUND_DELAY = LOGIN_DELAY -- the session's first pass starts then too (trade/calc/, FRV-569)
local HOLD_SECONDS = 0.5 -- a held pass looks again this often whether it may go on
local PIECE = 20 -- rows made or read again between two looks at the frame's time (FM.PieceBreak)
local PIECE_TRIES = 3 -- the rows begin again this often for data that changed between two pieces, then they are made at once
local WEEK = 7 * 86400
local WINDOW_12H, WINDOW_3D = 12 * 60, 72 * 60

local D = { rows = {}, byKey = {}, version = 0, nameVersion = 0, infoVersion = 0 }
local worker = { running = false, token = 0, index = 1, sig = nil, refreshAt = 0, loads = 0 }

local function Now()
    return FM.Now and FM.Now() or time()
end

local function ItemID(key)
    return FM.ItemIDFromKey and FM.ItemIDFromKey(key) or tonumber(key)
end

local function Bump()
    D.version = D.version + 1
end

-- The pass's signature: the latest snapshot and the day the usual price's window moves on (FM.UsualDay, local days;
-- the UTC day until review round 5 of PR 119 left Usual and Trend 7d up to a day behind for hours)
local function PassSig()
    local r = FM.R()
    local t = type(r.last) == "table" and r.last.t or 0
    local now = Now()
    local day = FM.UsualDay and FM.UsualDay(now) or math_floor((now - (FM.EPOCH or 0)) / 86400)
    return tostring(t) .. "|" .. tostring(day)
end

---------------------------------------------------------------- what the client says of an item

-- Type / Slot (no server query): equipment its slot ("Chest", Blizzard's own names), a weapon its kind ("Bows"),
-- anything else its subtype ("Herb", "Cloth") or type; the full "Armor · Leather · Chest" for the tooltip
local function TypeOf(id)
    if not (id and C_Item and C_Item.GetItemInfoInstant) then return nil, nil end
    local ok, _, itemType, subType, equipLoc, _, classID = pcall(C_Item.GetItemInfoInstant, id)
    if not ok or type(itemType) ~= "string" or FM.IsSecret(itemType) then return nil, nil end
    -- a slot only for gear (weapons 2, armor 4: FM.IsGear's classes); anything else may carry the client's
    -- "INVTYPE_NON_EQUIP_IGNORE" (review round 4 of PR 119), never a slot
    local gear = (classID == 2 or classID == 4) and type(equipLoc) == "string" and equipLoc ~= ""
        and not FM.IsSecret(equipLoc) and not equipLoc:find("^INVTYPE_NON_EQUIP")
    local slot = gear and FM.UpgradeSlotName and FM.UpgradeSlotName(equipLoc) or nil
    subType = (type(subType) == "string" and subType ~= "" and not FM.IsSecret(subType)) and subType or nil
    local short
    if classID == 2 then
        short = subType or itemType -- a weapon: its kind
    elseif slot then
        short = slot
    else
        short = subType or itemType
    end
    local parts = { itemType }
    if subType and subType ~= itemType then parts[#parts + 1] = subType end
    if slot and slot ~= subType then parts[#parts + 1] = slot end
    return short, table.concat(parts, " · ")
end

-- The required level and what a vendor pays, once the client has the item (nil before); true as the third value when
-- the client had it
local function InfoOf(id, key)
    local getInfo = C_Item and C_Item.GetItemInfo
    if not (id and getInfo) then return nil, nil, false end
    local ok, name, _, quality, _, minLevel, _, _, _, _, _, sellPrice = pcall(getInfo, id)
    if not ok or type(name) ~= "string" then
        -- not loaded: what a vendor pays as kept for a deposit, if ever (FM.VendorPays asks the client too)
        return nil, FM.VendorPays and FM.VendorPays(key) or nil, false
    end
    local level = (type(minLevel) == "number" and not FM.IsSecret(minLevel)) and math_max(minLevel, 1) or nil
    -- gear: kept for the Upgrades tab (FRV-571), which then loads only what its Level and Rarities can show
    if level and not FM.IsSecret(quality) and FM.GearInfoLearn and FM.IsGear and FM.IsGear(key) then
        FM.GearInfoLearn(id, minLevel, quality)
    end
    local vendor = (type(sellPrice) == "number" and not FM.IsSecret(sellPrice)) and sellPrice or nil
    return level, vendor, true
end

-- A row's level and vendor price from the client, when it did not have the item before; true when it has it now
local function ReadInfo(row)
    if row.info then return true end
    local level, vendor, known = InfoOf(row.id, row.key)
    row.vendor = vendor or row.vendor
    if known then
        row.level, row.info = level, true
        if worker.running then worker.learned = true else D.infoVersion = D.infoVersion + 1 end -- (at the pass's end: Learned)
    end
    return known
end

---------------------------------------------------------------- one item's numbers

-- best (when you saw the item listed last, nil never), or when the Market Data did if that is later (FRV-817)
local function PackSeen(key, best)
    local _, seen
    if FM.PackLast then _, _, seen = FM.PackLast(key) end
    return seen and (not best or seen > best) and seen or best
end

-- The newest time the item was seen listed by others or anyone: its newest record with a price (best: the detail records'
-- one, FM.RecordsSeen; AH searches), else the newest daily rollup with one (noon of that day), or the Market Data's later one; nil when nothing in
-- 60 days had a price. Beyond the daily rollups the month tells it, about (FM.MonthSeen, FRV-882): true as the second value
local function LastSeen(item, best, key)
    for record in string_gmatch(type(item.s) == "string" and item.s or "", "[^;]+") do
        local stamp, ladder = record:match("^s([^,]*),[^,]*,[^,]*,[^,]*,([^,]*)")
        local t = stamp and ladder and ladder ~= "" and FM.Unstamp(stamp)
        if t and (not best or t > best) then best = t end
    end
    if best then return PackSeen(key, best) end
    for roll in string_gmatch(type(item.r) == "string" and item.r or "", "[^;]+") do
        local day, nMin = roll:match("^D([^,]*),[^,]*,([^,]*)")
        local d, n = FM.Dec(day), FM.Dec(nMin)
        if d and n and n > 0 then
            local t = (FM.EPOCH or 0) + d * 86400 + 43200
            if not best or t > best then best = t end
        end
    end
    if not best then
        local day = FM.MonthSeen(item, math_floor((FM.Now() - FM.EPOCH) / 86400))
        local about = day and FM.EPOCH + day * 86400 + 43200
        local seen = PackSeen(key, about)
        return seen, seen ~= nil and seen == about or nil
    end
    return PackSeen(key, best)
end

local NONE = {} -- no records: the rollups alone

-- The numbers of one item as of now: { price, usual, usualDays, usualThen, trend, qty, own, sold12, soldWide, seen, seenAbout }: those the
-- trade pass noted when it parsed the item's records while they hold (FM.NotedNumbers, FRV-869), else one parse; the same functions as the other tabs and the item tooltip. trend = the usual price against the one
-- of 7 days before, in % (nil without both)
function FM.DatabaseNumbers(key, now, view)
    now = now or Now()
    local item = FM.R().items[key]
    local out = {}
    if type(item) ~= "table" then
        if not (FM.PackItem and FM.PackItem(key)) then return out end
        item = {} -- of the Market Data alone (FRV-817)
    end
    local noted = FM.NotedNumbers and FM.NotedNumbers(key, now)
    local records = not noted and FM.DetailRecords(item) or nil
    out.price = FM.FreshUnitPrice and FM.FreshUnitPrice(key, records, noted and noted.known) or nil
    if FM.UsualPrice then
        local _
        if noted then
            out.usual, out.usualDays = noted.usual, noted.usualDays
            -- the week before: records of the last days say nothing of it (else they are parsed after all)
            if (noted.firstDay or math_huge) >= FM.UsualDay(now - WEEK) then records = NONE end
        else
            out.usual, _, _, out.usualDays = FM.UsualPrice(key, now, records)
        end
        out.usualThen = FM.UsualPrice(key, now - WEEK, records)
    end
    if out.usual and out.usualThen and out.usualThen > 0 then
        out.trend = (out.usual - out.usualThen) / out.usualThen * 100
    end
    -- On AH: the latest snapshot's units, yours among them
    local p = view and view.Get(key)
    if p then out.qty, out.own = p.qty, p.own else out.qty, out.own = 0, 0 end
    -- C/8h and C/24h: the rate of the last 12 hours, or without enough of them of the last 3 days or the Market Data's (grey)
    if noted then
        out.sold12, out.soldWide = noted.sold12, noted.soldWide
    elseif FM.SoldPer12h then
        local nowMinutes = math_floor((now - (FM.EPOCH or 0)) / 60)
        local rate = FM.SoldPer12h(key, nowMinutes, WINDOW_12H, records)
        if rate then
            out.sold12, out.soldWide = rate, false
        else
            rate = FM.SoldPer12h(key, nowMinutes, WINDOW_3D, records)
            local left = not rate and FM.PackPerDay and FM.PackPerDay(key) -- (the Market Data's days, FRV-817)
            if left then rate = left / 2 end
            out.sold12, out.soldWide = rate, rate ~= nil
        end
    end
    local seen
    if noted then seen = noted.seen elseif FM.RecordsSeen then seen = FM.RecordsSeen(records) end
    out.seen, out.seenAbout = LastSeen(item, seen, key)
    return out
end

local NUMBERS = { "price", "usual", "usualDays", "usualThen", "trend", "qty", "own", "sold12", "soldWide", "seen", "seenAbout" }

-- The snapshot's market view, made again when the snapshot changes
local viewOf, viewNow
local function View()
    local r = FM.R()
    if not (FM.FpView and type(r.last) == "table") then return nil end
    if viewOf ~= r.last then viewOf, viewNow = r.last, FM.FpView(r.last) end
    return viewNow
end

-- Works a row's numbers out now (sig: the pass they belong to)
local function Compute(row, now, sig)
    local n = FM.DatabaseNumbers(row.key, now, View())
    for _, field in ipairs(NUMBERS) do row[field] = n[field] end
    row.sig, row.v, row.done = sig, FM.dataVersion or 0, true
end

---------------------------------------------------------------- the rows

-- Reads a row's name again; whether it changed
local function ReadName(row)
    local name = FM.GetName(row.key)
    if name == row.name then return false end
    row.name, row.lname = name, string_lower(name)
    return true
end

local syncedVersion, syncedR -- the data the rows match
local rowsR                  -- the realm's data the rows are of, also while they are being made
local changed = false        -- rows or names changed that the versions do not tell of yet (pieces that were given up leave it)

-- The rows match R.items and the items of the Market Data (FRV-817): new items get a row, gone ones lose theirs, every name
-- is read again (an item's name can arrive later). Cheap; runs when the data changed. pause (FM.PieceBreak, inside
-- FM.InPieces alone; FRV-1312): the work may take several frames. False when the data changed meanwhile: to be done again
local function Sync(pause)
    if pause then pause() end -- (the frame's first look at the clock: its time counts from here)
    local r = FM.R()
    local version = FM.dataVersion or 0
    if syncedR == r and syncedVersion == version then return true end
    if rowsR ~= r then
        D.rows, D.byKey = {}, {}
        worker.sig, worker.index = nil, 1
        rowsR, syncedR = r, nil
    end
    -- After a wait: whether the data are others now, or somebody who needed the rows at once has made them
    local function Overtaken(step)
        return pause and pause(step)
            and (FM.R() ~= r or (FM.dataVersion or 0) ~= version or syncedR == r and syncedVersion == version)
    end
    local items = type(r.items) == "table" and r.items or {}
    local more = FM.pack and FM.pack.lines or {}
    local keys = {} -- (a list: an item can be added between two pieces, which a loop of pairs does not survive)
    for key in pairs(items) do keys[#keys + 1] = key end
    for key in pairs(more) do
        if not items[key] then keys[#keys + 1] = key end
    end
    for i, key in ipairs(keys) do
        local row = D.byKey[key]
        if not row then
            local id = ItemID(key)
            row = { key = key, id = id }
            row.typeText, row.typeFull = TypeOf(id)
            D.byKey[key] = row
            D.rows[#D.rows + 1] = row
            changed = true
        end
        if ReadName(row) then changed = true end
        if i % PIECE == 0 and Overtaken() then return false end
    end
    if Overtaken(true) then return false end
    -- items gone from the data (a forgotten realm bucket, a pruned item): their rows go too
    local kept = {}
    for _, row in ipairs(D.rows) do
        if items[row.key] or more[row.key] then kept[#kept + 1] = row else D.byKey[row.key], changed = nil, true end
    end
    D.rows = kept
    syncedR, syncedVersion = r, version
    if changed then
        changed = false
        D.nameVersion = D.nameVersion + 1
        Bump()
    end
    return true
end

---------------------------------------------------------------- the pass

local function RefreshShownTable()
    if FM.TableTabShown and FM.TableTabShown() == "database" and FM.RefreshTable then FM.RefreshTable() end
end

-- While the pass runs only the rows in view and the footer follow, once a second: the list is sorted again once, at the end
-- (FRV-1219: 22 whole lists in one pass, each with the rows at other places)
local function RefreshShownRows()
    if FM.TableTabShown and FM.TableTabShown() == "database" and FM.RefreshTableRows then FM.RefreshTableRows() end
end

local readyAt = 0 -- GetTime() from which the pass may run: LOGIN_DELAY after login

-- Why work nobody waits for holds now, nil when it may go on: combat, the first seconds after login, a deep scan read or
-- saved, the feed imported, the Market Data read. The session's first pass goes by it too (trade/calc/, FRV-569)
function FM.BackgroundHeld()
    if InCombatLockdown and InCombatLockdown() then return "combat" end
    if GetTime and GetTime() < readyAt then return "login" end
    if FM.feedImporting then return "feed" end
    if FM.PackReading and FM.PackReading() then return "pack" end
    local state = FM.deep and FM.deep.state
    if state == "walking" or state == "saving" then return "scan" end
    return nil
end

-- Why this pass waits: the same, or another pass at work or, after login, about to start (each keeps its own budget per
-- frame; side by side they would add up)
local function Held()
    local why = FM.BackgroundHeld()
    if why then return why end
    if FM.FirstPassWaits and FM.FirstPassWaits() then return "pass" end
    for _, busy in ipairs({ FM.TradeBusy, FM.FarmBusy, FM.UpgradesBusy }) do
        if type(busy) == "function" and busy() then return "pass" end
    end
    return nil
end
FM.DatabaseHeld = Held -- for the tests

-- The levels and names that came while the pass ran count from its end on: a list drawn meanwhile keeps its order
local function Learned()
    if worker.learned then D.infoVersion = D.infoVersion + 1 end
    if worker.renamed then D.nameVersion = D.nameVersion + 1 end
    worker.learned, worker.renamed = nil, nil
end

-- One frame's work of the pass (direct: the whole pass at once, no timers: nothing waits)
local Slice
Slice = function(token, direct)
    if token ~= worker.token then return end
    -- waiting: looked at again a moment later (the rows on screen are still worked out at once, FM.DatabaseFresh)
    if not direct and (worker.syncing or Held()) then
        FM.TimingHold(worker.timing)
        C_Timer.After(HOLD_SECONDS, function() Slice(token) end)
        return
    end
    local rows = D.rows
    local timing = worker.timing -- (drawing the table may start the next pass)
    FM.TimingIn(timing)
    local clock = debugprofilestop
    local started = clock and clock()
    local now, sig = Now(), worker.sig
    local loads = 0
    while worker.index <= #rows do
        local row = rows[worker.index]
        if row.sig ~= sig then Compute(row, now, sig) end
        -- the required level and the vendor price: asked for while the client does not have the item
        if not row.info and not ReadInfo(row) and not row.asked and loads < LOADS_PER_SLICE and row.id
            and C_Item and C_Item.RequestLoadItemDataByID then
            row.asked = true
            loads = loads + 1
            FM.LoadItemData(row.id)
        end
        worker.index = worker.index + 1
        if started and clock() - started >= SLICE_MS then break end
    end
    local t = GetTime and GetTime() or now
    if worker.index > #rows then
        worker.running = false
        if FM.DropNotes then FM.DropNotes() end
        Learned()
        Bump()
        RefreshShownTable()
        FM.TimingDone(timing)
        return
    end
    if t >= worker.refreshAt then
        worker.refreshAt = t + REFRESH_SECONDS
        RefreshShownRows()
    end
    FM.TimingOut(timing)
    if direct then return end
    C_Timer.After(0, function() Slice(token) end)
end

-- Starts the pass when there are no numbers yet in this session, and when Refresh or a ticked trigger asks (now) for those
-- of an older snapshot or day again; true while it runs
local function Ensure(now)
    Sync()
    if worker.syncing then worker.syncing, now = nil, true end -- its rows are made: the pass they were for
    local sig = PassSig()
    if worker.sig and not now then return worker.running end
    if worker.running then
        if worker.sig ~= sig then worker.sig, worker.index = sig, 1 end
        return true
    end
    if worker.sig == sig and worker.done == #D.rows then return false end
    worker.token = worker.token + 1
    worker.running, worker.sig, worker.index, worker.done = true, sig, 1, #D.rows
    worker.refreshAt = (GetTime and GetTime() or 0) + REFRESH_SECONDS
    worker.timing = FM.TimingStart("items", "") -- /ffm perf's record of the pass (FRV-564); its wall time holds the waits (FM.TimingHold)
    local token = worker.token
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function() Slice(token) end)
    else
        -- no timers: the whole pass at once
        while worker.running and token == worker.token do Slice(token, true) end
    end
    return true
end

-- The same for the background (now): the rows are made in pieces first, which wait as the pass does (Held). Asked for again
-- meanwhile they begin again; who needs the rows before they are done makes the rest at once and starts the pass (Ensure)
local function StartInPieces()
    if syncedR == FM.R() and syncedVersion == (FM.dataVersion or 0) or not (C_Timer and C_Timer.After) then return Ensure(true) end
    local mine = {}
    worker.syncing = mine
    FM.InPieces(function()
        for _ = 1, PIECE_TRIES do
            if Sync(FM.PieceBreak) then return end
        end
    end, function()
        if worker.syncing ~= mine then return false end
        return Held() and HOLD_SECONDS or true
    end, function(err)
        if worker.syncing ~= mine then return end
        if err then worker.syncing = nil else Ensure(true) end
    end)
    return true
end

-- Whether the pass has the latest snapshot and day still to read: a trade pass then notes what it reads of the items' records
-- for it (trade/calc/Reading.lua, FRV-869)
function FM.DatabaseNeeds()
    return worker.running or worker.sig ~= PassSig()
end

-- What the pass has not read yet (FM.TabWaits); the rows on screen are current either way (FM.DatabaseFresh)
function FM.DatabaseWaits()
    if worker.syncing or not worker.sig or worker.sig == PassSig() then return nil end
    return "newer AH data"
end

-- Refresh on the Items tab: the pass for the latest snapshot and day
function FM.DatabaseRefresh()
    return Ensure(true)
end

-- Every row, the numbers as far as the pass has them (the pass runs on); read while the tab is shown, which starts the
-- pass when it has not run yet (Ensure)
function FM.DatabaseRows()
    Ensure()
    return D.rows
end

-- Starts the pass in the background (FRV-485): after a saved deep scan or feed import (trade/calc/
-- FM.OnDeepScanSaved) and after login (why: "scan", "feed", "login"), each with its trigger ticked (FRV-721); nothing while
-- the marketplace is off (FRV-253). True while it runs
function FM.DatabaseStartPass(why)
    if FM.MarketEnabled and not FM.MarketEnabled() or not FM.AutoTrigger(why) then return false end
    return StartInPieces()
end

-- After login: the realm's data is there from PLAYER_LOGIN on; the pass waits LOGIN_DELAY seconds more, a pass a feed
-- import started at login too, and then for the session's first pass (Held)
FM.On("PLAYER_LOGIN", function()
    readyAt = (GetTime and GetTime() or 0) + LOGIN_DELAY
    if C_Timer and C_Timer.After then C_Timer.After(LOGIN_DELAY, function() FM.DatabaseStartPass("login") end) end
end)

-- A row shown on screen: its numbers worked out now when they are older than the data, its level and vendor price
-- read once the client has the item
function FM.DatabaseFresh(row)
    if type(row) ~= "table" then return end
    -- older than the data, or of another snapshot or day (a new day moves the usual price without new data)
    local sig = PassSig()
    if row.v ~= (FM.dataVersion or 0) or not row.done or row.sig ~= sig then Compute(row, Now(), sig) end
    if not row.info then ReadInfo(row) end
end

-- Whether the pass runs (or waits, Held, or its rows are being made): the Items footer says how far it is, the sweep of the
-- saved data waits
function FM.DatabaseBusy()
    return worker.running or worker.syncing ~= nil
end

-- How far the pass is: rows done and all rows (the Items footer)
function FM.DatabaseProgress()
    local done = 0
    for _, row in ipairs(D.rows) do
        if worker.sig and row.sig == worker.sig then done = done + 1 end
    end
    return done, #D.rows
end

-- Goes up whenever rows, names, levels or numbers changed (the tab sorts again then); the names' and the levels' own
-- counts for a sort by name or by level alone
function FM.DatabaseVersion()
    return D.version, D.nameVersion, D.infoVersion
end

-- The row of an item, nil when ForeverFreeMarket has no data of it
function FM.DatabaseRow(key)
    Sync()
    return D.byKey[key]
end

-- The client got an item's data: its row's level, vendor price and name, the table drawn again at most once a second
local pendingRedraw = false
local function Arrived(itemID, success)
    if FM.IsSecret(itemID) or success == false then return end
    local row = D.byKey[tostring(itemID)]
    if not (row and not row.info and ReadInfo(row)) then return end
    local named = ReadName(row) -- (one of the Market Data alone has no saved name)
    if worker.running then
        worker.renamed = worker.renamed or named
    else
        if named then D.nameVersion = D.nameVersion + 1 end
        Bump()
    end
    if pendingRedraw or not (C_Timer and C_Timer.After) then return end
    pendingRedraw = true
    C_Timer.After(REFRESH_SECONDS, function()
        pendingRedraw = false
        if worker.running then RefreshShownRows() else RefreshShownTable() end
    end)
end
FM.On("GET_ITEM_INFO_RECEIVED", Arrived)
FM.On("ITEM_DATA_LOAD_RESULT", Arrived)
