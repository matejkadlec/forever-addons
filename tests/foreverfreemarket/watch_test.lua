-- ForeverFreeMarket trade/Watch.lua: the price watch (FRV-145, the analysis FRV-123).
-- Rules:
--   * one watch per item of the realm and faction (R.watchlist), up to three conditions: Drops to X (at least N units of
--     others at or under X), Rises to X (fewer than N units of others under X, also none listed at all), Changes by P %
--     (up, down or both; "and at least M copper" must hold too) against the price at the last notification, the first
--     time the price when the watch was set. N = min. units: the price that counts is the Nth cheapest unit of others;
--     your own auctions never count
--   * a condition notifies once when it becomes true, then it is met and silent until a later check finds the price 3 %
--     away (Drops to 2s 50c: above 2s 57c); Changes by moves its reference to the notified price
--   * at most one notification per watch per quiet time (60 min), also after it re-armed
--   * one chat line per check, however many watches it trips: three items by name, then "+N more", and its source and
--     age ("deep scan", "search", "feed, 40 min ago"); held back in combat and for a few seconds after a loading screen;
--     the line is a setting (off: no line, the watch is met all the same)
--   * at most 100 watches; a paused watch is never met; data older than the last check changes nothing
-- What the chat line and its links look like, and whether the client delivers the clicks, is the in-game test's job.

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Watch.lua" }
local LEATHER, CLOTH, HAT, HIDE, SILK = "4234", "2592", "4239", "4235", "4306"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    local r = FM.R()
    for key, name in pairs({ [LEATHER] = "Heavy Leather", [CLOTH] = "Wool Cloth", [HAT] = "Comfortable Hat",
        [HIDE] = "Rugged Hide", [SILK] = "Silk Cloth" }) do r.names[key] = name end
    -- the login's loading screen is over, and the few seconds after it
    FM.WatchLoadingDone()
    env.clock = env.clock + 10
    return FM, env
end

-- A snapshot's fingerprints of one item: others' units at unit prices { { unit, qty }, ... }, own ones marked "@"
local function Fp(others, own)
    local parts = {}
    for _, l in ipairs(others or {}) do parts[#parts + 1] = "?:" .. B(l[2]) .. ":" .. B(l[1] * l[2]) .. ":3" end
    for _, l in ipairs(own or {}) do parts[#parts + 1] = "@:" .. B(l[2]) .. ":" .. B(l[1] * l[2]) .. ":3" end
    return table.concat(parts, ",")
end

-- A deep scan ("rep") or a feed import ("api") saved age seconds ago with these listings ({ [key] = { others, own } }),
-- then the check after it
local function Scan(FM, env, items, source, age)
    local fp = {}
    for key, l in pairs(items) do fp[key] = Fp(l[1], l[2]) end
    FM.R().last = { t = env.clock - (age or 0), fp = fp, source = source or "rep" }
    return FM.WatchCheckSnapshot(env.clock) or {}
end

-- A chat line without colors, links and textures
local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|A.-|a", ""))
end

-- The lines printed since mark, plain
local function Since(env, mark)
    local out = {}
    for i = mark + 1, #env.printed do out[#out + 1] = Plain(env.printed[i]) end
    return out
end

local function Minutes(env, n) env.clock = env.clock + n * 60 end

H.test("watch: Drops to notifies once, stays silent while met, again after it re-armed and the quiet time passed", function()
    local FM, env = Load()
    H.eq(FM.WatchSave(LEATHER, { d = 250 }, env.clock), true, "saved")
    local mark = #env.printed
    local hits = Scan(FM, env, { [LEATHER] = { { { 210, 38 }, { 260, 100 } } } })
    H.eq(#hits, 1, "met: the cheapest unit of others at 2s 10c")
    H.same(Since(env, mark), { "[FFM] Watchlist: Heavy Leather 2s 10c (drops to 2s 50c) (deep scan)" }, "one line: item, price, condition, source")
    H.eq(FM.WatchOf(LEATHER).un, 38, "38 units at or under 2s 50c")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 210, 38 } } } }), 0, "the same price again: silent")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 257, 38 } } } }), 0, "2s 57c: not yet 3 % above, still met")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock):find("^met ") ~= nil, true, "still met")
    Minutes(env, 5)
    Scan(FM, env, { [LEATHER] = { { { 258, 38 } } } })
    H.eq(FM.WatchMetAt(FM.WatchOf(LEATHER)), nil, "above 2s 57c: re-armed")
    Minutes(env, 5)
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 210, 38 } } } }), 0, "back under it inside the quiet time: nothing yet")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock):find("^quiet until") ~= nil, true, "the state says it waits")
    Minutes(env, 21) -- 61 minutes after the notification
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 210, 38 } } } }), 1, "after the quiet time: again")
end)

H.test("watch: min. units 20 counts the 20th cheapest unit of others", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250, n = 20 }, env.clock)
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 200, 5 }, { 300, 50 } } } }), 0, "5 units at or under X: not met")
    H.eq(FM.WatchOf(LEATHER).pr, 300, "the price that counts: the 20th unit")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 200, 5 }, { 240, 15 }, { 300, 50 } } } }), 1, "20 units: met")
    H.eq(FM.WatchLabel(FM.WatchOf(LEATHER)), "drops to 2|cFFC7C7CFs|r 50|cFFEDA55Fc|r (20+)", "the label names min. units")
end)

H.test("watch: Rises to is met when nobody else lists under X, also when nobody lists the item", function()
    local FM, env = Load()
    FM.WatchSave(HAT, { u = 10800 }, env.clock)
    FM.WatchSave(HIDE, { u = 400 }, env.clock)
    local mark = #env.printed
    local hits = Scan(FM, env, { [HAT] = { { { 11200, 1 } } } })
    H.eq(#hits, 2, "the hat above 1g 08s, the hide not listed at all")
    H.same(Since(env, mark), { "[FFM] Watchlist: Comfortable Hat 1g 12s (rises to 1g 08s), Rugged Hide none listed (rises to 4s) (deep scan)" },
        "both in one line")
    H.eq(FM.WatchOf(HIDE).pr, false, "none listed")
end)

H.test("watch: Changes by 10 % from 100c to 111c notifies once, then counts from 111c", function()
    local FM, env = Load()
    FM.GetSettings().watchQuietMin = 0
    Scan(FM, env, { [SILK] = { { { 100, 10 } } } })
    FM.WatchSave(SILK, { c = 10 }, env.clock)
    H.eq(FM.WatchCheckNow(SILK, env.clock), nil, "set at 100c: the reference")
    H.eq(FM.WatchOf(SILK).ref, 100, "ref 100c")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [SILK] = { { { 111, 10 } } } }), 1, "111c: +11 %")
    H.eq(FM.WatchOf(SILK).ref, 111, "the reference moves to 111c")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [SILK] = { { { 115, 10 } } } }), 0, "115c: +3.6 % from 111c")
    H.eq(FM.WatchState(FM.WatchOf(SILK), env.clock), "+4% so far", "the state")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [SILK] = { { { 123, 10 } } } }), 1, "123c: +10.8 % from 111c")
end)

H.test("watch: Changes by keeps to its direction and its least amount", function()
    local FM, env = Load()
    FM.GetSettings().watchQuietMin = 0
    Scan(FM, env, { [SILK] = { { { 1000, 10 } } } })
    FM.WatchSave(SILK, { c = 10, cd = "up", cm = 200 }, env.clock)
    FM.WatchCheckNow(SILK, env.clock)
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [SILK] = { { { 800, 10 } } } }), 0, "down 20 %: only up counts")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [SILK] = { { { 1150, 10 } } } }), 0, "up 15 % but 150c: under the least amount")
    Minutes(env, 15)
    H.eq(#Scan(FM, env, { [SILK] = { { { 1200, 10 } } } }), 1, "up 20 % and 200c")
end)

H.test("watch: one scan that trips five watches prints one line, three items by name", function()
    local FM, env = Load()
    local items = {}
    for i, key in ipairs({ LEATHER, CLOTH, HAT, HIDE, SILK }) do
        FM.WatchSave(key, { d = 1000 }, env.clock)
        items[key] = { { { 100 * i, 5 } } }
    end
    local mark = #env.printed
    H.eq(#Scan(FM, env, items), 5, "five met")
    local lines = Since(env, mark)
    H.eq(#lines, 1, "one line")
    H.eq(lines[1], "[FFM] Watchlist: Comfortable Hat 3s (drops to 10s), Heavy Leather 1s (drops to 10s), Rugged Hide 4s (drops to 10s), +2 more (deep scan)",
        "three by name, then +2 more")
end)

H.test("watch: your own auctions never trip a watch", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 300, 20 } }, { { 100, 50 } } } }), 0, "yours at 1c: not met")
    H.eq(FM.WatchOf(LEATHER).pr, 300, "the cheapest of others")
end)

H.test("watch: a watch met in the feed's data at login is reported once, a few seconds after the loading screen", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    FM.R().names[LEATHER] = "Heavy Leather"
    FM.WatchSave(LEATHER, { d = 250 }, env.clock - 7200)
    local mark = #env.printed
    -- the feed's import runs in PLAYER_LOGIN, under the loading screen
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 210, 3 } } } }, "api", 40 * 60), 1, "met in the feed's data")
    H.same(Since(env, mark), {}, "nothing during the loading screen")
    env.FireEvent("LOADING_SCREEN_DISABLED")
    FM.WatchFlush()
    H.same(Since(env, mark), {}, "nor right after it")
    env.clock = env.clock + 6
    env.FlushTimers()
    H.same(Since(env, mark), { "[FFM] Watchlist: Heavy Leather 2s 10c (drops to 2s 50c) (feed, 40 min ago)" }, "once, with the data's age")
    env.FlushTimers()
    FM.WatchFlush()
    H.eq(#Since(env, mark), 1, "only once")
end)

H.test("watch: in combat nothing is printed, the line comes after the fight", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    env.InCombatLockdown = function() return true end
    local mark = #env.printed
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 210, 3 } } } }), 1, "met")
    H.same(Since(env, mark), {}, "held back")
    env.InCombatLockdown = function() return false end
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(#Since(env, mark), 1, "after the fight")
end)

H.test("watch: a full search of the item checks its watch", function()
    local FM, env = Load()
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    local mark = #env.printed
    local hit = FM.WatchSearched(CLOTH, { { 85, 40 } }, env.clock)
    H.eq(hit ~= nil, true, "met")
    H.same(Since(env, mark), { "[FFM] Watchlist: Wool Cloth 85c (drops to 90c) (search)" }, "named a search")
    H.eq(FM.WatchSearched(SILK, { { 1, 1 } }, env.clock), nil, "an item without a watch: nothing")
end)

H.test("watch: data older than the last check changes nothing", function()
    local FM, env = Load()
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    FM.WatchSearched(CLOTH, { { 120, 40 } }, env.clock)
    H.eq(#Scan(FM, env, { [CLOTH] = { { { 85, 40 } } } }, "api", 600), 0, "a feed snapshot of before the search")
    H.eq(FM.WatchOf(CLOTH).pr, 120, "the search's price stays")
end)

H.test("watch: a paused watch is never met and silent; resumed, it notifies", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    FM.WatchSetPaused(LEATHER, true)
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 210, 3 } } } }), 0, "paused")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "paused", "its state")
    H.eq(FM.WatchOf(LEATHER).pr, 210, "its price stays current")
    FM.WatchSetPaused(LEATHER, false)
    H.eq(FM.WatchCheckNow(LEATHER, env.clock) ~= nil, true, "resumed: met at once")
end)

H.test("watch: with the chat line off the watch is met without a line", function()
    local FM, env = Load()
    FM.GetSettings().watchChat = false
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    local mark = #env.printed
    H.eq(#Scan(FM, env, { [LEATHER] = { { { 210, 3 } } } }), 1, "met")
    H.same(Since(env, mark), {}, "no line")
    H.eq(select(2, FM.WatchCount()), 1, "one met")
end)

H.test("watch: at most 100, a save needs a condition, a changed condition starts over", function()
    local FM, env = Load()
    H.same({ FM.WatchSave(LEATHER, {}, env.clock) }, { nil, "none" }, "no condition")
    for i = 1, 100 do H.eq(FM.WatchSave(tostring(10000 + i), { d = 100 }, env.clock), true, "watch " .. i) end
    H.same({ FM.WatchSave(LEATHER, { d = 100 }, env.clock) }, { nil, "limit" }, "the 101st")
    H.eq(FM.WatchSave("10001", { d = 200 }, env.clock), true, "an existing one can still change")
    FM.WatchRemove("10001")
    H.eq(FM.WatchSave(LEATHER, { d = 100 }, env.clock), true, "after a removal there is room")
    -- a met Drops to whose price is changed is not met any more
    FM.WatchRemove("10002")
    H.eq(FM.WatchSave(CLOTH, { d = 90 }, env.clock), true, "saved")
    FM.WatchSearched(CLOTH, { { 85, 40 } }, env.clock)
    H.eq(FM.WatchMetAt(FM.WatchOf(CLOTH)) ~= nil, true, "met")
    FM.WatchSave(CLOTH, { d = 80 }, env.clock)
    H.eq(FM.WatchMetAt(FM.WatchOf(CLOTH)), nil, "a new price starts over")
end)

H.test("watch: labels and states in words", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250, c = 10, cd = "down" }, env.clock)
    H.eq(Plain(FM.WatchLabel(FM.WatchOf(LEATHER))), "drops to 2s 50c, changes by 10% down", "all conditions named")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "not checked yet", "a new watch")
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    FM.WatchSearched(CLOTH, { { 105, 4 } }, env.clock)
    H.eq(FM.WatchState(FM.WatchOf(CLOTH), env.clock), "17% above", "how far from Drops to")
    FM.WatchSave(HAT, { u = 10800 }, env.clock)
    FM.WatchSearched(HAT, { { 10260, 1 } }, env.clock)
    H.eq(FM.WatchState(FM.WatchOf(HAT), env.clock), "5% below", "how far from Rises to")
    H.eq(Plain(FM.WatchLabel({ u = 10000, c = 5, cm = 250 })), "rises to 1g, changes by 5% and at least 2s 50c", "whole gold, the least amount")
    H.eq(FM.WatchSourceText("scan", env.clock - 3 * 3600, env.clock), "deep scan, 3 h ago", "an old scan names its age")
end)
