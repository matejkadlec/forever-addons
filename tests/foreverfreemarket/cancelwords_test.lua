-- ForeverFreeMarket scan/Ledger.lua: a sale and an expiry told from a cancel (FRV-826). The client fires AUCTION_CANCELED for
-- every auction of yours that sells or runs out while you are online too, next to AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION.
-- Rules:
--   * an event with the AH's word on the same auction within seconds, before or after it, is no cancel: no ocancel line,
--     the auction stays in the last list until the next read, which logs what sold or ran out; each word takes one event
--   * an event without a word is a cancel, logged at once as before, also right after a part of the stack sold
--   * the read takes a vanished auction the AH said sold (one unit, or a stack while you watched) for sold and one it
--     said ran out for gone, never for cancelled
--   * FM.RepairCancels mends the lines of before once per realm bucket; a stray bucket folded into a mended log is
--     mended first; the batches of your listings the logs still hold are recorded again, a batch that comes out the
--     same keeps its counted share
-- What each kind of line becomes, and the record read from it: tests/fixtures/listings_cases.txt (both languages)
-- Your auctions, their sales, their ends and your cancels are those of the test Auction House (tests/lib/test_ah.lua), and so
-- is every list read. The AH's word and the event of a sale or an expiry are fired by hand: which comes first, and which one
-- never comes, is what the tests are about.

local H = require("harness")
local AH = require("test_ah")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua" }
local B = F.Base36
local NOW = 400000 -- minutes since FM.EPOCH
local SWORD, CLOTH = 2488, 4306
local SOLD, EXPIRED = 4, 5 -- Enum.AuctionHouseNotification
local CANCEL = 0.2 -- seconds until a cancel is answered

local function Load()
    local w = AH.With(FILES, { items = AH.Goods({ [CLOTH] = "Silk Cloth" }), wholeSeconds = true, frame = 0.1,
        delay = { cancel = { CANCEL, CANCEL, CANCEL } } })
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW * 60
    FM.PlayerName = function() return "Tester" end
    local r = FM.R()
    env.moves = {}
    FM.DataMoved = function(why) env.moves[#env.moves + 1] = why end
    return FM, env, r, w
end

-- Auctions of yours on the server: rows of { id, item, units, unit price, seconds left }
local function Posted(w, rows)
    for _, row in ipairs(rows) do w.MyAuction(row[2], row[4], row[3], nil, { id = row[1], left = row[5] or 80000 }) end
end

-- The client's list of your auctions is asked for and read (half a second after it came)
local function Read(w, rows)
    Posted(w, rows or {})
    H.eq(w.Owned(), true, "the list came")
    w.Run(0.6)
end

local function OpenAH(FM)
    FM.ahOpen, FM.ahOpenedAt = true, FM.Now()
end

-- What happens to an auction of yours on the server, without a word of it (w.open is not set): `units` of it are bought (all
-- without them), or it runs out. mailed: the sale's mail has gone out, so no list shows its sold row
local function Bought(w, id, units, mailed)
    H.eq(w.OtherBuys(id, units), true, "auction " .. id .. " runs")
    if mailed then
        local sale = w.server.sales[#w.server.sales]
        sale.at = sale.at - 3600
    end
end
local function RunsOut(w, id) H.eq(w.MyExpires(id), true, "auction " .. id .. " runs") end

local function Word(w, id, kind) w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", kind or SOLD, "the item", id) end
local function Event(w, id) w.Fire("AUCTION_CANCELED", id) end

-- You cancel it, and the server's answer comes
local function Cancel(w, id)
    w.inClick = true
    w.env.C_AuctionHouse.CancelAuction(id)
    w.inClick = nil
    w.Run(CANCEL + 0.05)
    H.eq(w.server.cancelled[#w.server.cancelled].id, id, "cancelled")
end

-- The lines on your auctions logged: { kind, units, auction }
local function Lines(FM, r)
    local out = {}
    for _, line in ipairs(r.events) do
        local f = FM.Split(line, ",")
        if f[3]:match("^o") then out[#out + 1] = { f[3], FM.Dec(f[5]), FM.Dec(f[7]) } end
    end
    return out
end

local function Listed(FM, r)
    local out = {}
    for entry in r.owned.Tester.list:gmatch("[^,]+") do
        local f = FM.Split(entry, ":")
        out[#out + 1] = FM.Dec(f[1]) .. ":" .. FM.Dec(f[3]) .. f[5]
    end
    table.sort(out)
    return table.concat(out, " ")
end

for _, order in ipairs({ "the word first", "the event first" }) do
    local function Both(w, id, kind)
        if order == "the word first" then Word(w, id, kind) end
        Event(w, id)
        if order == "the word first" then return end
        w.Run(1)
        Word(w, id, kind)
    end

    H.test("a sale and an expiry while you are online are no cancel: " .. order .. " (FRV-826)", function()
        local FM, env, r, w = Load()
        OpenAH(FM)
        Read(w, { { 1, SWORD, 1, 1500 }, { 2, CLOTH, 20, 90 }, { 3, CLOTH, 10, 95, 90 }, { 4, SWORD, 1, 1600 } })
        w.Run(60)
        env.moves = {}
        Bought(w, 1) -- one item sold
        Both(w, 1)
        Bought(w, 2, 5) -- a part of a stack sold: the rest runs on
        Both(w, 2)
        RunsOut(w, 3)
        Both(w, 3, EXPIRED)
        H.same(Lines(FM, r), {}, "no line of a cancel")
        H.eq(Listed(FM, r), "1:1a 2:20a 3:10a 4:1a", "the last list as it was: the next read judges it")
        local sale = 0
        for _, why in ipairs(env.moves) do if why == "sale" then sale = sale + 1 end end
        H.eq(sale, 3, "each is new data for the plan")
        -- the next read: the sold rows and the running rest
        w.Run(60)
        Read(w)
        H.eq(Listed(FM, r), "1:1s 2:15a 2:5s 4:1a", "what the AH lists now")
        local lines = Lines(FM, r)
        table.sort(lines, function(a, b) return a[3] < b[3] end)
        H.same(lines, { { "osold", 1, 1 }, { "osold", 5, 2 }, { "ogone", 10, 3 } }, "sold, a part sold, gone")
        -- a cancel of the rest a moment after another part of it sold: one word for two events
        Bought(w, 2, 3)
        Both(w, 2)
        w.Run(1)
        Cancel(w, 2)
        lines = Lines(FM, r)
        H.eq(#lines, 4, "one line")
        H.same(lines[4], { "ocancel", 15, 2 }, "the event no word came to is the cancel")
        H.eq(Listed(FM, r):find("2:15a", 1, true), nil, "and takes the auction off the list")
        -- the read after it takes the units sold before the cancel off its line, as before (FRV-315)
        w.Run(60)
        Read(w)
        H.same(Lines(FM, r)[4], { "ocancel", 12, 2 }, "12 of the 15 were cancelled")
    end)
end

H.test("a real cancel is logged at once, a word much later takes nothing back (FRV-826)", function()
    local FM, _, r, w = Load()
    OpenAH(FM)
    Read(w, { { 1, SWORD, 1, 1500 }, { 2, SWORD, 1, 1600 } })
    Cancel(w, 1)
    H.same(Lines(FM, r), { { "ocancel", 1, 1 } }, "at once")
    H.eq(Listed(FM, r), "2:1a", "off the list")
    w.Run(6)
    Word(w, 1)
    H.same(Lines(FM, r), { { "ocancel", 1, 1 } }, "a word 6 seconds later is not of that event")
    -- a word of the auction next to it: not its word
    Word(w, 7)
    Cancel(w, 2)
    H.same(Lines(FM, r), { { "ocancel", 1, 1 }, { "ocancel", 1, 2 } }, "another auction's word")
end)

H.test("the event first: the auction goes back into a list another cancel changed since, an unread post's line goes (FRV-826)", function()
    local FM, _, r, w = Load()
    OpenAH(FM)
    Read(w, { { 1, CLOTH, 20, 90 }, { 2, SWORD, 1, 1600 } })
    Posted(w, { { 3, CLOTH, 8, 90 } })
    r.posts[#r.posts + 1] = table.concat({ B(NOW), "Tester", CLOTH, B(8), B(90), "2", "c", B(3) }, ",")
    Bought(w, 1)
    Event(w, 1)
    Cancel(w, 2)
    Bought(w, 3) -- what no read had yet
    Event(w, 3)
    H.eq(Listed(FM, r), "", "all three off the list at first")
    Word(w, 1)
    Word(w, 3)
    H.eq(Listed(FM, r), "1:20a", "the sold one is back")
    H.same(Lines(FM, r), { { "ocancel", 1, 2 } }, "the cancel alone stays")
    -- a read between the event and its word: the line says what the word says, or goes with the read's own line
    Read(w, { { 4, SWORD, 1, 1700 }, { 5, SWORD, 1, 1800 } })
    w.Run(6) -- (the reads those words and events brought are over)
    local before = #Lines(FM, r)
    Bought(w, 4, nil, true)
    Event(w, 4)
    Bought(w, 5)
    Event(w, 5)
    Read(w)
    H.eq(Listed(FM, r):find("4:", 1, true), nil, "the read shows nothing of the one")
    H.eq(Listed(FM, r):find("5:1s", 1, true) ~= nil, true, "and the other one sold")
    Word(w, 4)
    Word(w, 5)
    local lines, after = Lines(FM, r), {}
    for i = before + 1, #lines do after[#after + 1] = lines[i] end
    table.sort(after, function(a, b) return a[3] < b[3] end)
    H.same(after, { { "osold", 1, 4 }, { "osold", 1, 5 } }, "each sold once")
end)

H.test("the read: an auction gone from the list goes by the AH's word, else as before (FRV-826)", function()
    local FM, _, r, w = Load()
    OpenAH(FM)
    Read(w, { { 1, SWORD, 1, 1500 }, { 2, CLOTH, 20, 90 }, { 3, SWORD, 1, 1600 }, { 4, SWORD, 1, 1700 } })
    w.Run(60)
    Bought(w, 1, nil, true)
    Word(w, 1)
    Bought(w, 2, nil, true)
    Word(w, 2)
    RunsOut(w, 3)
    Word(w, 3, EXPIRED)
    w.server.auctions[4].died = w.env.clock -- a cancel the AddOn heard nothing of
    w.Run(60)
    Read(w, { { 9, SWORD, 1, 1000 } }) -- none of the four, no sold row either
    H.eq(Listed(FM, r), "9:1a", "the list")
    local lines = Lines(FM, r)
    table.sort(lines, function(a, b) return a[3] < b[3] end)
    H.same(lines, { { "osold", 1, 1 }, { "osold", 20, 2 }, { "ogone", 1, 3 }, { "ocancel", 1, 4 } }, "while you watched")
    -- away from the AH until they were over: one unit is sold by its word; of a stack a part may have expired
    Read(w, { { 11, SWORD, 1, 1500, 600 }, { 12, CLOTH, 20, 90, 600 }, { 13, SWORD, 1, 1600, 600 } })
    FM.ahOpen = false
    w.Run(120)
    Bought(w, 11)
    Word(w, 11)
    Bought(w, 12, 5)
    Word(w, 12)
    w.o.frame = 10 -- (two hours away: nothing happens in them but the end of the two)
    w.Run(480)
    RunsOut(w, 12)
    RunsOut(w, 13)
    w.Run(6720)
    w.o.frame = 0.1
    OpenAH(FM)
    Read(w)
    local away = {}
    for _, line in ipairs(Lines(FM, r)) do if line[3] > 10 then away[#away + 1] = line end end
    table.sort(away, function(a, b) return a[3] < b[3] end)
    H.same(away, { { "osold", 1, 11 }, { "ogone", 20, 12 }, { "ogone", 1, 13 } }, "while you were away")
end)

H.test("your listings now: an auction the AH said ran out is not listed any more (FRV-826)", function()
    local FM, _, _, w = Load()
    OpenAH(FM)
    Read(w, { { 1, CLOTH, 20, 90 }, { 2, CLOTH, 10, 95 } })
    H.eq(FM.OwnListings()[tostring(CLOTH)].n, 30, "both")
    w.Run(60)
    RunsOut(w, 1)
    Word(w, 1, EXPIRED)
    Event(w, 1)
    H.eq(FM.OwnListings()[tostring(CLOTH)].n, 10, "the other alone, before a read")
end)

-- A log of 1.88 to 1.215.0: a post of 5 swords 2 days ago, two sold within the first hour and one cancelled 5 hours later
-- (the AH's words next to the first two), a post of 6 cloth 1 day ago sold out in an hour
local function OldLog(r)
    local function Line(list, ...) r[list][#r[list] + 1] = table.concat({ ... }, ",") end
    local at, cloth = NOW - 2 * 1440, NOW - 1440
    Line("events", B(at - 200), "Tester", "ogone", "999", B(1), B(1), "zz", B(at - 210)) -- the log reaches back before the posts
    Line("posts", B(at), "Tester", SWORD, B(5), B(1500), "2", "i", "a1")
    for i, ago in ipairs({ 30, 50 }) do
        Line("events", B(at + ago), "Tester", "nsold", "Short Sword", "a" .. i, B(20))
        Line("events", B(at + ago), "Tester", "ocancel", SWORD, B(1), B(1500), "a" .. i, B(at + 1))
    end
    Line("events", B(at + 300), "Tester", "ocancel", SWORD, B(1), B(1500), "a3", B(at + 1))
    Line("posts", B(cloth), "Tester", CLOTH, B(6), B(90), "2", "c", "c1")
    Line("events", B(cloth + 60), "Tester", "ocancel", CLOTH, B(6), B(90), "c1", B(cloth + 1))
    Line("events", B(cloth + 60), "Tester", "nsold", "Silk Cloth", "c1", B(20))
    r.owned.Tester = { t = 0, list = "", v = 2 }
end

H.test("the repair: the batches the logs hold are recorded again, older ones and equal ones' shares stay (FRV-826)", function()
    local FM, env, r, w = Load()
    H.eq(r.cancelsRepair, FM.CANCELS_REPAIR, "a new bucket is marked")
    OldLog(r)
    r.owned.Tester.t = FM.EPOCH + (NOW - 60) * 60
    r.cancelsRepair, r.batchesFill = nil, 1
    local at, cloth, old = NOW - 2 * 1440, NOW - 1440, NOW - 30 * 1440
    -- as recorded until now: an old batch, the swords with the units they come out with (sold 0), no batch of the cloth
    r.batches[tostring(SWORD)] = B(old) .. "," .. B(4) .. "," .. B(1) .. "," .. B(40) .. ";" .. B(at) .. "," .. B(5) .. ",0," .. B(55)
    r.batches[tostring(CLOTH)] = B(old) .. "," .. B(9) .. "," .. B(9) .. "," .. B(70) .. ";" .. B(cloth) .. "," .. B(3) .. ",0," .. B(60)
    FM.realm = nil
    r = FM.R() -- the next login
    H.same({ r.cancelsRepaired.sold, r.cancelsRepaired.gone, r.cancelsRepaired.dropped, r.cancelsRepaired.kept }, { 2, 0, 1, 1 },
        "two swords sold, the cloth's line gone, one cancel stays")
    local function Batches(key)
        local out = {}
        for _, b in ipairs((FM.OwnBatches(tostring(key)))) do out[#out + 1] = { b.t, b.n, b.sold, b.q } end
        return out
    end
    H.same(Batches(SWORD), { { old, 4, 1, 0.4 }, { at, 5, 2, 0.55 } }, "2 of 5 sold; the counted share stays")
    H.same(Batches(CLOTH), { { old, 9, 9, 0.7 }, { cloth, 6, 6, nil } }, "sold out; another number of units, no share")
    H.eq(r.batchesFill, FM.BATCHES_FILL, "marked")
    w.Run(10)
    local said = env.printed[#env.printed] or ""
    H.eq(said:find("3 sales and expiries had been logged as cancels, 1 cancels stay", 1, true) ~= nil, true, "chat says so")
    -- the next login changes nothing
    local events, swords = table.concat(r.events, "\n"), r.batches[tostring(SWORD)]
    FM.realm = nil
    r = FM.R()
    H.same({ table.concat(r.events, "\n"), r.batches[tostring(SWORD)] }, { events, swords }, "once")
end)

-- A bucket at the fill's mark of before, its sword posts ({ minutes ago, units, character, cancelled after }), each sold
-- out within the hour by the AH's word or really cancelled, its recorded batches ({ minutes ago, units, sold, share }) and
-- when each character last looked at its auctions (minutes ago); extra(Line): more lines of the log, which reaches back 9
-- days. Returns a table: Login(minutes later, looked) = the batches after the next login, Pass() = after a pass of Picks
local function Refill(posts, batches, looked, extra)
    local FM, env, r, w = Load()
    local function Line(list, ...) r[list][#r[list] + 1] = table.concat({ ... }, ",") end
    Line("events", B(NOW - 9 * 1440), "Tester", "ogone", "999", B(1), B(1), "zz", B(NOW - 9 * 1440 - 10))
    if extra then extra(Line) end
    for i, p in ipairs(posts) do
        local at, name, over = NOW - p[1], p[3] or "Tester", p[4] or 60
        Line("posts", B(at), name, SWORD, B(p[2]), B(90), "2", "c", "p" .. i)
        Line("events", B(at + over), name, "ocancel", SWORD, B(p[2]), B(90), "p" .. i, B(at + 1))
        if not p[4] then Line("events", B(at + over), name, "nsold", "Short Sword", "p" .. i, B(20)) end
    end
    local lines = {}
    for i, b in ipairs(batches) do lines[i] = B(NOW - b[1]) .. "," .. B(b[2]) .. "," .. B(b[3]) .. "," .. (b[4] and B(b[4]) or "") end
    r.batches[tostring(SWORD)] = lines[1] and table.concat(lines, ";") or nil
    r.cancelsRepair, r.batchesFill = nil, 1
    local run, later = { FM = FM }, 0
    local function Batches()
        local out = {}
        for i, b in ipairs((FM.OwnBatches(tostring(SWORD)))) do
            out[i] = { NOW - b.t, b.n, b.sold, b.q and math.floor(b.q * 100 + 0.5) }
        end
        return out
    end
    function run.Login(after, look)
        later = later + after
        w.o.frame = 60
        w.Run(FM.EPOCH + (NOW + later) * 60 - env.clock)
        for name, ago in pairs(look or {}) do r.owned[name] = { t = env.clock - ago * 60, list = "", v = 2 } end
        FM.realm = nil
        r = FM.R()
        run.r = r
        return Batches()
    end
    function run.Pass()
        FM.ListingsRecord(NOW + later)
        return Batches()
    end
    run.first = run.Login(0, looked)
    return run
end

local function Done(run, what)
    H.same({ run.r.batchesFill, run.r.batchesFrom }, { run.FM.BATCHES_FILL }, (what or "read") .. ": marked, nothing waits")
end

H.test("the repair: a mail sent long before the log's oldest other line does not reach further back (FRV-826)", function()
    local old = { 20 * 1440, 10, 3, 60 } -- 3 of 10 sold: the lines that told it are gone from the log
    local posts, batches = { { old[1], 10 }, { 3 * 1440, 6 } }, { old, { 3 * 1440, 6, 0, 50 } }
    for _, kind in ipairs({ "mexpired", "mcancelled" }) do
        local run = Refill(posts, batches, { Tester = 60 }, function(Line)
            Line("events", B(NOW - 25 * 1440), "Tester", kind, "Short Sword")
        end)
        H.same(run.first, { old, { 3 * 1440, 6, 6, 50 } }, kind .. ": the batch of 20 days ago stays as recorded, the other is read again")
        Done(run)
    end
end)

H.test("the repair: a batch with a post still running waits for the look after its end (FRV-826)", function()
    -- 20 sold out 5 hours ago, recorded as 0 sold: by the mended lines the post runs 3 more hours
    local older = { 2 * 1440, 7, 7, 60 }
    local run = Refill({ { 2 * 1440, 7 }, { 300, 20 } }, { { 2 * 1440, 7, 0, 60 }, { 300, 20, 0, 45 } }, { Tester = 10 })
    H.same(run.first, { older, { 300, 20, 0, 45 } }, "kept as recorded, the older one read")
    H.same({ run.r.batchesFill, run.r.batchesFrom }, { 1, NOW - 300 }, "the fill is not done")
    H.same(run.Login(60), run.first, "a login an hour later: still running")
    H.same(run.Login(600), run.first, "over, not looked at yet")
    H.same(run.Login(10, { Tester = 5 }), { older, { 300, 20, 20, 45 } }, "looked at: 20 of 20 sold, with its share")
    Done(run)
    H.same(run.Pass(), { older, { 300, 20, 20, 45 } }, "a pass adds nothing")
end)

H.test("the repair: a post of a character that has not looked since takes no recorded batch away (FRV-826)", function()
    -- the alt's post of 6 days ago is not over by its list; the batches after it are read again all the same
    local posts = { { 6 * 1440, 4, "Alt" }, { 5 * 1440, 5 }, { 4 * 1440, 6 }, { 2 * 1440, 7 } }
    local looked = { Tester = 60, Alt = 7 * 1440 }
    local run = Refill(posts, { { 5 * 1440, 5, 0, 40 }, { 4 * 1440, 6, 1, 50 }, { 2 * 1440, 7, 0, 60 } }, looked)
    H.same(run.first, { { 5 * 1440, 5, 5, 40 }, { 4 * 1440, 6, 6, 50 }, { 2 * 1440, 7, 7, 60 } }, "all three, now sold, with their shares")
    Done(run)
    -- after the newest recorded batch one that is not closed still ends it: a later pass records it once it is
    posts = { { 5 * 1440, 5 }, { 3 * 1440, 4, "Alt" }, { 2 * 1440, 7 } }
    run = Refill(posts, { { 5 * 1440, 5, 0, 40 } }, looked)
    H.same(run.first, { { 5 * 1440, 5, 5, 40 } }, "up to the alt's")
    Done(run)
end)

H.test("the repair: posts of a kept batch start no other one, and none recorded is lost beside it (FRV-826)", function()
    for _, days in ipairs({ 5, 2 }) do
        -- the alt's post, left out until now, joins the first batch: the hours of the batches shift by 30 minutes
        local at = days * 1440
        local posts = { { at + 30, 4, "Alt" }, { at, 5 }, { at - 45, 6 }, { at - 75, 7 } }
        local batches = { { at, 11, 2, 40 }, { at - 75, 7, 0, 50 } }
        local run = Refill(posts, batches, { Tester = 60, Alt = 7 * 1440 })
        H.same(run.first, batches, days .. " days ago: both as recorded, the alt has not looked")
        H.same({ run.r.batchesFill, run.r.batchesFrom }, { 1, NOW - at - 30 }, "the first one waits, from the alt's post on")
        H.same(run.Pass(), batches, "a pass counts none of their posts again")
        H.same(run.Login(60, { Alt = 5 }), { { at + 30, 9, 9 }, { at - 45, 13, 13 } }, "looked at: both read, other units and no share")
        Done(run)
    end
end)

H.test("a pass: the posts of the newest recorded batch start no other one (FRV-826)", function()
    -- the alt's post joins the hour of the newest recorded batch, so its last post would stand alone
    local at = 2 * 1440
    local batches = { { at, 11, 2, 40 } }
    local run = Refill({ { at + 30, 4, "Alt" }, { at, 5 }, { at - 45, 6 } }, batches, { Tester = 60, Alt = 7 * 1440 })
    H.same(run.first, batches, "kept")
    H.same(run.Pass(), batches, "the post 45 minutes later is in it")
    local read = { { at + 30, 9, 9 }, { at - 45, 6, 6 } }
    H.same(run.Login(60, { Alt = 5 }), read, "looked at: the alt's hour, then the later post alone")
    H.same(run.Pass(), read, "a pass adds nothing")
end)

H.test("the repair: the log's start: a batch that may lack its earlier posts takes no recorded one away (FRV-826)", function()
    local start = 9 * 1440
    -- the log starts within the hour before the first post; the second one was recorded as a batch of its own
    local posts, batches = { { start - 30, 4 }, { start - 80, 5 }, { start - 130, 6 } }, { { start - 80, 11, 3, 40 } }
    local run = Refill(posts, batches, { Tester = 60 })
    H.same(run.first, batches, "as recorded, and the third post starts none")
    Done(run)
    -- the recorded one itself starts within that hour: its last post starts none either
    batches = { { start - 50, 11, 3, 40 } }
    run = Refill({ { start - 10, 4 }, { start - 50, 5 }, { start - 75, 6 }, { start - 200, 7 } }, batches, { Tester = 60 })
    H.same(run.first, { batches[1], { start - 200, 7, 7 } }, "as recorded, then the next batch")
    Done(run)
    -- a second reading leaves the log's first day alone: here the alt's batch, which nobody will look at
    run = Refill({ { 8 * 1440 + 60, 4, "Alt" }, { 3 * 1440, 6 } }, { { 8 * 1440 + 60, 4, 1, 40 }, { 3 * 1440, 6, 0, 50 } },
        { Tester = 60, Alt = 10 * 1440 })
    H.eq(run.r.batchesFill, 1, "waits")
    H.same(run.Login(60, { Alt = 5 }), { { 8 * 1440 + 60, 4, 1, 40 }, { 3 * 1440, 6, 6, 50 } }, "too old to be read again")
    Done(run)
end)

H.test("the repair: a batch whose posts were really cancelled within 2 hours is none any more (FRV-399, FRV-826)", function()
    local posts = { { 5 * 1440, 5, nil, 40 }, { 4 * 1440, 6 } }
    local run = Refill(posts, { { 5 * 1440, 5, 0, 40 }, { 4 * 1440, 6, 0, 50 } }, { Tester = 60 })
    H.same(run.first, { { 4 * 1440, 6, 6, 50 } }, "left out, as the pass leaves it out")
    -- the same entry without its post in the log stays: nothing tells about it
    run = Refill({ { 4 * 1440, 6 } }, { { 5 * 1440, 5, 0, 40 }, { 4 * 1440, 6, 0, 50 } }, { Tester = 60 })
    H.same(run.first, { { 5 * 1440, 5, 0, 40 }, { 4 * 1440, 6, 6, 50 } }, "kept")
    -- with a post of the alt in its hour, not looked at since: it stays until that post can be told
    local at = 5 * 1440
    run = Refill({ { at, 5, nil, 40 }, { at - 20, 4, "Alt" }, { 4 * 1440, 6 } }, { { at, 9, 2, 40 }, { 4 * 1440, 6, 0, 50 } },
        { Tester = 60, Alt = 7 * 1440 })
    H.same(run.first, { { at, 9, 2, 40 }, { 4 * 1440, 6, 6, 50 } }, "kept, it waits")
    H.same({ run.r.batchesFill, run.r.batchesFrom }, { 1, NOW - at }, "from its first post on")
    H.same(run.Login(60, { Alt = 5 }), { { at - 20, 4, 4 }, { 4 * 1440, 6, 6, 50 } }, "looked at: the alt's post alone")
    Done(run)
end)

H.test("the repair: a 2h batch is read on its own beside the 8h one of its hour (FRV-829)", function()
    -- until now only the 8h posts were recorded: the sword's 5, and an hour's 2h posts of the same time are new
    local at = 4 * 1440
    local run = Refill({ { at, 5 } }, { { at, 5, 0, 40 } }, { Tester = 60 }, function(Line)
        Line("posts", B(NOW - at + 10), "Tester", SWORD, B(3), B(90), "1", "c", "h1")
        Line("events", B(NOW - at + 70), "Tester", "ocancel", SWORD, B(3), B(90), "h1", B(NOW - at + 11))
        Line("events", B(NOW - at + 70), "Tester", "nsold", "Short Sword", "h1", B(20))
    end)
    H.same(run.first, { { at, 5, 5, 40 }, { at - 10, 3, 3 } }, "the 8h batch with its share, the 2h one without")
    local list = run.FM.OwnBatches(tostring(SWORD))
    H.same({ list[1].hours, list[2].hours }, { 8, 2 }, "each with its length")
    Done(run)
    H.same(run.Pass(), run.first, "a pass adds nothing")
end)

H.test("the repair: a new batch of the last day is left to the next pass, which counts its share (FRV-442, FRV-826)", function()
    local run = Refill({ { 2 * 1440, 5 }, { 600, 6 } }, { { 2 * 1440, 5, 0, 40 } }, { Tester = 60 })
    H.same(run.first, { { 2 * 1440, 5, 5, 40 } }, "not yet")
    run.FM.SellShare, run.FM.Buyers = function() return 0.37 end, function() return { perDay = 1 } end
    run.FM.DetailRecords = run.FM.DetailRecords or function() return {} end
    H.same(run.Pass(), { { 2 * 1440, 5, 5, 40 }, { 600, 6, 6, 37 } }, "recorded by the pass, with a share")
    H.same(Refill({ { 2 * 1440, 5 }, { 600, 6 } }, {}, { Tester = 60 }).first, { { 2 * 1440, 5, 5 } }, "none recorded so far: the older one now")
end)
