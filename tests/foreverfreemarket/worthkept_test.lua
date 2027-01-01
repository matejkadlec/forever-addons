-- ForeverFreeMarket scan/worth/: what you hold is read once per change of it (FRV-868). The logs are taken apart once (Logs.lua),
-- the last reading is kept while what it is made of stands (Now.lua), the Profit tab draws only what is new.
-- Rules:
--   * a kept answer is the one a new session makes of the same data: after a pass, a purchase, a change in the bags, a post, a
--     list of your auctions, a mail, a log cut at its cap, a corrected line, a learned name, and as time goes on
--   * asked again with nothing new, neither the logs nor the lots are gone through
--   * the gold is always the one you have now
--   * a reading that waits for a deposit is not made at all; one with a deposit still to come is not kept
--   * the Profit tab's panel draws again when a number or a label of it changed, and after it was hidden

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/Timing.lua", "scan/Ledger.lua", "scan/worth/",
    "scan/Characters.lua", "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua" }
local NOW = 1795100000
local CLOTH, BAG, CLOAK = "4338", "4499", "3719"
local NAMES = { [CLOTH] = "Mageweave Cloth", [BAG] = "Huge Brown Sack", [CLOAK] = "Hillman's Cloak" }

local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Copy(v) end
    return out
end

-- A session of the character "Ada"; like: another one whose data, bags, gold and clock it starts with
local function Session(like)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local w = { FM = FM, env = env, gold = like and like.gold or 100000, bags = Copy(like and like.bags or { [4338] = 40, [4499] = 3 }) }
    env.clock = like and like.env.clock or NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    env.GetMoney = function() return w.gold end
    env.ForeverMarketDB = like and Copy(like.env.ForeverMarketDB) or nil
    FM.InitializeSavedData()
    FM.loginAt = NOW - 3600
    FM.PerfSetIgnoreOwn(false)
    FM.Deposit = function(_, n) return n * 10 end
    local index
    -- (a new table with every change of the bags, as trade/sources/Owned.lua's)
    function w.Bags(id, n)
        w.bags[id] = n
        index = {}
        for key, units in pairs(w.bags) do index[key] = { all = units, free = units } end
    end
    w.Bags(4338, w.bags[4338])
    FM.BagIndex = function() return index end
    w.r = FM.R()
    -- how often the logs and the lots were gone through
    w.read, w.lots = 0, 0
    local split, lots = FM.Split, FM.LotsHeld
    FM.Split = function(...)
        w.read = w.read + 1
        return split(...)
    end
    FM.LotsHeld = function(...)
        w.lots = w.lots + 1
        return lots(...)
    end
    return w
end

local aids = 5000
-- (a second ago: the Profit tab counts what was bought in this very second with its next one)
local function Buy(w, t, key, n, total) t = t - 1; w.r.buys[#w.r.buys + 1] = string.format("%d,%s,%d,%d,Ada", t, key, n, total) end
local function Post(w, t, key, n, unit, duration)
    aids = aids + 7
    w.r.posts[#w.r.posts + 1] = table.concat({ w.FM.Stamp(t), "Ada", key, B(n), B(unit), tostring(duration), key == CLOTH and "c" or "i", B(aids) }, ",")
    return B(aids)
end
-- (sent two minutes ago, read one)
local function Mail(w, t, side, key, n, money)
    t = t - 120
    w.r.invoices[#w.r.invoices + 1] = table.concat({ w.FM.Stamp(t), "Ada", side, NAMES[key], "", B(n), B(money), B(money), B(10), B(5), w.FM.Stamp(t + 60) }, ",")
end
local function Event(w, t, kind, ...) t = t - 1; w.r.events[#w.r.events + 1] = table.concat({ w.FM.Stamp(t), "Ada", kind, ... }, ",") end
-- The list of your auctions: rows of { aid, key, qty, unit, status, left }
local function List(w, rows)
    local list = {}
    for i, a in ipairs(rows) do list[i] = table.concat({ a[1], a[2], B(a[3]), B(a[4]), a[5] or "a", B(a[6] or 7200) }, ":") end
    w.r.owned.Ada = { t = w.env.clock, q = w.env.clock, full = 1, v = 2, list = table.concat(list, ",") }
end

local function Filled()
    local w = Session()
    local r = w.r
    for key, name in pairs(NAMES) do r.names[key] = name end
    r.buys, r.posts, r.invoices, r.events, r.owned, r.sent, r.mailbox = {}, {}, {}, {}, {}, {}, {}
    for i = 1, 20 do
        local t = NOW - 6 * 86400 + i * 14400
        Buy(w, t, CLOTH, 10, 1000 + 37 * i)
        if i % 4 == 0 then
            Buy(w, t + 60, CLOAK, 1, 900 + i)
            Post(w, t + 1200, CLOAK, 1, 1500 + i, 2)
            Mail(w, t + 9000, "seller", CLOTH, 2, 260)
        end
    end
    Post(w, NOW - 4000, CLOTH, 20, 140, 3)
    return w
end

local function Told(FM, env)
    local out = { M.ValueText({ FM.WorthNow(true) }) }
    for _, who in ipairs({ "char", "all" }) do
        for _, mode in ipairs({ "day", "week" }) do
            local series = FM.PerfSeries(mode, env.clock, who)
            local parts = { mode, who, tostring(series.heldNow), tostring(series.goldNow), tostring(series.change) }
            for _, p in ipairs(series.periods) do
                parts[#parts + 1] = table.concat({ tostring(p.value), tostring(p.change), tostring(p.gold), tostring(p.held) }, "/")
            end
            out[#out + 1] = table.concat(parts, " ")
        end
    end
    return table.concat(out, "\n")
end

-- What the session says now is what a new one says of the same data. The Profit tab keeps its series until a log it reads
-- changes, also while a post runs out (as before FRV-868): a line in the gold log, which no reading of what you hold reads,
-- has it built again
local function Check(w, what)
    w.r.gold = w.r.gold or {}
    w.r.gold[#w.r.gold + 1] = "-"
    local new = Session(w)
    local mine, its = Told(w.FM, w.env), Told(new.FM, new.env)
    if mine == its then return end
    local at = 1
    while mine:byte(at) == its:byte(at) and mine:byte(at) do at = at + 1 end
    H.eq((mine:sub(math.max(at - 60, 1), at + 60):gsub("\n", " ")), (its:sub(math.max(at - 60, 1), at + 60):gsub("\n", " ")), what)
end

---------------------------------------------------------------- the reading

H.test("kept reading: asked again it goes through no log and no lots, and the gold is today's", function()
    local w = Filled()
    local first = { w.FM.WorthNow(true) }
    H.eq(first[2] > 0 and w.read > 0 and w.lots > 0, true, "(something is held)")
    w.read, w.lots = 0, 0
    w.gold = 123456
    local again = { w.FM.WorthNow(true) }
    H.same({ w.read, w.lots }, { 0, 0 }, "nothing gone through")
    H.same({ again[1], again[2], again[3], again[4], again[5] }, { 123456, first[2], first[3], first[4], first[5] }, "the gold is new")
    H.eq(again[6], first[6], "the same parts")
    H.eq(select("#", w.FM.WorthNow()) and select(6, w.FM.WorthNow()), nil, "parts only for who asks for them")
    w.FM.sources = { byKey = {}, crafts = {} } -- a pass read the recipes again
    w.FM.WorthNow(true)
    w.read, w.lots = 0, 0
    w.FM.sources = { byKey = {}, crafts = {} }
    w.FM.WorthNow(true)
    H.same({ w.read, w.lots }, { 0, 0 }, "a pass with the same recipes changes nothing")
end)

H.test("kept reading: every change of what it is made of is seen", function()
    local w = Filled()
    local r, FM = w.r, w.FM
    Check(w, "as it was")
    local function Step(what, fn)
        local before = Told(FM, w.env)
        fn()
        local changed = Told(FM, w.env) ~= before
        Check(w, what)
        H.eq(changed, true, what .. ": it changes the numbers")
    end
    Step("a purchase", function() Buy(w, NOW, CLOTH, 5, 5000) end)
    Step("the bags", function() w.Bags(4338, 12) end)
    Step("the gold", function() w.gold = 90000 end)
    local aid
    Step("a post", function() aid = Post(w, NOW, BAG, 1, 900, 3) end)
    Step("a list with a sold row", function() List(w, { { aid, BAG, 1, 900, "s", 0 } }) end)
    w.env.clock = NOW + 600
    Step("another list in its place, in the same second", function() r.owned.Ada.list = r.owned.Ada.list:gsub(":s:", ":a:") end)
    Step("the auction gone", function()
        r.owned.Ada = { t = NOW + 600, q = NOW + 600, full = 1, v = 2, list = "" }
        Event(w, NOW + 600, "osold", BAG, B(1), B(900), aid, FM.Stamp(NOW), "s", "1", "")
    end)
    Step("its mail", function() Mail(w, NOW + 600, "seller", BAG, 1, 900) end)
    Step("the mailbox", function() r.mailbox.Ada = FM.Stamp(NOW + 700) .. "|0|4338:7" end)
    Step("a mail from another character", function() r.sent.Ada = { FM.Stamp(NOW + 710) .. "|4338:9" } end)
    Step("the bank", function() r.bank = { Ada = FM.Stamp(NOW + 710) .. "|3719:2:2" } end)
    Step("the account bank", function() r.accountBank = FM.Stamp(NOW + 710) .. "|4338:30:30" end)
    Step("another character", function()
        r.bags = { Bea = FM.Stamp(NOW) .. "|4338:33:33" }
        FM.WorthOthersChanged()
    end)
    Step("the oldest lines cut at the cap", function() for _ = 1, 12 do table.remove(r.buys, 1) end end)
    Step("a line corrected in its middle", function()
        r.buys[3] = r.buys[3]:gsub("^(%d+,%d+,%d+),%d+", "%1,99999")
        FM.dataVersion = (FM.dataVersion or 0) + 1
    end)
    Step("time: the auctions are over", function() w.env.clock = NOW + 3 * 86400 end)
end)

H.test("kept reading: a random week of changes, each time as a new session reads it", function()
    math.randomseed(868)
    local w = Filled()
    local r, FM = w.r, w.FM
    local keys, running = { CLOTH, BAG, CLOAK }, {}
    local deeds = {
        function(key) Buy(w, w.env.clock, key, math.random(1, 9), math.random(100, 9000)) end,
        function(key) w.Bags(tonumber(key), math.random(0, 60)) end,
        function(key)
            local n, unit = math.random(1, 5), math.random(100, 3000)
            running[#running + 1] = { Post(w, w.env.clock, key, n, unit, math.random(1, 3)), key, n, unit }
        end,
        function() List(w, running) end,
        function()
            local a = running[1] and table.remove(running, math.random(#running))
            if not a then return end
            local kind = ({ "osold", "ogone", "ocancel" })[math.random(3)]
            Event(w, w.env.clock, kind, a[2], B(a[3]), B(a[4]), a[1], FM.Stamp(w.env.clock - 300), kind == "osold" and "s" or "", "1", "")
            List(w, running)
        end,
        function(key) Mail(w, w.env.clock, "seller", key, math.random(1, 3), math.random(100, 3000)) end,
        function(key) Event(w, w.env.clock, "mexpired", NAMES[key] .. " (2)") end,
        function() r.mailbox.Ada = FM.Stamp(w.env.clock) .. "|0|4338:" .. math.random(1, 9) end,
        function() table.remove(({ r.posts, r.invoices, r.buys })[math.random(3)], 1) end,
        function() FM.sources = { byKey = {}, crafts = {} } end,
        function() end,
    }
    for step = 1, 150 do
        w.env.clock = w.env.clock + ({ 0, 60, 900, 7200, 20000 })[math.random(5)]
        deeds[math.random(#deeds)](keys[math.random(3)])
        Check(w, "step " .. step)
    end
end)

H.test("kept reading: as time goes on alone, hour by hour, each time as a new session reads it", function()
    local w = Filled()
    -- a post of each length no list tells of, a list with a row that ends after 90 minutes, a sale on its way, a mail to you
    for duration = 1, 3 do Post(w, NOW - 600, CLOAK, 1, 2000 + duration, duration) end
    List(w, { { Post(w, NOW - 7200, BAG, 2, 900, 3), BAG, 2, 900, "a", 5400 }, { "zz9", CLOTH, 3, 150, "s", 0 } })
    w.r.owned.Ada.t, w.r.owned.Ada.q = NOW - 1200, NOW - 1200 -- (read before the three posts)
    Event(w, NOW - 300, "ogone", BAG, B(1), B(900), Post(w, NOW - 9000, BAG, 1, 900, 1), w.FM.Stamp(NOW - 900), "", "1", "")
    w.r.sent.Ada = { w.FM.Stamp(NOW - 29 * 86400) .. "|4338:9" }
    local answers, last = 0, nil
    for i = 0, 75 do
        w.env.clock = NOW + i * 3600
        Check(w, "after " .. i .. " hours")
        local held = select(2, w.FM.WorthNow())
        if held ~= last then answers, last = answers + 1, held end
    end
    H.eq(answers >= 5, true, "what ran out changed it " .. answers .. " times")
end)

H.test("kept reading: a name learned later tells whose mail it was", function()
    local w = Filled()
    w.r.names[BAG] = nil
    Post(w, NOW - 3000, BAG, 1, 900, 3)
    Mail(w, NOW - 2000, "seller", BAG, 1, 900)
    local before = select(2, w.FM.WorthNow())
    w.r.names[BAG] = NAMES[BAG]
    H.eq(select(2, w.FM.WorthNow()) ~= before, true, "its auction is over")
    Check(w, "as a new session")
end)

H.test("kept reading: none is made while a deposit waits, none kept with one still to come", function()
    local w = Filled()
    local FM = w.FM
    local waits, readings = true, 0
    FM.DepositsPending = function() return waits end
    local worth = FM.WorthNow
    FM.WorthNow = function(...)
        readings = readings + 1
        return worth(...)
    end
    FM.RecordWorth(true)
    H.eq(readings, 0, "it waits: nothing is read for nothing")
    worth()
    w.read = 0
    worth()
    H.eq(w.lots >= 4, true, "read again while the deposit is to come")
    waits = false
    worth()
    w.lots = 0
    worth()
    H.eq(w.lots, 0, "then kept")
end)

---------------------------------------------------------------- the panel of the Profit tab

H.test("Profit tab: drawn again only when a number or a label of it changed", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "ui/Chart.lua" })
    local draws, series = 0, nil
    local create = FM.CreateChart
    FM.CreateChart = function(...)
        local chart = create(...)
        chart.Draw = function() draws = draws + 1 end
        return chart
    end
    FM.PERF_MODE_ORDER, FM.PERF_MODES = { "day" }, { day = { label = "Daily" } } -- trade/Performance.lua's
    FM.GetSettings = function() return { perfMode = "day" } end
    -- a checkbox and the tooltips of the marketplace's window (ui/)
    FM.TextCheck = function(parent)
        local c = env.CreateFrame("CheckButton", nil, parent)
        c.label = parent:CreateFontString()
        return c
    end
    FM.TableTip, FM.TableTipHook, FM.FitTip = function() end, function() end, function() end
    FM.PerfWho, FM.PerfIgnoreOwn, FM.PerfView = function() return "char" end, function() return true end, function() return "realized" end
    FM.GuideWord = function(word) return { text = word, label = word } end
    FM.FitText = function(fs, text)
        fs:SetText(text)
        return 100
    end
    FM.PerfSeries = function() return series end
    local function Series(value, gold)
        return { change = value, live = true, char = "Ada", activity = true, ignoreOwn = true, heldNow = 500, goldNow = gold,
            periods = { { from = NOW - 86400, to = NOW, value = value, change = value } } }
    end
    FM.MenuFollow = FM.MenuFollow or function() end -- (ui/Filters.lua is not loaded here)
    local chunk = assert(loadfile("addons/ForeverFreeMarket/ui/Performance.lua"))
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    local function Show(on) FM.PerfShow(env.UIParent, on, { x = 0, y = 0, w = 900, h = 400, filterY = 0 }) end
    series = Series(100, 900)
    Show(true)
    H.eq(draws, 1, "drawn")
    series = Series(100, 900)
    Show(true)
    H.eq(draws, 1, "a pass's start and end: the same numbers, not again")
    series = Series(100, 901)
    Show(true)
    H.eq(draws, 2, "your gold changed")
    series = Series(120, 901)
    Show(true)
    H.eq(draws, 3, "a dot changed")
    Show(false)
    Show(true)
    H.eq(draws, 4, "after it was hidden")
end)
