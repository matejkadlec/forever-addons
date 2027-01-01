-- ForeverFreeMarket's Expected line (FRV-1128): trade/ExpectedLine.lua, the past of the Profit tab's Expected view.
-- Rules:
--   * a day gets the result of the goods put up for sale by then, whenever they sell: a unit counts from its first post,
--     with what it brought (after the cut, less its cost and the deposits lost on the way) or today's estimate
--   * goods put up before midnight and sold the next day at any price move no later dot
--   * the line falls only for a real loss (sold under cost, a lost deposit, goods used up), by exactly that, once
--   * a reading that misses goods moves no dot of the past: units are gone once every reading of 24 hours missed them
--     (R.missing); the first record takes what is missing as gone, but for items posted in the last 3 days
--   * the last dot is the Realized result plus the estimate, in every view

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Snapshot.lua", "scan/worth/",
    "scan/Characters.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua",
    "trade/Expected.lua" }
local HOUR, DAY = 3600, 86400
local DAY1 = os.time({ year = 2026, month = 11, day = 21, hour = 0 }) -- local midnight, a Saturday
local GLOVES, POTION, LEATHER = "15085", "13446", "4304"
local NAMES = { [GLOVES] = "Wicked Leather Gloves", [POTION] = "Major Healing Potion", [LEATHER] = "Thick Leather" }
local CLASS = { [GLOVES] = { 4, 2 }, [POTION] = { 0, 1 }, [LEATHER] = { 7, 6 } }

-- Ada (or first) at the moment clock; state.bags = { [key] = units } she holds right now; a deposit is 1s a unit
local function Session(clock, first, saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { bags = { ["6948"] = 1 } } -- a hearthstone: bags that read empty give no reading
    env.clock = clock
    env.ForeverMarketDB = saved
    env.UnitName = function() return first or "Ada" end
    env.UnitNameUnmodified = env.UnitName
    env.UnitGUID = function() return "G-" .. (first or "Ada") end
    env.GetMoney = function() return 100000 end
    env.C_Item = {
        GetItemMaxStackSizeByID = function(id) return CLASS[tostring(id)] and CLASS[tostring(id)][1] == 4 and 1 or 20 end,
        GetItemInfoInstant = function(id)
            local c = CLASS[tostring(id)]
            if not c then return nil end
            return id, "", "", "", 0, c[1], c[2]
        end,
    }
    FM.InitializeSavedData()
    FM.Deposit = function(_, n) return n * 100 end
    FM.FairPrice = function() return 100 end
    FM.SellShare = function() return 0.5, {} end
    FM.BagIndex = function()
        local index = {}
        for key, n in pairs(state.bags) do index[tonumber(key)] = { all = n, free = n } end
        return index
    end
    local r = FM.R()
    for key, name in pairs(NAMES) do r.names[key] = name end
    return FM, env, state, r
end

local function Buy(r, t, key, qty, total, who)
    r.buys = r.buys or {}
    r.buys[#r.buys + 1] = string.format("%d,%s,%d,%d,%s", t, key, qty, total, who or "Ada")
end

-- qty auctions of one unit each for 8 hours (2) or 24 (3)
local function Post(FM, r, t, key, qty, unit, duration, who)
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), who or "Ada", key, B(qty), B(unit), tostring(duration or 2), "i", "" }, ",")
end

-- A sale's mail: the money, the deposit back (1s a unit), the 5% cut
local function Sale(FM, r, key, qty, money, sent, who)
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(sent), who or "Ada", "seller", NAMES[key], "", B(qty), B(money),
        B(money), B(qty * 100), B(math.floor(money * 0.05 + 0.5)), FM.Stamp(sent + 60) }, ",")
end

-- The Expected view's numbers by the day of November (days and all), read right now
local function Line(FM, env, who, own, mode)
    local series = FM.PerfSeries(mode or "day", env.clock, who or "Ada", own or false)
    local v = FM.PerfExpectedValues(series, who or "Ada", own or false, env.clock)
    local at = {}
    for i, p in ipairs(series.periods) do
        at[tonumber(os.date("%d", p.from))] = { value = v.values[i], change = v.changes[i], sold = v.sold[i], later = v.later[i],
            still = v.gains[i], units = v.units[i] }
    end
    return at, v, series
end

local function Near(a, b, what)
    H.eq(type(a) == "number" and math.abs(a - b) < 0.01, true, string.format("%s: %s against %s", what, tostring(a), tostring(b)))
end

---------------------------------------------------------------- a day counts what its goods brought

H.test("expected line: put up before midnight, sold the next day: the whole result on the first day, no fall", function()
    local FM, env, _, r = Session(DAY1 + 3 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 23 * HOUR, GLOVES, 1, 10000)
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + DAY + 3 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, 3500, "1g after the cut less 60s")
    Near(at[21].later, 3500, "it sold later")
    Near(at[21].sold, 0, "nothing sold by then")
    Near(at[22].change, 0, "the day of the sale")
    Near(at[22].sold, 3500, "sold by then")
    Near(at[22].later, 0, "nothing later")
    Near(at[24].value, 3500, "the last dot")
end)

H.test("expected line: goods sold on the day of their post, bought or held earlier, count on that day", function()
    local FM, env, _, r = Session(DAY1 + 3 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 2, 12000)
    Post(FM, r, DAY1 + 2 * DAY + 9 * HOUR, GLOVES, 2, 10000)
    Sale(FM, r, GLOVES, 2, 20000, DAY1 + 2 * DAY + 11 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, 0, "bought, not put up")
    Near(at[22].value, 0, "held")
    Near(at[23].change, 7000, "put up and sold")
end)

H.test("expected line: still for sale counts with today's estimate on the day first put up; the tooltip counts it", function()
    local FM, env, state, r = Session(DAY1 + 2 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 3, 18000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 2, 10000)
    state.bags[GLOVES] = 3 -- two came back unsold and wait, one was never put up
    local at, v = Line(FM, env)
    H.eq(v.gains[#v.gains] > 0, true, "an estimate")
    H.eq(at[21].units, 2, "2 items of the day are still for sale")
    H.eq(at[22].units, 0, "none of the next day")
    -- the estimate is of 3 units (the item was posted), 2 of them known by their post
    Near(at[21].still, v.gains[#v.gains] * 2 / 3, "their part of it")
    Near(at[22].change, 0, "no change the next day")
    Near(at[21].sold, -200, "the auctions ended that evening: their deposits")
    Near(at[21].later, 0, "nothing sold later")
end)

H.test("expected line: an item put up three times counts on the day of its first post, its lost deposits with it", function()
    local FM, env, _, r = Session(DAY1 + 4 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    for day = 0, 2 do Post(FM, r, DAY1 + day * DAY + 10 * HOUR, GLOVES, 1, 10000) end
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 2 * DAY + 12 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, 3500 - 200, "the sale less two lost deposits, on the first day")
    for day = 22, 25 do Near(at[day].change, 0, "the " .. day .. "th") end
end)

H.test("expected line: put up again after more than 7 days, or by another purchase, it counts anew", function()
    local FM, env, _, r = Session(DAY1 + 11 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 1, 10000)
    Post(FM, r, DAY1 + 9 * DAY + 10 * HOUR, GLOVES, 1, 10000) -- the 30th
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 9 * DAY + 12 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, -100, "the first post lost its deposit")
    Near(at[30].change, 3500, "the second one is a new start")
end)

H.test("expected line: a cancelled auction put up again keeps its day", function()
    local FM, env, _, r = Session(DAY1 + 3 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 20 * HOUR, GLOVES, 1, 10000, 3)
    r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + DAY + 9 * HOUR), "Ada", "ocancel", GLOVES, B(1), B(10000), "77",
        FM.Stamp(DAY1 + DAY + 9 * HOUR) }, ",")
    Post(FM, r, DAY1 + DAY + 10 * HOUR, GLOVES, 1, 9000, 3) -- while the first one would still run
    Sale(FM, r, GLOVES, 1, 9000, DAY1 + DAY + 12 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, 9000 * 0.95 - 6000 - 100, "the sale and the lost deposit on the first day")
    Near(at[22].change, 0, "nothing on the day it was put up again")
end)

-- A counted reading at t with the goods in the bags (one pair of gloves, or units of key), as before their first post
local function ReadAt(FM, env, state, t, key, units)
    key = key or GLOVES
    local clock = env.clock
    env.clock, state.bags[key] = t, units or 1
    FM.R().mailbox.Ada = FM.Stamp(t - HOUR) .. "|0|"
    FM.RecordWorth(true)
    env.clock, state.bags[key] = clock, nil
end

-- A look at one auction whose sale's mail came after its end, then the next pair of gloves (bought on the 22nd)
local function LateMail(sold)
    local FM, env, state, r = Session(DAY1 + DAY + 16 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 1, 10000) -- until 18:00
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 18.5 * HOUR)
    Buy(r, DAY1 + DAY + 8 * HOUR, GLOVES, 1, 5000)
    Post(FM, r, DAY1 + DAY + 10 * HOUR, GLOVES, 1, 10000)
    if sold then Sale(FM, r, GLOVES, 1, 10000, DAY1 + DAY + 12 * HOUR) end
    local at, v = Line(FM, env)
    return at, v, state
end

H.test("expected line: a sale's mail sent after the auction's end is that auction's, not the next one's", function()
    local at = LateMail(true)
    Near(at[21].value, 3500, "the first pair")
    Near(at[22].change, 4500, "the second pair on its own day")
    local running, v = LateMail(false)
    Near(running[21].value, 3500, "the first pair, the second still for sale")
    Near(running[21].still, 0, "none of the estimate on the first day")
    H.eq(running[22].units, 1, "the second pair counts on its day")
    Near(running[22].change, v.gains[#v.gains], "with its estimate")
end)

-- Gloves whose first auction (10000, until 23:45) ran out, up again at 00:05 for again, their sale's mail at 00:30
local function RelistedAtMidnight(money, again)
    local FM, env, _, r = Session(DAY1 + 3 * DAY + 16 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 15.75 * HOUR, GLOVES, 1, 10000)
    Post(FM, r, DAY1 + DAY + 300, GLOVES, 1, again)
    Sale(FM, r, GLOVES, 1, money, DAY1 + DAY + 1800)
    Buy(r, DAY1 + 3 * DAY + 8 * HOUR, GLOVES, 1, 5000)
    Post(FM, r, DAY1 + 3 * DAY + 9 * HOUR, GLOVES, 1, 10000)
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 3 * DAY + 12 * HOUR)
    return Line(FM, env)
end

H.test("expected line: relisted at another price and sold right after the first auction's end: still the first post's day", function()
    local at = RelistedAtMidnight(9000, 9000)
    Near(at[21].value, 9000 * 0.95 - 6000 - 100, "the sale and the first auction's deposit")
    Near(at[22].change, 0, "nothing on the day it was put up again")
    Near(at[24].change, 4500, "the next pair on its own day")
end)

H.test("expected line: cancelled, run out at another price, sold right after at the first price: the first post's day", function()
    local FM, env, _, r = Session(DAY1 + 3 * DAY + 16 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 15.8 * HOUR, GLOVES, 1, 10000)
    r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + 16 * HOUR), "Ada", "ocancel", GLOVES, B(1), B(10000), "77",
        FM.Stamp(DAY1 + 16 * HOUR) }, ",")
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(DAY1 + 16.1 * HOUR), "Ada", GLOVES, B(1), B(9000), "2", "i", "" }, ",")
    Post(FM, r, DAY1 + 24.2 * HOUR, GLOVES, 1, 10000)
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 24.5 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, 3500 - 200, "the result, less two lost deposits")
    Near(at[22].change, 0, "nothing on the day of the last post")
end)

H.test("expected line: cancelled, run out and sold the next day at the price it ran out at: the first post's day", function()
    for _, money in ipairs({ 9000, 8500 }) do -- the last posts' price, a bid
        local FM, env, _, r = Session(DAY1 + 3 * DAY + 16 * HOUR)
        Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
        Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 1, 10000, 3)
        r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + 11 * HOUR), "Ada", "ocancel", GLOVES, B(1), B(10000), "77",
            FM.Stamp(DAY1 + 11 * HOUR) }, ",")
        Post(FM, r, DAY1 + 11 * HOUR + 300, GLOVES, 1, 9000)
        Post(FM, r, DAY1 + DAY + 8 * HOUR, GLOVES, 1, 9000)
        Sale(FM, r, GLOVES, 1, money, DAY1 + DAY + 9 * HOUR)
        Buy(r, DAY1 + 3 * DAY + 8 * HOUR, GLOVES, 1, 5000)
        Post(FM, r, DAY1 + 3 * DAY + 9 * HOUR, GLOVES, 1, 10000)
        Sale(FM, r, GLOVES, 1, 10000, DAY1 + 3 * DAY + 12 * HOUR)
        local at = Line(FM, env)
        Near(at[21].value, money * 0.95 - 6000 - 200, money .. ": the result, less two lost deposits")
        Near(at[22].change, 0, money .. ": nothing on the day of the last post")
        Near(at[24].change, 4500, money .. ": the next pair on its own day")
    end
end)

-- Leather cancelled at 1000 and sold in a 2 hour auction at 900, its mail read at 23:30; the next leather up at the hour of
-- the 21st's midnight at price, sold or not
local function LeatherReadLate(hour, price, sold)
    local FM, env, state, r = Session(DAY1 + DAY + 14 * HOUR)
    local function Up(t, unit, duration)
        r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), "Ada", LEATHER, B(5), B(unit), duration, "c", "" }, ",")
    end
    Buy(r, DAY1 + 8 * HOUR, LEATHER, 5, 2000)
    Up(DAY1 + 18 * HOUR, 1000, "2")
    r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + 19 * HOUR), "Ada", "ocancel", LEATHER, B(5), B(1000), "77",
        FM.Stamp(DAY1 + 19 * HOUR) }, ",")
    Up(DAY1 + 19 * HOUR + 300, 900, "1")
    Sale(FM, r, LEATHER, 5, 4500, DAY1 + 23.5 * HOUR)
    Buy(r, DAY1 + (hour < 24 and 23 or 32) * HOUR, LEATHER, 5, 2000)
    Up(DAY1 + hour * HOUR, price, hour < 24 and "3" or "2")
    if sold then Sale(FM, r, LEATHER, 5, 5 * price, DAY1 + 36 * HOUR) end
    return Line(FM, env)
end

H.test("expected line: a commodity sold in a short auction, its mail read hours later: the next goods count on their day", function()
    local at = LeatherReadLate(33, 900, true)
    Near(at[21].value, 4500 * 0.95 - 2000 - 500, "the first five, less the cancelled deposit")
    Near(at[22].change, 4500 * 0.95 - 2000, "the next five on their own day")
    at = LeatherReadLate(33, 900, false)
    Near(at[21].still, 0, "still for sale: none of it on the first day")
    H.eq(at[22].units, 5, "the next five are for sale")
    -- put up before the mail was read, at another price
    at = LeatherReadLate(23.2, 950, false)
    H.eq(at[21].units, 5, "both on the 21st: the next five are still for sale")
end)

H.test("expected line: of two auctions side by side the price tells which one sold", function()
    local FM, env, _, r = Session(DAY1 + 3 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Buy(r, DAY1 + DAY + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 20 * HOUR, GLOVES, 1, 9000, 3) -- sold last
    Post(FM, r, DAY1 + DAY + 9 * HOUR, GLOVES, 1, 12000)
    Sale(FM, r, GLOVES, 1, 12000, DAY1 + DAY + 12 * HOUR)
    Sale(FM, r, GLOVES, 1, 9000, DAY1 + DAY + 19 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, 9000 * 0.95 - 6000, "the first auction's own price")
    Near(at[22].change, 12000 * 0.95 - 6000, "the second one's")
end)

H.test("expected line: a cancel takes the auction of its ID, else the one at its price", function()
    for _, id in ipairs({ "a2", "" }) do
        local FM, env, state, r = Session(DAY1 + 3 * DAY + 12 * HOUR)
        state.bags[GLOVES] = 1 -- the cancelled one, back
        Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
        Buy(r, DAY1 + DAY + 8 * HOUR, GLOVES, 1, 6000)
        for i, up in ipairs({ { DAY1 + 20 * HOUR, 9000 }, { DAY1 + DAY + 9 * HOUR, id == "" and 12000 or 9000 } }) do
            r.posts[#r.posts + 1] = table.concat({ FM.Stamp(up[1]), "Ada", GLOVES, B(1), B(up[2]), "3", "i", "a" .. i }, ",")
        end
        r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + DAY + 10 * HOUR), "Ada", "ocancel", GLOVES, B(1),
            B(id == "" and 12000 or 9000), id, FM.Stamp(DAY1 + DAY + 10 * HOUR) }, ",")
        Sale(FM, r, GLOVES, 1, 9000, DAY1 + DAY + 12 * HOUR)
        local at = Line(FM, env)
        Near(at[21].value, 9000 * 0.95 - 6000, "the first one sold")
        Near(at[22].change < 0 and at[22].change or -100, -100, "the second one's deposit is lost")
    end
end)

H.test("expected line: goods put up at the same price before the mail of the last ones is read count on their own day", function()
    local function Next(before, price, sold)
        local FM, env, state, r = Session(DAY1 + DAY + 14 * HOUR)
        state.bags[LEATHER] = not sold and 5 or nil -- back unsold
        local function Up(t, unit) r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), "Ada", LEATHER, B(5), B(unit), "2", "c", "" }, ",") end
        for i = 1, before do
            Buy(r, DAY1 + (8 + i) * HOUR, LEATHER, 5, 2000)
            Up(DAY1 + 15 * HOUR + i * 600, 900)
        end
        Buy(r, DAY1 + 23.5 * HOUR, LEATHER, 5, 2000)
        Up(DAY1 + 24 * HOUR + 600, price)
        for _ = 1, before do Sale(FM, r, LEATHER, 5, 4500, DAY1 + 24.5 * HOUR) end
        if sold then Sale(FM, r, LEATHER, 5, 5 * price, DAY1 + 36 * HOUR) end
        return Line(FM, env)
    end
    local at = Next(1, 900, true)
    Near(at[21].value, 2275, "the first five")
    Near(at[22].change, 2275, "the next five, sold")
    at = Next(1, 900, false)
    Near(at[21].value, 2275, "the first five, the next ones not sold yet")
    H.eq(at[22].units, 5, "they are for sale")
    at = Next(2, 950, true)
    Near(at[21].value, 4550, "two auctions side by side at one price")
    Near(at[22].change, 2512, "the next five at another one, the cut rounded up")
end)

-- Two pairs, up on the 21st at 20:00 and on the 22nd at 09:00 for 24 hours each: the second one sells at 12:00
local function NewerSellsFirst(clock)
    local FM, env, state, r = Session(clock)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 2, 12000)
    Post(FM, r, DAY1 + 20 * HOUR, GLOVES, 1, 9000, 3)
    Post(FM, r, DAY1 + DAY + 9 * HOUR, GLOVES, 1, 8000, 3)
    Sale(FM, r, GLOVES, 1, 8000, DAY1 + DAY + 12 * HOUR)
    if clock > DAY1 + DAY + 20 * HOUR then state.bags[GLOVES] = 1 end -- the first one came back
    return Line(FM, env)
end

H.test("expected line: a newer auction sells while an older one runs: the older one's deposit is not lost", function()
    local at, v = NewerSellsFirst(DAY1 + DAY + 14 * HOUR)
    Near(at[21].sold + at[21].later, 0, "the older one still runs: nothing lost")
    H.eq(at[21].units, 1, "it is for sale")
    Near(at[21].still, v.gains[#v.gains], "with the estimate")
    Near(at[22].change, 8000 * 0.95 - 6000, "the newer one's result on its day")
    at = NewerSellsFirst(DAY1 + 2 * DAY + 14 * HOUR)
    Near(at[21].sold + at[21].later, -100, "ended unsold: its deposit, once")
    Near(at[22].change - at[22].still + at[21].still, 8000 * 0.95 - 6000, "nothing of it on the next day")
    Near(at[23].change - at[23].still + at[22].still, 0, "nor on the one after")
end)

-- Five leather up on the 21st at 10:00 for 8 hours, five at the same price on the 22nd at 09:00, a sale's mail read at
-- 09:10. back: the first five came back unsold and are the ones put up again; lost: the log dropped that mail since
local function LeatherMailNextDay(back, lost)
    local FM, env, state, r = Session(DAY1 + DAY + 14 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, LEATHER, 5, 2000)
    ReadAt(FM, env, state, DAY1 + 9 * HOUR, LEATHER, 5) -- the Realized result goes by the readings, not by the logs' book
    r.mailbox.Ada = FM.Stamp(DAY1 + DAY + 9 * HOUR + 600) .. "|0|"
    if not back then Buy(r, DAY1 + DAY + 8 * HOUR, LEATHER, 5, 2000) end
    for _, t in ipairs({ DAY1 + 10 * HOUR, DAY1 + DAY + 9 * HOUR }) do
        r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), "Ada", LEATHER, B(5), B(900), "2", "c", "" }, ",")
    end
    if lost then
        r.eventsKept = { FM.Stamp(DAY1 + DAY + 8 * HOUR) .. ",Ada,mexpired," .. NAMES[GLOVES] }
    elseif back then
        r.events[#r.events + 1] = FM.Stamp(DAY1 + 18 * HOUR) .. ",Ada,mexpired," .. NAMES[LEATHER] .. " (5)"
    end
    Sale(FM, r, LEATHER, 5, 4500, DAY1 + DAY + 9 * HOUR + 600)
    return Line(FM, env)
end

H.test("expected line: a commodity's mail read after the next goods went up: the ended auction's, unless its goods came back", function()
    local at, v = LeatherMailNextDay()
    Near(at[21].value, 4500 * 0.95 - 2000, "the first five sold")
    Near(at[21].still, 0, "none of the estimate on their day")
    H.eq(at[22].units, 5, "the next five are for sale")
    Near(at[22].change, v.gains[#v.gains], "with their estimate")
    for _, lost in ipairs({ false, true }) do
        at = LeatherMailNextDay(true, lost)
        local what = lost and "the mail is not in the log: " or "an expired mail: "
        Near(at[21].value, 4500 * 0.95 - 2000 - 500, what .. "the sale and the first auction's deposit on the first day")
        -- without the mail the reading of right now takes the second auction for running: the last dot goes by it
        if not lost then Near(at[22].change, 0, what .. "nothing on the day it was put up again") end
    end
end)

H.test("expected line: an expired mail goes to the auction no sale was of, whichever stands first", function()
    -- two stacks up for 8 hours, minutes apart at most: the one at 900 sells, the one at 950 comes back, the sale's mail is
    -- read the next day; the expired mail's time is not exact
    -- next = the one that came back is up again at 900 the next morning, before that mail is read: it still runs, or expired too
    local cases = {}
    for _, c in ipairs({ { 900, 950, 0, 0 }, { 950, 900, 0, 0 }, { 900, 950, 5, -4 }, { 950, 900, 5, 6 } }) do
        for _, again in ipairs({ "", "runs", "expired" }) do cases[#cases + 1] = { c[1], c[2], c[3], c[4], next = again } end
    end
    for _, case in ipairs(cases) do
        local FM, env, state, r = Session(DAY1 + DAY + (case.next == "expired" and 20 or 14) * HOUR)
        local mail = DAY1 + DAY + 9 * HOUR
        Buy(r, DAY1 + 8 * HOUR, LEATHER, 10, 4000)
        ReadAt(FM, env, state, DAY1 + 9 * HOUR, LEATHER, 10)
        state.bags[LEATHER] = case.next ~= "runs" and 5 or nil
        r.mailbox.Ada = FM.Stamp(mail) .. "|0|"
        for i = 1, 2 do
            r.posts[#r.posts + 1] = table.concat({ FM.Stamp(DAY1 + 10 * HOUR + (i - 1) * case[3] * 60), "Ada", LEATHER, B(5),
                B(case[i]), "2", "c", "" }, ",")
        end
        r.events[#r.events + 1] = FM.Stamp(DAY1 + 18 * HOUR + case[4] * 60) .. ",Ada,mexpired," .. NAMES[LEATHER] .. " (5)"
        local lost = 500
        if case.next ~= "" then
            r.posts[#r.posts + 1] = table.concat({ FM.Stamp(mail - 600), "Ada", LEATHER, B(5), B(900), "2", "c", "" }, ",")
        end
        if case.next == "expired" then
            r.events[#r.events + 1] = FM.Stamp(mail - 600 + 8 * HOUR) .. ",Ada,mexpired," .. NAMES[LEATHER] .. " (5)"
            lost = 1000
        end
        Sale(FM, r, LEATHER, 5, 4500, mail)
        local at = Line(FM, env)
        local what = string.format("%d first, %d minutes apart, the next one %s: ", case[1], case[3], case.next)
        Near(at[21].sold + at[21].later, 4500 * 0.95 - 2000 - lost, what .. "the sale and the lost deposits on their day")
        H.eq(at[21].units, 5, what .. "the other one's goods are for sale")
        Near(at[22].change - at[22].still + at[21].still, 0, what .. "nothing on the day the mail was read")
    end
end)

H.test("expected line: an expired mail spares a sold auction whose mail came before its end, while a later one runs", function()
    -- 24 hours each: 900 and 950 up on the 21st at 20:00, the next at 900 on the 22nd at 09:00; the first at 900 sells, its
    -- mail of 12:00; the one at 950 expires at 20:00; looked at at 21:00
    for _, kind in ipairs({ "c", "i" }) do
        for _, case in ipairs({ { 900, 950, 0, 0 }, { 950, 900, 0, 0 }, { 900, 950, 5, -4 }, { 950, 900, 5, 6 } }) do
            local key, qty = kind == "c" and LEATHER or GLOVES, kind == "c" and 5 or 1
            local FM, env, state, r = Session(DAY1 + DAY + 21 * HOUR)
            Buy(r, DAY1 + 8 * HOUR, key, 3 * qty, 1200 * qty)
            ReadAt(FM, env, state, DAY1 + 9 * HOUR, key, 3 * qty)
            state.bags[key] = qty
            r.mailbox.Ada = FM.Stamp(DAY1 + DAY + 20.5 * HOUR) .. "|0|"
            local function Up(t, unit)
                r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), "Ada", key, B(qty), B(unit), "3", kind, "" }, ",")
            end
            for i = 1, 2 do Up(DAY1 + 20 * HOUR + (i - 1) * case[3] * 60, case[i]) end
            Up(DAY1 + DAY + 9 * HOUR, 900)
            r.events[#r.events + 1] = FM.Stamp(DAY1 + DAY + 20 * HOUR + case[4] * 60) .. ",Ada,mexpired," .. NAMES[key]
                .. (qty > 1 and " (5)" or "")
            Sale(FM, r, key, qty, 900 * qty, DAY1 + DAY + 12 * HOUR)
            local at = Line(FM, env)
            local what = string.format("%s, %d first, %d minutes apart: ", kind, case[1], case[3])
            Near(at[21].sold + at[21].later, 900 * qty * 0.95 - 400 * qty - 100 * qty, what .. "the sale and one lost deposit")
            H.eq(at[21].units, qty, what .. "the one that came back is for sale")
            H.eq(at[22].units, qty, what .. "the next one runs")
        end
    end
end)

H.test("expected line: an auction sold by a bid, its mail after the end, keeps its sale", function()
    local FM, env, _, r = Session(DAY1 + DAY + 16 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 1, 10000)
    Sale(FM, r, GLOVES, 1, 8000, DAY1 + 18.5 * HOUR)
    Buy(r, DAY1 + DAY + 8 * HOUR, GLOVES, 1, 5000)
    Post(FM, r, DAY1 + DAY + 10 * HOUR, GLOVES, 1, 10000)
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + DAY + 12 * HOUR)
    local at = Line(FM, env)
    Near(at[21].value, 1600, "the bid less its cost")
    Near(at[22].change, 4500, "the next pair on its own day")
end)

H.test("expected line: a sold auction whose mail is not read moves no day by its deposit", function()
    local FM, env, state, r = Session(DAY1 + DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    ReadAt(FM, env, state, DAY1 + 9 * HOUR)
    Post(FM, r, DAY1 + 20 * HOUR, GLOVES, 1, 10000, 3) -- would run until the 22nd, 20:00
    -- the list saw it sold at 11:00; the money and its deposit are on their way
    r.mailbox.Ada = FM.Stamp(DAY1 + 21 * HOUR) .. "|0|"
    r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + DAY + 11 * HOUR), "Ada", "osold", GLOVES, B(1), B(10000), "77",
        FM.Stamp(DAY1 + 20 * HOUR), "s", B(1), FM.Stamp(DAY1 + DAY + 12 * HOUR) }, ",")
    local at, _, series = Line(FM, env)
    H.eq(#series.liveParts.own.sold, 1, "its money is on its way")
    Near(at[22].value, 3500, "right now")
    Near(at[21].value, 3500, "the day it was put up")
    Near(at[22].change, 0, "no fall")
end)

H.test("expected line: a cancelled auction's deposit is lost on the day of the first post, before its end too", function()
    local FM, env, state, r = Session(DAY1 + DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    ReadAt(FM, env, state, DAY1 + 9 * HOUR)
    Post(FM, r, DAY1 + 20 * HOUR, GLOVES, 1, 10000, 3)
    r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + DAY + 9 * HOUR), "Ada", "ocancel", GLOVES, B(1), B(10000), "77",
        FM.Stamp(DAY1 + DAY + 9 * HOUR) }, ",")
    r.mailbox.Ada = FM.Stamp(DAY1 + DAY + 10 * HOUR) .. "|0|"
    state.bags[GLOVES] = 1
    local at, v, series = Line(FM, env)
    Near(at[21].value, -100 + v.gains[#v.gains], "the lost deposit and the estimate")
    Near(at[22].change, 0, "nothing today")
end)

H.test("expected line: a commodity's sale read a day after its auction's end counts on the day it was put up", function()
    local FM, env, state, r = Session(DAY1 + 2 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, LEATHER, 10, 4000)
    state.bags[LEATHER] = 5 -- the second post's, back unsold
    -- two posts at different prices; the mail (the minute it was read) is the first one's, by its price
    for i, unit in ipairs({ 1000, 1500 }) do
        r.posts[#r.posts + 1] = table.concat({ FM.Stamp(DAY1 + (i == 1 and 10 or 34) * HOUR), "Ada", LEATHER, B(5), B(unit), "2", "c",
            "" }, ",")
    end
    Sale(FM, r, LEATHER, 5, 5000, DAY1 + 2 * DAY + 9 * HOUR)
    local at = Line(FM, env)
    Near(at[21].sold + at[21].later, 5000 * 0.95 - 2000, "the first day has the whole result")
    H.eq(at[23].change >= 0, true, "nothing on the day it was read")
end)

---------------------------------------------------------------- what makes it fall

H.test("expected line: sold under cost and a lost deposit fall by exactly that, once", function()
    local FM, env, _, r = Session(DAY1 + 4 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + DAY + 10 * HOUR, GLOVES, 1, 4000, 3)
    Sale(FM, r, GLOVES, 1, 4000, DAY1 + 2 * DAY + 1 * HOUR)
    Buy(r, DAY1 + 3 * DAY + 8 * HOUR, LEATHER, 1, 500)
    Post(FM, r, DAY1 + 3 * DAY + 9 * HOUR, LEATHER, 1, 1000)
    Sale(FM, r, LEATHER, 1, 1000, DAY1 + 3 * DAY + 10 * HOUR)
    local at = Line(FM, env)
    Near(at[21].change, 0, "bought")
    Near(at[22].change, 4000 * 0.95 - 6000, "put up: the loss of its sale")
    Near(at[23].change, 0, "sold: nothing more")
    Near(at[24].change, 450, "another item's gain")
    Near(at[25].change, 0, "nothing after")
end)

H.test("expected line: goods used up fall by their cost once, evenly until they were found gone", function()
    local FM, env, _, r = Session(DAY1 + 4 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 12 * HOUR, POTION, 10, 4000)
    r.heldBase = { Ada = FM.Stamp(DAY1 + HOUR) .. "|", ["*"] = FM.Stamp(DAY1 + HOUR) .. "|" }
    r.heldRule = FM.HELD_RULE
    -- found gone at the 23rd, 12:00: 48 hours after they were bought
    r.missing = { Ada = FM.Stamp(env.clock) .. "|" .. POTION .. "=" .. B(10) .. "@" .. FM.Stamp(DAY1 + 2 * DAY + 12 * HOUR) .. ":0:" }
    local at, v = Line(FM, env)
    Near(at[21].change, -1000, "12 of 48 hours")
    Near(at[22].change, -2000, "a whole day")
    Near(at[23].change, -1000, "the rest")
    Near(at[24].change, 0, "nothing more")
    Near(v.change, -4000, "their cost, once")
end)

H.test("expected line: goods found gone in several rounds are lost each until its own moment", function()
    local FM, env, _, r = Session(DAY1 + 6 * DAY + 12 * HOUR)
    Buy(r, DAY1, POTION, 10, 4000)
    Buy(r, DAY1 + 4 * DAY, POTION, 5, 2000)
    r.heldBase = { Ada = FM.Stamp(DAY1 - HOUR) .. "|", ["*"] = FM.Stamp(DAY1 - HOUR) .. "|" }
    r.heldRule = FM.HELD_RULE
    r.missing = { Ada = FM.Stamp(env.clock) .. "|" .. POTION .. "=" .. B(10) .. "@" .. FM.Stamp(DAY1 + DAY) .. "." .. B(5) .. "@"
        .. FM.Stamp(DAY1 + 5 * DAY) .. ":0:" }
    local at = Line(FM, env)
    Near(at[21].change, -4000, "the first ten: gone within the day")
    for day = 22, 24 do Near(at[day].change, 0, "the " .. day .. ": nothing of them") end
    Near(at[25].change, -2000, "the five of the 25th")
    Near(at[26].change, 0, "nothing after")
end)

---------------------------------------------------------------- a reading moves nothing

H.test("expected line: a reading that misses goods moves no dot of the past", function()
    local FM, env, state, r = Session(DAY1 + 2 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 2, 12000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 1, 10000)
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 12 * HOUR)
    Buy(r, DAY1 + 9 * HOUR, LEATHER, 20, 8000)
    state.bags[GLOVES], state.bags[LEATHER] = 1, 20
    FM.RecordWorth(true)
    local good = Line(FM, env)
    -- an hour later the leather and the gloves are not found, as while a list is loading
    env.clock = env.clock + HOUR
    state.bags[GLOVES], state.bags[LEATHER] = nil, nil
    FM.RecordWorth(true)
    local bad = Line(FM, env)
    for day = 21, 22 do Near(bad[day].change, good[day].change, "the " .. day .. "st/nd") end
    H.eq(bad[23].value < good[23].value, true, "only the last dot is what you have right now")
    -- and the next reading finds them again
    env.clock = env.clock + HOUR
    state.bags[GLOVES], state.bags[LEATHER] = 1, 20
    FM.RecordWorth(true)
    local again = Line(FM, env)
    for day = 21, 23 do Near(again[day].value, good[day].value, "found again, the " .. day) end
end)

---------------------------------------------------------------- the last dot, the views

H.test("expected line: the last dot is the Realized result plus the estimate in every view, the parts add up", function()
    local FM, env, state, r = Session(DAY1 + 9 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 3, 18000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 3, 10000)
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 12 * HOUR)
    Post(FM, r, DAY1 + 8 * DAY + 10 * HOUR, GLOVES, 2, 9000)
    Buy(r, DAY1 + 8 * DAY, POTION, 5, 2000)
    Buy(r, DAY1 + 8 * DAY + HOUR, GLOVES, 1, 5000, "Bee")
    state.bags[GLOVES], state.bags[POTION] = 2, 1
    FM.RecordWorth(true)
    for _, mode in ipairs({ "day", "week", "month" }) do
        for _, who in ipairs({ "Ada", "*", "Bee" }) do
            for _, own in ipairs({ false, true }) do
                local what = mode .. " " .. who .. " " .. tostring(own)
                local _, v, series = Line(FM, env, who, own, mode)
                local n, before = #series.periods, series.before or 0
                local gain = series.live and FM.ExpectedNow(who, own, series.liveParts) or FM.ExpectedAt(env.clock, who, own) or 0
                Near(v.values[n], series.periods[n].value + gain, what .. ": Realized plus the estimate")
                local last = v.startGain
                for i = 1, n do
                    Near(v.sold[i] + v.later[i] + v.gains[i], before + v.values[i], what .. " " .. i .. ": the parts")
                    Near(v.changes[i], v.values[i] - last, what .. " " .. i .. ": the change")
                    last = v.values[i]
                end
                Near(v.change, last - v.startGain, what .. ": the big number")
            end
        end
    end
end)

H.test("expected line: Weekly and Monthly show the same line at their periods' ends", function()
    local FM, env, state, r = Session(DAY1 + 12 * DAY + 12 * HOUR) -- 3 December
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 2, 12000)
    Post(FM, r, DAY1 + DAY + 20 * HOUR, GLOVES, 2, 10000, 3) -- Sunday evening
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 2 * DAY + 9 * HOUR) -- Monday
    Post(FM, r, DAY1 + 9 * DAY + 20 * HOUR, GLOVES, 1, 10000, 3) -- 30 November
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 10 * DAY + 9 * HOUR) -- 1 December
    state.bags[GLOVES] = nil
    local days = {}
    local _, v, series = Line(FM, env)
    for i, p in ipairs(series.periods) do days[p.to] = v.values[i] - v.values[#v.values] end
    for _, mode in ipairs({ "week", "month" }) do
        local _, w, s = Line(FM, env, "Ada", false, mode)
        H.eq(#s.periods > 1, true, mode .. ": more than one")
        for i = 1, #s.periods - 1 do
            Near(w.values[i] - w.values[#w.values], days[s.periods[i].to], mode .. " " .. i)
        end
    end
end)

---------------------------------------------------------------- what is gone (R.missing)

-- The record's entry of an item: gone (its batches' sum), least
local function Gone(r, id, key)
    local batches, least = (r.missing[id] or ""):match("[|;]" .. key .. "=([%w@%.]*):(%w*):")
    local gone = 0
    for n in (batches or ""):gmatch("(%w+)@") do gone = gone + tonumber(n, 36) end
    return gone, tonumber(least or "0", 36) or 0
end

H.test("missing goods: gone after 24 hours in which every reading missed them, by the fewest any missed", function()
    local FM, env, state, r = Session(DAY1 + 10 * DAY)
    Buy(r, DAY1, POTION, 10, 4000)
    state.bags[POTION] = 10
    FM.RecordWorth(true)
    H.same({ Gone(r, "Ada", POTION) }, { 0, 0 }, "all there")
    local function Read(hours, units)
        env.clock = env.clock + hours * HOUR
        state.bags[POTION] = units > 0 and units or nil
        FM.RecordWorth(true)
        return { Gone(r, "Ada", POTION) }
    end
    H.same(Read(1, 4), { 0, 6 }, "6 missed: not gone yet")
    H.same(Read(10, 7), { 0, 3 }, "3 missed: the fewest")
    H.same(Read(10, 4), { 0, 3 }, "the fewest stays")
    H.same(Read(5, 4), { 3, 3 }, "26 hours: 3 gone, 3 more are counted anew")
    H.eq(select(2, r.missing.Ada:gsub("@", "")), 1, "one batch")
    H.same(Read(25, 4), { 6, 0 }, "the other 3 a day later")
    H.eq(select(2, r.missing.Ada:gsub("@", "")), 2, "two batches, each with its moment")
    H.same(Read(1, 7), { 3, 0 }, "3 are there again: the ones found gone last")
    H.same(Read(1, 10), { 0, 0 }, "all there again: none is gone")
    H.same(Read(1, 0), { 0, 10 }, "none found")
    H.same(Read(1, 10), { 0, 0 }, "one bad reading leaves nothing")
end)

H.test("missing goods: the first record takes them as gone, but for an item posted in the last 3 days", function()
    local FM, _, _, r = Session(DAY1 + 10 * DAY)
    r.heldBase = { Ada = FM.Stamp(DAY1) .. "|", ["*"] = FM.Stamp(DAY1) .. "|" }
    r.heldRule = FM.HELD_RULE
    Buy(r, DAY1 + DAY, POTION, 10, 4000)
    Buy(r, DAY1 + DAY + HOUR, LEATHER, 5, 500)
    Buy(r, DAY1 + DAY + 2 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 5 * DAY, LEATHER, 5, 200)
    Post(FM, r, DAY1 + 8 * DAY, GLOVES, 1, 10000)
    FM.RecordWorth(true)
    H.same({ Gone(r, "Ada", POTION) }, { 10, 0 }, "never posted: gone")
    H.same({ Gone(r, "Ada", LEATHER) }, { 5, 0 }, "posted 5 days ago: gone")
    H.same({ Gone(r, "Ada", GLOVES) }, { 0, 1 }, "posted 2 days ago: its mail may wait")
    H.same({ Gone(r, "*", POTION) }, { 10, 0 }, "all characters too")
end)

H.test("missing goods: a sold auction whose mail is not read is not missing, a new rule starts again", function()
    local FM, env, state, r = Session(DAY1 + 10 * DAY)
    Buy(r, DAY1, GLOVES, 1, 6000)
    state.bags[GLOVES] = 1
    FM.RecordWorth(true)
    local parts = select(6, FM.WorthNow(true))
    local sold = { { key = GLOVES, qty = 1, money = 9500 } }
    FM.MissingRecord(r, "Ada", env.clock, { own = { units = {}, sold = sold }, all = { units = {}, sold = sold } })
    H.same({ Gone(r, "Ada", GLOVES) }, { 0, 0 }, "its money is on its way")
    FM.MissingRecord(r, "Ada", env.clock, { own = { units = {} }, all = parts.all })
    H.same({ Gone(r, "Ada", GLOVES) }, { 0, 1 }, "without it: missed")
    H.same({ Gone(r, "*", GLOVES) }, { 0, 0 }, "another character's reading of its own")
    r.heldRule = "older"
    env.clock = env.clock + HOUR
    FM.RecordWorth(true)
    H.same({ Gone(r, "Ada", GLOVES) }, { 0, 0 }, "a new rule: a new record")
end)

H.test("expected line: a character not logged in: from its record, the last dot its last saved numbers", function()
    local FM, env, state, r = Session(DAY1 + 2 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 1, 6000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 1, 10000)
    state.bags[GLOVES] = 1
    FM.RecordWorth(true)
    local ada = Line(FM, env)
    local FM2, env2 = Session(env.clock + HOUR, "Bee", env.ForeverMarketDB)
    local at, _, series = Line(FM2, env2, "Ada")
    H.eq(series.live and true or false, false, "not read right now")
    -- a saved day keeps whole copper
    for day = 21, 23 do H.eq(math.abs(at[day].value - ada[day].value) < 1, true, "the " .. day) end
end)

H.test("expected line: a character with logs and no reading yet: what it holds by the logs is not lost", function()
    local FM, env, _, r = Session(DAY1 + 2 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, LEATHER, 20, 8000, "Bee")
    Buy(r, DAY1 + 9 * HOUR, GLOVES, 1, 6000, "Bee")
    Post(FM, r, DAY1 + DAY + 10 * HOUR, GLOVES, 1, 10000, 2, "Bee")
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + DAY + 12 * HOUR, "Bee")
    local at, v, series = Line(FM, env, "Bee")
    H.eq(series.heldNow, nil, "no reading")
    Near(v.startGain, 0, "it starts at nothing")
    Near(at[21].change, 0, "bought")
    Near(at[22].change, 3500, "the sale")
    Near(at[23].change, 0, "no fall")
    Near(v.values[#v.values], series.periods[#series.periods].value, "it ends at the Realized result")
end)

H.test("expected line: of five put up, the cancelled ones keep their day, sold ones or not", function()
    local FM, env, state, r = Session(DAY1 + 3 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 5, 30000)
    Post(FM, r, DAY1 + 20 * HOUR, GLOVES, 5, 10000, 3)
    Sale(FM, r, GLOVES, 1, 10000, DAY1 + 22 * HOUR) -- before the cancel
    r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + DAY + 9 * HOUR), "Ada", "ocancel", GLOVES, B(4), B(10000), "77",
        FM.Stamp(DAY1 + DAY + 9 * HOUR) }, ",")
    Post(FM, r, DAY1 + DAY + 10 * HOUR, GLOVES, 4, 9000, 3)
    Sale(FM, r, GLOVES, 3, 27000, DAY1 + DAY + 12 * HOUR) -- the logs give it to the first post, which could still run
    state.bags[GLOVES] = 1
    local at, v = Line(FM, env)
    Near(at[21].value, 3500 + 3 * 2550 - 400 - 100 + v.gains[#v.gains], "four sales, five lost deposits, one still for sale")
    H.eq(at[21].units, 1, "it counts on the first day")
    for day = 22, 24 do Near(at[day].change, 0, "the " .. day) end
end)
