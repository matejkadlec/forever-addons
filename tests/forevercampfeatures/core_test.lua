local H = require("harness")

-- ForeverCampFeatures' logic without the client (Core.lua, Data.lua, Locale.lua): the shared message format and
-- its validation, the rate limit per sender, distances, merging finds of one object, expiry, alerting once, the
-- texts, and the data table and strings themselves.

local FOLDER = "addons/ForeverCampFeatures"

local function Load()
    return H.LoadAddon(FOLDER, { "Locale.lua", "Data.lua", "Core.lua" })
end

-- A map of 1000 x 500 yards (0.1 of its width is 100 yd, 0.1 of its height 50 yd)
local function SizeOf()
    return 1000, 500
end

local function Find(key, x, y, time, kind, source, map)
    return { key = key, map = map or 1455, x = x, y = y, time = time, kind = kind or "s", source = source or "shared" }
end

--------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------

H.test("a report is encoded as version, key, map, thousandths of x and y, kind and whole seconds", function()
    local ns = Load()
    local text = ns.EncodeReport({ key = "ironoven", map = 1455, x = 0.3854, y = 0.7356, kind = "p", age = 119.6 })
    H.eq(text, "1,ironoven,1455,385,736,p,120", "message")
end)

H.test("a received message decodes to the object, map, coordinates (0-1), kind and age", function()
    local ns = Load()
    local report = ns.DecodeReport("1,tanningrack,1453,412,98,s,30", ns.OBJECT_BY_KEY)
    H.same(report, { key = "tanningrack", map = 1453, x = 0.412, y = 0.098, kind = "s", age = 30 }, "report")
end)

H.test("encoding and decoding keep a report within a thousandth of the map", function()
    local ns = Load()
    local report = ns.DecodeReport(ns.EncodeReport({ key = "loom", map = 1429, x = 0.5, y = 0.25, kind = "p", age = 0 }),
        ns.OBJECT_BY_KEY)
    H.same(report, { key = "loom", map = 1429, x = 0.5, y = 0.25, kind = "p", age = 0 }, "report")
end)

H.test("invalid messages are rejected with their reason", function()
    local ns = Load()
    local cases = {
        { nil, "empty" },
        { "", "empty" },
        { "2,ironoven,1455,385,736,p,120", "version" },
        { "1,ironoven,1455,385,736,p", "fields" },
        { "1,ironoven,1455,385,736,p,120,extra", "fields" },
        { "1,stove,1455,385,736,p,120", "object" },
        { "1,ironoven,0,385,736,p,120", "map" },
        { "1,ironoven,abc,385,736,p,120", "map" },
        { "1,ironoven,1455.5,385,736,p,120", "map" },
        { "1,ironoven,1455,1001,736,p,120", "coordinates" },
        { "1,ironoven,1455,385,-1,p,120", "coordinates" },
        { "1,ironoven,1455,38.5,736,p,120", "coordinates" },
        { "1,ironoven,1455,0,0,p,120", "coordinates" },
        { "1,ironoven,1455,385,736,x,120", "kind" },
        { "1,ironoven,1455,385,736,p,-5", "age" },
        -- as old as the object's 15 minutes or older: it is gone (FRV-1011)
        { "1,ironoven,1455,385,736,p,900", "age" },
        { "1,ironoven,1455,385,736,p,901", "age" },
        { "1,ironoven,1455,385,736,p,120" .. string.rep(" ", 80), "too long" }
    }
    for _, case in ipairs(cases) do
        local report, reason = ns.DecodeReport(case[1], ns.OBJECT_BY_KEY)
        H.eq(report, nil, "report of " .. tostring(case[1]))
        H.eq(reason, case[2], "reason of " .. tostring(case[1]))
    end
end)

H.test("an object reported in the last second of its lifetime is still accepted", function()
    local ns = Load()
    local report = ns.DecodeReport("1,ironoven,1455,385,736,p,899", ns.OBJECT_BY_KEY)
    H.eq(report and report.age, 899, "age")
end)

--------------------------------------------------------------------------------
-- Rate limit
--------------------------------------------------------------------------------

H.test("a sender may report 6 objects a minute, the next one waits until the first left the minute", function()
    local ns = Load()
    local state = {}
    for second = 0, 5 do
        H.eq(ns.AllowSender(state, "Elfiehu", second), true, "report " .. (second + 1))
    end
    H.eq(ns.AllowSender(state, "Elfiehu", 30), false, "report 7 within the minute")
    -- another sender has its own count
    H.eq(ns.AllowSender(state, "Other", 30), true, "another sender")
    -- the first report left the window at 60 s
    H.eq(ns.AllowSender(state, "Elfiehu", 60), true, "report after the first left the minute")
    H.eq(ns.AllowSender(state, "Elfiehu", 60.5), false, "the window is full again")
end)

H.test("senders idle for a minute are forgotten", function()
    local ns = Load()
    local state = {}
    ns.AllowSender(state, "Old", 0)
    ns.AllowSender(state, "Recent", 50)
    ns.PruneSenders(state, 70)
    H.eq(state.Old, nil, "idle sender")
    H.eq(#state.Recent, 1, "recent sender")
end)

--------------------------------------------------------------------------------
-- Distances and texts
--------------------------------------------------------------------------------

-- Yards to a thousandth (map coordinates are floating point)
local function Yards(value)
    return value and math.floor(value * 1000 + 0.5) / 1000
end

H.test("distances follow the map's size in yards", function()
    local ns = Load()
    H.eq(Yards(ns.Distance(0.5, 0.5, 0.6, 0.5, 1000, 500)), 100, "along the width")
    H.eq(Yards(ns.Distance(0.5, 0.5, 0.5, 0.6, 1000, 500)), 50, "along the height")
    H.eq(Yards(ns.Distance(0.1, 0.1, 0.4, 0.5, 1000, 1000)), 500, "diagonal (3-4-5)")
    -- a map of unknown size counts as 1000 yards across
    H.eq(Yards(ns.Distance(0.5, 0.5, 0.6, 0.5, 0, 0)), 100, "unknown size")
    H.eq(ns.Distance(nil, 0.5, 0.6, 0.5, 1000, 500), nil, "no position")
end)

H.test("coordinates, ages and distances read as the map and the chat show them", function()
    local ns = Load()
    H.eq(ns.FormatCoords(0.385, 0.736), "38.5, 73.6", "coordinates")
    H.eq(ns.FormatAge(45), "45 s", "seconds")
    H.eq(ns.FormatAge(-3), "0 s", "a clock a little ahead")
    H.eq(ns.FormatAge(180), "3 min", "minutes")
    H.eq(ns.FormatAge(3900), "1 h 05 min", "hours")
    H.eq(ns.FormatDistance(44.6), "45 yd", "distance")
end)

--------------------------------------------------------------------------------
-- Known objects
--------------------------------------------------------------------------------

H.test("a new find lasts the object's lifetime and alerts once", function()
    local ns = Load()
    local list = {}
    local entry, isNew = ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1000, "p"), 900, SizeOf)
    H.eq(isNew, true, "new")
    H.same(entry, { key = "ironoven", map = 1455, x = 0.5, y = 0.5, time = 1000, kind = "p", expires = 1900,
        source = "shared", alerted = false }, "entry")
    H.eq(#ns.TakeAlerts(list, 1455), 1, "first alert")
    H.eq(#ns.TakeAlerts(list, 1455), 0, "no second alert")
end)

H.test("finds of one object within 30 yards merge, other objects, places and maps do not", function()
    local ns = Load()
    local list = {}
    ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1000), 900, SizeOf)
    local _, near = ns.AddFind(list, Find("ironoven", 0.52, 0.5, 1001), 900, SizeOf)  -- 20 yd
    H.eq(near, false, "20 yards away merges")
    local _, far = ns.AddFind(list, Find("ironoven", 0.55, 0.5, 1002), 900, SizeOf)   -- 50 yd
    H.eq(far, true, "50 yards away is another oven")
    local _, other = ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1003), 900, SizeOf)
    H.eq(other, true, "another object in the same spot")
    local _, otherMap = ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1004, "s", "shared", 1453), 900, SizeOf)
    H.eq(otherMap, true, "the same spot of another map")
    H.eq(#list, 4, "entries")
end)

H.test("a later sighting moves the expiry, a placement time is exact", function()
    local ns = Load()
    local list = {}
    local entry = ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1000, "s"), 900, SizeOf)
    ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1100, "s"), 900, SizeOf)
    H.eq(entry.expires, 2000, "seen again 100 s later")
    ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1050, "s"), 900, SizeOf)
    H.eq(entry.expires, 2000, "an older sighting changes nothing")
    -- someone reports when it was placed: that is exact, even if earlier than the sighting's estimate
    ns.AddFind(list, Find("ironoven", 0.5, 0.5, 900, "p"), 900, SizeOf)
    H.eq(entry.kind, "p", "kind")
    H.eq(entry.time, 900, "placed at")
    H.eq(entry.expires, 1800, "expires 15 minutes after the placement")
    ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1500, "s"), 900, SizeOf)
    H.eq(entry.expires, 1800, "a sighting does not move a placement's expiry")
    -- placed again later in the same spot: a new object
    ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1700, "p"), 900, SizeOf)
    H.eq(entry.time, 1700, "placed again at")
    H.eq(entry.expires, 2600, "new expiry")
end)

H.test("a reported placement never shortens an object you found in range, a later one is a new object (FRV-1014)", function()
    local ns = Load()
    -- found in range first, or reported (or hovered) first and then found in range
    for _, first in ipairs({ "range", "shared", "hover" }) do
        local list = {}
        local entry = ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1000, "s", first), 900, SizeOf)
        ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1010, "s", "range"), 900, SizeOf)
        local same, isNew, placed = ns.AddFind(list, Find("ironoven", 0.5, 0.5, 112, "p"), 900, SizeOf, 1011)
        H.same({ same == entry, isNew, placed }, { true, false, false }, first .. ": the same object, no new time")
        H.same({ entry.kind, entry.time, entry.expires }, { "s", 1010, 1910 }, first .. ": unchanged")
        ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1010, "p"), 900, SizeOf, 1011)
        H.same({ entry.kind, entry.expires }, { "p", 1910 }, first .. ": placed the moment you saw it")
        ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1500, "p"), 900, SizeOf, 1500)
        H.eq(entry.expires, 2400, first .. ": placed again later")
    end
end)

-- A shared report of a sender: the loom number index, 100 yards from the next one
local function Report(sender, index, time, kind)
    local find = Find("loom", (index % 10) / 10, math.floor(index / 10) / 5, time, kind or "p")
    find.sender = sender
    return find
end

H.test("at most 12 known objects stand on one sender's reports, one of them can be reported again (FRV-1014)", function()
    local ns = Load()
    H.eq(ns.SENDER_LIMIT, 12, "the limit")
    local list = {}
    for index = 1, 12 do
        local _, isNew = ns.AddFind(list, Report("A", index, 1000), 900, SizeOf, 1000)
        H.eq(isNew, true, "object " .. index)
    end
    local entry, isNew, placed = ns.AddFind(list, Report("A", 13, 1000), 900, SizeOf, 1000)
    H.same({ entry == nil, isNew, placed, #list }, { true, false, false, 12 }, "the 13th is dropped")
    entry = ns.AddFind(list, Report("A", 12, 1300), 900, SizeOf, 1300)
    H.eq(entry.expires, 2200, "one of the 12 again")
    H.eq(select(2, ns.AddFind(list, Report("B", 13, 1300), 900, SizeOf, 1300)), true, "another sender has a limit of its own")
    H.eq(ns.AddFind(list, Report("A", 13, 1400), 900, SizeOf, 1400), nil, "another sender's object is not kept alive")
    H.eq(list[13].expires, 2200, "its time is unchanged")
    -- 11 of the 12 are over at 1900, before they leave the list
    H.eq(ns.CountFrom(list, "A", 1899), 12, "until their end")
    H.eq(ns.CountFrom(list, "A", 1900), 1, "one that is over does not count")
    H.eq(select(2, ns.AddFind(list, Report("A", 14, 1900), 900, SizeOf, 1900)), true, "room again")
end)

H.test("an object stops counting for its sender once you see it or another player's report renews it (FRV-1014)", function()
    local ns = Load()
    for _, source in ipairs({ "range", "hover" }) do
        local list = {}
        ns.AddFind(list, Report("A", 1, 1000), 900, SizeOf, 1000)
        ns.AddFind(list, Find("loom", 0.1, 0, 1010, "s", source), 900, SizeOf, 1010)
        H.eq(ns.CountFrom(list, "A", 1010), 0, source .. ": you saw it")
    end
    for _, kind in ipairs({ "s", "p" }) do
        local list = {}
        ns.AddFind(list, Report("A", 1, 1000, kind), 900, SizeOf, 1000)
        ns.AddFind(list, Report("B", 1, 990, "s"), 900, SizeOf, 1010)
        H.same({ ns.CountFrom(list, "A", 1010), ns.CountFrom(list, "B", 1010) }, { 1, 0 }, kind .. ": an older report")
        ns.AddFind(list, Report("B", 1, 1020, kind), 900, SizeOf, 1020)
        H.same({ ns.CountFrom(list, "A", 1020), ns.CountFrom(list, "B", 1020) }, { 0, 1 }, kind .. ": renewed")
    end
end)

H.test("a find says whether its placement time became the entry's", function()
    local ns = Load()
    local list = {}
    local _, isNew, placed = ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1000, "s"), 900, SizeOf)
    H.eq(isNew, true, "a new sighting")
    H.eq(placed, false, "a sighting is no placement")
    _, isNew, placed = ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1100, "p"), 900, SizeOf)
    H.eq(isNew, false, "merged")
    H.eq(placed, true, "placed in the known spot")
    _, _, placed = ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1050, "p"), 900, SizeOf)
    H.eq(placed, false, "an older placement report")
    _, _, placed = ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1200, "p"), 900, SizeOf)
    H.eq(placed, true, "placed again later")
    _, isNew, placed = ns.AddFind(list, Find("loom", 0.1, 0.1, 1200, "p"), 900, SizeOf)
    H.eq(isNew and placed, true, "a new placement")
end)

H.test("your own placement has an entry of its own: its report joins it, another's placement does not (FRV-654)", function()
    local ns = Load()
    local list = {}
    local function Own(x, time)
        local find = Find("tanningrack", x, 0.5, time, "p", "placed")
        find.owner = "me"
        return find
    end
    local theirs = ns.AddFind(list, Find("tanningrack", 0.472, 0.5, 400, "p", "shared"), 900, SizeOf)
    -- yours, 28 yards from theirs
    local yours, isNew, placed = ns.AddFind(list, Own(0.5, 1000), 900, SizeOf)
    H.same({ isNew, placed, yours.x, yours.expires }, { true, true, 0.5, 1900 }, "apart")
    H.same({ theirs.x, theirs.expires, theirs.owner == nil }, { 0.472, 1300, true }, "theirs is untouched")
    -- your report back from the channel, and a sighting near both
    H.eq(ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1001, "p", "shared"), 900, SizeOf), yours, "your report")
    H.eq(ns.AddFind(list, Find("tanningrack", 0.48, 0.5, 1100, "s", "range"), 900, SizeOf), yours, "seen: yours first")
    H.same({ yours.time, yours.expires }, { 1000, 1900 }, "its time stays exact")
    -- their old placement reported again, then a new one of another player, 28 yards away on the other side
    H.eq(ns.AddFind(list, Find("tanningrack", 0.472, 0.5, 401, "p", "shared"), 900, SizeOf), theirs, "theirs again")
    local third
    third, isNew = ns.AddFind(list, Find("tanningrack", 0.528, 0.5, 1300, "p", "shared"), 900, SizeOf)
    H.same({ isNew, third.alerted, third.x }, { true, false, 0.528 }, "a new one of its own, due to alert")
    H.eq(ns.AddFind(list, Find("tanningrack", 0.528, 0.5, 1301, "p", "shared"), 900, SizeOf), third, "reported again")
    -- you place another one near your first
    H.eq(ns.AddFind(list, Own(0.51, 1500), 900, SizeOf), yours, "yours moves")
    H.same({ yours.x, yours.time, yours.expires }, { 0.51, 1500, 2400 }, "place and time")
    H.eq(#list, 3, "three racks")
end)

H.test("a hover merges from 100 yards and takes the exact place of a later find without alerting again", function()
    local ns = Load()
    local list = {}
    local entry = ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1000, "s", "hover"), 900, SizeOf)
    ns.TakeAlerts(list, 1455)
    local _, again = ns.AddFind(list, Find("tanningrack", 0.58, 0.5, 1010, "s", "hover"), 900, SizeOf) -- 80 yd
    H.eq(again, false, "a second hover 80 yards away")
    local _, exact = ns.AddFind(list, Find("tanningrack", 0.59, 0.5, 1020, "p", "shared"), 900, SizeOf) -- 90 yd
    H.eq(exact, false, "a shared report near the hover")
    H.eq(entry.x, 0.59, "the shared place replaces where you stood")
    H.eq(entry.source, "shared", "source")
    H.eq(#ns.TakeAlerts(list, 1455), 0, "no second alert")
    local _, far = ns.AddFind(list, Find("tanningrack", 0.75, 0.5, 1030, "s", "shared"), 900, SizeOf) -- 160 yd
    H.eq(far, true, "a shared report far from it is another rack")
end)

-- Two maps side by side in the world, 1000 x 500 yards each: x = 1 of 1455 is x = 0 of 1426; 1453 is on another
-- continent, any other map has no world position
local function WorldOf(map, x, y)
    if map == 1455 then return 0, x * 1000, y * 500 end
    if map == 1426 then return 0, 1000 + x * 1000, y * 500 end
    if map == 1453 then return 1, x * 1000, y * 500 end
end

H.test("a find on the neighbouring map is the same object within the merge distance in the world (FRV-1009)", function()
    local ns = Load()
    local list = {}
    local entry = ns.AddFind(list, Find("ironoven", 0.98, 0.5, 1000, "s", "hover", 1455), 900, SizeOf, 1000, WorldOf)
    H.same(ns.TakeAlerts(list, 1455), { entry }, "alerts where you stood")
    -- 50 yards on, over the border: in range
    local again, isNew = ns.AddFind(list, Find("ironoven", 0.03, 0.5, 1003, "s", "range", 1426), 900, SizeOf, 1003, WorldOf)
    H.eq(again, entry, "one oven")
    H.eq(isNew, false, "not new")
    H.same({ entry.map, entry.x, entry.y, entry.source }, { 1426, 0.03, 0.5, "range" }, "the exact find's map and place")
    H.eq(#ns.TakeAlerts(list, 1426), 0, "no second alert")
    -- a report from the first map 45 yards away is another oven
    H.eq(ns.AddFind(list, Find("ironoven", 0.99, 0.54, 1010, "s", "shared", 1455), 900, SizeOf, 1010, WorldOf) == entry,
        false, "45 yards")
    H.eq(#list, 2, "two ovens")
    H.eq(ns.AddFind(list, Find("ironoven", 0.02, 0.5, 1011, "s", "shared", 1426), 900, SizeOf, 1011, WorldOf), entry,
        "the one on the find's own map goes first")
end)

H.test("finds on two maps stay two beyond the merge distance, on two continents and without a world position (FRV-1009)", function()
    local ns = Load()
    local function Count(first, second, worldOf)
        local list = {}
        ns.AddFind(list, first, 900, SizeOf, 1000, worldOf)
        ns.AddFind(list, second, 900, SizeOf, 1001, worldOf)
        return #list
    end
    local shared = Find("loom", 0.99, 0.5, 1000, "s", "shared", 1455)
    H.eq(Count(shared, Find("loom", 0.01, 0.5, 1001, "s", "range", 1426), WorldOf), 1, "20 yards")
    H.eq(Count(shared, Find("loom", 0.03, 0.5, 1001, "s", "range", 1426), WorldOf), 2, "40 yards")
    H.eq(Count(shared, Find("loom", 0.08, 0.5, 1001, "s", "hover", 1426), WorldOf), 1, "a hover, 90 yards")
    H.eq(Count(shared, Find("loom", 0.12, 0.5, 1001, "s", "hover", 1426), WorldOf), 2, "a hover, 130 yards")
    H.eq(Count(shared, Find("anvil", 0.01, 0.5, 1001, "s", "range", 1426), WorldOf), 2, "another object")
    H.eq(Count(shared, Find("loom", 0.99, 0.5, 1001, "s", "range", 1453), WorldOf), 2, "another continent")
    H.eq(Count(shared, Find("loom", 0.99, 0.5, 1001, "s", "range", 1400), WorldOf), 2, "no world position")
    H.eq(Count(shared, Find("loom", 0.01, 0.5, 1001, "s", "range", 1426)), 2, "nothing that knows the world")
end)

H.test("of two entries near a find the one on its own map takes it; an entry over the border alerts when asked (FRV-1009)", function()
    local ns = Load()
    local list = {}
    local over = ns.AddFind(list, Find("loom", 0.96, 0.5, 1000, "s", "hover", 1455), 900, SizeOf, 1000, WorldOf)
    local here = ns.AddFind(list, Find("loom", 0.07, 0.5, 1000, "s", "shared", 1426), 900, SizeOf, 1000, WorldOf) -- 110 yd
    H.eq(ns.AddFind(list, Find("loom", 0.05, 0.5, 1001, "s", "range", 1426), 900, SizeOf, 1001, WorldOf), here, "yours here")
    H.same({ over.map, over.source }, { 1455, "hover" }, "the other one is left alone")
    H.same(ns.TakeAlerts(list, 1426), { here }, "your zone's")
    H.same(ns.TakeAlerts(list, 1426, nil, over), { over }, "and the one over the border")
    H.eq(#ns.TakeAlerts(list, 1426, nil, over), 0, "once")
end)

H.test("expired objects are removed and returned, a placement a minute after its time, live ones stay (FRV-1011)", function()
    local ns = Load()
    local list = {}
    local oven = ns.AddFind(list, Find("ironoven", 0.1, 0.1, 1000, "p"), 900, SizeOf)      -- expires 1900
    ns.AddFind(list, Find("loom", 0.2, 0.2, 1500, "p"), 900, SizeOf)                       -- expires 2400
    local seen = ns.AddFind(list, Find("tanningrack", 0.3, 0.3, 1000, "s"), 900, SizeOf)   -- seen last, expires 1900
    H.same({ ns.IsFinished(oven, 1899), ns.IsFinished(oven, 1900) }, { false, true }, "finished at its 15 minutes")
    H.eq(ns.IsFinished(seen, 1900), false, "only a placement has an exact end")
    local removed = ns.Prune(list, 1900)
    H.same({ #removed, removed[1] == seen }, { 1, true }, "the sighting goes at its end")
    H.eq(#ns.Prune(list, 1959), 0, "the finished oven stays a minute")
    removed = ns.Prune(list, 1960)
    H.same({ #removed, removed[1] == oven }, { 1, true }, "then it goes")
    H.same({ #list, list[1].key }, { 1, "loom" }, "kept")
end)

H.test("a finished placement takes what is still seen or reported of it unchanged, a new placement is a new object (FRV-1011)", function()
    local ns = Load()
    for _, owner in ipairs({ "nobody", "me" }) do
        local list = {}
        local function Placed(time, source)
            local find = Find("ironoven", 0.5, 0.5, time, "p", source)
            find.owner = source == "placed" and "me" or nil
            return find
        end
        local source = owner == "me" and "placed" or "shared"
        local old = ns.AddFind(list, Placed(1000, source), 900, SizeOf, 1000)
        -- the game still answers for it, a late report of it comes in
        local entry, isNew, placed = ns.AddFind(list, Find("ironoven", 0.51, 0.5, 1900, "s", "range"), 900, SizeOf, 1900)
        H.same({ entry == old, isNew, placed }, { true, false, false }, owner .. ": seen in its last moment")
        entry, isNew, placed = ns.AddFind(list, Placed(1002, "shared"), 900, SizeOf, 1901)
        H.same({ entry == old, isNew, placed }, { true, false, false }, owner .. ": reported once more")
        H.same({ old.x, old.time, old.expires, old.source }, { 0.5, 1000, 1900, source }, owner .. ": nothing changed")
        -- placed in the same spot half a minute after its end
        local new
        new, isNew, placed = ns.AddFind(list, Placed(1930, source), 900, SizeOf, 1930)
        H.same({ new ~= old, isNew, placed, new.expires }, { true, true, true, 2830 }, owner .. ": a new oven")
        H.eq(ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1940, "s", "range"), 900, SizeOf, 1940), new,
            owner .. ": a sighting is the new one's")
    end
end)

H.test("a finished placement's last sighting never moves an object only seen nearby (FRV-1011)", function()
    local ns = Load()
    local list = {}
    -- a rack with a known placement, and one hovered from 110 yards west of it: too far to be the same one
    local placement = ns.AddFind(list, Find("tanningrack", 0.5, 0.5, 1000, "p"), 900, SizeOf, 1000)
    local hovered = ns.AddFind(list, Find("tanningrack", 0.39, 0.5, 1500, "s", "hover"), 900, SizeOf, 1500)
    H.eq(#list, 2, "two racks")
    -- 20 yards from the first and 90 from where the other was hovered, as the first one's time ends
    local entry = ns.AddFind(list, Find("tanningrack", 0.48, 0.5, 1900, "s", "range"), 900, SizeOf, 1900)
    H.eq(entry, placement, "the finished one takes it")
    H.same({ hovered.x, hovered.source, hovered.time }, { 0.39, "hover", 1500 }, "the hovered one is left alone")
end)

H.test("an object alerts again after you left its zone and came back, not while you stay", function()
    local ns = Load()
    local list = {}
    ns.AddFind(list, Find("ironoven", 0.5, 0.5, 1000, "p", "shared", 1455), 900, SizeOf)
    ns.AddFind(list, Find("loom", 0.5, 0.5, 1000, "p", "shared", 1453), 900, SizeOf)
    H.eq(#ns.TakeAlerts(list, 1455), 1, "Ironforge alerts its oven")
    H.eq(#ns.TakeAlerts(list, 1455), 0, "staying in Ironforge")
    ns.ResetAlerts(list, 1455)
    H.eq(#ns.TakeAlerts(list, 1455), 0, "a zone check in Ironforge itself")
    -- to Stormwind: its loom alerts, the oven waits
    ns.ResetAlerts(list, 1453)
    local due = ns.TakeAlerts(list, 1453)
    H.eq(#due, 1, "Stormwind alerts")
    H.eq(due[1].key, "loom", "Stormwind's object")
    -- back to Ironforge: the oven alerts again
    ns.ResetAlerts(list, 1455)
    H.eq(#ns.TakeAlerts(list, 1455), 1, "back in Ironforge")
end)

H.test("an entry the settings hide does not alert and stays due until it is shown again", function()
    local ns = Load()
    local list = {}
    ns.AddFind(list, Find("anvil", 0.5, 0.5, 1000, "p"), 900, SizeOf)
    ns.AddFind(list, Find("loom", 0.2, 0.2, 1000, "p"), 900, SizeOf)
    local hidden = { anvil = true }
    local function IsShown(entry) return not hidden[entry.key] end
    local due = ns.TakeAlerts(list, 1455, IsShown)
    H.eq(#due, 1, "only the loom")
    H.eq(due[1].key, "loom", "the loom")
    hidden.anvil = nil
    due = ns.TakeAlerts(list, 1455, IsShown)
    H.eq(#due, 1, "the anvil once it is shown")
    H.eq(due[1].key, "anvil", "the anvil")
end)

H.test("saved entries are checked before they are kept", function()
    local ns = Load()
    local good = { key = "ironoven", map = 1455, x = 0.5, y = 0.5, time = 1, expires = 901, kind = "p", source = "shared" }
    H.eq(ns.IsValidEntry(good, ns.OBJECT_BY_KEY), true, "valid")
    local function With(field, value)
        local copy = {}
        for k, v in pairs(good) do copy[k] = v end
        copy[field] = value
        return copy
    end
    H.eq(ns.IsValidEntry(With("key", "stove"), ns.OBJECT_BY_KEY), false, "unknown object")
    H.eq(ns.IsValidEntry(With("map", 0), ns.OBJECT_BY_KEY), false, "no map")
    H.eq(ns.IsValidEntry(With("x", 1.5), ns.OBJECT_BY_KEY), false, "x off the map")
    H.eq(ns.IsValidEntry(With("kind", nil), ns.OBJECT_BY_KEY), false, "no kind")
    H.eq(ns.IsValidEntry(With("expires", "soon"), ns.OBJECT_BY_KEY), false, "expiry not a number")
    H.eq(ns.IsValidEntry("ironoven", ns.OBJECT_BY_KEY), false, "not a table")
end)

--------------------------------------------------------------------------------
-- Data and strings
--------------------------------------------------------------------------------

H.test("every camp object has a unique key, item and recipe, a name, a profession and 15 minutes", function()
    local ns = Load()
    local professions = {}
    for _, profession in ipairs(ns.PROFESSIONS) do professions[profession] = true end
    local keys, items, recipes = {}, {}, {}
    for _, object in ipairs(ns.OBJECTS) do
        H.eq(keys[object.key], nil, "key used twice: " .. object.key)
        keys[object.key] = true
        H.eq(object.key:match("^[a-z]+$") ~= nil, true, "key is lowercase letters (fits a message): " .. object.key)
        H.eq(type(object.name), "string", "name of " .. object.key)
        H.eq(professions[object.profession], true, "profession of " .. object.key)
        H.eq(object.duration, 900, "duration of " .. object.key)
        -- every object has its camp item and recipe (FRV-527: the gathering professions' too)
        H.eq(type(object.item), "number", "item of " .. object.key)
        H.eq(items[object.item], nil, "item used twice: " .. tostring(object.item))
        items[object.item] = true
        H.eq(type(object.recipe), "number", "recipe of " .. object.key)
        H.eq(recipes[object.recipe], nil, "recipe used twice: " .. tostring(object.recipe))
        recipes[object.recipe] = true
        H.eq(ns.RECIPE_SPELLS[object.recipe], object, "recipe lookup of " .. object.key)
        H.eq(ns.OBJECT_BY_KEY[object.key], object, "key lookup of " .. object.key)
    end
    H.eq(#ns.OBJECTS, 38, "objects")
end)

H.test("a probe belongs to one object and is no camp recipe; the flasks are the Alchemy Laboratory's (FRV-527)", function()
    local ns = Load()
    local listed = 0
    for _, object in ipairs(ns.OBJECTS) do
        for _, recipeID in ipairs(object.probes or {}) do
            H.eq(ns.PROBE_OBJECT[recipeID], object, "probe lookup of " .. recipeID)
            H.eq(ns.RECIPE_SPELLS[recipeID], nil, "a probe is no camp recipe: " .. recipeID)
            listed = listed + 1
        end
    end
    local count = 0
    for _ in pairs(ns.PROBE_OBJECT) do count = count + 1 end
    H.eq(count, listed, "no probe listed twice")
    -- the 14 recipes that need the spell focus "Alchemy Lab" (the client's SpellCastingRequirements, focus 663)
    for _, recipeID in ipairs({ 17632, 17634, 17635, 17636, 17637, 17638, 1213544, 1213546, 1213548, 1213552,
        1293559, 1293560, 1293561, 1293562 }) do
        H.eq(ns.PROBE_OBJECT[recipeID], ns.OBJECT_BY_KEY.alchemylab, "Alchemy Lab recipe " .. recipeID)
    end
    H.eq(#ns.OBJECT_BY_KEY.alchemylab.probes, 14, "the Laboratory's probes")
    -- spot checks of the gathering professions' IDs from the client's tables
    H.eq(ns.OBJECT_BY_KEY.greenhouse.item, 279964, "Greenhouse item")
    H.eq(ns.OBJECT_BY_KEY.greenhouse.recipe, 1262980, "Greenhouse recipe")
    H.eq(ns.OBJECT_BY_KEY.trapperworkbench.item, 279938, "Trapper's Workbench item")
    H.eq(ns.OBJECT_BY_KEY.moltenfoundry.probes[1], 1306126, "Smelt Heavy Thorium needs the Molten Foundry")
end)

--------------------------------------------------------------------------------
-- The alert's sound and look (FRV-121, FRV-122)
--------------------------------------------------------------------------------

H.test("a sound's key reads as words, a few short names stay in capitals", function()
    local ns = Load()
    H.eq(ns.SoundName("RAID_WARNING"), "Raid Warning", "raid warning")
    H.eq(ns.SoundName("UI_EPICLOOT_TOAST"), "UI Epicloot Toast", "UI")
    H.eq(ns.SoundName("IG_MAINMENU_OPEN"), "IG Mainmenu Open", "IG")
    H.eq(ns.SoundName("READY_CHECK"), "Ready Check", "ready check")
end)

H.test("the sound list holds every sound of SOUNDKIT A-Z by its name, the key breaking a tie", function()
    local ns = Load()
    local list = ns.SoundList({ RAID_WARNING = 8959, READY_CHECK = 8960, AUCTION_WINDOW_OPEN = 5274,
        ready_check = 1, BROKEN = "x" })
    local keys = {}
    for index, sound in ipairs(list) do
        keys[index] = sound.key
    end
    H.same(keys, { "AUCTION_WINDOW_OPEN", "RAID_WARNING", "READY_CHECK", "ready_check" }, "order")
    H.same({ list[2].name, list[2].id }, { "Raid Warning", 8959 }, "an entry")
    H.same(ns.SoundList(nil), {}, "no SOUNDKIT")
end)

H.test("a saved position is two finite offsets, else the default place (nil)", function()
    local ns = Load()
    local saved = { x = -120.5, y = 300 }
    local position = ns.CleanPosition(saved)
    H.same(position, saved, "kept")
    H.eq(position ~= saved, true, "a new table")
    H.eq(ns.CleanPosition({ x = 1, y = "a" }), nil, "not a number")
    H.eq(ns.CleanPosition({ x = math.huge, y = 0 }), nil, "infinite")
    H.eq(ns.CleanPosition(nil), nil, "none")
end)

H.test("every text the AddOn shows is in Locale.lua", function()
    local ns = Load()
    local missing = {}
    local function Check(key, where)
        if rawget(ns.L, key) == nil then
            missing[#missing + 1] = key .. " (" .. where .. ")"
        end
    end
    for _, file in ipairs({ "Core.lua", "SettingsList.lua", "ForeverCampFeatures.lua", "Alert.lua", "Detect.lua",
        "Share.lua", "SettingsPanel.lua" }) do
        local handle = assert(io.open(FOLDER .. "/" .. file))
        local source = handle:read("*a")
        handle:close()
        for key in source:gmatch("L%.([%u_]+)") do
            Check(key, file)
        end
        -- the reasons /fcf debug gives for the channel (FRV-287)
        for key in source:gmatch('"(DEBUG_CHANNEL_[%u_]+)"') do
            Check(key, file)
        end
    end
    -- keys built at run time
    for _, source in ipairs({ ns.SOURCE_PLACED, ns.SOURCE_RANGE, ns.SOURCE_HOVER, ns.SOURCE_SHARED }) do
        Check("SOURCE_" .. source:upper(), "sources")
    end
    for _, profession in ipairs(ns.PROFESSIONS) do
        Check("PROFESSION_" .. profession, "professions")
    end
    H.eq(table.concat(missing, ", "), "", "missing texts")
end)

H.test("the feature search finds a part of a name in any case; an empty search matches everything (FRV-158)", function()
    local ns = Load()
    H.eq(ns.MatchesSearch("", "Iron Oven"), true, "empty")
    H.eq(ns.MatchesSearch("   ", "Iron Oven"), true, "only spaces")
    H.eq(ns.MatchesSearch(nil, "Iron Oven"), true, "none")
    H.eq(ns.MatchesSearch("oven", "Iron Oven"), true, "a part, lower case")
    H.eq(ns.MatchesSearch("IRON OV", "Iron Oven"), true, "capitals, with the space between the words")
    H.eq(ns.MatchesSearch(" forge ", "Master Forge"), true, "spaces around it")
    H.eq(ns.MatchesSearch("forge", "Anvil"), false, "no part of it")
    H.eq(ns.MatchesSearch("black", "Anvil", "Blacksmithing"), true, "its profession's name")
    H.eq(ns.MatchesSearch("doctor's", "Plague Doctor's Laboratory"), true, "an apostrophe")
    H.eq(ns.MatchesSearch("%a", "Iron Oven"), false, "a pattern is plain text")
    H.eq(ns.MatchesSearch(".", "Iron Oven"), false, "a dot is a dot")
    H.eq(ns.MatchesSearch("oven", nil, "Cooking"), false, "a name that is missing")
end)

H.test("the settings page's texts have no brackets and call the list Features (FRV-158)", function()
    local ns = Load()
    local checked = 0
    for key, text in pairs(ns.L) do
        -- PANEL_DESCRIPTION is the line on the shared overview page, written like the other AddOns' lines there
        if (key:match("^PANEL_") or key:match("^OPTION_")) and key ~= "PANEL_DESCRIPTION" then
            checked = checked + 1
            H.eq(text:find("[()]"), nil, key)
        end
    end
    H.eq(checked > 20, true, "the page's texts were found")
    H.eq(ns.L.PANEL_OBJECTS, "Features", "the list's header")
end)

--------------------------------------------------------------------------------
-- Priorities, many finds, the arrow (FRV-263 to FRV-265)
--------------------------------------------------------------------------------

H.test("every camp object has a fixed priority of 1, 2 or 3; the Iron Oven is 1, the Basic Campfire 3 (FRV-263)", function()
    local ns = Load()
    for _, object in ipairs(ns.OBJECTS) do
        H.eq(object.priority == 1 or object.priority == 2 or object.priority == 3, true, object.key)
    end
    H.eq(ns.OBJECT_BY_KEY.ironoven.priority, 1, "Iron Oven")
    H.eq(ns.OBJECT_BY_KEY.basiccampfire.priority, 3, "Basic Campfire")
    -- the features a recipe needs nearby are all the highest
    H.eq(ns.OBJECT_BY_KEY.masterforge.priority, 1, "Master Forge")
    H.eq(ns.OBJECT_BY_KEY.arcaneforge.priority, 1, "Arcane Forge")
    H.eq(ns.PriorityOf("ironoven", ns.OBJECT_BY_KEY), 1, "read by key")
    H.eq(ns.PriorityOf("nosuchthing", ns.OBJECT_BY_KEY), 3, "an unknown key is the lowest")
end)

-- An alert as the screen and the chat keep it
local function Alert(text, priority, at, seq)
    return { text = text, priority = priority, at = at, seq = seq }
end

H.test("alerts go by priority, the highest on top, then the newest, then the later in a moment (FRV-265)", function()
    local ns = Load()
    local list = { Alert("campfire", 3, 10, 1), Alert("oven", 1, 5, 2), Alert("rack", 2, 12, 3), Alert("forge", 1, 8, 4),
        Alert("loom", 1, 8, 5) }
    table.sort(list, ns.AlertBefore)
    local texts = {}
    for index, alert in ipairs(list) do
        texts[index] = alert.text
    end
    H.same(texts, { "loom", "forge", "oven", "rack", "campfire" }, "order")
end)

H.test("the line for the rest says how many more, one in the singular, none for none (FRV-265)", function()
    local ns = Load()
    H.eq(ns.MoreText(0), nil, "none")
    H.eq(ns.MoreText(-1), nil, "below none")
    H.eq(ns.MoreText(1), "... and 1 more Camp Feature", "one")
    H.eq(ns.MoreText(4), "... and 4 more Camp Features", "four")
end)

H.test("a burst's chat lines are the 3 highest by priority and one line for the rest (FRV-265)", function()
    local ns = Load()
    local burst = { Alert("campfire", 3, 1, 1), Alert("tent", 3, 1, 2), Alert("oven", 1, 1, 3), Alert("rack", 2, 1, 4),
        Alert("chair", 3, 1, 5) }
    H.same(ns.BurstLines(burst, 3), { "oven", "rack", "chair", "... and 2 more Camp Features" }, "five")
    H.same(ns.BurstLines({ Alert("oven", 1, 1, 1), Alert("rack", 2, 1, 2) }, 3), { "oven", "rack" }, "two: no more line")
    H.same(ns.BurstLines({ Alert("a", 3, 1, 1), Alert("b", 3, 1, 2), Alert("c", 3, 1, 3), Alert("d", 3, 1, 4) }, 3),
        { "d", "c", "b", "... and 1 more Camp Feature" }, "four of one priority: the newest first")
    H.eq(burst[1].text, "campfire", "the list itself keeps its order")
end)

-- A candidate for the arrow
local function Candidate(key, priority, distance, time)
    return { entry = { key = key, time = time }, priority = priority, distance = distance }
end

H.test("the arrow takes the highest priority, then the nearest, then the newest, then the key (FRV-264)", function()
    local ns = Load()
    H.eq(ns.PickArrowTarget({}), nil, "none")
    local best = ns.PickArrowTarget({ Candidate("basiccampfire", 3, 5, 100), Candidate("ironoven", 1, 80, 50),
        Candidate("tanningrack", 2, 10, 120) })
    H.eq(best.entry.key, "ironoven", "a higher priority far away beats a lower one nearby")
    best = ns.PickArrowTarget({ Candidate("masterforge", 1, 40, 100), Candidate("ironoven", 1, 20, 50) })
    H.eq(best.entry.key, "ironoven", "the same priority: the nearest")
    best = ns.PickArrowTarget({ Candidate("masterforge", 1, nil, 100), Candidate("ironoven", 1, 300, 50) })
    H.eq(best.entry.key, "ironoven", "no distance counts as the farthest")
    best = ns.PickArrowTarget({ Candidate("masterforge", 1, 20, 50), Candidate("ironoven", 1, 20, 100) })
    H.eq(best.entry.key, "ironoven", "the same distance: the newest")
    best = ns.PickArrowTarget({ Candidate("masterforge", 1, 20, 50), Candidate("ironoven", 1, 20, 50) })
    H.eq(best.entry.key, "ironoven", "all the same: the key, so the pick never changes")
    best = ns.PickArrowTarget({ Candidate("ironoven", 1, 20, 50), Candidate("masterforge", 1, 20, 50) })
    H.eq(best.entry.key, "ironoven", "whatever the order")
end)

--------------------------------------------------------------------------------
-- Timing (/fcf debug timing, FRV-262)
--------------------------------------------------------------------------------

H.test("a notice keeps when each way first noticed an object; the alert's record counts from the first (FRV-262)", function()
    local ns = Load()
    local notices = {}
    ns.AddNotice(notices, "fishbowl", "cursor", 100, 30)
    ns.AddNotice(notices, "fishbowl", "data", 100.4, 30)
    ns.AddNotice(notices, "fishbowl", "cursor", 100.6, 30)
    local record = ns.TimingRecord(notices.fishbowl, "fishbowl", 100.4, 1795400000, "hover")
    H.eq(record.delay, 0.4, "the alert 0.4 s after the first notice")
    H.same(record.ways, { cursor = 0, data = 0.4 }, "each way's first time")
    H.eq(record.at, 1795400000, "when, as time()")
    H.eq(record.source, "hover", "the entry's source")
    -- a way that comes after the alert is added to its record
    ns.AddNotice(notices, "fishbowl", "soft", 101.25, 30)
    H.eq(record.ways.soft, 1.25, "the soft target a second later")
    H.eq(ns.TimingWays(record), "world cursor +0.00, name arrived +0.40, soft target +1.25", "the text")
    -- after 30 s without a sighting it starts again
    local fresh = ns.AddNotice(notices, "fishbowl", "poll", 140, 30)
    H.eq(fresh.first, 140, "a new notice")
    H.same(fresh.ways, { poll = 140 }, "with only the new way")
    H.eq(ns.TimingRecord(nil, "fishbowl", 1, 1, "hover"), nil, "no notice: no record")
end)

H.test("saved timing records are checked and only the newest are kept (FRV-262)", function()
    local ns = Load()
    H.same(ns.CleanTimings(nil, ns.OBJECT_BY_KEY, 20), {}, "nothing saved")
    H.same(ns.CleanTimings("broken", ns.OBJECT_BY_KEY, 20), {}, "not a list")
    local list = {
        { key = "fishbowl", at = 1, delay = 0.4, ways = { cursor = 0, data = 0.4, [5] = 1, bad = "x" }, source = "hover" },
        { key = "nosuchthing", at = 2, delay = 0, ways = {} },
        { key = "ironoven", at = "3", delay = 0, ways = {} },
        "broken",
        { key = "ironoven", at = 4, delay = 0, ways = {} },
        { key = "loom", at = 5, delay = 0.25, ways = { soft = 0 }, source = 7 },
    }
    local kept = ns.CleanTimings(list, ns.OBJECT_BY_KEY, 20)
    H.eq(#kept, 3, "the valid ones")
    H.same(kept[1], { key = "fishbowl", at = 1, delay = 0.4, ways = { cursor = 0, data = 0.4 }, source = "hover" },
        "a clean copy")
    H.eq(kept[3].source, nil, "a broken source is dropped")
    kept = ns.CleanTimings(list, ns.OBJECT_BY_KEY, 2)
    H.same({ kept[1].key, kept[2].key }, { "ironoven", "loom" }, "the newest two")
end)

H.test("a GUID gives the type and the ID of a game object or a creature, nothing for a player (FRV-262)", function()
    local ns = Load()
    local kind, id = ns.GUIDInfo("GameObject-0-3299-0-12-482901-0000A1B2C3")
    H.same({ kind, id }, { "GameObject", 482901 }, "a game object")
    kind, id = ns.GUIDInfo("Creature-0-3299-0-12-1300050-0000A1B2C3")
    H.same({ kind, id }, { "Creature", 1300050 }, "a creature")
    kind, id = ns.GUIDInfo("Vehicle-0-3299-0-12-1300051-0000A1B2C3")
    H.same({ kind, id }, { "Vehicle", 1300051 }, "a vehicle")
    H.eq(ns.GUIDInfo("Player-6842-00CB83C3"), nil, "a player")
    H.eq(ns.GUIDInfo("Pet-0-3299-0-12-416-0100A1B2C3"), nil, "a pet")
    H.eq(ns.GUIDInfo(nil), nil, "none")
    H.eq(ns.GUIDInfo(""), nil, "empty")
end)
