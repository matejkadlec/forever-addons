local _, FM = ...

-- Deep scan: C_AuctionHouse.ReplicateItems() returns every auction of the AH one by one
-- (count, buyout, owner, time left). The server allows it once per 15 minutes.
-- On Forever the game fires REPLICATE_ITEM_LIST_UPDATE many times while the list arrives, so the walk
-- starts once the list has been quiet and stable for a moment.
--
-- FRV-130 (a request among other AH traffic often got no answer at all, and then cost 15 minutes):
--   * Queued: the request goes out only when the AH is free (FM.AHBusyReason, scan/AHTraffic.lua). While it waits,
--     the owned-auctions query (scan/Ledger.lua) and the sniper's searches hold back (FM.DeepScanWantsAH)
--   * The server's 15 minutes (r.lastReplicateT) start with a request the server answered. No answer within
--     MAX_WAIT_FOR_RESPONSE: the same request again after RETRY_DELAY, up to MAX_RETRIES times; only after the last
--     the 15 minutes count from it
--   * Another AddOn's full scan (its ReplicateItems call, hooked, or a list that comes without a request of ours)
--     starts the 15 minutes too, and its list is read like ours and saved (source "rep") when it is complete.
--     Auctionator's own full scan stays with scan/Auctionator.lua ("aucr"). A list that comes after our request gave
--     up waiting is that request's late answer
--   * FRV-484: the client keeps firing REPLICATE_ITEM_LIST_UPDATE for a list read already, also after the server's
--     15 minutes (seen in the maintainer's scan log of 2026-12-10: twice a "list nobody asked for" right as they
--     ended, with exactly the auctions of the list read 15 minutes before). An update with the count of the list the
--     client held (SeeList) is that list's: no list nobody asked for and no late answer. A request waiting for its
--     list passes it over while that list's updates keep coming (LIST_GAP): a quiet AH's answer can have its count.
--     After a /reload the newest scan log line that counted a list stands for it (KnownList)
--   * Every attempt goes into r.scanLog (the last ATTEMPTS_MAX), /ffm scanlog prints it

local GetTime = GetTime
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local pairs = pairs
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local tostring = tostring
local type = type

local WALK_PER_FRAME = 2000   -- auctions read per frame without the client's clock (FRV-1224: else what the frame has time for)
local WALK_FLOOR = 200        -- at least so many in every frame, and the clock is looked at every WALK_CHUNK more
local WALK_CHUNK = 50
local QUIET_SECONDS = 1.5
local MAX_WAIT_AFTER_FIRST_EVENT = 25
local MAX_WAIT_FOR_RESPONSE = 60
local RETRY_DELAY = 90        -- a request without an answer goes again this much later
local MAX_RETRIES = 3         -- this many times, then the next 15 minute window
local AUTO_DELAY = 4          -- the automatic scan waits this long after the AH opens (Auctionator may start its scan)
local LATE_WINDOW = 5 * 60    -- a list that comes this long after a request without an answer is that request's
local ATTEMPTS_MAX = 50       -- attempts kept in r.scanLog
local COMPLETE_SHARE = 0.99   -- another AddOn's list is saved when this share of its auctions could be read
local MIN_LIST_UPDATES = 2    -- a list without any request counts as a full scan only when it arrives in steps
local LOAD_PER_FRAME = 200    -- item data requests per frame for the gear links that came without a name (FRV-215)
local LOAD_WAIT = 8           -- seconds those links wait for their items' data before they are read again
local LIST_SETTLED = 5        -- a list without an update for this long has loaded (the attempt log, FRV-1266)
local UPS_STEP, UPS_FOR = 30, 15 * 60 -- its updates are counted per so many seconds, for so long after the request
local LIST_GAP = 60           -- a waiting request passes over the old list's updates only while they come this often

FM.deep = { state = "idle", progress = 0, retries = 0 }

local function AH()
    return C_AuctionHouse
end

function FM.DeepScanSupported()
    local ah = AH()
    return ah ~= nil and ah.ReplicateItems ~= nil and ah.GetNumReplicateItems ~= nil and ah.GetReplicateItemInfo ~= nil
end

-- Seconds until the server's 15 minutes are over (0 = over)
local function WindowLeft()
    local left = (FM.R().lastReplicateT or 0) + FM.LIMITS.replicateCooldown - FM.Now()
    return left > 0 and left or 0
end

-- Seconds until the retry of a request without an answer (0 = none waiting)
local function RetryLeft()
    local at = FM.deep.retryAt
    local left = at and at - GetTime() or 0
    return left > 0 and left or 0
end

-- Seconds until the next request is allowed (0 = now)
function FM.DeepScanCooldown()
    return math_max(WindowLeft(), RetryLeft())
end

local function Clock(t)
    return date("%H:%M:%S", t)
end

local function MinSec(seconds)
    return string_format("%d:%02d", math_floor(seconds / 60), math_floor(seconds % 60))
end

-- The time until the next deep scan may start, "12:40" as FM.DeepScanRefusal words it (the server's 15 minutes, or a
-- retry's wait while the AH is open); nil when one may start now. The marketplace's text before the first snapshot
-- names it (FRV-415)
function FM.DeepScanNextIn()
    local left = FM.DeepScanCooldown()
    return left > 0 and MinSec(left) or nil
end

-- Whether a snapshot is saved for this realm and faction (yours: the Market Data's prices are no scan)
local function HasSnapshot()
    local last = FM.OwnLast(FM.HouseR()) -- the open Auction House's (FRV-896)
    return type(last) == "table" and last.t ~= nil and type(last.fp) == "table"
end

local function SetState(state, progress)
    FM.deep.state = state
    FM.deep.progress = progress or 0
    if FM.UpdateAHButton then FM.UpdateAHButton() end
end

local function StopTicker()
    if FM.deep.ticker then
        FM.deep.ticker:Cancel()
        FM.deep.ticker = nil
    end
end

local function Joined(set)
    local list = {}
    for reason in pairs(set or {}) do list[#list + 1] = reason end
    table_sort(list)
    return #list > 0 and table_concat(list, "; ") or nil
end

---------------------------------------------------------------- the attempt log (r.scanLog)

-- An attempt: t = time() of the request, how (auto, manual, retry; addon = another AddOn's call, auc = Auctionator's,
-- list = a list without a request, late = a late answer to ours), try, q = seconds queued, busy = what the AH was busy
-- with meanwhile, thr = the throttle at the request, before = the requests of the 10 s before it, during / tev / err =
-- the requests, throttle events and AH errors while it waited for the list, first = seconds to the list, n = auctions
-- in it, read = auctions read, req = time() of the request a late answer belongs to, out = the outcome (ok, none = no
-- answer, a retry follows, gave = no answer on the last try, closed, qclosed = queued until the AH closed, empty, part
-- = not read completely, one = one update only, nolist, inwin = another AddOn's call inside the 15 minutes, auc, error,
-- wait = not finished, old = an update of the list read already after the 15 minutes), next = time() of the next try.
-- FRV-484: was / gap = the auctions of the list the client held before and the seconds since its last update, old =
-- its updates passed over while the attempt waited for its list; how = old (out = old) logs, once per list, its first
-- update after the 15 minutes, of = when that list was read or first seen (REFERENCE.md, Data format)
-- FRV-1266, how long a list that was read went on loading, in seconds from the request: quiet = its last update before the first
-- LIST_SETTLED s without one (nil: never while the AH was open), ups = its updates per UPS_STEP s ("310/295/12"), shut = the AH
-- closed, when within UPS_FOR s
local function LogAttempt(a)
    local r = FM.HouseR()
    if type(r.scanLog) ~= "table" then r.scanLog = {} end
    local log = r.scanLog
    log[#log + 1] = a
    while #log > ATTEMPTS_MAX do table.remove(log, 1) end
end

local function NewAttempt(how)
    local deep = FM.deep
    local a = { t = FM.Now(), how = how, thr = FM.AHThrottleState and FM.AHThrottleState(),
        before = FM.AHTrafficRecent and FM.AHTrafficRecent(), out = "wait" }
    deep.attempt = a
    deep.mark = FM.AHTrafficMark and FM.AHTrafficMark()
    deep.otherCalls = 0
    LogAttempt(a)
    return a
end

-- What happened at the AH while the attempt waited for its list
local function FillTraffic(a)
    local deep = FM.deep
    if not (a and FM.AHTrafficSince) then return end
    a.during, a.tev, a.err = FM.AHTrafficSince(deep.mark)
    if (deep.otherCalls or 0) > 0 then
        a.during = (a.during and (a.during .. ", ") or "") .. "full scan x" .. deep.otherCalls
    end
end

local function EndAttempt(out)
    local a = FM.deep.attempt
    if a and a.out == "wait" then
        if a.during == nil and a.tev == nil then FillTraffic(a) end
        a.out = out
    end
end

-- The updates of the list since the request on its way or answered last, from its first one on (deep.loading): { a = its
-- attempt once the list is read, from = GetTime() of the request, last = of its last update, n[i] = the updates of step i }
local function LoadingOver(shut)
    local deep = FM.deep
    local w = deep.loading
    deep.loading = nil
    if not (w and w.a) then return end
    if w.ticker then w.ticker:Cancel() end
    if shut then w.a.shut = math_floor(GetTime() - w.from + 0.5) end
end

local function LoadingStep(w)
    local now = GetTime()
    if w.a and not w.a.quiet and w.last and now - w.last >= LIST_SETTLED then w.a.quiet = math_floor(w.last - w.from + 0.5) end
    if now - w.from >= UPS_FOR then LoadingOver() end
end

local function LoadingUpdate()
    local w = FM.deep.loading
    if not w or not (w.a or FM.deep.firstEventAt) then return end -- (until then they are the list before's)
    LoadingStep(w)
    if FM.deep.loading ~= w then return end
    w.last = GetTime()
    local step = math_floor((w.last - w.from) / UPS_STEP) + 1
    for i = #w.n + 1, step do w.n[i] = 0 end
    w.n[step] = w.n[step] + 1
    if w.a then w.a.ups = table_concat(w.n, "/") end
end

-- The list of attempt a is read now: what it does from here on goes into the attempt
local function LoadingRead(a)
    local w = FM.deep.loading
    if not (w and a) then return end
    w.a, a.ups = a, table_concat(w.n, "/")
    w.ticker = C_Timer.NewTicker(1, function()
        if FM.deep.loading == w then LoadingStep(w) end
    end)
end

---------------------------------------------------------------- reading the list

local function Abort(reason, out)
    StopTicker()
    EndAttempt(out or "stopped")
    FM.deep.snap = nil
    FM.deep.reread, FM.deep.rereadEnd = nil, nil
    SetState("idle")
    if reason then FM.PrintError("Deep scan stopped: " .. reason) end
end
FM.AbortDeepScan = Abort

-- Why a deep scan of ours stopped when the AH closed (FRV-416): with when the server allows the next one while its 15
-- minutes run (they started with its first answer), and before the first snapshot that nothing was saved
local function ClosedReason()
    local text = "the Auction House was closed."
    local window = WindowLeft()
    if window > 0 then text = text .. " The server allows the next one in " .. MinSec(window) .. "." end
    if not HasSnapshot() then
        text = text .. " Nothing was saved yet: the marketplace stays empty until the next deep scan."
    end
    return text
end

-- Our scan was cut off by closing the AH: an error for one you started, for an automatic one a plain line that "Chat
-- lines for automatic scans" silences (FRV-595); another AddOn's scan says nothing
local function AbortClosed()
    local deep = FM.deep
    local ours, byPlayer = deep.source ~= "rep", deep.byPlayer
    local reason = ours and ClosedReason() or nil
    Abort(byPlayer and reason or nil, "closed")
    if reason and not byPlayer and FM.GetSettings().chatSummary then FM.Print("Deep scan stopped: " .. reason) end
end

-- The server answered: its 15 minutes started with the request
local function StartWindow()
    local deep = FM.deep
    local r = FM.R()
    r.lastReplicateT = deep.requestedT
    r.lastReplicateBy = deep.source
end

-- The auctions in the list the client holds (0 when it cannot be told)
local function ListCount()
    local n = AH().GetNumReplicateItems() or 0
    if FM.IsSecret(n) or type(n) ~= "number" then return 0 end
    return n
end

-- The list the client holds, as last seen (FRV-484): its auctions (listN), when it was read or first seen (listT),
-- its last update (listAt, GetTime()) and whether its first update after the 15 minutes was logged (listLogged).
-- read: a walk reads it now, so it counts as a new one even with the count of the one before
local function SeeList(n, read)
    local deep = FM.deep
    if read or n ~= deep.listN then
        deep.listN, deep.listT, deep.listLogged = n, FM.Now(), nil
    end
    deep.listAt = GetTime()
end

-- After a /reload FM.deep starts empty while the client may still hold the list it read: the newest attempt of the
-- scan log that counted a list names it, once per session (an old list gone since has another count). The newest of both
-- logs: the client may hold the list of the other Auction House (FRV-896)
local function KnownList()
    local deep = FM.deep
    if deep.listN ~= nil or deep.listFromLog then return end
    deep.listFromLog = true
    local newest
    local neutral = FM.NeutralBucket()
    for _, log in ipairs({ FM.InHouse(nil, FM.R).scanLog or false, neutral and neutral.scanLog or false }) do
        for i = type(log) == "table" and #log or 0, 1, -1 do
            local e = log[i]
            if type(e) == "table" and type(e.n) == "number" then
                if not newest or (tonumber(e.t) or 0) > (tonumber(newest.t) or 0) then newest = e end
                break
            end
        end
    end
    if newest then deep.listN, deep.listT = newest.n, newest.of or newest.t end
end

-- true when an update with n auctions belongs to the list the client held already: a new list has another count
local function SameList(n)
    KnownList()
    return FM.deep.listN ~= nil and n == FM.deep.listN
end

-- Items are keyed by item ID (see FM.KeyFromLink), so no item link is needed here. Names that are
-- missing because the item was not cached yet are loaded afterwards (FM.LearnName).
-- Random suffix items ("Arachnidian Pauldrons of Healing") share one item ID, and the replicate list
-- only gives the base name. One auction link per weapon or armor item that was never checked tells them
-- apart: a suffix ID or a longer name in the link = variants (items[key].v = 1), else v = 0. Only an auction
-- whose replicate name is there is looked at, and an empty name in the link decides nothing (FRV-138: an item
-- not loaded yet has "" for its name, which differs from every link's name)
local function CheckSuffix(snap, index, key, name)
    local checked = snap.suffixChecked
    if not checked then
        checked = {}
        snap.suffixChecked = checked
    end
    if checked[key] then return end
    checked[key] = true
    local item = FM.R().items[key]
    if item and item.v ~= nil then return end
    local ah = AH()
    if not ah.GetReplicateItemLink or not FM.IsGear(key) then return end
    local ok, link = pcall(ah.GetReplicateItemLink, index)
    if not ok or type(link) ~= "string" or FM.IsSecret(link) then return end
    local linkName = link:match("|h%[(.-)%]|h")
    if linkName == "" then linkName = nil end
    local suffix = link:match("item:%-?%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:|]*)")
    if (suffix and suffix ~= "" and suffix ~= "0") or (linkName and linkName ~= name) then
        FM.MarkVariants(key)
    elseif linkName then
        FM.Item(key).v = 0
        FM.itemsVersion = (FM.itemsVersion or 0) + 1 -- an item Flip left out until now (FRV-565)
    end
end

-- The gear variant of an auction (FRV-200): its link read for weapons and armor only (FM.IsGear once per item and
-- scan), the variant parsed once per link; nil for an item that is no gear, "" when the link holds none.
-- A link that cannot be read yet (FRV-215: about 4 in 10 gear auctions of the maintainer's scan of 2026-11-26 sat
-- under "") is told apart: the second value is "nolink" (the call failed or gave no text) or "noname" (the link's
-- name is empty: the client has not loaded the item's data, and FRV-200 trusts no field of such a link). Such an
-- auction is read again after the walk (Reread). snap.linkStats counts the links, both causes and how many of the
-- nameless links carried their bonus IDs anyway (bonus)
local function GearVariantOf(snap, index, key)
    local gear = snap.isGear
    if not gear then
        gear = {}
        snap.isGear = gear
        snap.variantOf = {}
        snap.links = 0
        snap.linkStats = { nolink = 0, noname = 0, bonus = 0 }
    end
    local isGear = gear[key]
    if isGear == nil then
        isGear = FM.IsGear ~= nil and FM.IsGear(key) and true or false -- trade/sources/Items.lua
        gear[key] = isGear
    end
    if not isGear then return nil end
    local getLink = AH().GetReplicateItemLink
    if not getLink then return "" end
    local ok, link = pcall(getLink, index)
    snap.links = snap.links + 1
    local stats = snap.linkStats
    if not ok or FM.IsSecret(link) or type(link) ~= "string" then
        stats.nolink = stats.nolink + 1
        return "", "nolink"
    end
    if FM.LinkNameless(link) then
        stats.noname = stats.noname + 1
        -- what its fields say meanwhile: only counted, and compared with the link read again
        local first = snap.namelessOf[link]
        if first == nil then
            first = FM.GearVariant(link, true)
            snap.namelessOf[link] = first
        end
        if first ~= "" then stats.bonus = stats.bonus + 1 end
        return "", "noname", first
    end
    local variant = snap.variantOf[link]
    if not variant then
        variant = FM.GearVariant(link)
        snap.variantOf[link] = variant
    end
    return variant
end

-- true when the auction could be read
local function ReadEntry(snap, index)
    local ah = AH()
    local name, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, itemID = ah.GetReplicateItemInfo(index)
    if not itemID or FM.IsSecret(itemID) or FM.IsSecret(buyout) or FM.IsSecret(count) then
        return false
    end
    local key = tostring(itemID)
    local band = ah.GetReplicateItemTimeLeft and ah.GetReplicateItemTimeLeft(index)
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then CheckSuffix(snap, index, key, name) end
    -- a bid-only auction is skipped by the snapshot: no link read for it
    local variant, unread, first
    if type(buyout) == "number" and buyout > 0 then variant, unread, first = GearVariantOf(snap, index, key) end
    if unread then
        -- its variant is told after the walk, once its item's data is there (Reread)
        local slot = FM.SnapshotAdd(snap, key, type(name) == "string" and name or nil, count, buyout, ownerFull or owner, band,
            FM.VARIANT_LATER)
        if slot then
            local list = snap.unread
            list[#list + 1] = { index = index, key = key, id = itemID, buyout = buyout, band = band, slot = slot, first = first }
        end
        return true
    end
    FM.SnapshotAdd(snap, key, type(name) == "string" and name or nil, count, buyout, ownerFull or owner, band, variant)
    return true
end

-- One frame of a reading (FRV-1224): Read(i) for the entries from first on, at most to last, while the frame has time (the
-- loader's budget, FM.FrameTimeLeft). Returns the next entry
local function ReadFrame(first, last, Read)
    local timed = FM.FrameTimeLeft(true) ~= nil -- (the frame's time counts from here)
    local at, count = first, timed and WALK_FLOOR or WALK_PER_FRAME
    repeat
        local stop = math_min(last, at + count - 1)
        for i = at, stop do Read(i) end
        at, count = stop + 1, WALK_CHUNK
    until at > last or not timed or not FM.FrameTimeLeft(true)
    return at
end

-- The gear auctions whose link could not be read in the walk (FRV-215), read again: their items' data is asked for
-- (C_Item.RequestLoadItemDataByID, LOAD_PER_FRAME items per frame; one already loaded needs no answer), and once
-- every answer is there (ITEM_DATA_LOAD_RESULT / GET_ITEM_INFO_RECEIVED) or LOAD_WAIT seconds passed, each of those
-- auctions' links is read once more, as many per frame as the walk (ReadFrame). The list of the full scan stays in the client until
-- the next one, so its indexes still name the same auctions (Auctionator's own full scan reads late links the same
-- way). A link that still has no name leaves its auction under "". The walk is complete by then, so the Auction
-- House closing ends only this second reading: the auctions not read again yet stay under "" and the snapshot is
-- saved, as a finished walk always was (deep.rereadEnd, called by the close handler). The attempt keeps the counts
-- for /ffm scanlog: unread = auctions read again, nolink / noname = why, bonus = nameless links that carried bonus
-- IDs anyway, again = links that had their name the second time, same = of those, how many say what their first
-- link said, still = auctions left under "" unread, rwait = seconds waited for the data
local function Reread(snap, a, done)
    local deep = FM.deep
    local unread = snap.unread
    local stats = snap.linkStats or { nolink = 0, noname = 0, bonus = 0 }
    if a then a.unread, a.nolink, a.noname, a.bonus = #unread, stats.nolink, stats.noname, stats.bonus end
    if #unread == 0 then return done() end
    local started = GetTime()
    local again, same, still = 0, 0, 0
    local index = 0 -- the unread auctions told their variant so far
    local ended = false
    -- The end of the second reading, also an early one (the AH closed): what was not read again stays under ""
    local function End()
        if ended then return end
        ended = true
        deep.reread, deep.rereadEnd = nil, nil
        StopTicker()
        for i = index + 1, #unread do
            local u = unread[i]
            still = still + 1
            FM.SnapshotGear(snap, u.key, u.slot, "", u.buyout, u.band)
        end
        index = #unread
        if a then
            a.again, a.same, a.still = again, same, still
            a.rwait = a.rwait or math_floor((GetTime() - started) * 10 + 0.5) / 10
        end
        snap.unread = {}
        done()
    end
    deep.rereadEnd = End
    -- the items to load, each once
    local ids, queue = {}, {}
    local cached = C_Item and C_Item.IsItemDataCachedByID
    for _, u in ipairs(unread) do
        if ids[u.id] == nil then
            local ok, loaded = false, false
            if cached then ok, loaded = pcall(cached, u.id) end
            -- false = an answer is awaited, true = nothing to wait for
            ids[u.id] = ok and not FM.IsSecret(loaded) and loaded == true
            if not ids[u.id] then queue[#queue + 1] = u.id end
        end
    end
    local waiting = #queue
    local job = { ids = ids, left = waiting }
    deep.reread = job
    local sent = 0
    local request = C_Item and C_Item.RequestLoadItemDataByID and FM.LoadItemData

    local function Read()
        deep.reread = nil
        StopTicker()
        if a then a.rwait = math_floor((GetTime() - started) * 10 + 0.5) / 10 end
        local getLink = AH().GetReplicateItemLink
        local function ReadAgain(i)
            local u = unread[i]
            local variant = ""
            local ok, link = false, nil
            if getLink then ok, link = pcall(getLink, u.index) end
            if ok and type(link) == "string" and not FM.IsSecret(link) and not FM.LinkNameless(link) then
                variant = snap.variantOf[link]
                if not variant then
                    variant = FM.GearVariant(link)
                    snap.variantOf[link] = variant
                end
                again = again + 1
                if u.first ~= nil and u.first == variant then same = same + 1 end
            else
                still = still + 1
            end
            FM.SnapshotGear(snap, u.key, u.slot, variant, u.buyout, u.band)
        end
        local function step()
            if deep.snap ~= snap or ended then return end
            -- the list is the open Auction House's: closed, the rest stays unread
            if not FM.ahOpen then return End() end
            index = ReadFrame(index + 1, #unread, ReadAgain) - 1
            if index < #unread then
                C_Timer.After(0, step)
                return
            end
            End()
        end
        step()
    end

    if waiting == 0 or not request then return Read() end
    -- asks for the next items, then looks whether every answer came
    deep.ticker = C_Timer.NewTicker(0.1, function()
        if deep.snap ~= snap or deep.reread ~= job then
            return
        end
        if not FM.ahOpen then return End() end
        local stop = math_min(#queue, sent + LOAD_PER_FRAME)
        for i = sent + 1, stop do request(queue[i]) end
        sent = stop
        deep.progress = 1
        if sent >= #queue and (job.left <= 0 or GetTime() - started >= LOAD_WAIT) then Read() end
    end)
end

-- An item's data arrived (or the client says it has none): one answer less to wait for
local function OnItemData(itemID)
    local job = FM.deep.reread
    if not job or FM.IsSecret(itemID) or job.ids[itemID] ~= false then return end
    job.ids[itemID] = true
    job.left = job.left - 1
end
FM.On("ITEM_DATA_LOAD_RESULT", OnItemData)
FM.On("GET_ITEM_INFO_RECEIVED", OnItemData)

local function Finish(snap, a)
    SetState("saving", 1)
    FM.FeedAuctionator(snap, function(written)
        snap.auctionatorWritten = written
        FM.FinalizeSnapshot(snap, function()
            FM.deep.snap = nil
            if a then a.out = "ok" end
            SetState("idle")
        end)
    end)
end

-- cut: the list still changed when MAX_WAIT_AFTER_FIRST_EVENT ran out
local function Walk(cut)
    StopTicker()
    local deep = FM.deep
    local a = deep.attempt
    FillTraffic(a)
    local total = ListCount()
    SeeList(total, true) -- the list the client holds now; its later updates are no new list (FRV-484)
    if a then
        a.first = deep.firstEventAt and deep.requestedAt and math_floor(deep.firstEventAt - deep.requestedAt + 0.5)
        a.n, a.cut = total, cut or nil
    end
    local foreign = deep.source == "rep"
    -- a list nobody here asked for: a full scan arrives in many steps, one update alone may be an old list
    if deep.how == "list" and (deep.events or 0) < MIN_LIST_UPDATES then
        if a then a.out = "one" end
        SetState("idle")
        return
    end
    -- such a list with auctions in it is taken for a new full scan: the server's 15 minutes started with it
    if deep.how == "list" and total > 0 then StartWindow() end
    if total <= 0 then
        if foreign then
            if a then a.out = "empty" end
            SetState("idle")
        else
            Abort("the Auction House returned no auctions", "empty")
        end
        return
    end
    LoadingRead(a)
    local snap = FM.NewSnapshot(deep.source)
    snap.unread, snap.namelessOf = {}, {} -- gear auctions to read again after the walk (FRV-215)
    -- for its "saved" line (scan/Snapshot.lua, FRV-595): one you started always has it, and the first automatic one of
    -- this realm and faction says that it runs by itself (FRV-416)
    snap.byPlayer = not foreign and deep.byPlayer or nil
    snap.firstAuto = not foreign and not deep.byPlayer and not HasSnapshot() or nil
    deep.snap = snap
    deep.reread = nil
    deep.retries, deep.retryAt, deep.lastNoAnswer = 0, nil, nil
    SetState("walking", 0)
    local index, read = 0, 0
    -- what the walk costs (FRV-200 reads the link of every gear auction): its time and the time spent reading
    local walkStart, readMs = GetTime(), 0
    local clock = debugprofilestop
    local function ReadOne(i)
        if ReadEntry(snap, i) then read = read + 1 end
    end
    local function step()
        if deep.snap ~= snap then return end
        if not FM.ahOpen then
            AbortClosed()
            return
        end
        local started = clock and clock()
        index = FM.InHouse(snap.house, ReadFrame, index, total - 1, ReadOne)
        if started then readMs = readMs + (clock() - started) end
        deep.progress = index / total
        if FM.UpdateAHButton then FM.UpdateAHButton() end
        if index < total then
            C_Timer.After(0, step)
            return
        end
        if a then
            a.read = read
            a.walk = math_floor((GetTime() - walkStart) * 10 + 0.5) / 10
            a.cpu = clock and math_floor(readMs + 0.5) or nil
            a.links = snap.links or 0
        end
        -- another AddOn's list is saved only when it could be read completely
        if foreign and (cut or read < total * COMPLETE_SHARE) then
            if a then a.out = "part" end
            deep.snap = nil
            SetState("idle")
            return
        end
        -- the gear links that came without a name are read again first (FRV-215)
        Reread(snap, a, function() Finish(snap, a) end)
    end
    step()
end

---------------------------------------------------------------- waiting for the list

local RetryDue

local function NoAnswer()
    StopTicker()
    local deep = FM.deep
    local a = deep.attempt
    FillTraffic(a)
    SetState("idle")
    if deep.source == "rep" then
        -- another AddOn's request without a list: the server's 15 minutes did not start, ours may go
        if a then a.out = "nolist" end
        return
    end
    deep.lastNoAnswer = { at = deep.requestedAt, t = deep.requestedT }
    local tries = MAX_RETRIES + 1
    local try = (deep.retries or 0) + 1
    if try <= MAX_RETRIES then
        deep.retries = try
        deep.retryAt = GetTime() + RETRY_DELAY
        deep.retryToken = (deep.retryToken or 0) + 1
        local token = deep.retryToken
        C_Timer.After(RETRY_DELAY, function() RetryDue(token) end)
        if a then a.out, a.next = "none", FM.Now() + RETRY_DELAY end
        FM.PrintError(string_format("Failed to deep scan: no answer from the Auction House in %d s (the server most likely dropped the request). Trying again at %s (try %d of %d).",
            MAX_WAIT_FOR_RESPONSE, Clock(FM.Now() + RETRY_DELAY), try + 1, tries))
    else
        -- the last try: the next one waits for the server's 15 minutes, counted from this request
        deep.retries, deep.retryAt = 0, nil
        local r = FM.R()
        r.lastReplicateT, r.lastReplicateBy = deep.requestedT, "fm"
        local nextT = deep.requestedT + FM.LIMITS.replicateCooldown
        if a then a.out, a.next = "gave", nextT end
        local settings = FM.GetSettings()
        FM.PrintError(string_format("Failed to deep scan: no answer from the Auction House after %d tries. The next deep scan %s at %s, when the server's 15 minutes from the last request are over.",
            tries, (settings.autoDeepScan and settings.rescanWhileOpen) and "starts" or "is possible", Clock(nextT)))
    end
end

local function WaitTick()
    local deep = FM.deep
    if deep.state ~= "waiting" then
        StopTicker()
        return
    end
    if not FM.ahOpen then
        AbortClosed()
        return
    end
    local now = GetTime()
    if not deep.firstEventAt then
        if now - deep.requestedAt > MAX_WAIT_FOR_RESPONSE then NoAnswer() end
        return
    end
    local n = ListCount()
    if n ~= deep.lastN then
        deep.lastN = n
        deep.lastChangeAt = now
    end
    local quiet = now - deep.lastEventAt >= QUIET_SECONDS and now - deep.lastChangeAt >= QUIET_SECONDS
    if quiet and n > 0 then
        Walk(false)
    elseif now - deep.firstEventAt > MAX_WAIT_AFTER_FIRST_EVENT then
        Walk(true)
    end
end

local function BeginWaiting()
    local deep = FM.deep
    deep.firstEventAt, deep.lastEventAt, deep.lastChangeAt, deep.lastN, deep.events = nil, nil, nil, nil, 0
    LoadingOver()
    deep.loading = { from = deep.requestedAt, n = {} }
    SetState("waiting", 0)
    StopTicker()
    deep.ticker = C_Timer.NewTicker(0.5, WaitTick)
end

-- One more update of the list while a request waits for it
local function ListUpdate()
    local deep = FM.deep
    local now = GetTime()
    deep.lastEventAt = now
    deep.events = (deep.events or 0) + 1
    if not deep.firstEventAt then
        deep.firstEventAt = now
        deep.lastChangeAt = now
        -- a list nobody asked for starts the 15 minutes only once it is taken for a full scan (Walk)
        if deep.how ~= "list" then StartWindow() end
    end
end

-- A full scan ForeverFreeMarket did not ask for: another AddOn's call ("addon"), a list without any request seen ("list")
-- or the late answer to our request that gave up waiting ("late"). Our queue or retry gives way to it
local function BeginForeign(how)
    local deep = FM.deep
    StopTicker()
    local late = how == "late" and deep.lastNoAnswer
    deep.how, deep.manual = how, false
    if not late then deep.byPlayer = false end -- a late answer is still the request's: yours stays yours
    deep.source = late and "fm" or "rep"
    deep.retryAt, deep.retryToken = nil, (deep.retryToken or 0) + 1
    local a = NewAttempt(how)
    -- the list the client held until now and its last update (FRV-484): /ffm scanlog tells a new list from it
    a.was = deep.listN
    a.gap = deep.listAt and math_floor(GetTime() - deep.listAt + 0.5) or nil
    if late then
        deep.requestedAt, deep.requestedT = late.at, late.t
        a.req = late.t
    else
        deep.requestedAt, deep.requestedT = GetTime(), FM.Now()
        deep.retries = 0
    end
    deep.lastNoAnswer = nil
    BeginWaiting()
end

-- Every update of the list. The event stays registered so that a list nobody here asked for is seen too
-- (ForeverArtisan_Core listens to it the same way). An update with the count of the list the client held already is
-- that list's (FRV-484): the client keeps firing it long after the list was read, past the server's 15 minutes too
local function OnListUpdate()
    local deep = FM.deep
    local n = ListCount()
    if deep.state == "waiting" then
        -- the list read already, not the one awaited: passed over, counted with the attempt. Only while its updates
        -- keep coming: on a quiet AH the answer can have the same count, and once they stopped it is taken for that
        if not deep.firstEventAt and SameList(n) and GetTime() - (deep.listAt or 0) < LIST_GAP then
            SeeList(n)
            local a = deep.attempt
            if a then a.old = (a.old or 0) + 1 end
            return
        end
        ListUpdate()
        return
    end
    if deep.state ~= "idle" and deep.state ~= "queued" then
        -- our own list, read now or saved: how long that takes must not age its last update (LIST_GAP, FRV-1224)
        if n == deep.listN then deep.listAt = GetTime() end
        return
    end
    if not FM.ahOpen or FM.aucReplicateRunning then return end -- Auctionator's own: scan/Auctionator.lua
    if SameList(n) then
        -- the list read already: no new full scan and no late answer; its first update after the 15 minutes is logged
        local gap = deep.listAt and math_floor(GetTime() - deep.listAt + 0.5) or nil
        SeeList(n)
        if WindowLeft() <= 0 and not deep.listLogged then
            deep.listLogged = true
            LogAttempt({ t = FM.Now(), how = "old", out = "old", n = n, of = deep.listT, gap = gap })
        end
        return
    end
    if deep.lastNoAnswer and GetTime() - deep.lastNoAnswer.at <= LATE_WINDOW then
        BeginForeign("late")
    elseif WindowLeft() > 0 then
        SeeList(n)
        return -- inside the server's 15 minutes no new list can come: an update of the list read already
    else
        BeginForeign("list")
    end
    ListUpdate()
end
FM.On("REPLICATE_ITEM_LIST_UPDATE", function()
    OnListUpdate()
    LoadingUpdate() -- (after it: it may have begun with this one)
end)

---------------------------------------------------------------- another AddOn's ReplicateItems call

local ownCall = false
local replicateHooked = false

local function OtherCall()
    local deep = FM.deep
    local state = deep.state
    if state == "waiting" or state == "walking" or state == "saving" then
        deep.otherCalls = (deep.otherCalls or 0) + 1 -- noted with the attempt that runs
        return
    end
    if FM.aucReplicateRunning then
        -- Auctionator's full scan: its integration saves the list and starts the 15 minutes (scan/Auctionator.lua)
        LogAttempt({ t = FM.Now(), how = "auc", out = "auc", thr = FM.AHThrottleState and FM.AHThrottleState(),
            before = FM.AHTrafficRecent and FM.AHTrafficRecent() })
        if state == "queued" then
            StopTicker()
            SetState("idle")
        end
        deep.retries, deep.retryAt, deep.lastNoAnswer = 0, nil, nil
        deep.retryToken = (deep.retryToken or 0) + 1
        return
    end
    if WindowLeft() > 0 then
        -- inside the server's 15 minutes its request gets no list: noted, ours keeps its plans
        LogAttempt({ t = FM.Now(), how = "addon", out = "inwin", thr = FM.AHThrottleState and FM.AHThrottleState(),
            before = FM.AHTrafficRecent and FM.AHTrafficRecent() })
        return
    end
    BeginForeign("addon")
end

local function HookReplicate()
    local ah = AH()
    if replicateHooked or not (ah and type(ah.ReplicateItems) == "function") or not hooksecurefunc then return end
    replicateHooked = true
    hooksecurefunc(ah, "ReplicateItems", function()
        FM.RecordCall(nil, "ReplicateItems")
        if ownCall then return end
        local ok, err = pcall(OtherCall)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end
HookReplicate()

---------------------------------------------------------------- the queue

local function Send()
    StopTicker()
    local deep = FM.deep
    local now = GetTime()
    local a = NewAttempt(deep.how)
    a.try = (deep.retries or 0) + 1
    a.q = math_floor(now - deep.queuedAt + 0.5)
    a.busy = Joined(deep.busySeen)
    deep.source = "fm"
    deep.requestedAt, deep.requestedT = now, FM.Now()
    BeginWaiting()
    HookReplicate()
    ownCall = true
    local ok, err = pcall(AH().ReplicateItems)
    ownCall = false
    if not ok then
        Abort(nil, "error")
        if geterrorhandler then geterrorhandler()(err) end
        return
    end
    -- an automatic scan says one line, once it is saved (FRV-595)
    if deep.byPlayer then FM.Print("Deep scan started, it takes a few seconds.") end
end

local JUST_OPENED = "the Auction House just opened"

-- Why the queued request cannot go yet, nil when it can
local function QueueHold()
    local deep = FM.deep
    if GetTime() < (deep.notBefore or 0) then return JUST_OPENED end
    if FM.aucScanRunning then return "Auctionator is scanning" end
    if FM.AHBusyReason then return FM.AHBusyReason() end
    return nil
end

local function QueueTick()
    local deep = FM.deep
    if deep.state ~= "queued" then
        StopTicker()
        return
    end
    if not FM.ahOpen then
        StopTicker()
        SetState("idle")
        return
    end
    local hold = QueueHold()
    if hold then
        deep.busy = hold
        if hold ~= JUST_OPENED then deep.busySeen[hold] = true end
        return
    end
    Send()
end

local function Queue(how, delay)
    local deep = FM.deep
    deep.how, deep.manual = how, how == "manual"
    if how ~= "retry" then deep.byPlayer = deep.manual end -- a retry belongs to whoever started the scan (FRV-595)
    deep.queuedAt = GetTime()
    deep.notBefore = deep.queuedAt + (delay or 0)
    deep.busy, deep.busySeen = nil, {}
    if FM.HookAHTraffic then FM.HookAHTraffic() end
    HookReplicate()
    SetState("queued")
    StopTicker()
    deep.ticker = C_Timer.NewTicker(0.25, QueueTick)
    QueueTick()
    if deep.state == "queued" and deep.manual then
        FM.Print("Deep scan waits for the Auction House to be free:", deep.busy)
    end
end

-- true while the deep scan needs the AH to itself: its request waits for the server's answer, or waits for the AH to be
-- free with nothing else holding it back. The owned-auctions query and the sniper hold back meanwhile
function FM.DeepScanWantsAH()
    local deep = FM.deep
    if deep.state == "waiting" then return true end
    if deep.state ~= "queued" then return false end
    return GetTime() >= (deep.notBefore or 0) and not FM.aucScanRunning
end

RetryDue = function(token)
    local deep = FM.deep
    if token ~= deep.retryToken or not deep.retryAt then return end
    deep.retryAt = nil
    if not FM.ahOpen or deep.state ~= "idle" then return end
    if not FM.StartDeepScan(false, "retry") then deep.retries = 0 end
end

-- Why a deep scan cannot start now, nil when it can: /ffm scan prints it, the "FFM: scan" button (FRV-84) is
-- disabled and says it in its tooltip. The second value is its kind (FRV-415: the marketplace's text before the first
-- snapshot): "unsupported", "closed" (the AH), "queued", "running", "auctionator", "retry", "window" (the 15 minutes)
function FM.DeepScanRefusal()
    if not FM.DeepScanSupported() then return "Deep scan is not supported by this client.", "unsupported" end
    if not FM.ahOpen then return "Open the Auction House first.", "closed" end
    local deep = FM.deep
    local state = deep.state
    local other = deep.source == "rep"
    if state == "queued" then
        return "A deep scan waits for the Auction House to be free: " .. (deep.busy or "a moment") .. ".", "queued"
    end
    if state == "waiting" then
        if other then return "Another AddOn asked for the full list, " .. FM.DISPLAY_NAME .. " reads it too.", "running" end
        return "A deep scan is already running: waiting for the server's list.", "running"
    end
    if state == "walking" then
        return string_format("%s: reading the list, %d%%.", other and "Another AddOn's full scan is being saved"
            or "A deep scan is already running", math_floor((deep.progress or 0) * 100)), "running"
    end
    if state ~= "idle" then return "A deep scan is already running: saving it.", "running" end
    if FM.aucReplicateRunning then
        return "Auctionator is running its own full scan, " .. FM.DISPLAY_NAME .. " saves that one.", "auctionator"
    end
    local window, retry = WindowLeft(), RetryLeft()
    if retry > 0 and retry >= window then
        return string_format("No answer from the Auction House: the deep scan tries again in %s (try %d of %d).",
            MinSec(retry), (deep.retries or 0) + 1, MAX_RETRIES + 1), "retry"
    end
    if window > 0 then
        local by = FM.R().lastReplicateBy
        if by == "rep" then
            return "Another AddOn's full scan used the server's 15 minutes, next deep scan in " .. MinSec(window) .. ".", "window"
        elseif by == "aucr" then
            return "Auctionator's full scan used the server's 15 minutes, next deep scan in " .. MinSec(window) .. ".", "window"
        end
        return "The server allows a deep scan every 15 minutes, next one in " .. MinSec(window) .. ".", "window"
    end
    return nil
end

-- manual: true when the player asked for it (prints why it cannot run); how: "retry" for a retry; delay: seconds the
-- request waits at least (the automatic scan as the AH opens)
function FM.StartDeepScan(manual, how, delay)
    local refusal = FM.DeepScanRefusal()
    if refusal then
        if manual then FM.PrintError(refusal) end
        return false
    end
    Queue(how or (manual and "manual" or "auto"), delay)
    return true
end

-- The automatic scan: when the AH opens (delay AUTO_DELAY) and while it stays open (the rescan ticker)
function FM.MaybeAutoDeepScan(delay)
    if not FM.GetSettings().autoDeepScan or not FM.ahOpen then return end
    if FM.deep.state ~= "idle" or FM.DeepScanCooldown() > 0 then return end
    FM.StartDeepScan(false, "auto", delay)
end

-- While the AH stays open, scan again whenever the 15 minutes are over: scans close together tell
-- sales apart from expired auctions, which scans hours apart cannot
local rescanTicker
local function StopRescan()
    if rescanTicker then
        rescanTicker:Cancel()
        rescanTicker = nil
    end
end

FM.On("AUCTION_HOUSE_SHOW", function()
    FM.ahOpen = true
    HookReplicate()
    -- queued at once, so the owned-auctions query a moment later waits for it (scan/Ledger.lua)
    FM.MaybeAutoDeepScan(AUTO_DELAY)
    StopRescan()
    rescanTicker = C_Timer.NewTicker(20, function()
        local settings = FM.GetSettings()
        if FM.ahOpen and settings.autoDeepScan and settings.rescanWhileOpen then FM.MaybeAutoDeepScan() end
    end)
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    FM.ahOpen = false
    StopRescan()
    LoadingOver(true)
    local deep = FM.deep
    local state = deep.state
    if state == "queued" then
        -- logged only when the AH was busy meanwhile: the request never found it free
        local busy = Joined(deep.busySeen)
        if busy then
            LogAttempt({ t = FM.Now(), how = deep.how, out = "qclosed", q = math_floor(GetTime() - deep.queuedAt + 0.5),
                busy = busy })
        end
        StopTicker()
        SetState("idle")
    elseif state == "walking" and deep.rereadEnd then
        -- the walk is complete and only its unread gear links are read again (FRV-215): that ends, the scan is saved
        deep.rereadEnd()
    elseif state == "waiting" or state == "walking" then
        AbortClosed()
    end
    -- a retry series ends with the visit
    deep.retries, deep.retryAt, deep.lastNoAnswer = 0, nil, nil
    deep.retryToken = (deep.retryToken or 0) + 1
end)

---------------------------------------------------------------- /ffm scanlog

local HOW = { auto = "automatic", manual = "manual", retry = "retry", addon = "another AddOn's full scan",
    auc = "Auctionator's full scan", list = "a list nobody here asked for", late = "late answer",
    old = "an update of the list read already" }

local OUTCOME = { closed = "the AH closed", qclosed = "the AH closed before it was free", empty = "the list was empty",
    one = "one update only, taken for an old list", nolist = "no list came", auc = "Auctionator saves it",
    inwin = "inside the server's 15 minutes, no list expected",
    error = "the request failed (Lua error)", stopped = "stopped", wait = "unfinished (a /reload or logout came first)" }

local function Outcome(a)
    local out = a.out
    if out == "ok" then return "saved, " .. tostring(a.n or "?") .. " auctions" end
    if out == "none" then
        return string_format("no answer in %d s, next try %s", MAX_WAIT_FOR_RESPONSE, a.next and Clock(a.next) or "?")
    end
    if out == "gave" then
        return string_format("no answer in %d s on the last try, next deep scan %s", MAX_WAIT_FOR_RESPONSE,
            a.next and Clock(a.next) or "?")
    end
    if out == "part" then return string_format("read %s of %s auctions, not saved", tostring(a.read), tostring(a.n)) end
    if out == "old" then
        -- FRV-484: after the server's 15 minutes, taken for no new full scan
        return string_format("the same %s auctions as the list of %s, no new full scan: the 15 minutes did not start",
            tostring(a.n), a.of and Clock(a.of) or "?")
    end
    return OUTCOME[out] or tostring(out)
end

-- One line of /ffm scanlog
function FM.DescribeScanAttempt(a)
    local when = "?"
    if type(a.t) == "number" then
        when = FM.Now() - a.t < 20 * 3600 and Clock(a.t) or (FM.FormatDate(a.t) .. date(" %H:%M", a.t))
    end
    local head = (HOW[a.how] or tostring(a.how)) .. ((a.try or 1) > 1 and (", try " .. a.try) or "")
    local parts = { Outcome(a) }
    if a.req then parts[#parts + 1] = "to the request of " .. Clock(a.req) end
    -- the list the client held before, its last update and its updates passed over while waiting (FRV-484)
    if a.was then parts[#parts + 1] = "the list before had " .. tostring(a.was) .. " auctions" end
    if a.gap then parts[#parts + 1] = "its previous update " .. tostring(a.gap) .. " s before" end
    if a.old then parts[#parts + 1] = tostring(a.old) .. " updates of the list before passed over" end
    if a.first then parts[#parts + 1] = "list after " .. a.first .. " s" end
    -- the walk's time, its reading time and the gear links it read (FRV-200)
    if a.walk then
        local cost = a.cpu and string_format(" (%s ms reading, %s gear links)", FM.FormatCount(a.cpu),
            FM.FormatCount(a.links or 0)) or ""
        parts[#parts + 1] = "read in " .. tostring(a.walk) .. " s" .. cost
    end
    -- the gear links that could not be read at first, why, and what reading them again brought (FRV-215)
    if (a.unread or 0) > 0 then
        local Count = FM.FormatCount
        parts[#parts + 1] = string_format(
            "%s gear links unread at first (%s without a name, %s no link; %s of them with bonus IDs already), "
                .. "%s read again after %s s (%s as their first link said), %s still unread",
            Count(a.unread), Count(a.noname or 0), Count(a.nolink or 0), Count(a.bonus or 0), Count(a.again or 0),
            tostring(a.rwait or 0), Count(a.same or 0), Count(a.still or 0))
    elseif a.unread == 0 and (a.links or 0) > 0 then
        parts[#parts + 1] = "every gear link read"
    end
    if a.cut then parts[#parts + 1] = "cut off while it still changed" end
    if a.q then parts[#parts + 1] = "queued " .. a.q .. " s" .. (a.busy and (" (" .. a.busy .. ")") or "") end
    if a.thr then parts[#parts + 1] = "throttle " .. a.thr end
    if a.before then parts[#parts + 1] = "before: " .. a.before end
    if a.during then parts[#parts + 1] = "while waiting: " .. a.during end
    if a.tev then parts[#parts + 1] = "throttle events: " .. a.tev end
    if a.err then parts[#parts + 1] = "AH errors: " .. a.err end
    return string_format("%s%s|r %s%s:|r %s", FM.COLOR.ORANGE, when, FM.COLOR.YELLOW, head, table_concat(parts, "; "))
end

-- The last count attempts (10 without a number), newest last, and what the deep scan does right now
function FM.PrintScanLog(count)
    local log = FM.HouseR().scanLog -- the open Auction House's (FRV-896)
    count = math_max(1, math_floor(tonumber(count) or 10))
    if type(log) ~= "table" or #log == 0 then
        FM.Print("No deep scan attempts logged yet.")
    else
        FM.Print(string_format("The last %d deep scan attempts (newest last):", math_min(count, #log)))
        for i = math_max(1, #log - count + 1), #log do
            print("  " .. FM.DescribeScanAttempt(log[i]))
        end
    end
    FM.Print("Now:", FM.ahOpen and (FM.DeepScanRefusal() or "a deep scan may start.") or "the Auction House is closed.")
end
