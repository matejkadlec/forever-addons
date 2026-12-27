-- ForeverFreeMarket core/Logs.lua: what the events log of your auctions keeps (FRV-926).
-- Rules:
--   * R.events keeps its newest FM.LIMITS.eventsMax lines, trimmed in batches of 100, whatever their kind: its readers
--     (Listings, Cancelling, the mailbox) read the same lines as before
--   * the lines of auctions that came back (mexpired, mcancelled, ocancel) it drops go on to R.eventsKept, in their order,
--     which ends at the post log's limit (FM.LIMITS.postsMax); every other kind goes
--   * so an expired auction's units and lost deposit stay on the Profit tab, and what is own use stays what it was, once
--     the events log has moved on
--   * a neutral Auction House keeps its own; a stray bucket's join the realm's

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Worth.lua", "scan/Characters.lua",
    "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua" }
local NOW = 1795100000 -- epoch seconds
local HOUR = 3600
local DAY = 24 * HOUR
local POTION, LEATHER = "13446", "4304"
local CLASS = { [POTION] = { 0, 1 }, [LEATHER] = { 7, 6 } }
local NAMES = { [POTION] = "Major Healing Potion", [LEATHER] = "Thick Leather" }

local function Session(deposit)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-Ada" end
    env.GetMoney = function() return 100000 end
    env.C_Item = {
        GetItemMaxStackSizeByID = function() return 20 end,
        GetItemInfoInstant = function(id)
            local c = CLASS[tostring(id)]
            if not c then return nil end
            return id, "", "", "", 0, c[1], c[2]
        end,
    }
    FM.InitializeSavedData()
    FM.FairPrice = function() return 100 end
    FM.Deposit = function() return deposit or 0 end
    FM.BagIndex = function() return { [6948] = { all = 1, free = 1 } } end
    local r = FM.R()
    for key, name in pairs(NAMES) do r.names[key] = name end
    return FM, r
end

local function Buy(r, t, key, qty, total)
    r.buys = r.buys or {}
    r.buys[#r.buys + 1] = string.format("%d,%s,%d,%d,%s", t, key, qty, total, "Ada")
end

local function Post(FM, r, t, key, qty)
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), "Ada", key, B(qty), B(500), "2", "c", "" }, ",")
end

local function Event(FM, t, ...)
    FM.Log("events", table.concat({ FM.Stamp(t), "Ada", ... }, ","), FM.LIMITS.eventsMax)
end

-- The lines your other auctions write all day
local function Traffic(FM, lines, t)
    for i = 1, lines do Event(FM, t, "ogone", "2589", B(1), B(100), "x" .. i, FM.Stamp(t - 600)) end
end

H.test("logs: the events log keeps its newest lines, and the returns it drops go on to their own log", function()
    local FM, r = Session()
    FM.LIMITS.eventsMax = 10
    local all = {}
    local kinds = { "mexpired", "osold", "mcancelled", "nsold", "ocancel", "nexpired", "ogone", "opart", "sold", "blocked" }
    for i = 1, 111 do
        local kind = kinds[(i - 1) % #kinds + 1]
        Event(FM, NOW + i * 60, kind, "n" .. i)
        all[i] = table.concat({ FM.Stamp(NOW + i * 60), "Ada", kind, "n" .. i }, ",")
        if i == 110 then
            H.eq(#r.events, 110, "trimmed in batches of 100")
            H.eq(r.eventsKept, nil, "and nothing kept apart before")
        end
    end
    H.eq(#r.events, 10, "the newest lines")
    H.same(r.events, { unpack(all, 102, 111) }, "of every kind, as before")
    local returns = {}
    for i = 1, 101 do
        if i % 10 == 1 or i % 10 == 3 or i % 10 == 5 then returns[#returns + 1] = all[i] end
    end
    H.same(r.eventsKept, returns, "the returns among the dropped ones, in their order")
    local read = {}
    for line in FM.AllEvents(r) do read[#read + 1] = line end
    H.eq(#read, #returns + 10, "both logs in one go")
    H.eq(read[1], all[1], "the kept ones first")
    H.eq(read[#read], all[111], "the newest last")
end)

H.test("logs: the returns kept longer end at the post log's limit", function()
    local FM, r = Session()
    FM.LIMITS.eventsMax, FM.LIMITS.postsMax = 10, 50
    for i = 1, 1000 do Event(FM, NOW + i * 60, "mexpired", "n" .. i) end
    H.eq(#r.eventsKept <= 50 + 100, true, "bounded, trimmed in batches as every log")
    H.eq(#r.events <= 10 + 100, true, "the events log too")
    local n, last = 0, nil
    for line in FM.AllEvents(r) do
        local i = tonumber(line:match("n(%d+)$"))
        H.eq(last == nil or i == last + 1, true, "no line lost between the two logs and none twice")
        n, last = n + 1, i
    end
    H.eq(last, 1000, "up to the newest line")
    H.eq(n >= 60, true, "the newest returns are there")
end)

H.test("logs: a bucket without lines, or with a broken kept log, reads as empty", function()
    local FM = Session()
    local n = 0
    for _ in FM.AllEvents({}) do n = n + 1 end
    for _ in FM.AllEvents({ events = 1, eventsKept = "x" }) do n = n + 1 end
    H.eq(n, 0, "nothing to read")
    local r = { events = { "a,Ada,mexpired,x" }, eventsKept = 5 }
    FM.LIMITS.eventsMax = 0
    for i = 1, 101 do r.events[#r.events + 1] = "b,Ada,osold," .. i end
    FM.CapEvents(r)
    H.same(r.eventsKept, { "a,Ada,mexpired,x" }, "a broken one starts again")
end)

H.test("logs: five weeks of expired auctions keep their units and deposits on Profit", function()
    local FM, r = Session(240)
    for week = 5, 1, -1 do
        local t = NOW - week * 7 * DAY
        Post(FM, r, t, LEATHER, 20)
        Event(FM, t + 8 * HOUR + 300, "mexpired", NAMES[LEATHER] .. " (20)")
    end
    local function Weeks()
        local units, lost, weeks = 0, 0, 0
        for _, p in ipairs(FM.PerfSeries("week", NOW, "*", false).periods) do
            for _, e in ipairs(p.expired) do units, weeks = units + e.qty, weeks + 1 end
            for _, e in ipairs(p.losses.deposit) do lost = lost + e.money end
        end
        return { units = units, lost = lost, weeks = weeks }
    end
    local before = Weeks()
    H.same(before, { units = 100, lost = 1200, weeks = 5 }, "each week's 20 units and 2s 40c")
    Traffic(FM, FM.LIMITS.eventsMax + 101, NOW - HOUR)
    H.eq(#r.events <= FM.LIMITS.eventsMax + 100, true, "the events log moved on")
    H.eq(r.events[1]:find("mexpired", 1, true), nil, "past the expired mails")
    H.same(Weeks(), before, "and no week lost its own")
end)

H.test("logs: own use stays what it was once the events log has moved on", function()
    -- 20 potions listed, back unsold (expired, or cancelled), 10 more bought and drunk, the 20 posted again
    for _, back in ipairs({ "mexpired", "ocancel" }) do
        local FM, r = Session()
        Buy(r, NOW - 6 * HOUR, POTION, 20, 2000)
        Post(FM, r, NOW - 6 * HOUR + 600, POTION, 20)
        if back == "mexpired" then
            Event(FM, NOW - 4 * HOUR, back, NAMES[POTION] .. " (20)")
        else
            Event(FM, NOW - 4 * HOUR, back, POTION, B(20), B(500), "a1", FM.Stamp(NOW - 5 * HOUR))
        end
        Buy(r, NOW - 3 * HOUR, POTION, 10, 1000)
        Post(FM, r, NOW - 2 * HOUR, POTION, 20)
        local function Drunk()
            local units = 0
            for _, e in ipairs(FM.OwnUse(r, NOW, { [POTION] = 20 }).list) do
                if e.key == POTION then units = units + e.units end
            end
            return units
        end
        H.eq(Drunk(), 10, back .. ": the 10 drunk are own use")
        Traffic(FM, FM.LIMITS.eventsMax + 101, NOW - HOUR)
        FM.dataVersion = (FM.dataVersion or 0) + 1 -- a new book, as after the next scan
        H.eq(Drunk(), 10, back .. ": and still are")
    end
end)

H.test("logs: a neutral Auction House keeps its own returns", function()
    local FM, r = Session()
    FM.LIMITS.eventsMax = 10
    FM.InHouse(FM.NEUTRAL_HOUSE, function()
        for i = 1, 111 do Event(FM, NOW + i * 60, "ocancel", LEATHER, B(1), B(500), "a" .. i) end
        FM.R().posts[1] = table.concat({ FM.Stamp(NOW), "Ada", LEATHER, B(1), B(500), "2", "c", "" }, ",")
    end)
    H.eq(r.eventsKept, nil, "your faction's bucket has none of them")
    local bucket = FM.NeutralBucket()
    H.eq(#bucket.eventsKept, 101, "the neutral one has")
    r.eventsKept = { "1,Ada,mexpired,x" }
    local n = 0
    for _ in FM.AllEvents(FM.Ledgers(r)[2]) do n = n + 1 end
    H.eq(n, 111, "and its ledger reads its own, not your faction's")
end)
