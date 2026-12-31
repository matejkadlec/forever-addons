-- ForeverFreeMarket: the Market Data packs (FRV-817, scan/PackReader.lua and scan/MarketData.lua). Rules:
--   * the reader gives what tests/fixtures/pack_cases.txt says a reader gets, the lines the feed server's builder is held to
--     too (tests/feed/test_pack.py); a pack that fails one check is not read at all
--   * your house is told by your first own scan (its prices stand in one pack to the copper), or by a realm known before;
--     until then, and with a scan that fits no house, no pack is used
--   * your own data wins: a day, a rate, a price of 8 hours or a snapshot of yours is never replaced, and nothing of a pack
--     is saved but the name of the house
--   * "of the ..." gear, which a pack does not tell apart, keeps the listings of your own snapshot with their own age
--   * your own auctions come off the pack's prices only where the pack can hold them
--   * nothing of it runs in the login's own frame: it is read over the frames after it (FRV-1225); until its house is known and
--     all of it is read no pack is there, and every pass waits; what a scan or an import brings meanwhile counts
--   * a character without any data has rows, usual prices, the week and picks from the pack alone, and no flip

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")
local Frames = require("frames")
local B = F.Base36

local FIXTURE = "tests/fixtures/pack_cases.txt"
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "scan/OwnedList.lua", "scan/Feed.lua", "scan/PackReader.lua", "scan/MarketData.lua", "trade/sources/", "trade/Cost.lua", "trade/Week.lua", "trade/Variants.lua", "trade/calc/" }
local DAY, T, GENERATED = 100, 1775908800, 1775909400 -- the fixture's: day 100 since FM.EPOCH, 12:00 UTC

-- The fixture's pack as one text and its `reads` lines: { { item, what, { value, ... } }, ... }
local function Fixture()
    local lines, reads = {}, {}
    for line in io.lines(FIXTURE) do
        local pack = line:match("^pack (.*)$")
        if pack then lines[#lines + 1] = pack end
        local item, what, rest = line:match("^reads (%d+) (%a+) (.*)$")
        if item then
            local values = {}
            for v in rest:gmatch("%S+") do values[#values + 1] = v end
            reads[#reads + 1] = { item, what, values }
        end
    end
    return table.concat(lines, "\n") .. "\n", reads
end

-- A pack's text: items = { [item ID] = its line }
local function PackText(items, o)
    o = o or {}
    local ids = {}
    for id in pairs(items) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return tonumber(a) < tonumber(b) end)
    local parts = { string.format("v=1|region=%s|house=%s|faction=%s|name=%s Auction House|rulesets=1|generated=%d|t=%d|day=%d|days=7|items=%d|source=Blizzard Battle.net API",
        o.region or "eu", o.house or "110", o.faction or "Alliance", o.faction or "Alliance", (o.t or T) + 600, o.t or T, o.day or DAY, #ids) }
    for _, id in ipairs(ids) do parts[#parts + 1] = id .. "|" .. items[id] end
    return table.concat(parts, "\n") .. "\n"
end

-- An item's line: its price now, on each of the seven days before and in the 72 hours, with `sold` units gone a day
local function Line(price, listed, sold)
    local p, days = B(price), { B(price) .. "," .. B(price) }
    for i = 1, 7 do days[i + 1] = p .. "," .. p .. "," .. B(sold) end
    return table.concat({ p .. "," .. B(math.ceil(listed / 4)) .. "," .. B(listed),
        table.concat({ B(72), p, B(listed), p, p, p }, ","), table.concat(days, ";") }, "|")
end

-- The client with the Market Data AddOn: packs = { [house key] = text }, each house's folder by its region; env.loaded
-- counts what was loaded
local function Install(env, packs, v)
    env.loaded = {}
    env.GetCurrentRegionName = function() return "EU" end
    env.C_AddOns = {
        GetAddOnMetadata = function() return "0.0.0-test" end,
        DoesAddOnExist = function(name) return name:find("^ForeverFreeMarket_MarketData") ~= nil end,
        LoadAddOn = function(name)
            env.loaded[name] = (env.loaded[name] or 0) + 1
            if name == "ForeverFreeMarket_MarketData" then
                local houses = {}
                for key, text in pairs(packs) do
                    local region, house = key:match("^(%l+)%-(%d+)$")
                    houses[#houses + 1] = { region = region, house = tonumber(house), faction = text:match("|faction=(%a+)"),
                        addon = "ForeverFreeMarket_MarketData_" .. region:upper() }
                end
                env.ForeverFreeMarketMarketData = { v = v or 1, houses = houses, packs = {} }
            else
                for key, text in pairs(packs) do
                    if name == "ForeverFreeMarket_MarketData_" .. key:match("^%l+"):upper() then
                        env.ForeverFreeMarketMarketData.packs[key] = text
                    end
                end
            end
            return true
        end,
    }
end

-- The AddOn at login with those packs; prepare(r, FM) fills the saved data first
local function Login(packs, prepare, v)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = GENERATED
    Install(env, packs, v)
    FM.FeedAuctionatorKeys = function() end
    FM.ItemStacks = function() return true end
    FM.InitializeSavedData()
    local r = FM.R()
    if prepare then prepare(r, FM) end
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    return FM, env, FM.R()
end

-- A record of a deep scan: its minute, the cheapest price, the units listed
local function Record(minutes, price, qty)
    local f = {}
    for k = 1, 22 do f[k] = "" end
    f[1], f[2], f[3], f[4], f[5], f[6], f[7] = "r" .. B(minutes), B(price), B(qty), B(3), B(qty), B(qty), B(price)
    f[9] = B(60)
    return table.concat(f, ",")
end

-- Prices that tell a house apart: n items, none round, each house `shift` copper from the next
local function Prices(n, shift)
    local prices = {}
    for i = 1, n do prices[tostring(1000 + i)] = 5101 + (i % 40) * 100 + i * 1000 + shift end
    return prices
end

local function PackOf(prices, o)
    local items = {}
    for id, price in pairs(prices) do items[id] = Line(price, 8, 2) end
    return PackText(items, o)
end

local function Snapshot(prices, t)
    local fp = {}
    for id, price in pairs(prices) do fp[id] = "?:1:" .. B(price) .. ":2" end
    return { t = t, fp = fp, source = "fm" }
end

-- A record's fields, also the empty ones
local function Fields(record)
    local f = {}
    for field in (record .. ","):gmatch("([^,]*),") do f[#f + 1] = field end
    return f
end

local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Copy(v) end
    return out
end

---------------------------------------------------------------- the reader

H.test("market data: the reader gives what the shared fixture says", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local text, reads = Fixture()
    local pack, why = FM.ReadPack(text, GENERATED)
    H.eq(why, nil, "nothing is wrong with it")
    H.eq(pack.key, "eu-110", "its house")
    H.eq(pack.name, "Alliance Auction House", "its name")
    H.eq(pack.full, 4, "four full days")
    H.same(pack.covered, { true, true, true, true }, "the days before today")
    H.eq(#reads > 8, true, "the fixture has cases")
    for _, case in ipairs(reads) do
        local id, what, values = case[1], case[2], case[3]
        local item, name = pack.Get(id), case[1] .. " " .. case[2]
        if what == "week" then
            local want, got = {}, {}
            for _, v in ipairs(values) do
                local ago, price = v:match("^(%d+)=(%d+)$")
                want[tonumber(ago)] = tonumber(price)
            end
            for day, d in pairs(item.days) do if day < pack.day then got[pack.day - day] = d.avg end end
            H.same(got, want, name)
        elseif what == "usual" then
            H.eq(item.scans, tonumber(values[1]), name .. ": the snapshots")
            H.eq(item.usual, tonumber(values[2]), name .. ": the price")
        elseif what == "ref" then
            H.eq(item.ref, tonumber(values[1]), name)
        elseif what == "now" then
            H.same({ item.min, item.near, item.qty }, { tonumber(values[1]), tonumber(values[2]), tonumber(values[3]) }, name)
        else
            error("a case the test does not know: " .. what)
        end
    end
    H.eq(pack.Get("4306").min, nil, "an item no longer listed has no price now")
    H.eq(pack.Get("1"), nil, "an item the house never had")
end)

H.test("market data: a pack that fails one check is not read at all, with the reason", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local text = Fixture()
    local function Fails(broken, reason, what, now)
        H.eq(broken == text and not now, false, what .. ": the text is changed")
        local pack, why = FM.ReadPack(broken, now or GENERATED)
        H.eq(pack, nil, what)
        H.eq(tostring(why):find(reason, 1, true) ~= nil, true, what .. ": " .. tostring(why))
    end
    local function Sub(from, to)
        local at, stop = text:find(from, 1, true)
        return text:sub(1, at - 1) .. to .. text:sub(stop + 1)
    end
    for length = 0, #text - 1 do
        H.eq(FM.ReadPack(text:sub(1, length), GENERATED), nil, "cut after " .. length .. " characters")
    end
    Fails(nil, "no text", "nothing")
    Fails(Sub("v=1", "v=2"), "its format is 2", "a later format")
    Fails(Sub("Blizzard Battle.net API", "somebody"), "source", "another source")
    Fails(Sub("items=3", "items=4"), "3 whole lines", "a line missing")
    Fails(Sub("day=100", "day=99"), "fit together", "a day that is not its time's")
    Fails(Sub("4g,14,5k", "4G,14,5k"), "item 2589", "a character that is none of a number")
    Fails(Sub("4g,14,5k", "4g,14,5k,1"), "item 2589", "a field too many")
    Fails(Sub("rs|rs,rs", "rs|rs,rszzzzzzzzz"), "item 7005", "a number no price has")
    Fails(Sub("7005|", "2589|"), "item 2589", "an item twice")
    Fails(Sub("7005|", "x005|"), "whole lines", "an item without an ID")
    Fails(text .. "7006|rs||rs\n", "4 whole lines", "a line its head does not count")
    Fails(text .. "x", "whole lines", "text after the last line")
    Fails(text, "older than 30 days", "an old pack", T + 31 * 86400)
    Fails(text, "from the future", "a pack from later than now", T - 2 * 86400)
end)

---------------------------------------------------------------- which house

H.test("market data: your first scan tells your house, and until then no pack is used", function()
    local mine = Prices(60, 0)
    local packs = { ["eu-110"] = PackOf(mine), ["eu-113"] = PackOf(Prices(60, 3), { house = "113" }),
        ["eu-111"] = PackOf(mine, { house = "111", faction = "Horde" }), ["us-120"] = PackOf(mine, { region = "us", house = "120" }) }
    local FM, env, r = Login(packs)
    H.eq(FM.pack, nil, "no pack yet")
    H.eq(r.last, nil, "no prices")
    H.eq(FM.PackStatus():find("not known yet", 1, true) ~= nil, true, FM.PackStatus())
    H.same(env.loaded, { ForeverFreeMarket_MarketData = 1, ForeverFreeMarket_MarketData_EU = 1 }, "your region's folder alone")
    H.eq(rawget(env, "ForeverFreeMarketMarketData"), nil, "the other houses' prices are dropped")
    -- his scan a quarter of an hour later: some prices moved
    r.last = Snapshot(mine, GENERATED + 900)
    for i = 1, 30 do r.last.fp[tostring(1000 + i)] = "?:1:" .. B(7777) .. ":2" end
    FM.PackScanned(r)
    H.eq(FM.pack and FM.pack.key, "eu-110", "the house of his prices")
    H.eq(r.packHouse, "eu-110", "it is saved")
    H.eq(r.last.source, "fm", "his own scan stays the latest snapshot")
    -- the next login needs no scan
    FM, env, r = Login(packs, function(saved) saved.packHouse = "eu-110" end)
    H.eq(FM.pack and FM.pack.key, "eu-110", "known from the saved name")
    H.eq(r.last.source, "pack", "its prices stand in for a snapshot")
end)

H.test("market data: a scan that fits none or two houses alike uses none, and a wrong house is dropped", function()
    local packs = { ["eu-110"] = PackOf(Prices(600, 0)), ["eu-113"] = PackOf(Prices(600, 3), { house = "113" }) }
    local FM, _, r = Login(packs)
    r.last = Snapshot(Prices(600, 7), GENERATED)
    FM.PackScanned(r)
    H.eq(FM.pack, nil, "prices of neither")
    H.eq(FM.PackStatus():find("fits none", 1, true) ~= nil, true, FM.PackStatus())
    FM, _, r = Login({ ["eu-110"] = PackOf(Prices(60, 0)), ["eu-113"] = PackOf(Prices(60, 0), { house = "113" }) })
    r.last = Snapshot(Prices(60, 0), GENERATED)
    FM.PackScanned(r)
    H.eq(FM.pack, nil, "two houses with the same prices: never guessed")
    FM, _, r = Login(packs, function(saved) saved.packHouse = "eu-113" end)
    H.eq(FM.pack.key, "eu-113", "the saved house")
    r.last = Snapshot(Prices(600, 0), GENERATED)
    FM.PackScanned(r)
    H.eq(FM.pack, nil, "his scan does not fit it")
    H.eq(r.packHouse, nil, "it is looked for again")
    H.eq(FM.UsualPrice("1001", GENERATED), nil, "none of its prices is left in a rule")
    local FM2, _, r2 = Login(packs, function(saved) saved.last = Snapshot(Prices(600, 0), T - 3600) end)
    H.eq(FM2.pack.key, "eu-110", "found at login by the snapshot saved before")
    H.eq(r2.last.source, "fm", "which is new enough to stay")
end)

H.test("market data: a realm told before needs no scan, but not against his own prices", function()
    local packs = { ["eu-110"] = PackOf(Prices(600, 0)), ["eu-113"] = PackOf(Prices(600, 3), { house = "113" }) }
    local function Known(_, FM) FM.PlayerGUID = function() return "Player-6842-0A" end end
    local FM = Login(packs, Known)
    H.eq(FM.pack and FM.pack.key, "eu-110", "his realm's house")
    FM = Login(packs, function(r, ns)
        Known(r, ns)
        r.last = Snapshot(Prices(600, 3), T)
    end)
    H.eq(FM.pack and FM.pack.key, "eu-113", "his scan says another one")
end)

H.test("market data: an AddOn that is missing, broken or of a later format leaves everything as it was", function()
    local text = Fixture()
    local function Unused(packs, reason, prepare, v)
        local FM, env, r = Login(packs, prepare, v)
        H.eq(FM.pack, nil, reason)
        H.eq(r.last, nil, reason .. ": no prices")
        H.eq(FM.PackStatus():find(reason, 1, true) ~= nil, true, FM.PackStatus())
        H.eq(rawget(env, "ForeverFreeMarketMarketData"), nil, reason .. ": nothing left in memory")
    end
    local function Saved(r) r.packHouse = "eu-110" end
    Unused({ ["eu-110"] = text:sub(1, -3) }, "it is ignored", Saved)
    Unused({ ["eu-110"] = (text:gsub("house=110", "house=113")) }, "not of eu-110", Saved)
    Unused({ ["eu-110"] = text }, "its format is 2", Saved, 2)
    Unused({ ["us-110"] = text }, "no house of your region", Saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = GENERATED
    FM.InitializeSavedData()
    env.FireEvent("PLAYER_LOGIN")
    H.eq(FM.pack, nil, "a client without the AddOn")
    H.eq(FM.UsualPrice("2589", GENERATED), nil, "and no prices")
end)

---------------------------------------------------------------- when it is read (FRV-1225)

-- The AddOn at login by the frame, `tick` ms a look at the clock; prepare(r, FM, env) before it
local function LoginFrames(packs, prepare, tick)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = GENERATED
    Install(env, packs)
    Frames(env, tick)
    FM.FeedAuctionatorKeys = function() end
    FM.ItemStacks = function() return true end
    FM.InitializeSavedData()
    local r = FM.R()
    if prepare then prepare(r, FM, env) end
    env.FireEvent("PLAYER_LOGIN")
    return FM, env, r
end

-- What two sessions leave behind, without the functions
local function Saved(FM, r)
    FM.PackLogout()
    return Copy(r)
end

H.test("market data: the login's frame loads nothing, and nothing has a price of it before its house is known", function()
    local mine = Prices(600, 0)
    local packs = { ["eu-110"] = PackOf(mine), ["eu-113"] = PackOf(Prices(600, 3), { house = "113" }) }
    local function Mine(r) r.last = Snapshot(mine, T - 30 * 3600) end -- (it tells the house and is old: the pack stands in)
    local FM, env, r = LoginFrames(packs, Mine, 0.5)
    H.same({ env.loaded, FM.PackReading(), FM.pack }, { {}, true }, "at the login: nothing loaded, it is being read")
    H.eq(FM.PackStatus(), "not used: it is being read", "what the player is told")
    local own, frames = r.last, 0
    while FM.PackReading() do
        H.same({ FM.pack, FM.PackItem("1001"), r.packHouse, FM.UsualPrice("1001", GENERATED) }, {}, "frame " .. frames .. ": no pack")
        H.eq(r.last, own, "frame " .. frames .. ": your snapshot is the latest")
        H.eq(FM.BackgroundHeld and FM.BackgroundHeld() or "pack", "pack", "what works in the background waits")
        env.Frame()
        frames = frames + 1
    end
    H.eq(frames > 8, true, "over the frames (" .. frames .. ")")
    H.same({ FM.pack.key, r.packHouse, r.last.source, r.last.own == own }, { "eu-110", "eu-110", "pack", true }, "then all of it at once")
    H.eq(FM.UsualPrice("1001", GENERATED) ~= nil, true, "with its prices")
    H.eq(rawget(env, "ForeverFreeMarketMarketData"), nil, "the other houses' prices are dropped")
    -- read in one go
    local FM2, env2, r2 = LoginFrames(packs, Mine)
    while FM2.PackReading() do env2.Frame() end
    H.eq(env2.frames < 8, true, "(a fast client: " .. env2.frames .. " frames)")
    H.same(r.last.fp, r2.last.fp, "the same prices")
    H.same({ FM.pack.lines, FM.pack.covered, FM.pack.full }, { FM2.pack.lines, FM2.pack.covered, FM2.pack.full }, "the same pack")
    H.same(Saved(FM, r), Saved(FM2, r2), "the same saved data")
end)

H.test("market data: a login with the house saved compares no prices", function()
    local packs = { ["eu-110"] = PackOf(Prices(600, 0)), ["eu-113"] = PackOf(Prices(600, 3), { house = "113" }) }
    local function Compared(house)
        local n = 0
        local FM, env = LoginFrames(packs, function(r, ns)
            r.packHouse, r.last = house, Snapshot(Prices(600, 0), T)
            local Match = ns.PackMatch
            ns.PackMatch = function(...) n = n + 1 return Match(...) end
        end)
        env.AllFrames()
        return FM.pack.key, n
    end
    H.same({ Compared("eu-110") }, { "eu-110", 0 }, "the house saved")
    H.same({ Compared(nil) }, { "eu-110", 2 }, "else against each house")
end)

-- The marketplace with a pack of 401 items, its house saved
local function Marketplace()
    local files = {}
    for _, file in ipairs(M.FILES) do files[#files + 1] = file end
    files[#files + 1] = "scan/PackReader.lua"
    files[#files + 1] = "scan/MarketData.lua"
    local FM, env = M.Load(files)
    Frames(env, 0.5)
    local now, r = env.clock, FM.R()
    r.packHouse = "eu-110"
    local lines = { [M.BELT] = Line(2000, 30, 200) }
    for i = 1, 400 do lines[tostring(50000 + i)] = Line(2000 + i, 30, 20) end
    Install(env, { ["eu-110"] = PackText(lines, { t = now - 3600, day = math.floor((now - 3600 - FM.EPOCH) / 86400) }) })
    return FM, env, r
end

H.test("market data: a logout while it is read keeps the saved plan of a character without a snapshot of its own", function()
    local FM, env, r = Marketplace()
    local me = FM.PlayerName()
    r.last, r.savedPlans = nil, { [me] = { v = FM.GetVersion(), t = 1, hidden = {}, plan = { pickT = 1, picks = { { key = "a" } } } } }
    env.FireEvent("PLAYER_LOGIN")
    env.Frame()
    H.same({ FM.PackReading(), r.last }, { true }, "(still being read, no prices yet)")
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(r.savedPlans and r.savedPlans[me] and r.savedPlans[me].plan.picks[1].key, "a", "the plan is still saved")
    -- read, and no prices at all: nothing the plan could stand on
    env.AllFrames()
    r.last = nil
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(r.savedPlans, nil, "without any prices it goes, as before")
end)

H.test("market data: a pass asked for meanwhile waits for it, also with the marketplace open", function()
    local FM, env = Marketplace()
    FM.TableAnyShown = function() return true end
    env.FireEvent("PLAYER_LOGIN")
    local item, early = FM.PackItem, 0
    FM.PackItem = function(...)
        if FM.PackReading() then early = early + 1 end
        return item(...)
    end
    local done = 0
    FM.RequestPass("refresh", function() done = done + 1 end)
    while FM.PackReading() do
        H.same({ done, early }, { 0, 0 }, "no row is made without its prices")
        env.Frame()
    end
    env.AllFrames()
    H.same({ done, FM.pack.key, FM.trade.err }, { 1, "eu-110" }, "it runs once the pack is there")
end)

H.test("market data: a scan saved while it is read is looked at once it is there", function()
    local packs = { ["eu-110"] = PackOf(Prices(600, 0)), ["eu-113"] = PackOf(Prices(600, 3), { house = "113" }) }
    -- a wrong house saved: the scan drops it
    local FM, env, r = LoginFrames(packs, function(saved) saved.packHouse = "eu-113" end, 0.5)
    for _ = 1, 5 do env.Frame() end
    r.last = Snapshot(Prices(600, 0), GENERATED)
    FM.PackScanned(r)
    H.eq(FM.PackReading(), true, "(still being read)")
    env.AllFrames()
    H.same({ FM.pack, r.packHouse, r.last.source }, { nil, nil, "fm" }, "it does not fit: dropped")
    -- no house known at the login: the scan tells it
    FM, env, r = LoginFrames(packs, nil, 0.5)
    for _ = 1, 3 do env.Frame() end
    r.last = Snapshot(Prices(600, 3), GENERATED)
    FM.PackScanned(r)
    env.AllFrames()
    H.same({ FM.pack and FM.pack.key, r.packHouse }, { "eu-113", "eu-113" }, "it tells the house")
end)

H.test("market data: a house not known yet waits for the Data Feed import, whose snapshot tells it", function()
    local packs = { ["eu-110"] = PackOf(Prices(600, 0)), ["eu-113"] = PackOf(Prices(600, 3), { house = "113" }) }
    local FM, env, r = LoginFrames(packs, function(_, _, e)
        local Exists, LoadIt = e.C_AddOns.DoesAddOnExist, e.C_AddOns.LoadAddOn
        e.C_AddOns.DoesAddOnExist = function(name) return name == "ForeverFreeMarket_DataFeed" or Exists(name) end
        e.C_AddOns.LoadAddOn = function(name)
            if name ~= "ForeverFreeMarket_DataFeed" then return LoadIt(name) end
            local recs = {}
            for i = 1, 300 do recs[i] = i .. "|" .. Record((T - 3600 - 1767225600) / 60, 100 + i, 5) end
            e.ForeverMarketFeedData = { v = 1, faction = "Alliance", bucket = "", variants = "",
                snapshots = { { t = T - 3600, n = 300, items = 300, recs = table.concat(recs, ";") } },
                last = { t = T - 3600, fp = Snapshot(Prices(600, 3), T).fp } }
            return true
        end
    end, 0.5)
    env.AllFrames()
    H.same({ FM.feedImporting, FM.pack and FM.pack.key, r.last.source }, { nil, "eu-113", "api" }, "told by the feed's prices")
end)

H.test("market data: an error while it is read is told, leaves no pack and holds nothing up", function()
    local told = 0
    local FM, env = LoginFrames({ ["eu-110"] = PackOf(Prices(60, 0)) }, function(r, ns, e)
        r.packHouse = "eu-110"
        e.geterrorhandler = function() return function() told = told + 1 end end
        ns.ReadPack = function() error("broken") end
    end)
    env.AllFrames()
    H.same({ told, FM.PackReading(), FM.pack }, { 1, false }, "told once")
    H.eq(FM.PackStatus(), "not used: it could not be read", "what the player is told")
    H.eq(rawget(env, "ForeverFreeMarketMarketData"), nil, "nothing left in memory")
end)

---------------------------------------------------------------- what the rules read

local function House(r) r.packHouse = "eu-110" end

H.test("market data: the week, the 72 hours and the 8 hours come from it without data of your own", function()
    local FM = Login({ ["eu-110"] = Fixture() }, House)
    local today = FM.UsualDay(GENERATED)
    H.same(FM.DayPrices("2589", GENERATED), { [today - 1] = 100, [today - 2] = 100, [today - 3] = 100, [today - 4] = 100 }, "the week")
    H.eq((FM.UsualPrice("2589", GENERATED)), 100, "the usual price")
    H.eq((FM.UsualPrice("4306", GENERATED)), nil, "an item listed on two days has none, as with scans of your own")
    H.eq(FM.ScanDays(GENERATED), 4, "days with data")
    local st = FM.FlipSignals("2589", GENERATED, nil, {})
    H.eq(st.u72, 100, "the flip rule's 72 hours")
    H.eq(st.swing, 0, "and their swing")
    H.eq(FM.FlipSignals("7005", GENERATED, nil, {}).u72, nil, "4 snapshots are too few for it")
    H.eq(FM.LastPrice("4306"), 5000, "the last price of an item gone since")
    local price = FM.MaterialRef("2589", T)
    H.eq(type(price) == "table" and price[1] or price, 123, "a material's 8 hours")
    H.eq(FM.UsualPrice("1", GENERATED), nil, "an item the house never had")
end)

H.test("market data: your own days, hours and rates win over it", function()
    local FM = Login({ ["eu-110"] = Fixture() }, function(r)
        House(r)
        local records = {}
        -- yesterday around noon and the last hours, all at your own prices
        for hour = 10, 14 do records[#records + 1] = Record(99 * 1440 + hour * 60, 300, 50) end
        for hour = 4, 12 do records[#records + 1] = Record(100 * 1440 + hour * 60, 280, 50) end
        r.items["2589"] = { d = table.concat(records, ";") }
    end)
    local today = FM.UsualDay(GENERATED)
    H.same(FM.DayPrices("2589", GENERATED), { [today - 1] = 300, [today - 2] = 100, [today - 3] = 100, [today - 4] = 100 },
        "yesterday is yours, the days before the pack's")
    local price = FM.MaterialRef("2589", T)
    H.eq(type(price) == "table" and price[1] or price, 280, "the 8 hours are yours")
    H.eq(FM.LastPrice("2589"), 280, "the last price is yours")
end)

H.test("market data: buyers a day until your own scans tell them", function()
    local now = 100 * 1440 + 720
    local function Records(hours, sold)
        local records = {}
        for hour = hours, 0, -1 do
            local f = Fields(Record(now - hour * 60, 100, 50))
            f[10], f[11], f[12], f[22] = B(sold), B(sold), B(sold * 100), B(sold)
            records[#records + 1] = table.concat(f, ",")
        end
        return table.concat(records, ";")
    end
    local FM, _, r = Login({ ["eu-110"] = Fixture() }, House)
    local function Buyers(d)
        r.items["2589"] = d and { d = d } or nil
        return FM.Buyers(FM.DetailRecords(r.items["2589"]), now, "2589")
    end
    -- 5 units left the house on each of 4 days: 3 in 10 of them count as bought
    local b = Buyers(nil)
    H.eq(b.perDay, 1.5, "no scan of yours: the pack's")
    H.eq(b.intervals, 4, "its days with sales")
    H.eq(b.auctions, 20, "and what left on them")
    H.eq(b.oldStyle, true, "an estimate")
    H.eq(FM.BuyersProven(b), true, "enough for a pick")
    b = Buyers(Records(3, 0))
    H.eq(b.perDay, 1.5, "three hours without a sale say little")
    b = Buyers(Records(3, 2))
    H.eq(b.perDay > 40, true, "four scans with sales are your own rate")
    b = Buyers(Records(30, 0))
    H.eq(b.perDay, 0, "a day without a sale is one too")
    H.eq(FM.Buyers({}, now, "1").perDay, 0, "an item the house never had")
    H.eq(FM.Buyers({}, now).perDay, nil, "asked without an item: your records alone")
end)

H.test("market data: the Items tab and the price history show an item of the pack alone, with its age", function()
    local files = { "core/Core.lua" }
    for i = 2, #FILES do files[i] = FILES[i] end
    files[#files + 1] = "trade/Database.lua"
    files[#files + 1] = "trade/Performance.lua"
    files[#files + 1] = "trade/PriceHistory.lua"
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files)
    env.clock = GENERATED
    Install(env, { ["eu-110"] = Fixture() })
    FM.InitializeSavedData()
    House(FM.R())
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    local out = FM.DatabaseNumbers("2589", GENERATED, FM.FpView(FM.R().last))
    H.eq(out.usual, 100, "its usual price")
    H.eq(out.qty, 200, "on the AH")
    H.eq(out.sold12, 2.5, "half a day's units")
    H.eq(out.soldWide, true, "as a rate of days, in grey")
    H.eq(out.seen, T, "last seen at the pack's time")
    H.eq(FM.DatabaseNumbers("4306", GENERATED).seen, FM.EPOCH + 98 * 86400 + 43200, "one gone since: its last day")
    H.same(FM.DatabaseNumbers("1", GENERATED), {}, "an item of neither")
    local series = FM.PriceSeries("2589", "day")
    H.eq(#series.periods > 0, true, "a history")
    H.eq(series.last, FM.EPOCH + 100 * 86400 + 43200, "up to its day")
    H.eq(FM.PriceSeries("1", "day").periods[1], nil, "none without data")
end)

---------------------------------------------------------------- the snapshot, and what is saved

H.test("market data: it stands in for a missing or old snapshot in memory alone", function()
    local old = Snapshot({ ["2589"] = 777 }, T - 40 * 3600)
    local FM, _, r = Login({ ["eu-110"] = Fixture() }, function(saved)
        House(saved)
        saved.last = old
    end)
    H.eq(r.last.source, "pack", "newer by more than 12 hours")
    H.eq(r.last.t, T, "with its own time, which every age on the screen is counted from")
    H.eq(FM.OwnLast(r), old, "yours is kept")
    local p = FM.FpView(r.last).Get("2589")
    H.eq(p.ladder[1][1], 160, "its cheapest price")
    H.eq(p.qty, 200, "its units")
    H.eq(p.approx, true, "an estimate")
    H.eq(r.last.fp["4306"], nil, "an item no longer listed is not in it")
    FM.PackLogout()
    H.eq(r.last, old, "the game saves yours")
    FM, _, r = Login({ ["eu-110"] = Fixture() }, House)
    FM.PackLogout()
    H.eq(r.last, nil, "or none, when you have none")
    FM, _, r = Login({ ["eu-110"] = Fixture() }, function(saved)
        House(saved)
        saved.last = Snapshot({ ["2589"] = 777 }, T - 11 * 3600)
    end)
    H.eq(r.last.source, "fm", "a snapshot 11 hours older stays")
    -- the logout's handler runs before the one that measures what is saved
    local handle = assert(io.open("addons/ForeverFreeMarket/ForeverFreeMarket.lua"))
    local source = handle:read("*a")
    handle:close()
    local at, limit = source:find('FM.On("PLAYER_LOGOUT", FM.PackLogout)', 1, true), source:find("FM.SavedLogout", 1, true)
    H.eq(at ~= nil and at < limit, true, "the handler and its place")
end)

-- A login with your auctions: posts = { { minutes after the pack, units, unit price, kind ("c"), duration ("2": 8 hours) },
-- ... }, their auction IDs from 71 on; list = your last list of auctions, events = the AH's words on them; the ladder others
-- have of the item in the stand-in, and your units in it
local function Priced(posts, list, events)
    local packs = { ["eu-110"] = PackText({ ["2589"] = B(160) .. "," .. B(40) .. "," .. B(200) .. "|" .. B(72) .. "," .. B(100) .. "|" }) }
    local FM, _, r = Login(packs, function(saved, FM)
        House(saved)
        for i, p in ipairs(posts) do
            saved.posts[i] = table.concat({ B((T - FM.EPOCH) / 60 + p[1]), "Tester", "2589", B(p[2]), B(p[3]), p[5] or "2", p[4] or "c",
                B(70 + i) }, ",")
        end
        for i, e in ipairs(events or {}) do
            local at = B((T - FM.EPOCH) / 60 + e[1])
            saved.events[i] = e[2] == "ocancel" and table.concat({ at, "Tester", e[2], "2589", B(1), B(160), B(e[3]), at }, ",")
                or table.concat({ at, "Tester", e[2], "Linen Cloth", B(e[3]) }, ",")
        end
        if list then saved.owned.Tester = list end
    end)
    local p = FM.FpView(r.last).Get("2589")
    local own = 0
    for units in r.last.fp["2589"]:gmatch("@:(%w+):") do own = own + FM.Dec(units) end
    return p.ladder, own
end

H.test("market data: your own auctions come off its prices only where it can hold them", function()
    local ladder, own = Priced({})
    H.same(ladder[1], { 160, 20 }, "none of yours: its cheapest price")
    ladder, own = Priced({ { -60, 40, 160 } })
    H.eq(own, 40, "yours at the cheapest price")
    H.eq(ladder[1][1] > 168, true, "are all the units near it: the others start above")
    ladder, own = Priced({ { -60, 10, 160 } })
    H.same({ ladder[1], own }, { { 160, 10 }, 10 }, "a part of them")
    ladder, own = Priced({ { -60, 40, 165 } })
    H.same({ ladder[1], own }, { { 160, 1 }, 39 }, "yours above it: somebody else has the cheapest unit")
    ladder, own = Priced({ { -60, 40, 100 } })
    H.same({ ladder[1], own }, { { 160, 20 }, 0 }, "yours under it was gone by then")
    ladder, own = Priced({ { 5, 40, 160 } })
    H.same({ ladder[1], own }, { { 160, 20 }, 0 }, "yours posted after it is not in it")
    -- the list of your auctions, read after the pack: 71 stood there before it, 72 is a post of after it
    local list = { t = T + 480, list = table.concat({ B(71), "2589", B(10), B(160), "a", B(80000) }, ":") .. ","
        .. table.concat({ B(72), "2589", B(10), B(160), "a", B(80000) }, ":") }
    ladder, own = Priced({ { -60, 10, 160 }, { 5, 10, 160 } }, list)
    H.same({ ladder[1], own }, { { 160, 10 }, 10 }, "nor in a list read since")
end)

H.test("market data: of your auctions in doubt none comes off its prices", function()
    local function Rows(t, ...)
        local rows = {}
        for i, r in ipairs({ ... }) do rows[i] = table.concat({ B(r[1]), "2589", B(r[2]), B(r[3]), "a", B(r[4] or 80000) }, ":") end
        return { t = t, list = table.concat(rows, ",") }
    end
    local function Own(...)
        local _, own = Priced(...)
        return own
    end
    -- three units sold per auction, posted after it: the post's line knows 71 alone, the list has 71 to 73, and 60 from before
    local three = Rows(T + 480, { 60, 1, 160 }, { 71, 1, 160 }, { 72, 1, 160 }, { 73, 1, 160 })
    H.eq(Own({ { 5, 3, 160, "i" } }, three), 1, "several auctions of one later post: all of them are no part of it")
    three.list = three.list:gsub("^[^,]*,", "")
    H.eq(Own({ { 5, 3, 160, "i" } }, three), 0, "with none from before nothing is yours")
    H.eq(Own({ { 5, 40, 160 } }, Rows(T + 480, { 60, 10, 160 }, { 71, 5, 160 })), 10, "a later stack that sold in part is its own auction only")
    -- what was over by then
    H.eq(Own({ { -60, 1, 160, "i" } }, nil, { { -30, "nsold", 71 } }), 0, "a post the AH said sold")
    H.eq(Own({ { -60, 1, 160, "i" } }, nil, { { -30, "ocancel", 71 } }), 0, "one you cancelled")
    H.eq(Own({ { -60, 1, 160, "i" } }, nil, { { 30, "nsold", 71 } }), 1, "one that sold later was there")
    H.eq(Own({ { -180, 10, 160, "c", "1" } }), 0, "a post of 2 hours, 3 hours old")
    H.eq(Own({ { -60, 10, 160, "b" } }), 0, "one without a buyout")
    H.eq(Own({}, Rows(T - 7200, { 60, 1, 160 }), { { -30, "nexpired", 60 } }), 0, "a row of an older list that expired since")
    H.eq(Own({}, Rows(T - 7200, { 60, 1, 160, 3600 })), 0, "one that ran out")
    H.eq(Own({}, Rows(T - 7200, { 60, 10, 160 }), { { -30, "nsold", 60 }, { 30, "nsold", 60 } }), 0, "a stack sold in part since the list: how much is not told")
    H.eq(Own({}, Rows(T - 7200, { 60, 10, 160 }), { { -150, "nsold", 60 } }), 10, "the list is newer than the word: its units")
    local bid = Rows(T - 7200, { 60, 1, 160 })
    bid.bids = B(60)
    H.eq(Own({}, bid), 0, "a row whose price is a bid")
end)

H.test("market data: \"of the ...\" gear keeps the listings of your own snapshot, with their own age", function()
    local eagle, bear = ":1:1001", ":1:1002"
    local own = Snapshot({ ["15638"] = 20000, ["15639"] = 30000, ["15640"] = 40000 }, T - 14 * 3600)
    own.gear = { ["15638"] = eagle .. "=" .. B(25000) .. ":" .. B(2) .. ":3;" .. bear .. "=" .. B(20000) .. ":" .. B(1) .. ":2",
        ["15640"] = eagle .. "=" .. B(40000) .. ":" .. B(1) .. ":3" }
    local pack = { ["15638"] = Line(18000, 6, 1), ["15639"] = Line(29000, 4, 1), ["15641"] = Line(50000, 3, 1),
        ["15640"] = "||" .. B(39000) .. "," .. B(39000) .. "," .. B(1) }
    local function At(snapshot)
        return Login({ ["eu-110"] = PackText(pack) }, function(saved, FM)
            House(saved)
            saved.last = snapshot
            FM.ItemStacks = function() return false end
            for _, key in ipairs({ "15638", "15640", "15641" }) do saved.items[key] = { v = 1 } end
            saved.items["15639"] = { v = 0 }
        end)
    end
    local FM = At(own)
    H.eq(FM.R().last.source, "pack", "the pack stands in")
    local of = {}
    for _, l in ipairs(FM.GearListings("15638")) do of[l.bonus] = { l.buyout, l.n, l.t } end
    H.same(of, { ["1001"] = { 25000, 2, own.t }, ["1002"] = { 20000, 1, own.t } }, "both variants, seen when you scanned them")
    H.eq(FM.HouseGear("15638"), own, "and whose they are")
    local plain = FM.GearListings("15639")[1]
    H.same({ plain.variant, plain.buyout, plain.t }, { "", 29000 }, "gear without variants: the pack's price, of its time")
    H.eq(FM.GearListings("15640"), nil, "one the house does not list any more")
    H.eq(FM.GearListings("15641")[1].variant, "", "one you never saw listed: a listing whose variant is not known")
    H.eq(FM.PackGearNote(T), ", \"of the ...\" gear from your own one " .. FM.FormatAge(GENERATED - own.t) .. " old", "the Upgrades tab's line")
    H.eq(FM.PackGearNote(T - 1), "", "not of an older snapshot's rows")
    -- gear your first scan read the variants of, but not whether it has any (its links had no name yet): as a new player has it
    FM.R().items["15638"].v = nil
    H.eq(FM.GearListings("15638")[1].variant, "", "no weapon or armor: no variants are looked for")
    FM.IsGear = function() return true end
    H.eq(#FM.GearListings("15638"), 2, "gear not checked yet: the variants your snapshot has of it")
    H.eq(FM.IsVariant("15638"), true, "so it is priced by variant")
    FM.R().items["15638"].v = 0
    H.eq(FM.GearListings("15638")[1].variant, "", "gear found without variants is plain: the pack's price")
    H.eq(FM.HouseGear("15638").source, "pack", "of its time")
    FM = At(nil)
    H.eq(FM.GearListings("15638")[1].variant, "", "without a snapshot of yours the variant is not known either")
    H.eq(FM.PackGearNote(T), "", "and nothing is said of one")
end)

H.test("market data: your auctions among your Data Feed's listings are counted at the feed's time", function()
    local feed = Snapshot({ ["15638"] = 20000 }, T - 14 * 3600)
    feed.source = "api"
    local FM = Login({ ["eu-110"] = PackText({ ["15638"] = Line(18000, 6, 1) }) }, function(saved, FM)
        House(saved)
        saved.last = feed
        -- your auction ran out between the feed's snapshot and the pack
        saved.owned.Tester = { t = T - 15 * 3600, list = table.concat({ B(60), "15638", B(1), B(20000), "a", B(5 * 3600) }, ":"), bonus = B(60) .. "=1001" }
    end)
    H.eq(FM.R().last.source, "pack", "the pack stands in")
    H.same((FM.OwnInFeed("15638", "1001")), { [20000] = 1 }, "it is in the feed's listings")
end)

H.test("market data: a stand-in a logout left behind is no saved data", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = GENERATED
    FM.InitializeSavedData()
    local r = FM.R()
    r.last = { t = T, fp = {}, source = "pack", own = { t = 5, fp = {}, source = "fm" } }
    FM.InitializeSavedData()
    H.same(FM.R().last, { t = 5, fp = {}, source = "fm" }, "your snapshot is back")
end)

H.test("market data: your next scan is compared with your last one, never with the pack", function()
    local text = PackText({ ["2589"] = Line(100, 50, 5) })
    local function Scan(packs)
        local FM, env, r = Login(packs, function(saved)
            House(saved)
            saved.last = { t = T - 20 * 3600, fp = { ["2589"] = "x:5:" .. B(500) .. ":3" }, source = "fm" }
        end)
        env.clock = GENERATED + 60
        local snap = FM.NewSnapshot("fm")
        FM.SnapshotAdd(snap, "2589", "", 5, 500, "x", 3)
        FM.FinalizeSnapshot(snap, function() end)
        env.FlushTimers()
        H.eq(r.last.source ~= "pack", true, "the scan is the latest snapshot")
        return r.items["2589"].d, r.last.fp["2589"]
    end
    local with, withFp = Scan({ ["eu-110"] = text })
    local without, withoutFp = Scan({})
    H.eq(with, without, "the scan's record")
    H.eq(withFp, withoutFp, "its listings")
end)

H.test("market data: a Data Feed import and your saved data are the same with a pack as without", function()
    local feed = { v = 1, faction = "Alliance", bucket = "", variants = "", snapshots = {},
        last = { t = T - 30 * 3600, fp = { ["2589"] = "?:5:" .. B(700) .. ":3", ["7005"] = "?:1:" .. B(900) .. ":2" } } }
    local function Session(packs)
        local FM, env, r = Login(packs, function(saved, ns)
            House(saved)
            saved.last = Snapshot({ ["2589"] = 777 }, (98 * 1440 + 600) * 60 + ns.EPOCH)
            saved.items["2589"] = { d = Record(98 * 1440 + 600, 300, 50) .. ";" .. Record(99 * 1440 + 600, 310, 40),
                r = "D" .. B(90) .. ",2,2," .. B(600) .. "," .. B(300) }
            saved.scans = { "r" .. B(97 * 1440 + 600) .. ",1", "r" .. B(98 * 1440 + 600) .. ",1" }
        end)
        env.C_AddOns.DoesAddOnExist = function() return true end
        env.C_AddOns.LoadAddOn = function()
            env.ForeverMarketFeedData = Copy(feed)
            return true
        end
        env.FireEvent("PLAYER_LOGIN")
        env.FlushTimers()
        local used = r.last.source
        -- what a session reads
        for _, key in ipairs({ "2589", "4306", "7005" }) do
            FM.UsualPrice(key, GENERATED)
            FM.DayPrices(key, GENERATED)
            FM.MaterialRef(key, T)
            FM.LastPrice(key)
        end
        FM.PackLogout()
        local saved = Copy(r)
        -- (what "Past 3 days" worked out from the newest prices is no record: the pack's make no entry of it)
        saved.packHouse, saved.track = nil, nil
        return saved, used
    end
    local with, used = Session({ ["eu-110"] = Fixture() })
    H.eq(used, "pack", "the pack was in use")
    H.eq(with.last.source, "api", "the feed's snapshot is saved")
    H.eq(with.last.t, feed.last.t, "with its time")
    H.same(with, (Session({})), "all that is saved")
end)

---------------------------------------------------------------- a new player's first day

H.test("market data: a character without any data has crafts, their week and picks, and no flips", function()
    local files = {}
    for _, file in ipairs(M.FILES) do files[#files + 1] = file end
    files[#files + 1] = "scan/PackReader.lua"
    files[#files + 1] = "scan/MarketData.lua"
    local FM, env = M.Load(files)
    local now = env.clock
    local r = FM.R()
    r.items, r.last, r.packHouse = {}, nil, "eu-110"
    Install(env, { ["eu-110"] = PackText({ [M.LEATHER] = Line(100, 2000, 900), [M.CURED] = Line(160, 900, 700),
        [M.THREAD] = Line(900, 40, 20), [M.SPICE] = Line(2500, 60, 200), [M.CLOTH] = Line(4000, 60, 80),
        [M.BELT] = Line(2000, 30, 200), [M.VEST] = Line(9000, 20, 150), [M.BOOTS] = Line(5000, 20, 150),
        [M.HAT] = Line(7000, 20, 150) }, { t = now - 3600, day = math.floor((now - 3600 - FM.EPOCH) / 86400) }) })
    env.FireEvent("PLAYER_LOGIN")
    for _ = 1, 100 do
        if FM.PackReading() then env.FlushTimers() end
    end
    H.eq(r.last and r.last.source, "pack", "the pack's prices are the latest")
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    local rows = {}
    for _, row in ipairs(FM.trade.crafts) do rows[row.key] = row end
    H.eq(rows[M.BELT].usual, 2000, "the belt's usual price")
    H.eq((rows[M.BELT].profit or 0) > 0, true, "its profit")
    H.eq(rows[M.BELT].sold12 or rows[M.BELT].sold, 100, "half a day's sales")
    local week = FM.RecipeWeek(rows[M.BELT])
    H.eq(week and week.days, 7, "its week: seven days")
    H.eq(week and week.share, 1, "in profit on each")
    H.eq(#FM.trade.flips, 0, "nothing to flip on prices this old")
    local picks = {}
    for _, p in ipairs(FM.trade.picks) do picks[p.key] = p end
    H.eq(picks[M.BELT] ~= nil or picks[M.VEST] ~= nil, true, "a craft he can make is a pick")
    H.same(r.items, {}, "nothing of the pack is saved with the items")
    H.same(r.track and r.track.h or {}, {}, "nor in the craft history")
end)
