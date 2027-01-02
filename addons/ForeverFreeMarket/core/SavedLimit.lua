local _, FM = ...

-- The game's limit for a saved file (FRV-1174): the client reads it as one Lua chunk, which holds at most 262,143
-- different strings and numbers. One more and it loads nothing of the file, without a word (seen in game, FRV-880), and
-- the next logout writes over it. So the values are counted here, the least useful ones go before the limit, the player
-- is warned in time, and a load that failed anyway is noticed and said. Rules and order: REFERENCE.md, Data format,
-- The game's limit for the saved file. Tests: savedlimit_test.lua

local type, pairs, ipairs, next = type, pairs, ipairs, next
local tonumber, tostring = tonumber, tostring
local pcall, error = pcall, error
local math_floor, math_max, math_min = math.floor, math.max, math.min
local string_format, string_byte = string.format, string.byte
local table_sort, table_concat = table.sort, table.concat

FM.SAVED_LIMITS = {
    loads = 262143,     -- the values the client loads from one file
    warn = 183000,      -- from here on (70%) the player is told
    max = 235000,       -- above this (90%) the least useful data goes ...
    goal = 225000,      -- ... until this is left, so not every scan has something to drop
    countFrom = 150000, -- from here on a count follows every saved scan; below, the one after login is enough
    logout = 260000,    -- the most a logout may leave behind when a scan was saved since the last count
}
local LIMITS = FM.SAVED_LIMITS

local LOGIN_DELAY = 60      -- the first count of a session: after the sweep (core/Store.lua, 20 s after login)
local SAVE_DELAY = 5        -- a count after a saved scan or a feed import
local BUSY_WAIT = 5         -- the next look while a scan is saved or a pass runs
local LOOK_EVERY = 100      -- entries between two looks at the frame's clock, and the most of a table read at once (FRV-1227)
local DROP_COST = 500       -- the entries one that goes counts as
local PER_FRAME = 4000      -- entries a frame without the client's clock
local SAY_EVERY = 7 * 86400 -- the login line comes at most this often
local GEAR_DAYS_KEPT = 3    -- days before today: what a variant's usual price needs (trade/Variants.lua)
local PLANS_KEPT = 500      -- the newest lines of the plan log
local UNSEEN_MINUTES = 1440 -- an item not at the AH for a day

-- What of a realm's data is the market's; everything else there is yours (the texts tell the two apart)
local MARKET = { items = true, last = true, gearDays = true, scans = true, scanLog = true, names = true, quality = true,
    depth = true }

---------------------------------------------------------------- counting

-- A tally: total = the different values, refs[shard][value] = how often each stands in the file, so a dropped entry frees
-- exactly the values nothing else holds. part.n: the values first met in that part.
-- In 16 tables by the value's last character or its remainder: a table of 65,536 entries grows at once, for 7 ms (FRV-1227)
local SHARDS = 16
local function NewRefs()
    local refs = {}
    for i = 0, SHARDS - 1 do refs[i] = {} end
    return refs
end
local function RefsOf(tally, value, kind)
    local shard = (kind == "string" and string_byte(value, -1) or kind == "number" and math_floor(value) or 0) % SHARDS
    return tally.refs[shard] or tally.refs[0] -- (an infinite number has no remainder)
end

local function AddValue(tally, value, part)
    local kind = type(value)
    if (kind ~= "string" and kind ~= "number") or value ~= value then return end
    local refs = RefsOf(tally, value, kind)
    local n = refs[value]
    if n then
        refs[value] = n + 1
        return
    end
    refs[value] = 1
    tally.total = tally.total + 1
    if part then part.n = part.n + 1 end
end

local function DropValue(tally, value)
    local refs = RefsOf(tally, value, type(value))
    local n = refs[value]
    if not n then return end
    if n > 1 then
        refs[value] = n - 1
    else
        refs[value] = nil
        tally.total = tally.total - 1
    end
end

-- Whether a key is a position in a table's list part of n entries: those are not written into the file
local function Listed(key, n)
    return type(key) == "number" and key >= 1 and key <= n and key % 1 == 0
end

-- fn on every key and value of one table; a table goes to Deeper
local function Visit(tally, t, fn, Deeper)
    local n = #t
    for key, value in pairs(t) do
        if not Listed(key, n) then fn(tally, key) end
        if type(value) == "table" then Deeper(value) else fn(tally, value) end
    end
end

-- Each(key, value, listed, part, Push) on the next LOOK_EVERY entries of a table (read = { t, part, n }); returns how many it
-- read and whether it is through. The other keys of a larger table are listed at its first piece (read.keys): it can change
-- between two frames, and `next` would go wrong after that. An entry gone by then is passed over
local function ReadPiece(read, Each, Push)
    local t, part, n, keys = read.t, read.part, read.n, read.keys
    local seen = 0
    if keys then
        local at, last = read.at, math_min(read.at + LOOK_EVERY - 1, #keys)
        for i = at, last do
            local key = keys[i]
            local value = t[key]
            if value ~= nil then Each(key, value, Listed(key, n), part, Push) end
        end
        read.at = last + 1
        return last - at + 1, last == #keys
    end
    local key, value = next(t)
    while key ~= nil do
        if seen == LOOK_EVERY then
            keys = {}
            while key ~= nil do
                keys[#keys + 1] = key
                key = next(t, key)
            end
            read.keys, read.at = keys, 1
            return seen, false
        end
        seen = seen + 1
        Each(key, value, Listed(key, n), part, Push)
        key, value = next(t, key)
    end
    return seen, true
end

-- fn on everything in a value at once (one entry that is dropped or changed)
local function Walk(tally, value, fn)
    if type(value) ~= "table" then
        fn(tally, value)
        return
    end
    local function Deeper(t) Visit(tally, t, fn, Deeper) end
    Deeper(value)
end

-- The keys of your realm's buckets: the faction's and the neutral Auction House's
local function HereKeys()
    local here = {}
    if FM.realm and FM.realmKey then
        here[FM.realmKey] = true
        local neutral = FM.NeutralKey and FM.NeutralKey()
        if neutral then here[neutral] = true end
    end
    return here
end

-- When a bucket's market was last read
local function ReadAt(r)
    return math_max(type(r.last) == "table" and tonumber(r.last.t) or 0, tonumber(r.lastReplicateT) or 0)
end

-- { key, r, t } of your realm's buckets, and of every other one, the one unused for the longest first
local function Buckets()
    local keys, here, others = HereKeys(), {}, {}
    for key, r in pairs(FM.db.realms) do
        if type(r) == "table" then
            local list = keys[key] and here or others
            list[#list + 1] = { key = key, r = r, t = ReadAt(r) }
        end
    end
    local function Older(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return tostring(a.key) < tostring(b.key)
    end
    table_sort(here, Older)
    table_sort(others, Older)
    return here, others
end
FM.SavedBuckets = Buckets -- (core/SavedSize.lua)

-- Whether this frame's work goes on: by the client's clock, else by the entries done
local function GoOn(done)
    local left = FM.FrameTimeLeft and FM.FrameTimeLeft()
    if left == nil then return done < PER_FRAME end
    return left
end

-- Calls step() in slices until it returns true, never while a scan is saved or a pass runs; then onDone(). An error ends
-- it: onDone(err)
local function Sliced(step, onDone)
    local Run
    local function Go()
        if FM.DataBusy() then
            C_Timer.After(BUSY_WAIT, Run)
            return
        end
        local done, sinceLook = 0, 0
        while true do
            local over, n = step()
            if over then
                onDone()
                return
            end
            done, sinceLook = done + n, sinceLook + n
            if sinceLook >= LOOK_EVERY then
                sinceLook = 0
                if not GoOn(done) then break end
            end
        end
        C_Timer.After(0, Run)
    end
    function Run()
        local ok, err = pcall(Go)
        if not ok then onDone(err) end
    end
    Run()
end

FM.Sliced = Sliced -- (core/OtherRealms.lua)

-- Reads tables and all tables in them, a few ms a frame: Fill(Push) names the first ones with Push(t, part), Each(key, value,
-- listed, part, Push) gets every entry (listed: the key is a position in a list) and pushes what is to be read further;
-- onDone(err)
function FM.ReadSaved(Fill, Each, onDone)
    local stack, owners, top = {}, {}, 0
    local function Push(t, part)
        top = top + 1
        stack[top], owners[top] = t, part
    end
    Fill(Push)
    local read -- the table being read; what it holds waits on the stack until it is through
    Sliced(function()
        if not read then
            if top == 0 then return true end
            read = { t = stack[top], part = owners[top], n = #stack[top] }
            stack[top], owners[top] = nil, nil
            top = top - 1
        end
        local seen, through = ReadPiece(read, Each, Push)
        if through then read = nil end
        return false, seen + 1
    end, onDone)
end

-- Counts the values of the saved file (this AddOn's account variables), a few ms a frame; onDone(tally, err).
-- tally.parts: { key, own, n } per realm and side of it, key nil for what belongs to no realm
function FM.CountSaved(onDone)
    local tally = { total = 0, refs = NewRefs(), parts = {} }
    local function Part(key, own)
        local part = { key = key, own = own, n = 0 }
        tally.parts[#tally.parts + 1] = part
        return part
    end
    FM.ReadSaved(function(Push)
        local function Add(value, part)
            if type(value) == "table" then Push(value, part) else AddValue(tally, value, part) end
        end
        local account = Part(nil, true)
        AddValue(tally, "ForeverMarketDB", account)
        AddValue(tally, "JimsForeverAddOnsDB", account)
        -- (the last one pushed is read first: a value several realms hold counts as your realm's)
        local here, others = Buckets()
        for _, list in ipairs({ others, here }) do
            for _, bucket in ipairs(list) do
                AddValue(tally, bucket.key, account)
                local market, own = Part(bucket.key, false), Part(bucket.key, true)
                for name, value in pairs(bucket.r) do
                    AddValue(tally, name, account)
                    if name == "last" then value = FM.OwnLast(bucket.r) end -- (the Market Data's stand-in is never saved, FRV-817)
                    Add(value, MARKET[name] and market or own)
                end
            end
        end
        for name, value in pairs(FM.db) do
            AddValue(tally, name, account)
            if name ~= "realms" then Add(value, account) end
        end
        if type(JimsForeverAddOnsDB) == "table" then Push(JimsForeverAddOnsDB, account) end
    end, function(key, value, listed, part, Push)
        if not listed then AddValue(tally, key, part) end
        if type(value) == "table" then Push(value, part) else AddValue(tally, value, part) end
    end, function(err) onDone(tally, err) end)
end

---------------------------------------------------------------- what goes, in this order

-- holder[key] changed by fn (nil: it goes): the tally follows
local function Change(tally, holder, key, fn)
    if type(holder) ~= "table" or holder[key] == nil then return end
    Walk(tally, holder[key], DropValue)
    if fn then fn(holder[key]) else holder[key] = nil end
    if holder[key] == nil then DropValue(tally, key) else Walk(tally, holder[key], AddValue) end
end

-- fn(...) with FM.R() as a bucket's stand-in: folding an item's records asks that realm's posts and scans, not yours
local function As(bucket, fn, ...)
    if not bucket.stand then
        local r = bucket.r
        bucket.stand = { items = r.items, depth = {}, posts = type(r.posts) == "table" and r.posts or {},
            scans = type(r.scans) == "table" and r.scans or {} }
    end
    local realm, house = FM.realm, FM.houseScope
    FM.realm, FM.houseScope = bucket.stand, nil
    local ok, err = pcall(fn, ...)
    FM.realm, FM.houseScope = realm, house
    if not ok then error(err, 0) end
end
FM.AsBucket = As -- (core/OtherRealms.lua)

local function Minutes() return math_floor((FM.Now() - FM.EPOCH) / 60) end

-- The last entry of a ";" list (the greedy ".*" finds the last ";" from the end: these strings hold thousands of characters)
local function LastOf(list)
    if type(list) ~= "string" or list == "" then return nil end
    return list:match("^.*;(.*)$") or list
end

-- The minutes of an item's newest per-scan record, nil without one
local function NewestRecord(item)
    return type(item) == "table" and FM.NewestMinutes(item.d) or nil
end

-- The day an item was last at the AH, by its records, else its day and month lines
local function LastDay(item)
    if type(item) ~= "table" then return 0 end
    local minutes = NewestRecord(item)
    if minutes then return math_floor(minutes / 1440) end
    local day = FM.Dec((LastOf(item.r) or ""):match("^D(%w+)"))
    if day then return day end
    local month = FM.Dec((LastOf(item.m) or ""):match("^M(%w+)"))
    return month and month * 30 or 0
end

-- All per-scan records of an item into its day lines, whatever their age. (By a clock 72 hours ahead: day lines go into
-- their month three days early with it)
local function FoldAll(bucket, key, item)
    As(bucket, FM.PruneDetail, item, Minutes() + FM.LIMITS.detailHours * 60, key)
end

local function Entry(list, bucket, what, key, order)
    list[#list + 1] = { bucket = bucket, what = what, key = key, order = order or 0 }
end

-- Entries with the smallest order first, buckets in their own order
local function Sorted(list)
    for i, entry in ipairs(list) do entry.i = i end
    table_sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.i < b.i
    end)
    return list
end

local function GearDays(list, bucket, before)
    local days = {}
    for day in pairs(type(bucket.r.gearDays) == "table" and bucket.r.gearDays or {}) do
        if (tonumber(day) or 0) < before then days[#days + 1] = day end
    end
    table_sort(days, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
    for _, day in ipairs(days) do Entry(list, bucket, "gearDay", day) end
end

local function Items(bucket) return type(bucket.r.items) == "table" and bucket.r.items or {} end

-- The logs only an analysis outside the game reads: the sniper's timing log, the plan log's older lines
local function Diagnostics(list, bucket)
    Entry(list, bucket, "times")
    Entry(list, bucket, "plans")
end

-- How each kind of entry goes
local DROP = {
    last = function(tally, bucket) Change(tally, bucket.r, "last") end,
    gearDay = function(tally, bucket, day) Change(tally, bucket.r.gearDays, day) end,
    times = function(tally, bucket) Change(tally, bucket.r.snipe, "times") end,
    plans = function(tally, bucket)
        local plans = bucket.r.plans
        if type(plans) ~= "table" or #plans <= PLANS_KEPT then return end
        Change(tally, bucket.r, "plans", function() FM.CapList(plans, PLANS_KEPT) end)
    end,
    -- what this realm's own sweep would do at the next login there (FM.SweepItems)
    sweep = function(tally, bucket, key)
        local now = Minutes()
        Change(tally, bucket.r.items, key, function()
            As(bucket, function() FM.SweepKey(FM.realm, key, now, now - FM.LIMITS.searchDays * 1440, {}) end)
        end)
    end,
    fold = function(tally, bucket, key)
        Change(tally, bucket.r.items, key, function(item) FoldAll(bucket, key, item) end)
    end,
    records = function(tally, bucket, key)
        Change(tally, bucket.r.items, key, function(item)
            FoldAll(bucket, key, item)
            item.s, item.a = nil, nil
            if next(item) == nil then bucket.r.items[key] = nil end
        end)
    end,
    item = function(tally, bucket, key) Change(tally, bucket.r.items, key) end,
}

-- The steps in their order; each lists its entries once the ones before were not enough. They name market data and
-- diagnostic logs only: what is yours (posts, sales, purchases, crafts, gold, Profit, settings, lists) is in none
FM.SAVED_STEPS = {
    -- the other realms and factions: snapshots too old for the next diff and gear days no usual price reads, then what
    -- their next visit would fold or drop (the slow part: it reads every record)
    { id = "expired", entries = function(_, others)
        local list, now = {}, FM.Now()
        for _, bucket in ipairs(others) do
            local last = bucket.r.last
            if type(last) == "table" and now - (tonumber(last.t) or 0) > FM.LIMITS.diffMaxGapHours * 3600 then
                Entry(list, bucket, "last")
            end
            GearDays(list, bucket, FM.UsualDay(now) - (FM.FLIP and FM.FLIP.USUAL_DAYS or 7))
        end
        for _, bucket in ipairs(others) do
            for key in pairs(Items(bucket)) do Entry(list, bucket, "sweep", key) end
        end
        return list
    end },
    -- your realm: the oldest details, first what no window shows
    { id = "details", entries = function(here)
        local list, cutoff = {}, Minutes() - UNSEEN_MINUTES
        for _, bucket in ipairs(here) do Diagnostics(list, bucket) end
        for _, bucket in ipairs(here) do GearDays(list, bucket, FM.UsualDay(FM.Now()) - GEAR_DAYS_KEPT) end
        local folds = {}
        for _, bucket in ipairs(here) do
            for key, item in pairs(Items(bucket)) do
                local minutes = NewestRecord(item)
                if minutes and minutes < cutoff then Entry(folds, bucket, "fold", key, minutes) end
            end
        end
        for _, entry in ipairs(Sorted(folds)) do list[#list + 1] = entry end
        return list
    end },
    -- the other realms: the rest of their market data but the price history
    { id = "others", entries = function(_, others)
        local list = {}
        for _, bucket in ipairs(others) do
            Diagnostics(list, bucket)
            Entry(list, bucket, "last")
            GearDays(list, bucket, math.huge)
        end
        for _, bucket in ipairs(others) do
            for key in pairs(Items(bucket)) do Entry(list, bucket, "records", key) end
        end
        return list
    end },
    -- the price history: whole items, the one not at the AH for the longest first; the other realms', then yours
    { id = "history", entries = function(here, others)
        local list = {}
        for _, buckets in ipairs({ others, here }) do
            local items = {}
            for _, bucket in ipairs(buckets) do
                for key, item in pairs(Items(bucket)) do Entry(items, bucket, "item", key, LastDay(item)) end
            end
            for _, entry in ipairs(Sorted(items)) do list[#list + 1] = entry end
        end
        return list
    end },
}

-- Drops step after step until the tally is at the goal, nothing is left to drop or Stop() says so; onDone(err, emptied),
-- emptied: nothing was left
local function MakeRoom(tally, Stop, onDone)
    local here, others = Buckets()
    local emptied = false
    local step, list, i = 0, {}, 0
    Sliced(function()
        if tally.total <= LIMITS.goal or Stop() then return true end
        i = i + 1
        while not list[i] do
            step = step + 1
            if not FM.SAVED_STEPS[step] then
                emptied = true
                return true
            end
            list, i = FM.SAVED_STEPS[step].entries(here, others), 1
        end
        local entry = list[i]
        DROP[entry.what](tally, entry.bucket, entry.key)
        return false, entry.what == "item" and 10 or DROP_COST -- (folding an item's records can take a millisecond)
    end, function(err) onDone(err, emptied) end)
end

---------------------------------------------------------------- the texts

-- The size as last counted: ForeverMarketDB.savedSize = { n = values, t = when, said = the last login line, dropped =
-- values dropped last, droppedAt = when }; nil before the first count
local function Size()
    local size = FM.db and FM.db.savedSize
    return type(size) == "table" and type(size.n) == "number" and size or nil
end

local mostText -- which realms hold the most, by this session's last count

-- The character of a bucket seen last, nil when it knows none
local function LastCharacter(r)
    local name, seen
    for key, info in pairs(type(r) == "table" and type(r.charInfo) == "table" and r.charInfo or {}) do
        local t = type(info) == "table" and tonumber(info.seen) or 0
        if not name or t > seen or (t == seen and tostring(key) < name) then
            name, seen = type(info) == "table" and type(info.full) == "string" and info.full or tostring(key), t
        end
    end
    return name
end

-- A bucket as the texts name it, told apart from the others: the key of a realm with a name. The client gives none since
-- 1.60.1.71037 (FRV-92), and FM.RealmLabel calls each "Server <id>" bucket "this realm", so another one is named by its
-- character seen last: "the realm of First (Alliance, server 6842)". A neutral bucket has no characters of its own
local function BucketLabel(key)
    local label = FM.RealmLabel(key)
    if label == key or HereKeys()[key] then return label end
    local server, faction = key:match("^Server (%d+)%-([^%-]*)$")
    if not server then return key end
    local realms, realm = FM.db.realms, "Server " .. server .. "-"
    local name = LastCharacter(realms[key]) or LastCharacter(realms[realm .. "Alliance"]) or LastCharacter(realms[realm .. "Horde"])
    return (name and ("the realm of " .. name) or "a realm") .. " (" .. faction .. ", server " .. server .. ")"
end
FM.SavedBucketLabel = BucketLabel -- (core/SavedSize.lua)

-- "Realm-Alliance 82,000 (market 60,000, yours 22,000), ..." of the two biggest
local function MostText(parts)
    local by, list = {}, {}
    for _, part in ipairs(parts) do
        if part.key then
            local entry = by[part.key]
            if not entry then
                entry = { key = part.key, market = 0, own = 0 }
                by[part.key] = entry
                list[#list + 1] = entry
            end
            local side = part.own and "own" or "market"
            entry[side] = entry[side] + part.n
        end
    end
    table_sort(list, function(a, b)
        local na, nb = a.market + a.own, b.market + b.own
        if na ~= nb then return na > nb end
        return a.key < b.key
    end)
    local out = {}
    for i = 1, math.min(#list, 2) do
        local e = list[i]
        out[i] = string_format("%s %s (market data %s, your own logs %s)", BucketLabel(e.key),
            FM.FormatCount(e.market + e.own), FM.FormatCount(e.market), FM.FormatCount(e.own))
    end
    return out[1] and table_concat(out, ", ") or nil
end

-- What goes by itself, for Settings > About and the end of what helps
function FM.SavedRoomText()
    return "Above " .. FM.FormatCount(LIMITS.max) .. " values the oldest market data goes by itself, never your own "
        .. "posts, sales, purchases and settings"
end

-- What /ffm status, Settings > About and the login line say: the size, what takes the most (nil before this session's
-- count), what helps (nil below the warning)
function FM.SavedSizeTexts()
    local size = Size()
    if not size then return "not counted yet (a minute after login)" end
    local text = string_format("%s of the %s values the game can load (%d%%)", FM.FormatCount(size.n),
        FM.FormatCount(LIMITS.loads), math_floor(size.n / LIMITS.loads * 100 + 0.5))
    local most = mostText and ("Most of it: " .. mostText) or nil
    if size.n < LIMITS.warn then return text, most end
    return text, most, "To make room, delete the data of a realm you no longer play in Settings > About: it says what it "
        .. "deletes and asks first"
end

-- When data last went to make room, nil when it never did
function FM.SavedDroppedText()
    local size = Size()
    if not (size and type(size.dropped) == "number" and type(size.droppedAt) == "number") then return nil end
    return string_format("%s values of the oldest market data, %s ago", FM.FormatCount(size.dropped),
        FM.FormatAge(FM.Now() - size.droppedAt))
end

local tooMuchSaid = false

-- The login line, at most once a week; what cannot be made to fit is said once a session
local function Say(size)
    if size.n > LIMITS.max and not tooMuchSaid and not FM.SavedDataNewer() then
        tooMuchSaid = true
        FM.PrintError(string_format("Failed to make room in the saved data: it holds %s, and your own logs are not "
            .. "deleted for you. Above %s the game loads nothing of it. Delete the data of a realm you no longer play "
            .. "in Settings > About: it says what it deletes and asks first.", (FM.SavedSizeTexts()), FM.FormatCount(LIMITS.loads)))
        return
    end
    local now = FM.Now()
    if size.n < LIMITS.warn or now - (tonumber(size.said) or 0) < SAY_EVERY then return end
    size.said = now
    local text, most, help = FM.SavedSizeTexts()
    FM.Print("Saved data: " .. text .. ". " .. (most and most .. ". " or "") .. help .. ". "
        .. FM.SavedRoomText() .. ".")
end

---------------------------------------------------------------- when it runs

local running, pending = false, false
local changed = false -- asked for while one runs (a wipe, a scan): it counts again, and makes room again when it has to
local grew = false    -- a scan or an import was saved that no count has seen yet: the logout reckons with it

-- Counts, makes room above the limit, counts again and says what there is to say; onDone(size) once it is through
function FM.CheckSaved(onDone)
    if running then changed = true end
    if running or not (FM.db and type(FM.db.realms) == "table" and C_Timer and C_Timer.After) then return end
    running = true
    local dropped
    local through -- everything that may go is gone: the next count is the last, whatever it says
    local Count
    local function Failed(err)
        running, changed = false, false
        if geterrorhandler then geterrorhandler()(err) end
    end
    local function Done(tally, started)
        running, grew = false, false
        local size = Size() or {}
        FM.db.savedSize = size
        size.n, size.t = tally.total, started
        if dropped then
            size.dropped, size.droppedAt = dropped, FM.Now()
            if FM.ForgetSavedBytes then FM.ForgetSavedBytes() end
        end
        mostText = MostText(tally.parts)
        Say(size)
        if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end
        if onDone then onDone(size) end
    end
    function Count()
        local started = FM.Now()
        FM.CountSaved(function(tally, err)
            if err then return Failed(err) end
            if changed then
                changed, through = false, false
                return Count()
            end
            -- nothing goes while the realm is not known (which data is yours?) nor from a newer build's data (FRV-437)
            if through or tally.total <= LIMITS.max or not FM.realm or FM.SavedDataNewer() then
                return Done(tally, started)
            end
            local before = tally.total
            MakeRoom(tally, function() return changed end, function(failed, emptied)
                if failed then return Failed(failed) end
                if tally.total < before then dropped = (dropped or 0) + before - tally.total end
                through, changed = emptied and not changed, false
                FM.dataVersion = (FM.dataVersion or 0) + 1 -- the rows and caches read the data again
                if FM.ResetSignatures then FM.ResetSignatures() end -- no "unchanged" record without one before it
                Count()
            end)
        end)
    end
    Count()
end

-- After a saved scan and a feed import: a run under way counts it too, else a count a moment later, only where the limit
-- is near enough
function FM.SavedDataGrew()
    grew = true
    if running then
        changed = true
        return
    end
    local size = Size()
    if pending or not size or size.n < LIMITS.countFrom or not (C_Timer and C_Timer.After) then return end
    pending = true
    C_Timer.After(SAVE_DELAY, function()
        pending = false
        FM.CheckSaved()
    end)
end

FM.On("PLAYER_LOGIN", function()
    if C_Timer and C_Timer.After then C_Timer.After(LOGIN_DELAY, function() FM.CheckSaved() end) end
end)

local function CountKeys(t)
    local n = 0
    for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
    return n
end

-- A logout right after a saved scan has no time for a count: with the most that scan can have added (each item's key,
-- name, record and snapshot, each gear item's variants) above what may be left, the other realms' snapshots and gear
-- days go whole, then your realm's older gear days
local function LogoutRoom(size)
    local here, others = Buckets()
    local added = 0
    for _, bucket in ipairs(here) do
        local last = type(bucket.r.last) == "table" and bucket.r.last or {}
        if grew or (tonumber(last.t) or 0) > (tonumber(size.t) or 0) then -- (an import has the time of its scan)
            added = added + 4 * CountKeys(bucket.r.items) + 2 * CountKeys(last.gear)
        end
    end
    -- (some of a dropped table's values stand elsewhere too: twice as many entries go as are needed)
    local over = added > 0 and 2 * (size.n + added - LIMITS.logout) or 0
    local dropped = 0
    local function Drop(holder, key, entries)
        holder[key] = nil
        over, dropped = over - entries, dropped + entries
    end
    for _, bucket in ipairs(others) do
        local r = bucket.r
        if over > 0 and type(r.last) == "table" then Drop(r, "last", CountKeys(r.last.fp) + CountKeys(r.last.gear)) end
        local days = {}
        GearDays(days, bucket, math.huge)
        for _, entry in ipairs(days) do
            if over > 0 then Drop(r.gearDays, entry.key, CountKeys(r.gearDays[entry.key])) end
        end
    end
    for _, bucket in ipairs(here) do
        local days = {}
        GearDays(days, bucket, FM.UsualDay(FM.Now()))
        for _, entry in ipairs(days) do
            if over > 0 then Drop(bucket.r.gearDays, entry.key, CountKeys(bucket.r.gearDays[entry.key])) end
        end
    end
    if dropped > 0 then size.dropped, size.droppedAt = dropped, FM.Now() end
end

-- The last of the AddOn's handlers of PLAYER_LOGOUT (ForeverFreeMarket.lua): what is saved is complete then
function FM.SavedLogout()
    if type(ForeverMarketDB) ~= "table" then return end
    local size = Size()
    if size and FM.realm and not FM.SavedDataNewer() then
        local ok, err = pcall(LogoutRoom, size)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
    ForeverMarketMark = { t = FM.Now(), n = size and size.n or nil }
end

---------------------------------------------------------------- a load that failed

-- ForeverMarketMark, saved per character and so in another file than the data: { t = when this character last saved, n =
-- the values then }. A mark without any account data: the game did not load the file, or it is gone

local FILE = "ForeverFreeMarket.lua"

local function SayFailed()
    local failed = FM.loadFailed
    local ORANGE, RED = FM.COLOR.ORANGE, FM.COLOR.RED
    FM.PrintError(string_format("Failed to load the saved data: the game gave none, but this character saved it on %s%s. "
        .. "Everything starts empty now.", FM.FormatDate(failed.t), failed.n and (" (" .. FM.FormatCount(failed.n)
        .. " values, the game loads at most " .. FM.FormatCount(LIMITS.loads) .. ")") or ""))
    FM.PrintError("Before you log out or /reload, copy " .. ORANGE .. FILE .. RED .. " and " .. ORANGE .. FILE .. ".bak"
        .. RED .. " out of World of Warcraft\\_forever_\\WTF\\Account\\<your account>\\SavedVariables. The next logout or "
        .. "/reload writes the empty data over the first and the first over the second.")
    FM.PrintError("Then close the game and put your copy of the .bak file back as " .. ORANGE .. FILE .. RED
        .. ": it is the save before the last one. If you deleted the file yourself, there is nothing to do.")
end
FM.SayLoadFailed = SayFailed

-- Called by FM.InitializeSavedData when there is no account data: whether it was there before (FM.loadFailed)
function FM.NoteFailedLoad()
    local mark = ForeverMarketMark
    if type(mark) ~= "table" or type(mark.t) ~= "number" then return false end
    FM.loadFailed = { t = mark.t, n = type(mark.n) == "number" and mark.n or nil }
    if C_Timer and C_Timer.After then C_Timer.After(5, SayFailed) else SayFailed() end
    return true
end
