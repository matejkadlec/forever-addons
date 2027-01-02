-- ForeverFreeMarket core/OtherRealms.lua (FRV-881): the data of the realms and factions you are not logged in on. Rules:
--   * after the login's own sweep every other bucket whose newest per-scan record is older than LIMITS.detailHours is left
--     as a visit at the same time would leave it: the same records, day and month lines, searches and depth flags
--   * nothing else of it changes, and a bucket read lately, one of an older build and data of a newer build stay as they are
--   * deleting takes one bucket's market data and logs and keeps what /ffm wipe confirm keeps; a neutral one goes whole;
--     the logged-in one's is /ffm wipe confirm; never on a newer build's data nor while a scan or a pass runs
-- The list and the question of Settings > About: settingspanel_test.lua

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/SavedLimit.lua", "core/SavedSize.lua", "scan/Diff.lua",
    "scan/Snapshot.lua", "core/SlashCommands.lua" }

local NOW = 900 * 1440 + 17 * 60 -- minutes since FM.EPOCH
local HERE, OTHER, NEUTRAL = "TestRealm-Alliance", "TestRealm-Horde", "Farmond-Neutral"
local KEPT = { "charInfo", "settings", "settingsScope", "charFilters", "watchlist", "legacy", "vendorRep", "standings", "cooldowns" }

local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end

-- The AddOn as it loads with the saved data db, its character of `faction`
local function Load(db, faction)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES, function(env)
        env.ForeverMarketDB = Copy(db)
        if faction then env.UnitFactionGroup = function() return faction, faction end end
    end)
    FM.UsualDay = function(t) return math.floor(t / 86400) end -- (trade/calc/Usual.lua)
    env.clock = FM.EPOCH + NOW * 60
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    FM.R()
    return FM, env
end

local function Login(FM, env)
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
end

-- A full deep record at minutes t: 40 units in 5 auctions, one sold
local function Deep(FM, t, price)
    local p = FM.Enc(price)
    return table.concat({ "r" .. FM.Enc(t), p, "14", "5", p, p, p, "", "u", "1", "1", p, "", "", "", "", "", "", "", "", "", "0" }, ",")
end

-- A realm's data whose newest per-scan record is `ago` minutes old, with everything a sweep looks at
local function Bucket(FM, ago)
    local last = NOW - ago
    local today = math.floor(NOW / 1440)
    local old = NOW - 20 * 1440
    local r = { keyVersion = FM.KEY_VERSION, lastReplicateT = FM.EPOCH + last * 60, last = { t = FM.EPOCH + last * 60, fp = { ["1"] = "f" } },
        items = {}, names = { ["1"] = "Wool" }, scans = { "r" .. FM.Enc(last) .. ",api" }, gold = { "g1" }, posts = {}, invoices = { "i1" }, buys = { "b1" },
        depth = { ["1"] = "p", ["2"] = "s", ["3"] = "m", ["4"] = "p", ["5"] = "s", ["6"] = "p", ["77"] = "p" },
        snipe = { list = { "4" } }, watchlist = { ["5"] = { lo = 5, y = 60 } }, charInfo = { Tester = { seen = FM.EPOCH + last * 60 } },
        settings = { Tester = { x = 1 } }, settingsScope = { Tester = "char" }, charFilters = { Tester = { a = 1 } }, legacy = { Tester = "l" },
        vendorRep = { Tester = { a = 1 } }, standings = { Tester = { b = 2 } }, cooldowns = { Tester = { c = 3 } } }
    r.posts[1] = FM.Enc(NOW - 60) .. ",Tester,6,1," .. FM.Enc(300) .. ",3" -- (posted lately: its flag stays)
    -- the feed's record at the price of one of that realm's own posts: its minimum may be yours
    r.posts[2] = FM.Enc(last - 10) .. ",Tester,8,1," .. FM.Enc(5000) .. ",3"
    for i = 1, 9 do
        local item = { d = Deep(FM, last - 120, i * 1000) }
        for step = 1, 4 do
            local t = last - 120 + step * 30
            item.d = item.d .. ";" .. FM.PackRecord(Deep(FM, t, i == 8 and step == 4 and 5000 or i * 1000 - step), t - 30)
        end
        item.r = "D" .. FM.Enc(today - 70) .. ",4,4,2s,b4,2s,1,2s,0,3c;D" .. FM.Enc(today - 12) .. ",4,4,2s,b4,2s,1,2s,0,3c"
        r.items[tostring(i)] = item
    end
    r.items["2"].s = "s" .. FM.Enc(old) .. ",i,1,1,2s:1"
    r.items["2"].a = FM.Enc(old) .. "|1|2s:1"
    r.items["9"] = { m = "M" .. FM.Enc(FM.MonthOfDay(today - 500)) .. ",1,2s,2s,4,4,14" }
    return r
end

-- The bucket without what a sweep may change
local function Rest(r)
    local rest = Copy(r)
    rest.items, rest.depth = nil, nil
    return rest
end

H.test("other realms: a login elsewhere leaves a bucket's records as a visit at the same time would", function()
    local FM, env = Load()
    FM.db.realms[OTHER] = Bucket(FM, 5 * 1440)
    local before = Copy(FM.db.realms[OTHER])
    H.eq(before.items["1"].d:find(";[cd]") ~= nil, true, "compact records among them")
    local there, tenv = Load(env.ForeverMarketDB, "Horde")
    H.eq(there.realmKey, OTHER, "the visit")
    Login(there, tenv)
    local visited = there.db.realms[OTHER]
    local realm = FM.realm
    Login(FM, env)
    local away = FM.db.realms[OTHER]
    H.same(away.items, visited.items, "records, day and month lines, searches")
    H.same(away.depth, visited.depth, "depth flags")
    H.eq(away.items["1"].d, nil, "its records are folded")
    H.eq(away.items["1"].r ~= before.items["1"].r, true, "into its day lines")
    H.eq(away.items["9"], nil, "an empty entry is gone")
    H.same(away.depth, { ["3"] = "m", ["4"] = "p", ["5"] = "s", ["6"] = "p" }, "flags with a reason stay")
    H.same(Rest(away), Rest(before), "logs, characters, settings and marks as they were")
    H.eq(FM.realm, realm, "this realm is the open one")
    local once = Copy(away)
    FM.SweepOthers(function(n) H.eq(n, 0, "a second time changes nothing") end)
    env.FlushTimers()
    H.same(away, once, "and it stays")
end)

H.test("other realms: this session's own reasons for a depth flag do not count there", function()
    local FM, env = Load()
    FM.db.realms[OTHER] = Bucket(FM, 5 * 1440)
    FM.KeepDepth("1", "p")
    FM.SweepOthers()
    env.FlushTimers()
    H.eq(FM.db.realms[OTHER].depth["1"], nil, "gone there")
    H.eq(FM.R().depth["1"], "p", "kept here")
end)

H.test("other realms: one read within the limit, one of an older build and a newer build's data stay as they are", function()
    for _, case in ipairs({ "fresh", "older", "newer", "no realm" }) do
        local FM, env = Load()
        local r = Bucket(FM, case == "fresh" and FM.LIMITS.detailHours * 60 - 200 or 5 * 1440)
        if case == "older" then r.keyVersion = 1 end
        FM.db.realms[OTHER] = r
        if case == "newer" then FM.dataNewer = true end
        if case == "no realm" then FM.realm = nil end
        if case == "fresh" then -- (an item of it is past the limit all the same)
            r.items["7"].d = Deep(FM, NOW - 30 * 1440, 70)
        end
        local before = Copy(r)
        FM.SweepOthers()
        env.FlushTimers()
        H.same(r, before, case)
    end
end)

H.test("other realms: a neutral Auction House's flags stay for the watches of either faction", function()
    local FM, env = Load()
    local r = Bucket(FM, 5 * 1440)
    FM.db.realms[NEUTRAL] = { items = r.items, depth = r.depth, posts = {}, scans = r.scans, last = r.last }
    FM.db.realms["Farmond-Horde"] = { watchlist = { ["1"] = {} } }
    FM.db.realms["Farmond-Alliance"] = { snipe = { list = { "77" } } }
    FM.SweepOthers()
    env.FlushTimers()
    H.eq(r.items["1"].d, nil, "folded, though it carries no mark")
    H.same(r.depth, { ["1"] = "p", ["3"] = "m", ["77"] = "p" }, "the two named by them, and m")
end)

H.test("other realms: the sweep waits while a scan is saved, works in slices, and stops where a bucket was deleted", function()
    local FM, env = Load()
    FM.db.realms[OTHER] = Bucket(FM, 5 * 1440)
    local r = FM.db.realms[OTHER]
    local busy = true
    FM.DataBusy = function() return busy end
    local done
    FM.SweepOthers(function(n) done = n end)
    H.eq(done, nil, "waiting")
    H.eq(r.items["1"].d ~= nil, true, "nothing folded")
    busy = false
    H.eq(FM.DeleteRealmData(OTHER), true, "deleted meanwhile")
    local wiped = Copy(FM.db.realms[OTHER])
    env.FlushTimers()
    H.eq(done ~= nil, true, "through")
    H.same(FM.db.realms[OTHER], wiped, "the new bucket is not touched")
    -- a clock without time left: one look at it a frame
    FM.db.realms[OTHER] = Bucket(FM, 5 * 1440)
    FM.FrameTimeLeft = function() return false end
    done = nil
    FM.SweepOthers(function(n) done = n end)
    H.eq(done, nil, "not in one frame")
    env.FlushTimers()
    H.eq(done > 0, true, "but to its end")
end)

H.test("delete: one realm's market data and logs go, what /ffm wipe confirm keeps stays, the other buckets untouched", function()
    local FM, env = Load()
    FM.db.realms[OTHER], FM.db.realms["Farmond-Horde"], FM.db.realms[NEUTRAL] = Bucket(FM, 100), Bucket(FM, 100), { items = { ["1"] = { v = "1" } } }
    FM.Item("5").v = "1"
    local before = Copy(FM.db.realms)
    H.eq(FM.DeleteRealmData("Farmond-Horde"), true, "done")
    local kept = {}
    for _, name in ipairs(KEPT) do kept[name] = before["Farmond-Horde"][name] end
    H.same(FM.db.realms["Farmond-Horde"], kept, "what stays")
    before["Farmond-Horde"] = kept
    H.same(FM.db.realms, before, "the rest as it was")
    H.eq(env.printed[#env.printed]:find("All data of Farmond-Horde deleted.", 1, true) ~= nil, true, "the chat says it")
    -- as the command does it there
    local there, tenv = Load({ realms = { [OTHER] = before[OTHER] } }, "Horde")
    tenv.SlashCmdList.FOREVERFREEMARKET("wipe confirm")
    H.eq(FM.DeleteRealmData(OTHER), true, "the other faction")
    for _, name in ipairs(KEPT) do H.same(FM.db.realms[OTHER][name], there.db.realms[OTHER][name], "as the command keeps it: " .. name) end
    H.eq(next(there.db.realms[OTHER].items), nil, "and the command's items are gone too")
    -- a neutral one goes whole
    H.eq(FM.DeleteRealmData(NEUTRAL), true, "a neutral one")
    H.eq(FM.db.realms[NEUTRAL], nil, "gone")
    H.eq(FM.R().items["5"].v, "1", "yours is there")
end)

H.test("delete: yours is /ffm wipe confirm, with the realm's neutral Auction House", function()
    local FM = Load()
    FM.Item("5").v = "1"
    FM.R().charInfo.Tester = { seen = 5 }
    FM.db.realms["TestRealm-Neutral"] = { items = { ["1"] = { v = "1" } } }
    FM.db.realms[OTHER] = Bucket(FM, 100)
    local other = Copy(FM.db.realms[OTHER])
    H.eq(FM.DeleteRealmData(HERE), true, "done")
    H.eq(next(FM.R().items), nil, "no item")
    H.eq(FM.R(), FM.db.realms[HERE], "the new bucket is the open one")
    H.same(FM.R().charInfo, { Tester = { seen = 5 } }, "its characters")
    H.eq(FM.db.realms["TestRealm-Neutral"], nil, "the neutral one too")
    H.same(FM.db.realms[OTHER], other, "the other faction's stays")
end)

H.test("delete: nothing on a newer build's data, while a scan runs or of a bucket that is not there", function()
    local FM, env = Load()
    FM.db.realms[OTHER] = Bucket(FM, 100)
    local before = Copy(FM.db.realms)
    H.eq(FM.DeleteRealmData("Nowhere-Horde"), false, "not there")
    FM.dataNewer = true
    H.eq(FM.DeleteRealmData(OTHER), false, "newer")
    FM.dataNewer = false
    FM.DataBusy = function() return true end
    H.eq(FM.DeleteRealmData(OTHER), false, "a scan")
    H.same(FM.db.realms, before, "all there")
    H.eq(env.printed[#env.printed]:find("a scan or a computing is running", 1, true) ~= nil, true, "and it says why")
end)

H.test("the list: yours first, then the one written last, with size and time; nothing to delete once only the kept is left", function()
    local FM = Load()
    FM.db.realms[OTHER], FM.db.realms["Farmond-Horde"] = Bucket(FM, 3 * 1440), Bucket(FM, 1440)
    FM.db.realms["TestRealm-Neutral"] = { items = {} }
    local function Keys()
        local keys = {}
        for i, realm in ipairs(FM.SavedRealms()) do keys[i] = realm.key end
        return keys
    end
    H.same(Keys(), { HERE, "TestRealm-Neutral", "Farmond-Horde", OTHER }, "the order")
    local list = FM.SavedRealms()
    H.same({ list[1].here, list[2].here, list[2].neutral, list[2].holds, list[3].holds }, { true, false, true, false, true }, "what they are")
    H.eq(FM.SavedRealmText(list[3]), "size not read yet, last written 24h ago", "before the size is read")
    H.eq(FM.SavedRealmText(list[3], { realms = { ["Farmond-Horde"] = { total = 2 * 1024 * 1024 } } }), "about 2.0 MB, last written 24h ago", "after")
    H.eq(FM.SavedRealmText(list[1]), "size not read yet, in use now", "yours")
    FM.DeleteRealmData("Farmond-Horde")
    H.eq(FM.SavedRealms()[3].holds, false, "nothing left to delete")
end)
