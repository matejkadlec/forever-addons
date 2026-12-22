-- ForeverMarket scan/Ledger.lua: a sale and an expiry told from a cancel (FRV-826). The client fires AUCTION_CANCELED for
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

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua" }
local B = F.Base36
local NOW = 400000 -- minutes since FM.EPOCH
local SWORD, CLOTH = 2488, 4306
local SOLD, EXPIRED = 3, 4 -- Enum.AuctionHouseNotification of the stub

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW * 60
    env.Enum = { AuctionHouseNotification = { AuctionSold = SOLD, AuctionExpired = EXPIRED } }
    FM.PlayerName = function() return "Tester" end
    local r = FM.R()
    env.moves = {}
    FM.DataMoved = function(why) env.moves[#env.moves + 1] = why end
    return FM, env, r
end

-- The client's list of your auctions, read: rows of { id, item, units, buyout, sold, seconds left }
local function Read(env, rows)
    env.C_AuctionHouse = env.C_AuctionHouse or {}
    env.C_AuctionHouse.GetNumOwnedAuctions = function() return #rows end
    env.C_AuctionHouse.GetOwnedAuctionInfo = function(i)
        local row = rows[i]
        return { auctionID = row[1], itemKey = { itemID = row[2] }, status = row[5] and 1 or 0, quantity = row[3],
            buyoutAmount = row[5] and row[3] * row[4] or row[4], timeLeftSeconds = row[6] or 80000 }
    end
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
end

local function OpenAH(FM, env)
    FM.ahOpen, FM.ahOpenedAt = true, FM.Now()
end

local function Word(env, id, kind) env.FireEvent("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", kind or SOLD, "the item", id) end
local function Event(env, id) env.FireEvent("AUCTION_CANCELED", id) end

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
    local function Both(env, id, kind)
        if order == "the word first" then Word(env, id, kind) end
        Event(env, id)
        env.clock = env.clock + (order == "the word first" and 0 or 1)
        if order ~= "the word first" then Word(env, id, kind) end
    end

    H.test("a sale and an expiry while you are online are no cancel: " .. order .. " (FRV-826)", function()
        local FM, env, r = Load()
        OpenAH(FM, env)
        Read(env, { { 1, SWORD, 1, 1500 }, { 2, CLOTH, 20, 90 }, { 3, CLOTH, 10, 95, false, 30 }, { 4, SWORD, 1, 1600 } })
        env.clock = env.clock + 60
        env.moves = {}
        Both(env, 1)          -- one item sold
        Both(env, 2)          -- a part of a stack sold: the rest runs on
        Both(env, 3, EXPIRED) -- ran out
        H.same(Lines(FM, r), {}, "no line of a cancel")
        H.eq(Listed(FM, r), "1:1a 2:20a 3:10a 4:1a", "the last list as it was: the next read judges it")
        local sale = 0
        for _, why in ipairs(env.moves) do if why == "sale" then sale = sale + 1 end end
        H.eq(sale, 3, "each is new data for the plan")
        -- the next read: the sold rows and the running rest
        env.clock = env.clock + 60
        Read(env, { { 1, SWORD, 1, 1500, true, 3500 }, { 2, CLOTH, 5, 90, true, 3500 }, { 2, CLOTH, 15, 90 }, { 4, SWORD, 1, 1600 } })
        local lines = Lines(FM, r)
        table.sort(lines, function(a, b) return a[3] < b[3] end)
        H.same(lines, { { "osold", 1, 1 }, { "osold", 5, 2 }, { "ogone", 10, 3 } }, "sold, a part sold, gone")
        -- a cancel of the rest a moment after another part of it sold: one word for two events
        Both(env, 2)
        env.clock = env.clock + 2
        Event(env, 2)
        lines = Lines(FM, r)
        H.eq(#lines, 4, "one line")
        H.same(lines[4], { "ocancel", 15, 2 }, "the event no word came to is the cancel")
        H.eq(Listed(FM, r):find("2:15a", 1, true), nil, "and takes the auction off the list")
        -- the read after it takes the units sold before the cancel off its line, as before (FRV-315)
        env.clock = env.clock + 60
        Read(env, { { 1, SWORD, 1, 1500, true, 3400 }, { 2, CLOTH, 5, 90, true, 3400 }, { 2, CLOTH, 3, 90, true, 3500 },
            { 4, SWORD, 1, 1600 } })
        H.same(Lines(FM, r)[4], { "ocancel", 12, 2 }, "12 of the 15 were cancelled")
    end)
end

H.test("a real cancel is logged at once, a word much later takes nothing back (FRV-826)", function()
    local FM, env, r = Load()
    OpenAH(FM, env)
    Read(env, { { 1, SWORD, 1, 1500 }, { 2, SWORD, 1, 1600 } })
    Event(env, 1)
    H.same(Lines(FM, r), { { "ocancel", 1, 1 } }, "at once")
    H.eq(Listed(FM, r), "2:1a", "off the list")
    env.clock = env.clock + 6
    Word(env, 1)
    H.same(Lines(FM, r), { { "ocancel", 1, 1 } }, "a word 6 seconds later is not of that event")
    -- a word of the auction next to it: not its word
    Word(env, 7)
    Event(env, 2)
    H.same(Lines(FM, r), { { "ocancel", 1, 1 }, { "ocancel", 1, 2 } }, "another auction's word")
end)

H.test("the event first: the auction goes back into a list another cancel changed since, an unread post's line goes (FRV-826)", function()
    local FM, env, r = Load()
    OpenAH(FM, env)
    Read(env, { { 1, CLOTH, 20, 90 }, { 2, SWORD, 1, 1600 } })
    r.posts[#r.posts + 1] = table.concat({ B(NOW), "Tester", CLOTH, B(8), B(90), "2", "c", B(3) }, ",")
    Event(env, 1) -- a sale
    Event(env, 2) -- a cancel
    Event(env, 3) -- a sale of what no read had yet
    H.eq(Listed(FM, r), "", "all three off the list at first")
    Word(env, 1)
    Word(env, 3)
    H.eq(Listed(FM, r), "1:20a", "the sold one is back")
    H.same(Lines(FM, r), { { "ocancel", 1, 2 } }, "the cancel alone stays")
    -- a read between the event and its word: the line says what the word says, or goes with the read's own line
    Read(env, { { 4, SWORD, 1, 1700 }, { 5, SWORD, 1, 1800 } })
    local before = #Lines(FM, r)
    Event(env, 4)
    Event(env, 5)
    env.clock = env.clock + 1
    Read(env, { { 5, SWORD, 1, 1800, true, 3500 } })
    Word(env, 4)
    Word(env, 5)
    local lines, after = Lines(FM, r), {}
    for i = before + 1, #lines do after[#after + 1] = lines[i] end
    table.sort(after, function(a, b) return a[3] < b[3] end)
    H.same(after, { { "osold", 1, 4 }, { "osold", 1, 5 } }, "each sold once")
end)

H.test("the read: an auction gone from the list goes by the AH's word, else as before (FRV-826)", function()
    local FM, env, r = Load()
    OpenAH(FM, env)
    Read(env, { { 1, SWORD, 1, 1500 }, { 2, CLOTH, 20, 90 }, { 3, SWORD, 1, 1600 }, { 4, SWORD, 1, 1700 } })
    env.clock = env.clock + 60
    Word(env, 1)
    Word(env, 2)
    Word(env, 3, EXPIRED)
    env.clock = env.clock + 60
    Read(env, { { 9, SWORD, 1, 1000 } }) -- none of the four, no sold row either
    local lines = Lines(FM, r)
    table.sort(lines, function(a, b) return a[3] < b[3] end)
    H.same(lines, { { "osold", 1, 1 }, { "osold", 20, 2 }, { "ogone", 1, 3 }, { "ocancel", 1, 4 } }, "while you watched")
    -- away from the AH until they were over: one unit is sold by its word; of a stack a part may have expired
    Read(env, { { 11, SWORD, 1, 1500, false, 600 }, { 12, CLOTH, 20, 90, false, 600 }, { 13, SWORD, 1, 1600, false, 600 } })
    FM.ahOpen = false
    env.clock = env.clock + 120
    Word(env, 11)
    Word(env, 12)
    env.clock = env.clock + 7200
    OpenAH(FM, env)
    Read(env, { { 9, SWORD, 1, 1000 } })
    local away = {}
    for _, line in ipairs(Lines(FM, r)) do if line[3] > 10 then away[#away + 1] = line end end
    table.sort(away, function(a, b) return a[3] < b[3] end)
    H.same(away, { { "osold", 1, 11 }, { "ogone", 20, 12 }, { "ogone", 1, 13 } }, "while you were away")
end)

H.test("your listings now: an auction the AH said ran out is not listed any more (FRV-826)", function()
    local FM, env, r = Load()
    OpenAH(FM, env)
    Read(env, { { 1, CLOTH, 20, 90 }, { 2, CLOTH, 10, 95 } })
    H.eq(FM.OwnListings()[tostring(CLOTH)].n, 30, "both")
    env.clock = env.clock + 60
    Word(env, 1, EXPIRED)
    Event(env, 1)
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
    local FM, env, r = Load()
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
    env.FlushTimers()
    local said = env.printed[#env.printed] or ""
    H.eq(said:find("3 sales and expiries had been logged as cancels, 1 cancels stay", 1, true) ~= nil, true, "chat says so")
    -- the next login changes nothing
    local events, swords = table.concat(r.events, "\n"), r.batches[tostring(SWORD)]
    FM.realm = nil
    r = FM.R()
    H.same({ table.concat(r.events, "\n"), r.batches[tostring(SWORD)] }, { events, swords }, "once")
end)

-- A bucket at the fill's mark of before, its sword posts ({ minutes ago, units, character }), each sold out by the AH's
-- word, its recorded batches ({ minutes ago, units, sold, share }) and when each character last looked at its auctions
-- (minutes ago); extra(Line): more lines of the log, which reaches back 9 days. Returns the batches after the next login
local function Refill(posts, batches, looked, extra)
    local FM, _, r = Load()
    local function Line(list, ...) r[list][#r[list] + 1] = table.concat({ ... }, ",") end
    Line("events", B(NOW - 9 * 1440), "Tester", "ogone", "999", B(1), B(1), "zz", B(NOW - 9 * 1440 - 10))
    if extra then extra(Line) end
    for i, p in ipairs(posts) do
        local at, name = NOW - p[1], p[3] or "Tester"
        Line("posts", B(at), name, SWORD, B(p[2]), B(90), "2", "c", "p" .. i)
        Line("events", B(at + 60), name, "ocancel", SWORD, B(p[2]), B(90), "p" .. i, B(at + 1))
        Line("events", B(at + 60), name, "nsold", "Short Sword", "p" .. i, B(20))
    end
    for name, ago in pairs(looked) do r.owned[name] = { t = FM.EPOCH + (NOW - ago) * 60, list = "", v = 2 } end
    local lines = {}
    for i, b in ipairs(batches) do lines[i] = B(NOW - b[1]) .. "," .. B(b[2]) .. "," .. B(b[3]) .. "," .. (b[4] and B(b[4]) or "") end
    r.batches[tostring(SWORD)] = lines[1] and table.concat(lines, ";") or nil
    r.cancelsRepair, r.batchesFill, FM.realm = nil, 1, nil
    r = FM.R()
    H.eq(r.batchesFill, FM.BATCHES_FILL, "marked")
    local out = {}
    for i, b in ipairs((FM.OwnBatches(tostring(SWORD)))) do out[i] = { NOW - b.t, b.n, b.sold, b.q and math.floor(b.q * 100 + 0.5) } end
    return out
end

H.test("the repair: a mail sent long before the log's oldest other line does not reach further back (FRV-826)", function()
    local old = { 20 * 1440, 10, 3, 60 } -- 3 of 10 sold: the lines that told it are gone from the log
    local posts, batches = { { old[1], 10 }, { 3 * 1440, 6 } }, { old, { 3 * 1440, 6, 0, 50 } }
    for _, kind in ipairs({ "mexpired", "mcancelled" }) do
        H.same(Refill(posts, batches, { Tester = 60 }, function(Line)
            Line("events", B(NOW - 25 * 1440), "Tester", kind, "Short Sword")
        end), { old, { 3 * 1440, 6, 6, 50 } }, kind .. ": the batch of 20 days ago stays as recorded, the other is read again")
    end
end)

H.test("the repair: a post of a character that has not looked since takes no recorded batch away (FRV-826)", function()
    -- the alt's post of 6 days ago is not over by its list; the batches after it are read again all the same
    local posts = { { 6 * 1440, 4, "Alt" }, { 5 * 1440, 5 }, { 4 * 1440, 6 }, { 2 * 1440, 7 } }
    local looked = { Tester = 60, Alt = 7 * 1440 }
    H.same(Refill(posts, { { 5 * 1440, 5, 0, 40 }, { 4 * 1440, 6, 1, 50 }, { 2 * 1440, 7, 0, 60 } }, looked),
        { { 5 * 1440, 5, 5, 40 }, { 4 * 1440, 6, 6, 50 }, { 2 * 1440, 7, 7, 60 } }, "all three, now sold, with their shares")
    -- the alt posted within the hour of a recorded batch: that batch cannot be judged again and stays as it was
    posts = { { 5 * 1440 + 30, 4, "Alt" }, { 5 * 1440, 5 }, { 4 * 1440, 6 } }
    H.same(Refill(posts, { { 5 * 1440, 5, 2, 40 }, { 4 * 1440, 6, 1, 50 } }, looked),
        { { 5 * 1440, 5, 2, 40 }, { 4 * 1440, 6, 6, 50 } }, "the first as recorded, once")
    -- after the newest recorded batch one that is not closed still ends it: a later pass records it once it is
    posts = { { 5 * 1440, 5 }, { 3 * 1440, 4, "Alt" }, { 2 * 1440, 7 } }
    H.same(Refill(posts, { { 5 * 1440, 5, 0, 40 } }, looked), { { 5 * 1440, 5, 5, 40 } }, "up to the alt's")
end)

H.test("the repair: a new batch of the last day is left to the next pass, which counts its share (FRV-442, FRV-826)", function()
    H.same(Refill({ { 2 * 1440, 5 }, { 600, 6 } }, { { 2 * 1440, 5, 0, 40 } }, { Tester = 60 }), { { 2 * 1440, 5, 5, 40 } }, "not yet")
    H.same(Refill({ { 2 * 1440, 5 }, { 600, 6 } }, {}, { Tester = 60 }), { { 2 * 1440, 5, 5 } }, "none recorded so far: the older one now")
end)
