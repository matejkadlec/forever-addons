-- ForeverFreeMarket core/SavedLimit.lua: the game loads a saved file of at most 262,143 different strings and numbers, one
-- more and it loads nothing (FRV-880, FRV-1174). Rules:
--   * the count is the number of constants luac makes of the file, taken in slices
--   * above 235,000 the least useful data goes until 225,000 are left, in this order: the expired records of other
--     realms and factions, the oldest details of this one, the rest of the others' market data, then the price history of
--     the items not at the AH for the longest (the others' first); nothing below the limit
--   * posts, sales, purchases, crafts, gold, Profit, characters, lists and settings never go, on no realm
--   * from 183,000 (70%) a login says so, at most once a week
--   * a logout right after a saved scan leaves no more than the game loads, without a count
--   * a character's mark without account data is a failed load, no mark a first install, and /ffm wipe confirm neither

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/SavedLimit.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "core/SlashCommands.lua" }

local NOW = 900 * 1440 + 17 * 60 -- minutes since FM.EPOCH
local HERE, OTHER, OLDER = "TestRealm-Alliance", "TestRealm-Horde", "Farmond-Horde"
-- what never goes, on any realm
local OWN = { "posts", "invoices", "buys", "vendor", "crafts", "gold", "events", "worth", "farm", "gather", "pool", "chars",
    "charInfo", "settings", "watchlist", "charFilters", "batches", "savedPlans", "frozenPicks", "names" }

local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end

-- The saved file as the client writes it: a list's entries without their position, everything else with its key
local function Serialize(value, out)
    if type(value) == "table" then
        out[#out + 1] = "{\n"
        local n = #value
        for i = 1, n do
            Serialize(value[i], out)
            out[#out + 1] = ",\n"
        end
        for k, v in pairs(value) do
            if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then
                out[#out + 1] = "[" .. (type(k) == "number" and string.format("%.17g", k) or string.format("%q", k)) .. "] = "
                Serialize(v, out)
                out[#out + 1] = ",\n"
            end
        end
        out[#out + 1] = "}"
    elseif type(value) == "number" then
        out[#out + 1] = string.format("%.17g", value)
    elseif type(value) == "string" then
        out[#out + 1] = string.format("%q", value)
    else
        out[#out + 1] = tostring(value)
    end
end

-- The file compiled as the client does: the chunk, or nil and the compiler's word
local function Compile(env)
    local out = { "ForeverMarketDB = " }
    Serialize(env.ForeverMarketDB, out)
    out[#out + 1] = "\nJimsForeverAddOnsDB = "
    Serialize(env.JimsForeverAddOnsDB, out)
    return loadstring(table.concat(out))
end

-- The constants of a compiled chunk's main function, read from its dump (Lua 5.1, as luac -l counts them)
local function Constants(chunk)
    local dump = string.dump(chunk)
    local sizeInt, sizeT, sizeCode = dump:byte(8), dump:byte(9), dump:byte(10)
    local function Number(at, size)
        local n = 0
        for i = size - 1, 0, -1 do n = n * 256 + dump:byte(at + i) end
        return n
    end
    local at = 13 + sizeT + Number(13, sizeT) + 2 * sizeInt + 4 -- the header, the source's name, two lines, four bytes
    at = at + sizeInt + Number(at, sizeInt) * sizeCode
    return Number(at, sizeInt)
end

-- before(env): what the client loaded before ADDON_LOADED
local function Load(before)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES, function(env)
        env.JimsForeverAddOnsDB = { updated = 5 }
        if before then before(env) end
    end)
    FM.UsualDay = function(t) return math.floor(t / 86400) end -- (trade/calc/Usual.lua)
    env.clock = FM.EPOCH + NOW * 60
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    FM.R()
    return FM, env
end

-- A full deep record at minutes t with a price of its own
local function Deep(FM, t, price)
    return table.concat({ "r" .. FM.Enc(t), FM.Enc(price), "14", "5", "", "", "", "", "1o", "1", "1", "2s" }, ",")
end

-- A realm's data: n items, each with records of the last hours before `seen` (minutes), a day line, a snapshot and gear
-- days, and logs of your own; every value but the items' keys differs from the other realms' by salt
local function Bucket(FM, n, seen, salt)
    local r = { items = {}, names = {}, quality = {}, depth = {}, scans = {}, gearDays = {}, lastReplicateT = 0,
        last = { t = FM.EPOCH + seen * 60, fp = {}, source = "fm", gear = {} },
        posts = {}, invoices = {}, buys = {}, vendor = {}, crafts = {}, gold = {}, events = {}, gather = {}, plans = {},
        snipe = { list = { "1" }, times = {} }, worth = { Tester = {} }, farm = { mobs = {} }, pool = { Tester = { t = salt } },
        chars = { Tester = "r" .. salt }, charInfo = { Tester = { seen = salt } }, settings = { Tester = { x = salt } },
        watchlist = { ["1"] = { lo = salt } }, batches = { ["1"] = "b" .. salt }, savedPlans = { Tester = { v = salt } } }
    local today = math.floor((FM.EPOCH + seen * 60) / 86400)
    for i = 1, n do
        local key = tostring(i)
        local price = salt * 1000000 + i
        r.names[key] = "Item " .. i
        r.items[key] = { d = Deep(FM, seen, price), r = "D" .. FM.Enc(math.floor(seen / 1440) - 5) .. ",1,1," .. FM.Enc(price)
            .. "," .. FM.Enc(price) .. ",1,0,0,0,0" }
        r.last.fp[key] = "f" .. price
        if i % 2 == 0 then r.last.gear[key] = "g" .. price end
        for ago = 0, 6 do
            local day = tostring(today - ago)
            r.gearDays[day] = r.gearDays[day] or {}
            if i % 4 == 0 then r.gearDays[day][key] = "1:" .. price .. "." .. ago end
        end
        if i % 5 == 0 then
            for _, log in ipairs({ "posts", "invoices", "buys", "vendor", "crafts", "gold", "events", "gather" }) do
                r[log][#r[log] + 1] = log .. price
            end
            r.worth.Tester[#r.worth.Tester + 1] = "w" .. price
            r.plans[#r.plans + 1] = "p" .. price
            r.snipe.times[#r.snipe.times + 1] = "t" .. price
        end
    end
    return r
end

local function Own(db)
    local out = { settings = Copy(db.settings) }
    for key, r in pairs(db.realms) do
        out[key] = { snipe = Copy(r.snipe and r.snipe.list) }
        for _, name in ipairs(OWN) do out[key][name] = Copy(r[name]) end
    end
    return out
end

-- The limits as they are, but reached by a small record: above max values data goes, until goal are left
local function Limits(FM, max, goal, warn)
    FM.SAVED_LIMITS.max, FM.SAVED_LIMITS.goal, FM.SAVED_LIMITS.warn = max, goal, warn or 1e9
end

local function Count(FM, env)
    local tally
    FM.CountSaved(function(t, err) tally = err == nil and t or error(err, 0) end)
    env.FlushTimers()
    return tally.total, tally
end

local function Check(FM, env)
    local size
    FM.CheckSaved(function(s) size = s end)
    env.FlushTimers()
    return size
end

local function Printed(env, text)
    local n = 0
    for _, line in ipairs(env.printed) do
        if line:find(text, 1, true) then n = n + 1 end
    end
    return n
end

H.test("saved limit: the limits are the ones measured in the game and decided for it", function()
    local FM = Load()
    local L = FM.SAVED_LIMITS
    H.same({ L.loads, L.warn, L.max }, { 262143, 183000, 235000 }, "loads, warning, room is made")
    H.eq(L.goal < L.max and L.logout < L.loads, true, "and what follows from them")
end)

H.test("saved limit: the count is the compiler's number of constants, off by a handful", function()
    local FM, env = Load()
    FM.db.realms[HERE] = Bucket(FM, 300, NOW - 60, 1)
    FM.db.realms[OTHER] = Bucket(FM, 200, NOW - 60, 2)
    FM.db.half, FM.db.minus, FM.db.sparse = 0.5, -7, { [3] = "c", [9] = "i" }
    FM.realm = nil
    FM.R()
    local total = Count(FM, env)
    H.eq(math.abs(total - Constants(assert(Compile(env)))) <= 3, true,
        "counted " .. total .. ", compiled " .. Constants(assert(Compile(env))))
end)

H.test("saved limit: the count works in slices and waits while a scan is saved", function()
    local FM, env = Load()
    FM.db.realms[HERE] = Bucket(FM, 3000, NOW - 60, 1)
    FM.realm = nil
    FM.R()
    FM.deep = { state = "saving" }
    local slices, done = 0, false
    local After = env.C_Timer.After
    env.C_Timer.After = function(s, fn)
        slices = slices + 1
        if slices == 3 then FM.deep = nil end
        return After(s, fn)
    end
    FM.CountSaved(function() done = true end)
    H.eq(done, false, "nothing while it is saved")
    env.FlushTimers()
    H.eq(done, true, "then to its end")
    H.eq(slices > 5, true, "in several frames: " .. slices)
end)

-- FRV-1227: a large table is read in pieces, so that a slice ends at its budget; the count is the same however it is cut
H.test("saved limit: the clock is looked at every 100 entries, also within one large table; the count stays the same", function()
    local FM, env = Load()
    local r = Bucket(FM, 3000, NOW - 60, 1)
    FM.db.realms[HERE] = r
    FM.realm = nil
    FM.R()
    -- goOn: every look's answer; between: run between two frames
    local function Run(goOn, between)
        local looks, frames, got = 0, 0, nil
        FM.FrameTimeLeft = function()
            looks = looks + 1
            return goOn
        end
        local After = env.C_Timer.After
        env.C_Timer.After = function(s, fn)
            frames = frames + 1
            if between then between(frames) end
            return After(s, fn)
        end
        FM.CountSaved(function(tally, err)
            H.eq(err, nil, "no error")
            got = tally
        end)
        env.FlushTimers()
        env.C_Timer.After = After
        local parts = {}
        for i, part in ipairs(got.parts) do parts[i] = (part.key or "") .. " " .. tostring(part.own) .. " " .. part.n end
        return got.total, parts, looks, frames
    end
    r.plans = {}
    local _, _, before = Run(true)
    for i = 1, 5000 do r.plans[i] = "plan" .. i end -- one table of 5,000 entries
    local total, parts, looks = Run(true)
    local cut, cutParts, _, frames = Run(false)
    H.eq(cut, total, "the same total")
    H.same(cutParts, parts, "and the same parts")
    H.eq(looks - before >= 49, true, "looks in it: " .. looks - before)
    H.eq(frames >= looks - 1, true, "a frame's work ends at the first look over its budget: " .. frames)
    -- the table changes while it is read
    Run(false, function(n)
        r.plans[5001 - n] = nil
        r.items["new" .. n] = { q = n }
    end)
end)

-- The acceptance test: four realms, 300,000 values and more. The compiler refuses the file as the game does
H.test("saved limit: a record of several realms past the limit is brought under it, compiles and keeps all that is yours", function()
    local FM, env = Load()
    local realms = FM.db.realms
    realms[HERE] = Bucket(FM, 16000, NOW - 60, 1)
    realms[OTHER] = Bucket(FM, 16000, NOW - 6 * 1440, 2)
    realms[OLDER] = Bucket(FM, 16000, NOW - 30 * 1440, 3)
    realms["Farmond-Alliance"] = Bucket(FM, 16000, NOW - 120, 4)
    FM.realm = nil
    FM.R()
    H.eq(Compile(env), nil, "the made-up file does not load")
    local own, last = Own(FM.db), realms[HERE].last
    local size = Check(FM, env)
    H.eq(size.n <= FM.SAVED_LIMITS.goal, true, "left: " .. size.n)
    local chunk, err = Compile(env)
    H.eq(err, nil, "the file loads")
    -- (the size saved after the count adds a few values of its own)
    H.eq(math.abs(Constants(chunk) - size.n) <= 12, true, "with the values counted")
    H.same(Own(FM.db), own, "posts, sales, purchases, logs, lists and settings of every realm")
    H.eq(realms[HERE].last, last, "this realm's snapshot stays")
    H.eq(realms[OLDER].last, nil, "the realm unused for the longest gave its first")
    H.eq(type(size.dropped) == "number" and size.dropped > 50000, true, "and what went is known")
end)

-- What is there of the parts that can go, per realm
local function Left(FM)
    local out = {}
    for key, r in pairs(FM.db.realms) do
        local days, records, items = 0, 0, 0
        for _ in pairs(r.gearDays or {}) do days = days + 1 end
        for _, item in pairs(r.items) do
            items = items + 1
            if item.d then records = records + 1 end
        end
        out[key] = { last = r.last ~= nil, days = days, records = records, items = items,
            times = r.snipe.times and #r.snipe.times or 0, plans = #r.plans }
    end
    return out
end

-- Rule: each step only when the ones before were not enough. The goal is moved to where the step has to stop
H.test("saved limit: the order: others' expired data, this realm's details, the others' rest, the price history", function()
    -- a run to the goal: what is left, the values left
    local function Run(goal)
        local FM, env = Load()
        local realms = FM.db.realms
        realms[HERE] = Bucket(FM, 400, NOW - 60, 1)
        realms[OTHER] = Bucket(FM, 400, NOW - 120, 2)
        realms[OLDER] = Bucket(FM, 400, NOW - 10 * 1440, 3)
        realms[HERE].items["7"].d = Deep(FM, NOW - 2 * 1440, 77) -- not at the AH for two days
        for i = 1, 700 do realms[HERE].plans[i] = "plan" .. i end
        FM.realm = nil
        FM.R()
        Limits(FM, goal, goal)
        local size = Check(FM, env)
        return Left(FM), size.n
    end
    local full, all = Run(1e9)
    H.same(full[HERE], { last = true, days = 7, records = 400, items = 400, times = 80, plans = 700 }, "below the limit nothing goes")

    local left, n = Run(all - 1)
    H.eq(n < all, true, "one step's first entry is enough for one value")
    H.same(left[HERE], full[HERE], "expired data first: nothing of this realm")
    H.same(left[OTHER], full[OTHER], "nothing of a realm used today")
    H.eq(left[OLDER].last, false, "the snapshot of ten days ago")

    -- everything expired is gone, this realm's details begin
    local FM, env = Load()
    FM.db.realms[OLDER] = Bucket(FM, 400, NOW - 10 * 1440, 3)
    FM.db.realms[HERE] = Bucket(FM, 400, NOW - 60, 1)
    FM.realm = nil
    FM.R()
    local here, others = {}, { { key = OLDER, r = FM.db.realms[OLDER], t = 0 } }
    local kinds = {}
    for _, entry in ipairs(FM.SAVED_STEPS[1].entries(here, others)) do kinds[entry.what] = (kinds[entry.what] or 0) + 1 end
    H.same(kinds, { last = 1, gearDay = 7, sweep = 400 }, "the expired step's entries")

    local ids = {}
    for i, step in ipairs(FM.SAVED_STEPS) do ids[i] = step.id end
    H.same(ids, { "expired", "details", "others", "history" }, "the steps")

    -- a goal nothing can reach: how far each part goes at the end, and what stays then
    left = Run(1)
    H.same(left[OTHER], { last = false, days = 0, records = 0, items = 0, times = 0, plans = 80 }, "the others' market data")
    H.eq(left[HERE].last, true, "this realm's snapshot never goes")
    H.eq(left[HERE].plans, 500, "the newest lines of its plan log stay")

    -- the goals in between: this realm's details go before the fresh data of the other one, its history last
    local seenDetails, seenOthers, seenHistory
    for goal = all, 1, -math.floor(all / 30) do
        local at = Run(goal)
        local details = at[HERE].times < 80 or at[HERE].days < 7
        local fresh = not at[OTHER].last or at[OTHER].records < 400
        local history = at[OTHER].items < 400 or at[OLDER].items < 400
        if at[HERE].items < 400 then H.same({ at[OTHER].items, at[OLDER].items }, { 0, 0 }, "its history after the others'") end
        if history then H.same({ at[OTHER].last, at[OTHER].days }, { false, 0 }, "history after the rest of the others") end
        if fresh and at[HERE].items == 400 then H.same({ at[HERE].times, at[HERE].days, at[HERE].records }, { 0, 4, 399 }, "the others' fresh data after its details") end
        if details then H.same({ at[OLDER].last, at[OLDER].days, at[OLDER].records }, { false, 0, 0 }, "details after all expired data") end
        seenDetails, seenOthers, seenHistory = seenDetails or details, seenOthers or fresh, seenHistory or history
    end
    H.same({ seenDetails, seenOthers, seenHistory }, { true, true, true }, "every step was reached")
end)

H.test("saved limit: the price history goes by when an item was last at the AH", function()
    local FM, env = Load()
    local r = Bucket(FM, 50, NOW - 60, 1)
    FM.db.realms[HERE] = r
    for i = 1, 50 do
        r.items[tostring(i)] = { r = "D" .. FM.Enc(800 + (i * 7) % 50) .. ",1,1," .. FM.Enc(5000 + i) .. ",1,1,0,0,0,0" }
    end
    r.gearDays, r.snipe.times = {}, nil
    FM.realm = nil
    FM.R()
    local all = Count(FM, env)
    Limits(FM, all - 20, all - 20)
    Check(FM, env)
    local gone, kept = 0, 1e9
    for i = 1, 50 do
        local day = 800 + (i * 7) % 50
        if r.items[tostring(i)] then kept = math.min(kept, day) else gone = math.max(gone, day) end
    end
    H.eq(gone >= 800 and gone < kept, true, "the last day gone " .. gone .. ", the first kept " .. kept)
end)

H.test("saved limit: another realm's records are folded as its own visit would fold them", function()
    local FM, env = Load()
    local r = Bucket(FM, 20, NOW - 10 * 1440, 3)
    -- a feed record at the price of one of that realm's own posts: its minimum may be yours, so it counts as no price
    r.scans = { "r" .. FM.Enc(NOW - 10 * 1440) .. ",api" }
    r.posts = { FM.Enc(NOW - 10 * 1440 - 10) .. ",Tester,5,1," .. FM.Enc(3000005) .. ",3" }
    FM.db.realms[OLDER] = r
    -- what the sweep makes of it there
    local expected = Copy(r)
    local there = Load()
    there.db.realms[HERE] = expected
    there.realm = nil
    for key in pairs(Copy(there.R().items)) do there.SweepKey(there.R(), key, NOW, NOW - FM.LIMITS.searchDays * 1440, {}) end
    local realm, all = FM.R(), Count(FM, env)
    Limits(FM, all - 1, 1) -- (every step runs to its end; only the first is compared)
    local steps = FM.SAVED_STEPS
    FM.SAVED_STEPS = { steps[1] }
    Check(FM, env)
    H.same(r.items, expected.items, "the same day lines")
    H.eq(FM.R(), realm, "this realm's bucket is the open one again")
end)

H.test("saved limit: data of a newer build is counted, nothing of it goes", function()
    local FM, env = Load(function(env) env.ForeverMarketDB = { version = 99, realms = {} } end)
    FM.db.realms[OLDER] = Bucket(FM, 50, NOW - 10 * 1440, 3)
    local before = Copy(FM.db.realms)
    Limits(FM, 10, 5)
    H.eq(Check(FM, env).n > 100, true, "counted")
    H.same(FM.db.realms, before, "untouched")
end)

---------------------------------------------------------------- the warning

H.test("saved limit: the login line comes from the warning on, at most once a week, and says what helps", function()
    local FM, env = Load()
    FM.db.realms[OTHER] = Bucket(FM, 100, NOW - 60, 2)
    FM.db.savedSize = { n = 1, t = 1 } -- (its own fields count from the first run on)
    Check(FM, env)
    local n = Count(FM, env)
    env.printed = {}
    Limits(FM, 1e9, 1e9, n + 3)
    Check(FM, env)
    H.eq(Printed(env, "Saved data:"), 0, "just below: nothing")
    Limits(FM, 1e9, 1e9, n)
    Check(FM, env)
    H.eq(Printed(env, "Saved data:"), 1, "at the warning: one line")
    local line = env.printed[#env.printed]
    for _, part in ipairs({ "of the 262,143 values the game can load", "Most of it: " .. OTHER, "market data", "your own logs",
        "Settings > About", "never your own posts, sales, purchases and settings" }) do
        H.eq(line:find(part, 1, true) ~= nil, true, "the line says: " .. part)
    end
    env.clock = env.clock + 6 * 86400
    Check(FM, env)
    H.eq(Printed(env, "Saved data:"), 1, "six days later: silent")
    env.clock = env.clock + 86400
    Check(FM, env)
    H.eq(Printed(env, "Saved data:"), 2, "a week later: again")
end)

-- The client names no realm since 1.60.1.71037: every bucket saved since is "Server <id>-<faction>"
H.test("saved limit: realms without a name are told apart by their characters, only yours is this realm", function()
    local here = "Server 7001-Alliance"
    local FM, env = Load(function(env)
        env.GetRealmName = function() return "" end
        env.UnitGUID = function() return "Player-7001-0000000A" end
    end)
    H.eq(FM.realmKey, here, "logged in on 7001")
    local realms = FM.db.realms
    realms[here] = Bucket(FM, 20, NOW - 60, 1)
    realms["Server 6842-Alliance"] = Bucket(FM, 200, NOW - 60, 2)
    realms["Server 6842-Alliance"].charInfo = { Old = { full = "Old Friend", seen = 5 }, Elf = { full = "Elfiehu", seen = 9 } }
    realms["Server 5500-Horde"] = Bucket(FM, 100, NOW - 60, 3)
    realms["Server 5500-Horde"].charInfo = {}
    FM.realm = nil
    FM.R()
    Check(FM, env)
    local _, most = FM.SavedSizeTexts()
    H.eq(most:find("the realm of Elfiehu (Alliance, server 6842) ", 1, true) ~= nil, true, "its newest character: " .. most)
    H.eq(most:find("a realm (Horde, server 5500) ", 1, true) ~= nil, true, "no character known: the server: " .. most)
    H.eq(most:find("this realm", 1, true), nil, "neither is yours")
    realms["Server 5500-Horde"], realms["Server 6842-Neutral"] = nil, Bucket(FM, 150, NOW - 60, 4)
    realms["Server 6842-Neutral"].charInfo = nil
    Check(FM, env)
    _, most = FM.SavedSizeTexts()
    H.eq(most:find("the realm of Elfiehu (Neutral, server 6842) ", 1, true) ~= nil, true, "its neutral house: " .. most)
    realms["Server 6842-Neutral"], realms["Server 6842-Alliance"] = nil, nil
    Check(FM, env)
    _, most = FM.SavedSizeTexts()
    H.eq(most:find("Most of it: this realm (Alliance) ", 1, true), 1, "yours")
end)

H.test("saved limit: after /ffm wipe confirm the size is counted again, also when a count was under way", function()
    local FM, env = Load()
    FM.db.realms[HERE] = Bucket(FM, 300, NOW - 60, 1)
    FM.db.realms[OTHER] = Bucket(FM, 300, NOW - 60, 2)
    FM.realm = nil
    FM.R()
    local all = Check(FM, env).n
    env.SlashCmdList.FOREVERFREEMARKET("wipe confirm")
    env.FlushTimers()
    local wiped = FM.db.savedSize.n
    H.eq(wiped < all, true, "less than before: " .. wiped .. " of " .. all)

    -- what a count or the making of room still holds of the wiped data makes nothing of the other realm go
    local function Under(way, Start)
        FM.db.realms[HERE] = Bucket(FM, 300, NOW - 60, 1)
        FM.realm = nil
        FM.R()
        Limits(FM, all - 1, 1)
        local before = Copy(FM.db.realms[OTHER])
        Start()
        env.FlushTimers()
        H.same(FM.db.realms[OTHER], before, way .. ": the other realm is untouched")
        H.eq(FM.db.savedSize.n, wiped, way .. ": the size is the new one")
    end
    local function WipeNow() env.SlashCmdList.FOREVERFREEMARKET("wipe confirm") end
    Under("a count that waits for a scan", function()
        FM.deep = { state = "saving" }
        FM.CheckSaved()
        FM.deep = nil
        WipeNow()
    end)
    Under("room being made", function()
        local entries, wipe = FM.SAVED_STEPS[1].entries, true
        FM.SAVED_STEPS[1].entries = function(...)
            local list = entries(...)
            if wipe then
                wipe = false
                WipeNow()
            end
            return list
        end
        FM.CheckSaved()
    end)
end)

-- A scan of a new realm saved while the first run of all (no savedSize yet) counts after making room: room is made for it
-- too, also were nothing to tell the run of it
H.test("saved limit: what is saved during a run gets room as well, the chat does not say there was none", function()
    for _, told in ipairs({ true, false }) do
        local FM, env = Load()
        FM.db.realms[HERE] = Bucket(FM, 300, NOW - 60, 1)
        FM.db.realms[OTHER] = Bucket(FM, 300, NOW - 10 * 1440, 2)
        FM.realm = nil
        FM.R()
        local all = Count(FM, env)
        Limits(FM, all - 50, all - 100)
        local CountSaved, counts = FM.CountSaved, 0
        FM.CountSaved = function(onDone)
            counts = counts + 1
            if counts == 2 then
                local market, r = Bucket(FM, 300, NOW - 10 * 1440, 3), { settings = {} }
                for _, name in ipairs({ "items", "last", "gearDays", "scans" }) do r[name] = market[name] end
                FM.db.realms[OLDER] = r
                if told then FM.SavedDataGrew() end
            end
            return CountSaved(onDone)
        end
        H.eq(FM.db.savedSize, nil, "the first run")
        local size = Check(FM, env)
        H.eq(size.n <= all - 100, true, "room was made for it: " .. size.n .. " of " .. all)
        H.eq(Printed(env, "Failed to make room"), 0, "and nothing says otherwise")
        H.eq(counts, told and 4 or 3, "before, after, " .. (told and "again for the new data, " or "") .. "after")
    end
end)

H.test("saved limit: a login counts a minute in; a saved scan only when the limit is near enough", function()
    local FM, env = Load()
    local runs = 0
    FM.CheckSaved = function() runs = runs + 1 end
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.eq(runs, 1, "after the login")
    FM.db.savedSize = { n = 149999, t = 1 }
    FM.SavedDataGrew()
    env.FlushTimers()
    H.eq(runs, 1, "far from it: no count after a scan")
    FM.db.savedSize.n = 150000
    FM.SavedDataGrew()
    FM.SavedDataGrew()
    env.FlushTimers()
    H.eq(runs, 2, "near it: one")
end)

H.test("saved limit: what only your own logs hold is not deleted, the chat says so once a session", function()
    local FM, env = Load()
    FM.db.realms[OTHER] = Bucket(FM, 100, NOW - 60, 2)
    local own = Own(FM.db)
    Limits(FM, 50, 40)
    Check(FM, env)
    Check(FM, env)
    H.eq(Printed(env, "Failed to make room in the saved data"), 1, "one line")
    H.same(Own(FM.db)[OTHER], own[OTHER], "nothing of yours went")
end)

H.test("saved limit: /ffm status names the size, and from the warning on what helps", function()
    local FM, env = Load()
    env.SlashCmdList.FOREVERFREEMARKET("status")
    H.eq(Printed(env, "not counted yet"), 1, "before the first count")
    FM.db.savedSize = { n = 98503, t = 1 }
    env.SlashCmdList.FOREVERFREEMARKET("status")
    H.eq(Printed(env, "98,503 of the 262,143 values the game can load (38%)"), 1, "the size")
    H.eq(Printed(env, "To make room"), 0, "no advice below the warning")
    FM.db.savedSize.n = 183000
    env.SlashCmdList.FOREVERFREEMARKET("status")
    H.eq(Printed(env, "To make room"), 1, "at it the advice")
end)

---------------------------------------------------------------- the logout

H.test("saved limit: a logout right after a saved scan drops other realms' snapshots when it may not fit", function()
    local FM, env = Load()
    local realms = FM.db.realms
    realms[HERE] = Bucket(FM, 300, NOW, 1)
    realms[OTHER] = Bucket(FM, 300, NOW - 60, 2)
    realms[OLDER] = Bucket(FM, 300, NOW - 1440, 3)
    FM.realm = nil
    FM.R()
    local own = Own(FM.db)
    FM.CountSaved = function() error("no count at a logout") end
    -- counted before the scan, far from the limit
    FM.db.savedSize = { n = 98000, t = FM.Now() - 600 }
    FM.SavedLogout()
    H.eq(realms[OLDER].last ~= nil, true, "far from the limit nothing goes")
    -- near it, but nothing was saved since the count
    FM.db.savedSize = { n = 259500, t = FM.Now() }
    FM.SavedLogout()
    H.eq(realms[OLDER].last ~= nil, true, "no scan since the count: nothing goes")
    -- a scan newer than the count, known by its time alone (one the logout itself saves tells nobody that data grew)
    local older = Copy(realms[OLDER].last)
    FM.db.savedSize = { n = 259500, t = FM.Now() - 600 }
    FM.SavedLogout()
    H.eq(realms[OLDER].last, nil, "the realm unused for the longest first")
    H.eq(realms[HERE].last ~= nil and realms[HERE].items["1"].d ~= nil, true, "the scan just saved stays")
    -- a feed import has the time of its scan, before the count. Last here: its mark stays until the next count and
    -- would carry the scan above past the comparison of the times
    realms[OLDER].last, realms[HERE].last.t = older, FM.Now() - 3600
    FM.SavedLogout()
    H.eq(realms[OLDER].last ~= nil, true, "a scan before the count: nothing goes")
    FM.SavedDataGrew()
    FM.SavedLogout()
    H.eq(realms[OLDER].last, nil, "an import since the count counts as well")
    H.same(Own(FM.db), own, "nothing of yours went")
end)

---------------------------------------------------------------- the mark

-- The account's and the character's files after a logout, loaded again; account false: the game gave nothing of it
local function Again(env, account)
    local db, mark = account ~= false and Copy(env.ForeverMarketDB) or nil, Copy(env.ForeverMarketMark)
    return Load(function(new) new.ForeverMarketDB, new.ForeverMarketMark = db, mark end)
end

H.test("saved limit: a first install has no mark and says nothing", function()
    local FM, env = Load()
    env.FlushTimers()
    H.eq(FM.loadFailed, nil, "no failed load")
    H.eq(Printed(env, "Failed to load"), 0, "nothing said")
    H.eq(FM.db.tour.state, "new", "the tour offers itself")
end)

H.test("saved limit: account data gone but the character's mark there: the login says what to copy, before the next logout", function()
    local FM, env = Load()
    FM.db.savedSize = { n = 98503, t = 1 }
    FM.SavedLogout()
    H.same(env.ForeverMarketMark, { t = FM.Now(), n = 98503 }, "the mark of the logout")
    FM, env = Again(env, false)
    env.FlushTimers()
    H.eq(Printed(env, "Failed to load the saved data"), 1, "said")
    H.eq(Printed(env, "98,503 values"), 1, "with the values saved")
    H.eq(Printed(env, "ForeverFreeMarket.lua") >= 2 and Printed(env, ".bak") >= 2, true, "both files named")
    H.eq(Printed(env, "Before you log out or /reload"), 1, "and until when")
    H.eq(FM.db.tour.state, "closed", "no tour for a player who is not new")
    env.printed = {}
    env.SlashCmdList.FOREVERFREEMARKET("status")
    H.eq(Printed(env, "Failed to load the saved data"), 1, "/ffm status says it again")
    -- the empty start was saved: the next login has data again
    FM.SavedLogout()
    FM, env = Again(env)
    env.FlushTimers()
    H.eq(FM.loadFailed, nil, "over")
    H.eq(Printed(env, "Failed to load"), 0, "nothing said")
end)

H.test("saved limit: a normal login and a deliberate reset are no failed load", function()
    local FM, env = Load()
    FM.SavedLogout()
    FM, env = Again(env)
    env.FlushTimers()
    H.eq(FM.loadFailed, nil, "a normal login")
    env.SlashCmdList.FOREVERFREEMARKET("wipe confirm")
    FM.SavedLogout()
    FM, env = Again(env)
    env.FlushTimers()
    H.eq(FM.loadFailed, nil, "after /ffm wipe confirm")
    H.eq(Printed(env, "Failed to load"), 0, "nothing said")
end)

H.test("saved limit: a broken mark counts as none", function()
    for _, mark in ipairs({ "x", {}, { t = "y" } }) do
        local FM = Load(function(env) env.ForeverMarketMark = mark end)
        H.eq(FM.loadFailed, nil, "no failed load")
    end
end)
