-- ForeverFreeMarket's "Held from the AH": the auctions a reading counts and the guard's heal (scan/Worth.lua,
-- scan/Ledger.lua), found in the maintainer's saved data of 2026-12-09 (FRV-466).
-- Rules:
--   * every auction of your list has its post (FRV-471): the post whose line holds its ID, else a post of the item at
--     its price made before the list (an item post of n units is n auctions and its line holds only the first ID;
--     auction IDs grow, so of two such posts the newer one whose first ID is not above the auction's); a running
--     auction counts its share of its post's deposit, a sold one brings its share back with its money
--   * an auction runs until its seconds left are over; one the client gave none runs for its post's duration, never
--     0 (FRV-470, FM.OwnedRowEnds)
--   * a post the list does not tell of (the list was asked for before the post, or followed no query, or came
--     incomplete) runs with the units no auction of the list or of a change took; a list asked for later ends what
--     it lacks (as before)
--   * a fall heals by the part of it the logs do not explain: the lots and deposits that left, or the money of the
--     sales whose mail was read (FRV-468); a rise back to the level before such a fall counts, also with a sale's mail
--     read in between; what a sale took out stays out
--   * the one-time repair of the marks (R.heldRepair) judges the readings left out again by that rule: a mark only goes
-- A post's deposit is 10c a unit here, a quarter of that for 2h (FM.Deposit is set by the tests).

local H = require("harness")
local F = require("fixtures")
local C = dofile("tests/fixtures/held_cases.lua")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Worth.lua",
    "scan/Characters.lua", "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua" }
local DAY1 = os.time({ year = 2026, month = 11, day = 21, hour = 0 }) -- local midnight, as the Profit tab's days
local CLOAK = "3719" -- Hillman's Cloak: does not stack, an item post of n units is n auctions
local CLOTH = "4338" -- Mageweave Cloth: a commodity
local LEATHER = C.bracers.leather.key

-- A session of the character "Ada" (a new install); state.bags is what its bags hold
local function Session(clock)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { bags = { ["6948"] = 1 }, gold = 100000 } -- a hearthstone: bags that read empty give no reading
    env.clock = clock
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    env.GetMoney = function() return state.gold end
    FM.InitializeSavedData()
    FM.PerfSetIgnoreOwn(false)
    FM.Deposit = function(_, n, duration) return n * (duration == 1 and 2.5 or 10) end
    FM.BagIndex = function()
        local index = {}
        for id, n in pairs(state.bags) do index[tonumber(id)] = { all = n, free = n } end
        return index
    end
    local r = FM.R()
    for key, name in pairs(C.names) do r.names[key] = name end
    return FM, env, state, r
end

local function Post(FM, r, t, key, qty, unit, duration, kind, aid)
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), "Ada", key, B(qty), B(unit), tostring(duration), kind, aid or "" }, ",")
end

-- A row of the list of your auctions: aid:key:qty:buyout:status:left
local function Row(aid, key, qty, buyout, status, left)
    return table.concat({ aid, key, B(qty), B(buyout), status or "a", B(left or 0) }, ":")
end

local function Buy(r, t, key, qty, total)
    r.buys = r.buys or {}
    r.buys[#r.buys + 1] = string.format("%d,%s,%d,%d,%s", t, key, qty, total, "Ada")
end

local function SaleMail(FM, r, name, qty, money, deposit, cut, sent, read)
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(sent), "Ada", "seller", name, "", B(qty), B(money), B(money),
        B(deposit), B(cut), FM.Stamp(read) }, ",")
end

local function SoldMoney(parts)
    local sum = 0
    for _, e in ipairs(parts.own.sold) do sum = sum + e.money end
    return sum
end

local function Round(n)
    return math.floor(n + 0.5)
end

-- The AH result of the last day shown, this character alone
local function Today(FM, env)
    local series = FM.PerfSeries("day", env.clock, "char")
    return Round(series.periods[#series.periods].change)
end

---------------------------------------------------------------- FRV-471: every auction of a post has its deposit

H.test("held readings: an item post of 5 running counts its whole deposit, not a fifth", function()
    local t0 = DAY1 + 10 * 3600
    local FM, _, _, r = Session(t0 + 600)
    r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
    Post(FM, r, t0, CLOAK, 5, 1000, 2, "i", B(100))
    local rows = {}
    for i = 0, 4 do rows[#rows + 1] = Row(B(100 + i), CLOAK, 1, 1000, "a", 7 * 3600) end
    r.owned.Ada = { t = t0 + 300, q = t0 + 290, v = 2, full = 1, list = table.concat(rows, ",") }
    local _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 5, "the five auctions")
    H.eq(Round(parts.own.deposits), 50, "the post's whole deposit (until 1.132: 10, the first auction's share)")
end)

H.test("held readings: two of the five sold: three fifths run, the sold ones' deposits come with their money", function()
    local t0 = DAY1 + 10 * 3600
    local FM, _, _, r = Session(t0 + 600)
    r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
    Post(FM, r, t0, CLOAK, 5, 1000, 2, "i", B(100))
    local rows = {}
    for i = 0, 2 do rows[#rows + 1] = Row(B(100 + i), CLOAK, 1, 1000, "a", 7 * 3600) end
    for i = 3, 4 do rows[#rows + 1] = Row(B(100 + i), CLOAK, 1, 1000, "s", 1800) end
    r.owned.Ada = { t = t0 + 300, q = t0 + 290, v = 2, full = 1, list = table.concat(rows, ",") }
    local _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 3, "three running")
    H.eq(Round(parts.own.deposits), 30, "their three fifths of the deposit")
    H.eq(#parts.own.sold, 2, "two sales on their way")
    H.eq(Round(SoldMoney(parts)), 2 * (950 + 10), "each 10s less the cut, and its fifth of the deposit")
end)

H.test("held readings: two posts of one item at one price: each auction counted once, each post's deposit once", function()
    local t0 = DAY1 + 10 * 3600
    local FM, _, _, r = Session(t0 + 900)
    r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
    -- 3 for 24h (30c deposit), then 2 for 2h (5c)
    Post(FM, r, t0, CLOAK, 3, 1000, 3, "i", B(100))
    Post(FM, r, t0 + 120, CLOAK, 2, 1000, 1, "i", B(103))
    local rows = {}
    for i = 0, 4 do rows[#rows + 1] = Row(B(100 + i), CLOAK, 1, 1000, "a", 3600) end
    r.owned.Ada = { t = t0 + 600, q = t0 + 590, v = 2, full = 1, list = table.concat(rows, ",") }
    local _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 5, "five auctions, none twice")
    H.eq(Round(parts.own.deposits), 35, "30c of the first post and 5c of the second, by the auctions' IDs")
    -- without the IDs' order (IDs that do not decode), still each auction once and no post's deposit twice
    rows = {}
    for i = 1, 5 do rows[#rows + 1] = Row("x-" .. i, CLOAK, 1, 1000, "a", 3600) end
    r.owned.Ada.list = table.concat(rows, ",")
    r.posts[1] = r.posts[1]:gsub(",[^,]*$", ",")
    r.posts[2] = r.posts[2]:gsub(",[^,]*$", ",")
    _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 5, "five auctions")
    H.eq(parts.own.deposits <= 35 and parts.own.deposits >= 15, true, "at most both posts' deposits")
end)

H.test("held readings: a commodity post is one auction, its rest counts its share as before", function()
    local t0 = DAY1 + 10 * 3600
    local FM, _, _, r = Session(t0 + 600)
    r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
    Post(FM, r, t0, CLOTH, 20, 500, 2, "c", B(200))
    r.owned.Ada = { t = t0 + 300, q = t0 + 290, v = 2, full = 1, list = Row(B(200), CLOTH, 12, 500, "a", 7 * 3600) }
    local _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOTH], 12, "the units still listed")
    H.eq(Round(parts.own.deposits), 120, "twelve twentieths of 2s")
end)

---------------------------------------------------------------- FRV-470: no running auction is dropped

H.test("held readings: a row without its seconds left runs for its post's duration, also after a look into the mailbox", function()
    local t0 = DAY1 + 10 * 3600
    local FM, env, _, r = Session(t0 + 3600)
    Post(FM, r, t0, CLOAK, 1, 1000, 2, "i", B(100))
    r.owned.Ada = { t = t0 + 600, q = t0 + 590, v = 2, full = 1, list = Row(B(100), CLOAK, 1, 1000, "a", 0) }
    r.mailbox.Ada = FM.Stamp(t0 + 1200) .. "|0|" -- a look into the mailbox after the list
    local _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 1, "running (until 1.132: ended with the list, gone after the look)")
    H.eq(Round(parts.own.deposits), 10, "with its deposit")
    H.eq(FM.OwnedRowEnds(t0 + 600, 0, t0, 8), t0 + 8 * 3600, "until its post's 8 hours are over")
    H.eq(FM.OwnedRowEnds(t0 + 600, 0), t0 + 600 + 86400, "without a post: 24 hours from the list")
    H.eq(FM.OwnedRowEnds(t0 + 600, 300, t0, 8), t0 + 900, "with its seconds: those")
    env.clock = t0 + 8 * 3600 + 60
    _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 1, "over with its post's time: on its way back by mail")
    H.eq(Round(parts.own.deposits), 0, "its deposit is gone")
end)

H.test("held readings: a post the list lacks keeps running while the list was asked for before it", function()
    local t0 = DAY1 + 10 * 3600
    for _, case in ipairs({
        { name = "asked for before the post", q = t0 - 300 },
        { name = "no query this session", q = 0 },
        { name = "an incomplete list", q = t0 + 85, full = 0 },
    }) do
        local FM, _, _, r = Session(t0 + 600)
        r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
        Post(FM, r, t0, CLOAK, 2, 1000, 2, "i", B(100))
        -- read 90 s after the post's minute: until 1.132 it ended the post (older than the list by more than a minute)
        r.owned.Ada = { t = t0 + 90, q = case.q, v = 2, full = case.full or 1, list = "" }
        local _, _, _, _, _, parts = FM.WorthNow(true)
        H.eq(parts.own.units[CLOAK], 2, case.name .. ": both units run")
        H.eq(Round(parts.own.deposits), 20, case.name .. ": with the deposit")
    end
end)

H.test("held readings: a post the list of a later query lacks has ended, as before", function()
    local t0 = DAY1 + 10 * 3600
    local FM, _, _, r = Session(t0 + 600)
    r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
    Post(FM, r, t0, CLOAK, 2, 1000, 2, "i", B(100))
    r.owned.Ada = { t = t0 + 160, q = t0 + 150, v = 2, full = 1, list = "" }
    local _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], nil, "nothing runs")
    H.eq(Round(parts.own.deposits), 0, "no deposit")
    -- a list saved before 1.132 (no q): read more than a minute after the post, it ended it, as before
    r.owned.Ada = { t = t0 + 90, v = 2, full = 1, list = "" }
    _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], nil, "an older list read 90 s after: ended")
end)

H.test("held readings: an auction sold between two lists takes its unit off its post, also when no list tells of posts", function()
    local t0 = DAY1 + 10 * 3600
    for _, case in ipairs({ { name = "an incomplete list", full = 0, q = t0 + 4790 }, { name = "no query this session", full = 1, q = 0 } }) do
        local FM, env, _, r = Session(t0 + 4900)
        r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
        -- 2 cloaks posted 10:00, 10 minutes after a list; the 10:30 list showed the second one sold (its line's prev is
        -- the list of 09:50, before the post); the list of 11:20 has the first one alone
        Post(FM, r, t0, CLOAK, 2, 1000, 2, "i", B(100))
        r.events[#r.events + 1] = table.concat({ FM.Stamp(t0 + 1800), "Ada", "osold", CLOAK, B(1), B(1000), B(101),
            FM.Stamp(t0 - 600), "s", B(1), FM.Stamp(t0 + 1800 + 3600) }, ",")
        r.owned.Ada = { t = t0 + 4800, q = case.q, v = 2, full = case.full, list = Row(B(100), CLOAK, 1, 1000, "a", 7 * 3600) }
        local _, _, _, _, _, parts = FM.WorthNow(true)
        H.eq(parts.own.units[CLOAK], 1, case.name .. ": the one running, no second one from the post")
        H.eq(Round(parts.own.deposits), 10, case.name .. ": its half of the deposit")
        H.eq(Round(SoldMoney(parts)), 950 + 10, case.name .. ": the sale on its way with the other half")
        -- the sale's mail read: the sale is done, the running one stays
        SaleMail(FM, r, C.names[CLOAK], 1, 1000, 10, 50, t0 + 1800 + 3600, t0 + 1800 + 3660)
        env.clock = t0 + 5500
        _, _, _, _, _, parts = FM.WorthNow(true)
        H.eq(parts.own.units[CLOAK], 1, case.name .. ", the mail read: the one running")
        H.eq(#parts.own.sold, 0, case.name .. ", the mail read: nothing on its way")
    end
end)

H.test("held readings: an item post with some of its auctions in the list counts every unit once", function()
    local t0 = DAY1 + 10 * 3600
    local FM, _, _, r = Session(t0 + 600)
    r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
    Post(FM, r, t0, CLOAK, 5, 1000, 2, "i", B(100))
    -- asked for while the post still made its auctions: two of them in the list
    r.owned.Ada = { t = t0 + 40, q = t0 + 30, v = 2, full = 1,
        list = Row(B(100), CLOAK, 1, 1000, "a", 8 * 3600) .. "," .. Row(B(101), CLOAK, 1, 1000, "a", 8 * 3600) }
    local _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 5, "two from the list, three from the post")
    H.eq(Round(parts.own.deposits), 50, "the whole deposit once")
    -- one of the three cancelled since (the line the AH's cancel left): four
    r.events[#r.events + 1] = table.concat({ FM.Stamp(t0 + 60), "Ada", "ocancel", CLOAK, B(1), B(1000), B(104), FM.Stamp(t0) }, ",")
    _, _, _, _, _, parts = FM.WorthNow(true)
    H.eq(parts.own.units[CLOAK], 5, "four running and the cancelled one on its way back")
    H.eq(Round(parts.own.deposits), 40, "the cancelled one's deposit is gone")
end)

H.test("held readings: the reading's parts name the list it was made from", function()
    local t0 = DAY1 + 10 * 3600
    local FM, env, state, r = Session(t0 + 600)
    r.mailbox.Ada = FM.Stamp(t0 - 3600) .. "|0|"
    Post(FM, r, t0, CLOAK, 2, 1000, 2, "i", B(100))
    r.owned.Ada = { t = t0 + 300, q = t0 + 288, v = 2, full = 1,
        list = Row(B(100), CLOAK, 1, 1000, "a", 0) .. "," .. Row(B(101), CLOAK, 1, 1000, "a", 3600) }
    FM.RecordWorth(true)
    local detail = r.heldLog.Ada[#r.heldLog.Ada]
    H.eq(detail:match("|([^|]*)$"), table.concat({ FM.Stamp(t0 + 300), "1", B(12), B(2), B(1) }, ":"),
        "the list's minute, complete, asked for 12 s before, 2 running, 1 without its seconds")
    env.printed = {}
    FM.PrintHeld()
    local text = table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    H.eq(text:find("your auctions as listed", 1, true) ~= nil, true, "/ffm held says it: " .. text)
    H.eq(text:find("complete, 2 running, 1 without their time left, asked for 12 s before", 1, true) ~= nil, true, text)
    -- a line saved before 1.132 (no list field) still reads
    r.heldLog.Ada[#r.heldLog.Ada] = detail:gsub("|[^|]*$", "")
    env.printed = {}
    FM.PrintHeld()
    text = table.concat(env.printed, "\n")
    H.eq(text:find("The last readings", 1, true) ~= nil, true, "the older line")
    H.eq(text:find("your auctions as listed", 1, true), nil, "without a list")
    H.eq(state.gold, 100000, "nothing else moved")
end)

---------------------------------------------------------------- FRV-468: the guard's heal with a sale in between

-- Ada holds 77 leather and 40 cloth from the AH; a reading at 01:00 sees all of it
local function GuardDay()
    local FM, env, state, r = Session(DAY1 + 3600)
    Buy(r, DAY1 - 86400, LEATHER, 77, 38833)
    Buy(r, DAY1 - 86400, CLOTH, 40, 40000)
    r.mailbox.Ada = FM.Stamp(DAY1) .. "|0|"
    state.bags[LEATHER], state.bags[CLOTH] = 77, 40
    FM.RecordWorth(true)
    local function Reading(t, leather, cloth)
        env.clock = t
        state.bags[LEATHER], state.bags[CLOTH] = leather, cloth
        FM.RecordWorth(true)
    end
    local function Mark() return FM.Split(r.worth.Ada[#r.worth.Ada], ",")[7] end
    return FM, env, state, r, Reading, Mark
end

H.test("held readings: a fall and a rise back minutes later heal, also with a sale's mail read in between", function()
    local FM, env, _, r, Reading, Mark = GuardDay()
    -- 01:20 a sale of 2 cloth (20s, cut 1s) is read; 01:30 a reading misses the 77 leather; 01:33 they are back
    SaleMail(FM, r, C.names[CLOTH], 2, 2000, 0, 100, DAY1 + 3600 + 600, DAY1 + 3600 + 1200)
    Reading(DAY1 + 3600 + 1800, 0, 38)
    H.eq(Today(FM, env) < -30000, true, "the fall")
    Reading(DAY1 + 3600 + 1980, 77, 38)
    H.eq(Mark(), nil, "the rise back counts (until 1.132: left out, a sale's mail was read in the fall)")
    H.eq(Today(FM, env), 1900 - 2000, "what is left is the sale: 19s for two units that cost 20s")
end)

H.test("held readings: a fall and a rise back without a sale heal, as before", function()
    local FM, env, _, _, Reading, Mark = GuardDay()
    Reading(DAY1 + 3600 + 1800, 0, 40)
    Reading(DAY1 + 3600 + 1980, 77, 40)
    H.eq(Mark(), nil, "counted")
    H.eq(Today(FM, env), 0, "healed")
end)

-- 40 more cloth bought at t (80 then), a reading that sees 40 of them; a sale of 40 read 20 minutes later and a
-- reading without cloth (the sale explains that fall); then 40 cloth seen again: units of the lots back after a sale
-- took as many out, no recovery (the existing rule of tests/foreverfreemarket/held_test.lua, with a sale)
local function SaleThenBack(FM, r, Reading, t)
    Buy(r, t, CLOTH, 40, 40000)
    r.mailbox.Ada = FM.Stamp(t + 60) .. "|0|"
    Reading(t + 300, 77, 40)
    SaleMail(FM, r, C.names[CLOTH], 40, 40000, 0, 2000, t + 600, t + 1200)
    Reading(t + 1800, 77, 0)
end

H.test("held readings: units a sale took out stay out: back in a later reading they are no gain", function()
    local FM, env, _, r, Reading, Mark = GuardDay()
    SaleThenBack(FM, r, Reading, DAY1 + 2 * 3600)
    H.eq(Mark(), nil, "the fall is the sale")
    local sold = Today(FM, env)
    Reading(DAY1 + 3 * 3600, 77, 40)
    H.eq(Mark(), "x", "left out: the sale explains the fall, nothing comes back from it")
    H.eq(Today(FM, env), sold, "and moves nothing")
end)

---------------------------------------------------------------- FRV-468: the repair of the saved marks

H.test("held readings: the repair takes the marks off readings the guard counts now, and only those", function()
    local FM, env, _, r, Reading = GuardDay()
    -- as 1.130 saved the day: the rise back after a fall with a sale's mail in it left out, and the reading after it
    -- (01:59 the fall, 02:01 back, 03:00: a line each, a reading replaces the line of its own hour)
    SaleMail(FM, r, C.names[CLOTH], 2, 2000, 0, 100, DAY1 + 3600 + 600, DAY1 + 3600 + 1200)
    Reading(DAY1 + 2 * 3600 - 60, 0, 38)
    Reading(DAY1 + 2 * 3600 + 60, 77, 38)
    Reading(DAY1 + 3 * 3600, 77, 38)
    -- and a later sale whose units came back in a reading: left out, and rightly so
    SaleThenBack(FM, r, Reading, DAY1 + 4 * 3600)
    Reading(DAY1 + 6 * 3600, 77, 40)
    local list = r.worth.Ada
    H.eq(FM.Split(list[#list], ",")[7], "x", "the units back after the sale")
    local counted = Today(FM, env)
    -- 1.130 left the rise back of 02:01 out and the reading after it, and twelve hours on the level of 04:05 became
    -- a new baseline: the false fall stayed in the day (12/09 in the maintainer's data)
    for i, mark in pairs({ [3] = "x", [4] = "x", [5] = "r" }) do
        local f = FM.Split(list[i], ",")
        f[7] = mark
        list[i] = table.concat(f, ",")
    end
    for i, detail in ipairs(r.heldLog.Ada) do
        if detail:match("^(%w+)|") == FM.Split(list[3], ",")[1] then r.heldLog.Ada[i] = detail:gsub("^(%w+)||", "%1|x|") end
    end
    FM.dataVersion = (FM.dataVersion or 0) + 1 -- the series is built again from the marks
    H.eq(Today(FM, env) < counted - 30000, true, "left out, the fall of the leather stays in the day")
    r.heldRepair = nil
    H.eq(FM.RepairHeldMarks(r), 3, "three readings")
    H.eq(FM.Split(list[3], ",")[7], nil, "the rise back counts")
    H.eq(FM.Split(list[4], ",")[7], nil, "and the reading after it")
    H.eq(FM.Split(list[5], ",")[7], nil, "and the baseline is a reading like any other")
    H.eq(FM.Split(list[#list], ",")[7], "x", "the units back after the sale stay left out")
    for _, detail in ipairs(r.heldLog.Ada) do
        H.eq(detail:match("^%w+|(%a*)|") ~= "x" or detail:match("^(%w+)|") == FM.Split(list[#list], ",")[1], true,
            "the parts' marks follow: " .. detail)
    end
    H.eq(r.heldRepair, FM.HELD_REPAIR, "marked")
    -- the game repairs as the saved data loads, before any series is built: here the one built above is dropped
    FM.dataVersion = FM.dataVersion + 1
    H.eq(Today(FM, env), counted, "the false fall is gone from the day")
    -- once: a bucket at this number or above is left alone
    local f = FM.Split(list[3], ",")
    f[7] = "x"
    list[3] = table.concat(f, ",")
    H.eq(FM.RepairHeldMarks(r), 0, "nothing again")
    H.eq(FM.Split(list[3], ",")[7], "x", "the mark stays")
end)
