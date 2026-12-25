-- ForeverFreeMarket trade/Listings.lua: your batches per item (FRV-442, R.batches), read by FM.OwnBatches and shown in the
-- item tooltip and the Sell tab's row ("Your last 6 listings: 41 of 60 sold (68%)").
-- Rules:
--   * a batch = your posts of one item of one length, 8h or 2h (FRV-829), all characters, within 60 minutes of the first
--     of them; an hour with posts of both gives two batches; 24h posts are left out; a post cancelled within 2 hours of
--     its post is left out with what it had sold, one cancelled later
--     counts with what it had sold till then; a batch whose every post is left out is no batch
--   * closed = every post of it over and its character's auction list read after its end; written when the listings
--     record is built (FM.ListingsRecord), each batch once (an item's newest recorded batch of a length is its mark), in
--     time order up to the first one of that length not closed yet
--   * a line: the minute of the first post, the units listed, the units sold, the share Picks counted then (FM.SellShare,
--     of an 8h listing for both lengths, only for a batch recorded within a day of its post), and 2 for a 2h batch (none
--     for an 8h one, as in every older line); 10 batches per item, both lengths together, an item's record goes after 60
--     days without a new batch
--   * filled once from the logs (R.batchesFill): the record from the oldest line of R.events on, without a counted
--     share; it changes no other table

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua" }
local B = F.Base36
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH
local DURATION = { [2] = "1", [8] = "2", [24] = "3" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    FM.InitializeSavedData()
    return FM, FM.R(), env
end

-- A post of n units at unit, `ago` minutes before now: "t,char,key,qty,unit,duration,kind,aid"
local function Post(r, key, ago, n, unit, hours, kind, aid, char)
    r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - ago), char or "Tester", key, B(n), B(unit), DURATION[hours or 8],
        kind or "i", aid or "" }, ",")
end

-- An event of your auctions `ago` minutes before now
local function Event(r, kind, key, ago, qty, buyout, aid)
    r.events[#r.events + 1] = table.concat({ B(NOW_MINUTES - ago), "Tester", kind, key, B(qty), B(buyout), aid or "", "" }, ",")
end

-- A sale mail of one unit for total, sent `ago` minutes before now
local function SaleMail(FM, r, key, ago, total)
    r.invoices[#r.invoices + 1] = table.concat({ B(NOW_MINUTES - ago), "Tester", "seller", FM.GetName(key), "",
        B(1), B(total), B(1), "0", "0", B(NOW_MINUTES - ago + 5) }, ",")
end

-- The expiry mail of count units, sent `ago` minutes before now
local function ExpiryMail(FM, r, key, ago, count)
    r.events[#r.events + 1] = table.concat({ B(NOW_MINUTES - ago), "Tester", "mexpired",
        FM.GetName(key) .. string.format(" (%d)", count) }, ",")
end

-- A character's auction list, read `ago` minutes before now, with no auction running
local function ListRead(FM, r, ago, char)
    r.owned[char or "Tester"] = { t = FM.EPOCH + (NOW_MINUTES - ago) * 60, list = "", v = 2 }
end

-- The record of an item as { { ago, units, sold, share }, ... }
local function Record(FM, key)
    local out = {}
    for _, b in ipairs((FM.OwnBatches(key))) do out[#out + 1] = { NOW_MINUTES - b.t, b.n, b.sold, b.q } end
    return out
end

local function Build(FM)
    return FM.ListingsRecord(NOW_MINUTES)
end

H.test("own batches: posts within 60 minutes of the first are one batch, a post 61 minutes after it a new one", function()
    local FM, r = Load()
    Post(r, "850", 1000, 5, 1000)             -- the first post: 3 of 5 sold
    for _, ago in ipairs({ 990, 980, 970 }) do SaleMail(FM, r, "850", ago, 1000) end
    Post(r, "850", 940, 3, 1000)              -- 60 minutes after it: the same batch, none sold
    Post(r, "850", 939, 4, 1100)              -- 61 minutes after it: a new batch at 11s, all 4 sold
    for _, ago in ipairs({ 930, 920, 910, 900 }) do SaleMail(FM, r, "850", ago, 1100) end
    ListRead(FM, r, 0)
    Build(FM)
    -- buyers not known (no deep records): Picks counted 50% for each
    H.same(Record(FM, "850"), { { 1000, 8, 3, 0.5 }, { 939, 4, 4, 0.5 } }, "two batches")
    local list, sums = FM.OwnBatches("850")
    H.eq(#list, 2, "two")
    H.same(sums, { batches = 2, listed = 12, sold = 7 }, "their sums")
end)

H.test("own batches: a batch is recorded once it is closed, and only once", function()
    local FM, r = Load()
    Post(r, "850", 600, 4, 1000)              -- ends 120 minutes ago
    SaleMail(FM, r, "850", 590, 1000)
    ListRead(FM, r, 200)                      -- your list was read before its end
    Build(FM)
    H.same(Record(FM, "850"), {}, "not closed: its list was not read after its end")
    ListRead(FM, r, 100)
    Build(FM)
    H.same(Record(FM, "850"), { { 600, 4, 1, 0.5 } }, "closed: recorded")
    Build(FM)
    H.same(Record(FM, "850"), { { 600, 4, 1, 0.5 } }, "built again: not recorded twice")
    -- an earlier batch of another character whose list was not read holds back a later one of yours
    FM, r = Load()
    Post(r, "851", 900, 2, 1000, 8, "i", nil, "Alt")
    Post(r, "851", 700, 3, 1000)
    ListRead(FM, r, 0)
    ListRead(FM, r, 600, "Alt")               -- Alt's list was read before its post ended
    Build(FM)
    H.same(Record(FM, "851"), {}, "the later batch waits for the earlier one")
    ListRead(FM, r, 0, "Alt")
    Build(FM)
    H.same(Record(FM, "851"), { { 900, 2, 0, 0.5 }, { 700, 3, 0, 0.5 } }, "both, in time order")
end)

H.test("own batches: a post cancelled within 2 hours is left out, one cancelled later counts what it sold", function()
    local FM, r = Load()
    -- 3 posted, all cancelled an hour later and listed again 5 minutes after the cancel
    Post(r, "850", 1000, 3, 1000)
    for i = 1, 3 do Event(r, "ocancel", "850", 940, 1, 1000, "a" .. i) end
    Post(r, "850", 935, 3, 900)
    SaleMail(FM, r, "850", 920, 900)
    -- 4 posted, 1 sold, the other 3 cancelled 200 minutes after the post
    Post(r, "851", 1000, 4, 1000)
    SaleMail(FM, r, "851", 990, 1000)
    for i = 1, 3 do Event(r, "ocancel", "851", 800, 1, 1000, "b" .. i) end
    ListRead(FM, r, 0)
    Build(FM)
    H.same(Record(FM, "850"), { { 935, 3, 1, 0.5 } }, "the early cancel left out: the batch is the relisting")
    H.same(Record(FM, "851"), { { 1000, 4, 1, 0.5 } }, "a later cancel counts with its sale")
    -- a batch whose every post is cancelled early is no batch
    FM, r = Load()
    Post(r, "852", 1000, 2, 1000)
    for i = 1, 2 do Event(r, "ocancel", "852", 990, 1, 1000, "c" .. i) end
    ListRead(FM, r, 0)
    Build(FM)
    H.same(Record(FM, "852"), {}, "no batch")
end)

H.test("own batches: 24h posts are left out; a commodity post counts by its expiry mail", function()
    local FM, r = Load()
    Post(r, "850", 1500, 5, 1000, 24)
    Post(r, "853", 1000, 40, 200, 8, "c", "p1")
    ExpiryMail(FM, r, "853", 520, 30)        -- 30 of 40 came back at its end: 10 sold
    ListRead(FM, r, 0)
    Build(FM)
    H.same(Record(FM, "850"), {}, "a 24h post alone: no batch")
    H.same(Record(FM, "853"), { { 1000, 40, 10, 0.4 } }, "the commodity's batch (40% counted without buyers)")
end)

---------------------------------------------------------------- 2h batches (FRV-829)

-- The record of an item with each batch's length, as { { ago, units, sold, share, hours }, ... }
local function Lengths(FM, key)
    local out = {}
    for i, b in ipairs((FM.OwnBatches(key))) do out[i] = { NOW_MINUTES - b.t, b.n, b.sold, b.q or "-", b.hours } end
    return out
end

H.test("own batches: a 2h batch is recorded with its length, its counted share the 8h listing's (FRV-829)", function()
    local FM, r = Load()
    Post(r, "850", 1000, 5, 1000, 2)
    for _, ago in ipairs({ 990, 980, 970 }) do SaleMail(FM, r, "850", ago, 1000) end
    Post(r, "850", 950, 2, 1000, 2)          -- 50 minutes later: the same batch, none sold
    Post(r, "853", 1000, 40, 200, 2, "c", "p1")
    ExpiryMail(FM, r, "853", 880, 30)        -- 30 of 40 came back at its end, 2 hours after the post
    ListRead(FM, r, 0)
    Build(FM)
    H.same(Lengths(FM, "850"), { { 1000, 7, 3, 0.5, 2 } }, "an item's")
    H.eq(r.batches["850"], table.concat({ B(NOW_MINUTES - 1000), "7", "3", B(50), "2" }, ","), "the line: its length last")
    H.same(Lengths(FM, "853"), { { 1000, 40, 10, 0.4, 2 } }, "a commodity's: 40%, not 40% x 0.75")
    -- closed 2 hours after its last post: a list read 125 minutes after the first one is after the end of neither
    FM, r = Load()
    Post(r, "850", 300, 2, 1000, 2)
    Post(r, "850", 290, 2, 1000, 2)
    ListRead(FM, r, 175)
    Build(FM)
    H.same(Lengths(FM, "850"), {}, "the second post was still running then")
    ListRead(FM, r, 160)
    Build(FM)
    H.same(Lengths(FM, "850"), { { 300, 4, 0, 0.5, 2 } }, "over and looked at")
    Build(FM)
    H.eq(#Lengths(FM, "850"), 1, "not recorded twice")
end)

H.test("own batches: an hour with 2h and 8h posts gives two batches, each with its own mark and order (FRV-829)", function()
    local FM, r = Load()
    Post(r, "850", 1000, 5, 1000, 8)
    Post(r, "850", 990, 3, 1000, 2)
    Post(r, "850", 980, 2, 1000, 8)          -- with the 8h post, whatever was posted between them
    Post(r, "850", 935, 4, 1000, 2)          -- 65 minutes after the first post, 55 after the first 2h one: with that
    ListRead(FM, r, 700)                      -- the 2h posts are over then, the 8h ones run
    Build(FM)
    H.same(Lengths(FM, "850"), { { 990, 7, 0, 0.5, 2 } }, "the 2h batch does not wait for the 8h one")
    ListRead(FM, r, 0)
    Build(FM)
    local both = { { 1000, 7, 0, 0.5, 8 }, { 990, 7, 0, 0.5, 2 } }
    H.same(Lengths(FM, "850"), both, "the 8h batch, started before it, is recorded all the same, in time order")
    Build(FM)
    H.same(Lengths(FM, "850"), both, "built again: nothing twice")
    -- both at the same minute
    FM, r = Load()
    Post(r, "850", 1000, 1, 1000, 2)
    Post(r, "850", 1000, 2, 1000, 8)
    ListRead(FM, r, 0)
    Build(FM)
    H.same(Lengths(FM, "850"), { { 1000, 2, 0, 0.5, 8 }, { 1000, 1, 0, 0.5, 2 } }, "two of one minute")
end)

H.test("own batches: a 2h post with a cancel is left out, as an 8h one cancelled within 2 hours (FRV-829)", function()
    local FM, r = Load()
    Post(r, "850", 1000, 3, 1000, 2)
    for i = 1, 3 do Event(r, "ocancel", "850", 940, 1, 1000, "a" .. i) end
    Post(r, "850", 935, 3, 900, 2)
    SaleMail(FM, r, "850", 920, 900)
    ListRead(FM, r, 0)
    Build(FM)
    H.same(Lengths(FM, "850"), { { 935, 3, 1, 0.5, 2 } }, "the batch is the relisting")
end)

H.test("own batches: a line without a length is an 8h batch; the 10 kept are of both lengths together (FRV-829)", function()
    local FM, r = Load()
    -- 8 batches of an older build, 8h, 40 to 33 days ago: none carries a length
    local lines = {}
    for i = 1, 8 do lines[i] = table.concat({ B(NOW_MINUTES - (41 - i) * 1440), B(10), B(i), B(60) }, ",") end
    r.batches["850"] = table.concat(lines, ";")
    for i, b in ipairs((FM.OwnBatches("850"))) do H.same({ b.hours, b.sold, b.q }, { 8, i, 0.6 }, "read as 8h") end
    -- then two 2h batches and an 8h one
    Post(r, "850", 1000, 1, 1000, 2)
    Post(r, "850", 900, 2, 1000, 8)
    Post(r, "850", 800, 3, 1000, 2)
    ListRead(FM, r, 0)
    Build(FM)
    local got = Lengths(FM, "850")
    H.eq(#got, 10, "10 kept")
    H.same(got[1], { 39 * 1440, 10, 2, 0.6, 8 }, "the oldest one dropped")
    H.same({ got[8], got[9], got[10] }, { { 1000, 1, 0, 0.5, 2 }, { 900, 2, 0, 0.5, 8 }, { 800, 3, 0, 0.5, 2 } }, "the new ones last")
    H.eq(r.batches["850"]:sub(1, #lines[2]), lines[2], "an older line stays as it was written")
    Build(FM)
    H.same(Lengths(FM, "850"), got, "built again: the same")
end)

H.test("own batches: one length's batches push out the other's oldest, which is not counted again (FRV-829)", function()
    local FM, r = Load()
    Post(r, "850", 2700, 9, 1000, 8)
    for i = 0, 9 do Post(r, "850", 2600 - i * 200, i + 1, 1000, 2) end
    ListRead(FM, r, 0)
    Build(FM)
    local got = Lengths(FM, "850")
    H.eq(#got, 10, "10 kept")
    H.same({ got[1][1], got[1][5] }, { 2600, 2 }, "the 8h batch before them dropped, its mark with it")
    Build(FM)
    H.same(Lengths(FM, "850"), got, "built again: it does not come back")
end)

H.test("own batches: the tooltip line counts both lengths together (FRV-829)", function()
    local FM, r = Load()
    r.batches["850"] = table.concat({ B(NOW_MINUTES - 900) .. "," .. B(10) .. "," .. B(3) .. "," .. B(75),
        B(NOW_MINUTES - 700) .. "," .. B(6) .. "," .. B(5) .. "," .. B(75) .. ",2" }, ";")
    H.same({ FM.OwnBatchesLine("850") }, { "Your last 2 listings", "8 of 16 sold (50%)" }, "an 8h and a 2h batch")
end)

H.test("own batches: the 11th batch drops the oldest; a record goes 60 days after its newest batch", function()
    local FM, r = Load()
    -- 11 batches 2 hours apart, the oldest 30 hours ago
    for i = 0, 10 do Post(r, "850", 1800 - i * 120, i + 1, 1000) end
    ListRead(FM, r, 0)
    Build(FM)
    local got = Record(FM, "850")
    H.eq(#got, 10, "10 kept")
    H.same({ got[1][1], got[1][2] }, { 1680, 2 }, "the oldest (30 hours ago, 1 unit) dropped")
    H.same({ got[10][1], got[10][2] }, { 600, 11 }, "the newest last")
    -- recorded over a day after its post: no counted share
    H.eq(got[1][4], nil, "28 hours after its post: no share")
    H.eq(got[10][4], 0.5, "10 hours after its post: the share")
    -- a record whose newest batch is 61 days old goes at the next build
    r.batches["900"] = B(NOW_MINUTES - 61 * 1440) .. ",5,2,"
    r.batches["901"] = B(NOW_MINUTES - 59 * 1440) .. ",5,2,"
    FM.kept.book = nil -- (written here by hand, in the minute of the build before, whose record is kept: FRV-770)
    Build(FM)
    H.eq(r.batches["900"], nil, "61 days: gone")
    H.eq(r.batches["901"] ~= nil, true, "59 days: kept")
end)

-- A deep copy of a table
local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Copy(v) end
    return out
end

H.test("own batches: the fill reads the logs once from the oldest event on, without a share, and changes nothing else", function()
    local FM, r = Load()
    H.eq(r.batchesFill, FM.BATCHES_FILL, "a new bucket is marked")
    r.batchesFill = nil
    -- the oldest event 9 days ago; a batch 7 days ago (older than the record's 96 hours) and one 2 days ago
    Event(r, "ocancel", "999", 9 * 1440, 1, 1, "z1")
    Post(r, "850", 7 * 1440, 6, 1000)
    for _, ago in ipairs({ 7 * 1440 - 10, 7 * 1440 - 20 }) do SaleMail(FM, r, "850", ago, 1000) end
    Post(r, "850", 2 * 1440, 4, 1000)
    -- a post before the oldest event: no cancel or outcome can be read for it, left out
    Post(r, "851", 10 * 1440, 3, 1000)
    Post(r, "852", 3 * 1440, 5, 1000, 2)
    ListRead(FM, r, 0)
    local before = Copy(r)
    FM.FillOwnBatches(r)
    H.same(Record(FM, "850"), { { 7 * 1440, 6, 2, nil }, { 2 * 1440, 4, 0, nil } }, "both batches, no counted share")
    H.same(Record(FM, "851"), {}, "a post older than the oldest event: not read")
    H.same(Record(FM, "852"), { { 3 * 1440, 5, 0, nil } }, "a 2h batch is read too (FRV-829)")
    H.eq((FM.OwnBatches("852"))[1].hours, 2, "with its length")
    H.eq(r.batchesFill, FM.BATCHES_FILL, "marked")
    local after = Copy(r)
    after.batches, after.batchesFill, before.batches, before.batchesFill = nil, nil, nil, nil
    H.same(after, before, "no other table changed")
    -- run again: nothing added
    r.batches["850"] = nil
    FM.FillOwnBatches(r)
    H.eq(r.batches["850"], nil, "a second run reads nothing")
end)

H.test("own batches: the tooltip line for one and for several batches", function()
    local FM, r = Load()
    H.eq(FM.OwnBatchesLine("850"), nil, "no batch: no line")
    r.batches["850"] = B(NOW_MINUTES - 900) .. "," .. B(10) .. "," .. B(3) .. ","
    H.same({ FM.OwnBatchesLine("850") }, { "Your last listing", "3 of 10 sold (30%)" }, "one batch")
    local lines = {}
    for i, b in ipairs({ { 10, 8 }, { 10, 10 }, { 10, 6 }, { 10, 7 }, { 10, 5 }, { 10, 5 } }) do
        lines[i] = B(NOW_MINUTES - 2000 + i * 100) .. "," .. B(b[1]) .. "," .. B(b[2]) .. "," .. B(75)
    end
    r.batches["851"] = table.concat(lines, ";")
    H.same({ FM.OwnBatchesLine("851") }, { "Your last 6 listings", "41 of 60 sold (68%)" }, "six batches")
    local list, sums = FM.OwnBatches("851")
    H.same({ list[1].n, list[1].sold, list[1].q }, { 10, 8, 0.75 }, "a batch with its counted share")
    H.same(sums, { batches = 6, listed = 60, sold = 41 }, "the sums")
end)
