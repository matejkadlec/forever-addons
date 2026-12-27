-- ForeverFreeMarket's Expected result (FRV-473, FRV-474): trade/Expected.lua, the reading's running auctions with their
-- prices (scan/Worth.lua) and the Profit tab's Expected view of the series (FM.PerfExpectedValues).
-- Rules:
--   * a unit for sale is held from the AH (it has a cost in your lots) and running (in your auction) or waiting (held,
--     of an item one of your characters posted within 7 days); a unit without a cost, a material never posted and an
--     item not posted for 7 days have no part
--   * running: E = q m(P) - (1 - q) d + (1 - q) 0.85 [q m(0.95 P) - (1 - q) d + (1 - q) 0.85 (q m(0.9025 P) - (1 - q) d)],
--     m(P) = P after the 5% cut less the unit's cost, d = the deposit of one listing of one unit; waiting: 0.85 [the
--     same over two listings] from P' = 0.95 x the item's newest post; a gain can be negative
--   * a waiting unit's d is that of the length the rule gives it at P' (FM.ListingLength, FRV-828): 2h or 8h
--   * q = FM.SellShare of all the item's units for sale in the scope; "Ignore non-profit purchases" leaves out the
--     share of the waiting units that is your own use (FM.OwnUse)
--   * four numbers per reading (this character / all, each with and without your own use), one line per local day in
--     R.expected[char], replaced through the day, never by a reading the guard left out ("x")
--   * the one-time fill estimates the days before from your posts (b lines), once (R.expectedFill), keeping days that
--     have a line
--   * the Expected view: each dot = its Realized value + the saved gain at the period's end (a day without a line takes
--     the newest before it); the Realized numbers do not change

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Snapshot.lua", "scan/Worth.lua",
    "scan/Characters.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua",
    "trade/Expected.lua" }
local DAY1 = os.time({ year = 2026, month = 11, day = 21, hour = 0 }) -- local midnight, as the Profit tab's days
local DAY = 86400
local HOUR = 3600

local GLOVES, LEATHER, RING, BRACERS, POTION = "15085", "4304", "9800", "15084", "13446"
local NAMES = { [GLOVES] = "Wicked Leather Gloves", [LEATHER] = "Thick Leather", [RING] = "Silver Ring",
    [BRACERS] = "Wicked Leather Bracers", [POTION] = "Major Healing Potion" }
local CLASS = { [GLOVES] = { 4, 2 }, [LEATHER] = { 7, 6 }, [RING] = { 4, 0 }, [BRACERS] = { 4, 2 }, [POTION] = { 0, 1 } }

-- A session of one character on saved variables; state.bags = { [key] = units } it holds right now
local function Session(first, clock, saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { bags = { ["6948"] = 1 }, gold = 100000 } -- a hearthstone: bags that read empty give no reading
    env.clock = clock
    env.ForeverMarketDB = saved
    env.UnitName = function() return first or "Ada" end
    env.UnitNameUnmodified = function() return first or "Ada" end
    env.UnitGUID = function() return "G-" .. (first or "Ada") end
    env.GetMoney = function() return state.gold end
    env.C_Item = {
        GetItemMaxStackSizeByID = function(id) return CLASS[tostring(id)] and CLASS[tostring(id)][1] == 4 and 1 or 20 end,
        GetItemInfoInstant = function(id)
            local c = CLASS[tostring(id)]
            if not c then return nil end
            return id, "", "", "", 0, c[1], c[2]
        end,
    }
    FM.InitializeSavedData()
    FM.Deposit = function(_, n) return n * 100 end -- 1s a unit
    FM.FairPrice = function() return 100 end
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

-- A post: kind "i" n auctions of one unit, "c" one auction of n units; duration 2 = 8h, 3 = 24h
local function Post(FM, r, t, key, qty, unit, duration, kind, who)
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), who or "Ada", key, B(qty), B(unit), tostring(duration or 2),
        kind or "i", "" }, ",")
end

local function SaleMail(FM, r, name, qty, money, sent, read, who)
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(sent), who or "Ada", "seller", name, "", B(qty), B(money),
        B(money), B(0), B(math.floor(money * 0.05 + 0.5)), FM.Stamp(read) }, ",")
end

-- The ticket's formula, written out: running over three listings, waiting 0.85 x two listings from 95% of the post
local function M(P, c) return P * 0.95 - c end
local function Running(q, P, c, d)
    return q * M(P, c) - (1 - q) * d + (1 - q) * 0.85 * (q * M(0.95 * P, c) - (1 - q) * d
        + (1 - q) * 0.85 * (q * M(0.9025 * P, c) - (1 - q) * d))
end
local function Waiting(q, post, c, d)
    local P = 0.95 * post
    return 0.85 * (q * M(P, c) - (1 - q) * d + (1 - q) * 0.85 * (q * M(0.95 * P, c) - (1 - q) * d))
end

local function Near(a, b, what)
    H.eq(math.abs((a or 0) - b) < 0.01, true, string.format("%s: %s against %s", what, tostring(a), tostring(b)))
end

-- The saved number of a line's field
local function Field(FM, line, i)
    local v = FM.Split(line, ",")[i]
    if v:sub(1, 1) == "-" then return -FM.Dec(v:sub(2)) end
    return FM.Dec(v)
end

---------------------------------------------------------------- the rule

H.test("expected: the gain of one unit, running and waiting, against the ticket's formula", function()
    local FM = Session(nil, DAY1)
    Near(FM.ExpectedGain(0.5, 10000, 6000, 100, 3), Running(0.5, 10000, 6000, 100), "running at 1g, cost 60s")
    Near(FM.ExpectedGain(0.5, 10000, 6000, 100, 3), 2544.973046875, "by hand")
    Near(0.85 * FM.ExpectedGain(0.5, 9500, 6000, 100, 2), Waiting(0.5, 10000, 6000, 100), "waiting after a post at 1g")
    Near(0.85 * FM.ExpectedGain(0.5, 9500, 6000, 100, 2), 1689.94609375, "by hand")
    Near(FM.ExpectedGain(0.2, 5000, 6000, 100, 3), Running(0.2, 5000, 6000, 100), "listed under its cost")
    H.eq(FM.ExpectedGain(0.2, 5000, 6000, 100, 3) < 0, true, "a unit listed under its cost has a negative gain")
    H.same(FM.EXPECTED, { LISTINGS = 3, AGAIN = 0.85, PRICE_STEP = 0.95, WAIT_DAYS = 7 }, "the constants")
end)

-- Ada bought 4 gloves at 60s, posted 2 at 1g an hour ago (8h: running) and holds the other 2; a material she never
-- posted, a looted ring she posted, bracers last posted 8 days ago; q is 50% everywhere (FM.SellShare's own tests
-- cover it), its n recorded
local function Shop()
    local now = DAY1 + 20 * DAY + 12 * HOUR
    local FM, env, state, r = Session(nil, now)
    -- the logs are oldest first
    Buy(r, now - 10 * DAY, BRACERS, 1, 3000)
    Post(FM, r, now - 8 * DAY, BRACERS, 1, 8000, 3, "i")
    r.events[#r.events + 1] = table.concat({ FM.Stamp(now - 7 * DAY), "Ada", "mexpired", NAMES[BRACERS] }, ",")
    state.bags[BRACERS] = 1
    Post(FM, r, now - 2 * DAY, RING, 1, 5000, 3, "i")
    r.events[#r.events + 1] = table.concat({ FM.Stamp(now - DAY), "Ada", "mexpired", NAMES[RING] }, ",")
    state.bags[RING] = 1
    Buy(r, now - 3 * HOUR, LEATHER, 20, 2000)
    state.bags[LEATHER] = 20
    Buy(r, now - 2 * HOUR, GLOVES, 4, 24000)
    Post(FM, r, now - HOUR, GLOVES, 2, 10000, 2, "i")
    state.bags[GLOVES] = 2
    r.mailbox.Ada = FM.Stamp(now - 30) .. "|0|"
    local n = {}
    FM.SellShare = function(units, _, _, _, _, _, key)
        n[key] = units
        return 0.5, {}
    end
    return FM, env, state, r, n
end

-- Logs written out of order put back in time order
local function Sorted(FM, list)
    table.sort(list, function(x, y) return FM.Unstamp(x:match("^(%w+),")) < FM.Unstamp(y:match("^(%w+),")) end)
end

local function Item(scope, key)
    for _, e in ipairs(scope.items) do
        if e.key == key then return e end
    end
    return nil
end

H.test("expected: running and waiting units of an item you posted; no cost, a material and an old post have no part", function()
    local FM, env, state, r, n = Shop()
    local parts = select(6, FM.WorthNow(true))
    local b = FM.ExpectedBreakdown(parts, env.clock)
    local gloves = Item(b.own, GLOVES)
    H.same({ gloves and gloves.run, gloves and gloves.wait }, { 2, 2 }, "2 running, 2 waiting")
    H.eq(n[GLOVES], 4, "the share is of all 4 units for sale")
    Near(gloves.gain, 2 * Running(0.5, 10000, 6000, 100) + 2 * Waiting(0.5, 10000, 6000, 100), "the gloves' gain")
    Near(gloves.waitGain, 2 * Waiting(0.5, 10000, 6000, 100), "the waiting units' part")
    H.eq(gloves.share, 0.5, "their share of one listing")
    H.eq(Item(b.own, LEATHER), nil, "a material never posted: no part")
    H.eq(Item(b.own, RING), nil, "a looted ring has no cost: no part")
    H.eq(Item(b.own, BRACERS), nil, "bracers last posted 8 days ago: no part")
    Near(b.own.gain, gloves.gain, "the reading's gain")
    Near(b.all.gain, gloves.gain, "one character: all of them the same")
    -- the live answer and its items
    local gain, items = FM.ExpectedNow("char", false)
    Near(gain, gloves.gain, "FM.ExpectedNow")
    H.same({ #items, items[1].key, items[1].units }, { 1, GLOVES, 4 }, "its item")
    -- a fresh reading of the same holdings gets the same answer; one that holds less, a moment later, its own
    H.eq(FM.ExpectedNow("char", false, select(6, FM.WorthNow(true))), gain, "the same holdings")
    state.bags[GLOVES] = 1
    local fewer = select(6, FM.WorthNow(true))
    Near(FM.ExpectedNow("char", false, fewer), FM.ExpectedBreakdown(fewer, env.clock).own.gain, "one glove less: computed again")
    H.eq(FM.ExpectedNow("char", false, fewer) < gain, true, "less for sale")
    state.bags[GLOVES] = 2
    -- the waiting price follows the newest post: an older one at 1.2g changes nothing
    Post(FM, r, env.clock - 2 * DAY, GLOVES, 1, 12000, 3, "i")
    r.events[#r.events + 1] = table.concat({ FM.Stamp(env.clock - DAY), "Ada", "mexpired", NAMES[GLOVES] }, ",")
    Sorted(FM, r.posts)
    Sorted(FM, r.events)
    b = FM.ExpectedBreakdown(select(6, FM.WorthNow(true)), env.clock)
    Near(Item(b.own, GLOVES).waitGain, 2 * Waiting(0.5, 10000, 6000, 100), "the newest post (1g an hour ago) sets it")
end)

H.test("expected: a waiting unit loses the deposit of the length the rule gives it (FRV-828)", function()
    local FM, env = Shop()
    local d8
    FM.Deposit = function(_, n, duration) return n * d8 * ({ 0.25, 1, 3 })[duration] end
    local function Gloves()
        return Item(FM.ExpectedBreakdown(select(6, FM.WorthNow(true)), env.clock).own, GLOVES)
    end
    -- at 95s, 90s 25c after the cut, they bring 30s 25c over their 60s; at a share of 50% 2h wins under 3.5 deposits
    d8 = 1000
    local gloves = Gloves()
    Near(gloves.waitGain, 2 * Waiting(0.5, 10000, 6000, 250), "under 35s: the 2h deposit of 2s 50c")
    Near(gloves.gain - gloves.waitGain, 2 * Running(0.5, 10000, 6000, 1000), "the running ones keep their post's 10s")
    d8 = 800
    Near(Gloves().waitGain, 2 * Waiting(0.5, 10000, 6000, 800), "over 28s: the 8h deposit of 8s")
    -- no buyers known: 8h (24h until 1.215)
    d8 = 1000
    FM.SellShare = function() return 0.5, { noBuyers = true } end
    Near(Gloves().waitGain, 2 * Waiting(0.5, 10000, 6000, 1000), "nothing measured: the 8h deposit")
end)

H.test("expected: all characters count another one's units; your own use leaves the waiting units it holds", function()
    local FM, env, state, r = Shop()
    -- Bee bought 3 gloves at 70s and holds them (her saved bags)
    Buy(r, env.clock - 5 * HOUR, GLOVES, 3, 21000, "Bee")
    r.bags.Bee = FM.Stamp(env.clock - HOUR) .. "|" .. B(tonumber(GLOVES)) .. ":" .. B(3) .. ":" .. B(3)
    r.charInfo.Bee = { seen = env.clock - HOUR }
    -- Ada bought 10 potions 3 hours ago, posted 5 of them at 30s (running) and kept 5: past the hour, own use
    Buy(r, env.clock - 3 * HOUR, POTION, 10, 1000)
    Post(FM, r, env.clock - 2.5 * HOUR, POTION, 5, 3000, 3, "c")
    Sorted(FM, r.buys)
    Sorted(FM, r.posts)
    state.bags[POTION] = 5
    local b = FM.ExpectedBreakdown(select(6, FM.WorthNow(true)), env.clock)
    local own, all = Item(b.own, GLOVES), Item(b.all, GLOVES)
    H.same({ own.run, own.wait, all.run, all.wait }, { 2, 2, 2, 5 }, "Bee's 3 gloves wait in all characters' part")
    local potions = Item(b.own, POTION)
    H.same({ potions.run, potions.wait }, { 5, 5 }, "5 potions running, 5 waiting")
    Near(potions.ignore, potions.gain - potions.waitGain, "checked: the 5 kept are own use, their part leaves")
    Near(b.own.ignore, b.own.gain - potions.waitGain, "this character's number without own use")
    Near(b.all.ignore, b.all.gain - Item(b.all, POTION).waitGain, "all characters' number without own use")
    H.eq(b.all.gain > b.own.gain, true, "all characters hold more for sale")
    H.eq(FM.ExpectedNow("*", true), b.all.ignore, "FM.ExpectedNow: all characters, own use left out")
    H.eq(FM.ExpectedNow("*", false), b.all.gain, "FM.ExpectedNow: all characters, every purchase")
end)

---------------------------------------------------------------- the day's line

H.test("expected: one line per day, replaced through the day, a new one the next day, none from a reading left out", function()
    local FM, env, state, r = Shop()
    local day = FM.PerfStart("day", env.clock)
    FM.RecordWorth(true)
    local list = r.expected.Ada
    H.eq(#list, 1, "the reading wrote the day's line")
    local first = list[1]
    H.eq(#FM.Split(first, ","), 5, "stamp and four numbers")
    local b = FM.ExpectedBreakdown(select(6, FM.WorthNow(true)), env.clock)
    H.same({ Field(FM, first, 2), Field(FM, first, 3), Field(FM, first, 4), Field(FM, first, 5) },
        { math.floor(b.own.gain + 0.5), math.floor(b.all.gain + 0.5), math.floor(b.own.ignore + 0.5),
            math.floor(b.all.ignore + 0.5) }, "own, all, own without own use, all without it")
    -- later the same day: the line is replaced
    env.clock = env.clock + 2 * HOUR
    state.bags[GLOVES] = 1
    FM.RecordWorth(true)
    H.eq(#list, 1, "still one line")
    H.eq(list[1] ~= first, true, "replaced")
    H.eq(FM.Unstamp(list[1]:match("^(%w+),")), env.clock - env.clock % 60, "by the newest reading")
    -- the next day: a new line
    env.clock = day + DAY + 9 * HOUR
    FM.RecordWorth(true)
    H.eq(#list, 2, "a line for the new day")
    -- a reading the guard leaves out writes nothing
    env.clock = day + 2 * DAY + 9 * HOUR
    FM.HeldJump = function() return 50000 end
    FM.RecordWorth(true)
    H.eq(FM.Split(r.worth.Ada[#r.worth.Ada], ",")[7], "x", "the reading is left out")
    H.eq(#list, 2, "no line for its day")
    -- nothing for sale: a line of zeros
    FM.ExpectedRecord(r, "Ada", day + 3 * DAY, { own = { items = {}, running = {} }, all = { items = {}, running = {} } })
    H.eq(Field(FM, list[#list], 2), 0, "nothing for sale: 0")
    -- at most 800 days per character, the oldest go
    local old = {}
    for i = 1, 805 do old[i] = FM.Stamp(day - (806 - i) * DAY) .. ",1,1,1,1" end
    r.expected.Ada = old
    FM.ExpectedRecord(r, "Ada", day + 4 * DAY, { own = { items = {}, running = {} }, all = { items = {}, running = {} } })
    H.eq(#r.expected.Ada, 800, "capped at 800 lines")
    H.eq(FM.Unstamp(r.expected.Ada[800]:match("^(%w+),")), day + 4 * DAY - (day + 4 * DAY) % 60, "the new day kept")
end)

H.test("expected: the saved part at a moment: the newest day at or before it, any character for all of them", function()
    local FM, _, _, r = Session(nil, DAY1 + 10 * DAY)
    FM.PerfSetIgnoreOwn(false)
    r.expected = {
        Ada = { FM.Stamp(DAY1 + 20 * HOUR) .. "," .. B(1000) .. "," .. B(2000) .. "," .. B(500) .. "," .. B(1500) .. ",b",
            FM.Stamp(DAY1 + 2 * DAY + 20 * HOUR) .. ",-" .. B(300) .. "," .. B(4000) .. ",-" .. B(400) .. "," .. B(3500) },
        Bee = { FM.Stamp(DAY1 + DAY + 22 * HOUR) .. "," .. B(700) .. "," .. B(2500) .. "," .. B(700) .. "," .. B(2400) },
    }
    H.eq(FM.ExpectedAt(DAY1 + 10 * HOUR, "Ada"), nil, "before the first line: nothing")
    H.same({ FM.ExpectedAt(DAY1 + DAY + 23 * HOUR, "Ada") }, { 1000, true, DAY1 + 20 * HOUR }, "a day without a line: the one before")
    H.eq(FM.ExpectedAt(DAY1 + DAY + 23 * HOUR, "Ada", true), 500, "own use left out")
    H.eq(FM.ExpectedAt(DAY1 + 3 * DAY, "Ada"), -300, "a loss keeps its sign")
    H.eq(FM.ExpectedAt(DAY1 + 3 * DAY, "Ada", true), -400, "and without own use")
    H.same({ FM.ExpectedAt(DAY1 + DAY + 23 * HOUR, "*") }, { 2500, false, DAY1 + DAY + 22 * HOUR }, "all: Bee's newer line")
    H.eq(FM.ExpectedNow("Bee", false), 700, "another character right now: its last saved day")
    -- a reading whose last number is 11 copper ends in ",b" too: five fields, no estimate
    r.expected.Cy = { FM.Stamp(DAY1 + 20 * HOUR) .. "," .. B(1) .. "," .. B(1) .. "," .. B(1) .. "," .. B(11) }
    H.eq(B(11), "b", "11 copper reads b")
    H.eq(select(2, FM.ExpectedAt(DAY1 + DAY, "Cy")), false, "a reading, not an estimate")
    -- of one day, a reading wins over an estimate at the day's end
    table.insert(r.expected.Bee, FM.Stamp(DAY1 + 3 * DAY - 60) .. "," .. B(1) .. "," .. B(9999) .. "," .. B(1) .. "," .. B(9999) .. ",b")
    H.eq(FM.ExpectedAt(DAY1 + 3 * DAY, "*"), 4000, "day 3: Ada's reading, not Bee's later estimate")
    H.eq(FM.ExpectedAt(DAY1 + DAY + 23 * HOUR, "*", true), 2400, "all without own use")
end)

---------------------------------------------------------------- the one-time fill

-- Ada bought 3 gloves at 60s on day 1, posted them at 1g for 24h at 10:00; one sold at 15:00 (its mail read at
-- 16:00), two came back unsold at the end on day 2 and are in her bags. Bee posted a looted ring (no cost)
local function History()
    local now = DAY1 + 3 * DAY + 12 * HOUR
    local FM, env, state, r = Session(nil, now)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 3, 18000)
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 3, 10000, 3, "i")
    SaleMail(FM, r, NAMES[GLOVES], 1, 10000, DAY1 + 15 * HOUR, DAY1 + 16 * HOUR)
    Post(FM, r, DAY1 + 11 * HOUR, RING, 1, 5000, 3, "i", "Bee")
    r.owned.Ada = { t = now - HOUR, list = "", full = 1, v = 2 }
    state.bags[GLOVES] = 2
    return FM, env, state, r
end

H.test("expected: the fill estimates each day's end from your posts: running, then back and waiting", function()
    local FM, _, _, r = History()
    FM.FillExpected(r, true)
    H.eq(r.expectedFill, 1, "marked done")
    local list = r.expected.Ada
    H.eq(#list, 3, "a line for each day from the first post to yesterday")
    for i, line in ipairs(list) do
        H.eq(line:sub(-2), ",b", "estimated: " .. i)
        H.eq(FM.Unstamp(line:match("^(%w+),")), DAY1 + i * DAY - 60, "at the day's last minute: " .. i)
    end
    -- day 1: 2 of the 3 still running at 1g, at no buyers' share (50%), each listing's deposit 1s
    local running = 2 * Running(0.5, 10000, 6000, 100)
    H.eq(Field(FM, list[1], 2), math.floor(running + 0.5), "day 1: the 2 running")
    -- day 2 and 3: they came back at 10:00 on day 2 and wait (posted within 7 days)
    local waiting = 2 * Waiting(0.5, 10000, 6000, 100)
    H.eq(Field(FM, list[2], 2), math.floor(waiting + 0.5), "day 2: the 2 back, waiting")
    H.eq(Field(FM, list[3], 2), math.floor(waiting + 0.5), "day 3: still waiting")
    for i = 1, 3 do
        H.eq(Field(FM, list[i], 3), Field(FM, list[i], 2), "all characters: Bee's ring has no cost: " .. i)
        H.eq(Field(FM, list[i], 4), Field(FM, list[i], 2), "the numbers without own use are the same: " .. i)
    end
    H.eq(#r.expected.Bee, 3, "Bee gets the days from her first post")
    H.eq(Field(FM, r.expected.Bee[1], 2), 0, "her own part: nothing with a cost")
    H.eq(select(2, FM.ExpectedAt(DAY1 + DAY + 23 * HOUR, "Ada")), true, "an estimated day")
end)

H.test("expected: the fill: a piece you cancelled waits from then on, the others run (FRV-1170)", function()
    local FM, _, _, r = Session(nil, DAY1 + 2 * DAY + 12 * HOUR)
    Buy(r, DAY1 + 8 * HOUR, GLOVES, 3, 18000)
    -- 3 posted for 24h at 10:00 on day 1, one cancelled at 20:00; the other 2 run over midnight
    Post(FM, r, DAY1 + 10 * HOUR, GLOVES, 3, 10000, 3)
    r.events[#r.events + 1] = table.concat({ FM.Stamp(DAY1 + 20 * HOUR), "Ada", "ocancel", GLOVES, B(1), B(10000), "a1",
        FM.Stamp(DAY1 + 19 * HOUR) }, ",")
    r.owned.Ada = { t = DAY1 + 2 * DAY + 11 * HOUR, list = "", full = 1, v = 2 }
    FM.FillExpected(r, true)
    local list = r.expected.Ada
    H.eq(#list, 2, "a line for each day before today")
    H.eq(Field(FM, list[1], 2), math.floor(2 * Running(0.5, 10000, 6000, 100) + Waiting(0.5, 10000, 6000, 100) + 0.5),
        "day 1: 2 running, 1 waiting")
    H.eq(Field(FM, list[2], 2), math.floor(3 * Waiting(0.5, 10000, 6000, 100) + 0.5), "day 2: all 3 waiting")
end)

H.test("expected: the fill runs once and keeps the days that have a line", function()
    local FM, _, _, r = History()
    local kept = FM.Stamp(DAY1 + DAY + 20 * HOUR) .. "," .. B(777) .. "," .. B(777) .. "," .. B(777) .. "," .. B(777)
    r.expected = { Ada = { kept } }
    FM.FillExpected(r, true)
    H.eq(#r.expected.Ada, 3, "two days filled, day 2 kept")
    H.eq(r.expected.Ada[2], kept, "day 2's own line, in its place")
    r.expected.Ada[1] = "changed"
    FM.FillExpected(r, true)
    H.eq(r.expected.Ada[1], "changed", "marked: not again")
    -- in slices: one replay a frame, the mark at the end
    local FM2, env2, _, r2 = History()
    FM2.FillExpected(r2)
    H.eq(r2.expectedFill, nil, "not done in one frame")
    env2.FlushTimers()
    H.eq(r2.expectedFill, 1, "done after the slices")
    H.eq(#r2.expected.Ada, 3, "the same lines")
    -- no post at all: nothing to fill, marked
    local FM3, _, _, r3 = Session(nil, DAY1)
    FM3.FillExpected(r3, true)
    H.eq(r3.expectedFill, 1, "nothing to fill")
end)

---------------------------------------------------------------- the Expected view (FRV-474)

local function Values(series)
    local out = {}
    for i, p in ipairs(series.periods) do out[i] = { p.value, p.change } end
    return out
end

H.test("expected view: Realized plus the saved gain at each period's end, the day before where a day has none", function()
    local FM, env, _, r = History()
    FM.FillExpected(r, true)
    -- day 2's own reading, later replaced by a real one
    r.expected.Ada[2] = FM.Stamp(DAY1 + DAY + 23 * HOUR) .. "," .. B(5000) .. "," .. B(6000) .. "," .. B(4000) .. "," .. B(5500)
    local series = FM.PerfSeries("day", env.clock, "Ada", false)
    series.live = false -- the saved part only (the live one is ExpectedNow's)
    local v = FM.PerfExpectedValues(series, "Ada", false, env.clock)
    local n = #series.periods
    local function At(i) return (FM.ExpectedAt(series.periods[i].to - 1, "Ada", false)) or 0 end
    for i, p in ipairs(series.periods) do
        if i < n then
            H.eq(v.values[i], p.value + At(i), "dot " .. i .. ": Realized plus the gain at its end")
        end
    end
    -- the days: day 1's estimate, day 2's own line, day 3's estimate; today takes day 3's (the newest before now)
    local today = n
    H.eq(v.gains[today], (FM.ExpectedAt(env.clock, "Ada", false)), "today: the newest line before now")
    H.eq(v.gains[today - 2], 5000, "day 2: its own line")
    H.eq(v.estimated[today - 2], false, "not estimated")
    H.eq(v.estimated[today - 1], true, "day 3: estimated")
    H.eq(v.changes[today - 2], v.values[today - 2] - v.values[today - 3], "a dot's change against the one before")
    H.eq(v.change, v.values[today] - v.startGain, "the big number: over the dots shown")
    H.eq(v.startGain, 0, "nothing saved before the first dot")
    -- checked "Ignore non-profit purchases": the numbers without own use
    local own = FM.PerfExpectedValues(FM.PerfSeries("day", env.clock, "Ada", false), "Ada", true, env.clock)
    H.eq(own.gains[today - 2], 4000, "own use left out")
    -- all characters: the all field
    local all = FM.PerfSeries("day", env.clock, "*", false)
    all.live = false
    H.eq(FM.PerfExpectedValues(all, "*", false, env.clock).gains[today - 2], 6000, "all characters")
    H.eq(FM.PerfExpectedValues(all, "*", true, env.clock).gains[today - 2], 5500, "all characters, own use left out")
end)

H.test("expected view: weeks and months take the gain at each period's end", function()
    local FM, env, _, r = History()
    FM.FillExpected(r, true)
    for _, mode in ipairs({ "week", "month" }) do
        local series = FM.PerfSeries(mode, env.clock, "Ada", false)
        series.live = false
        local v = FM.PerfExpectedValues(series, "Ada", false, env.clock)
        local n = #series.periods
        for i = 1, n - 1 do
            local p = series.periods[i]
            H.eq(v.values[i], p.value + ((FM.ExpectedAt(p.to - 1, "Ada", false)) or 0), mode .. " " .. i)
        end
        H.eq(v.gains[n], (FM.ExpectedAt(env.clock, "Ada", false)), mode .. ": the last one now")
    end
end)

H.test("expected view: the switch changes no Realized number, in both views of own use", function()
    local FM, env, _, r = History()
    FM.RecordWorth(true)
    local saved = r.expected
    local before = {}
    for _, own in ipairs({ false, true }) do
        before[own] = Values(FM.PerfSeries("day", env.clock, "Ada", own))
    end
    -- without any saved Expected line, then with the fill's lines, in the Expected view
    r.expected = nil
    for _, own in ipairs({ false, true }) do
        H.same(Values(FM.PerfSeries("day", env.clock, "Ada", own)), before[own], "no Expected line: " .. tostring(own))
    end
    r.expected = saved
    FM.FillExpected(r, true)
    FM.PerfSetView("expected")
    for _, own in ipairs({ false, true }) do
        local series = FM.PerfSeries("day", env.clock, "Ada", own)
        H.same(Values(series), before[own], "the Realized dots stay: " .. tostring(own))
        FM.PerfExpectedValues(series, "Ada", own, env.clock)
        H.same(Values(series), before[own], "and the Expected view leaves them as they are: " .. tostring(own))
    end
end)

H.test("expected view: Realized on a fresh install, the choice saved per character and kept over a reload", function()
    local FM, env = Session(nil, DAY1)
    local function Login(e)
        e.C_Timer.NewTicker = function() end -- the readings' ticker
        e.FireEvent("PLAYER_LOGIN")
    end
    Login(env)
    H.eq(FM.PerfView(), "realized", "a fresh install opens Realized")
    H.eq(FM.CHAR_SETTINGS.perfView, true, "follows the Settings scope")
    FM.PerfSetView("expected")
    H.eq(FM.PerfView(), "expected", "switched")
    H.eq(FM.GetSettings().perfView, "expected", "saved")
    FM.PerfSetView("anything")
    H.eq(FM.PerfView(), "realized", "anything else is Realized")
    FM.PerfSetView("expected")
    -- a /reload: the saved variables load again
    local again, againEnv = Session(nil, DAY1 + 60, env.ForeverMarketDB)
    Login(againEnv)
    H.eq(again.PerfView(), "expected", "after a reload")
    -- This character: its own choice; another character keeps the shared one
    again.SetSettingsScope("char")
    again.PerfSetView("realized")
    H.eq(again.PerfView(), "realized", "this character's own")
    local bee, beeEnv = Session("Bee", DAY1 + 120, env.ForeverMarketDB)
    Login(beeEnv)
    H.eq(bee.PerfView(), "expected", "another character: the shared choice")
end)
