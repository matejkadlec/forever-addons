-- ForeverFreeMarket trade/picks/EndRecord.lua: what became of your units of an item over all their listings (FRV-1359). Rules:
--   * units first listed in the last 14 days whose outcome is known: a sold one sold, one that came back did not, until it does;
--     one whose first listing still runs, or that came back while nobody looked into the mailbox since, is not known
--   * units that came back are the first ones of that character's next post of the item within 7 days
--   * a cancel within 30 minutes of the post costs its deposit and is no listing
--   * newer units weigh more, half after 5 days; under 4 units it is no record
--   * Picks: chance = (units x share + 4 x Confidence) / (units + 4); a unit brings its share of the usual price now, at most its
--     list price; the deposits lost a unit come off; the 15% of one listing does not count. Without a record all is as before
--   * the days until the sale count in the order only while the gold does not pay for both picks
-- The same cases stand in tests/tools/test_confidence.py (end_record).

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/AnsweredLog.lua", "trade/Places.lua",
    "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" }
local NOW, DAY = 400000, 1440
local KEY = "401"

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Near(got, want, what)
    H.eq(type(got) == "number" and math.abs(got - want) < 1e-6, true, what .. ": " .. tostring(got) .. ", not " .. tostring(want))
end

-- A listing of 8h that went up `ago` minutes ago: n units at a price, sold of them (30 minutes later), the minutes after the post
-- of its cancels; the rest came back when its time was over
local function Post(ago, n, sold, more)
    local L = { kind = "i", key = KEY, char = "Me", t = NOW - ago, n = n, sold = sold, unit = 900, hours = 8, times = {}, cancels = {} }
    for k, v in pairs(more or {}) do L[k] = v end
    L.finish = L.t + L.hours * 60
    if sold > 0 then L.times[1] = { L.t + 30, sold } end
    for i, after in ipairs(L.cancels) do L.cancels[i] = L.t + after end
    L.cancelled = #L.cancels
    L.expired = L.expired or L.finish <= NOW and n - sold - #L.cancels or 0
    return L
end

-- The AddOn with these listings; the usual price was always 10s, the mailbox was read just now
local function With(posts, mail)
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.R().mailboxFull = { Me = FM.EPOCH + (mail or NOW) * 60 }
    FM.UsualPrice = function() return 1000 end
    FM.ListingsRecord = function() return { now = NOW, byKey = { [KEY] = posts } } end
    return FM, FM.EndRecord(KEY, NOW)
end

---------------------------------------------------------------- the record

H.test("end record: units followed over their relists", function()
    -- four units, one sold; the three go up again and two sell; the last one at the third try
    local _, rec = With({ Post(3000, 4, 1), Post(2400, 3, 2), Post(1800, 1, 1) })
    H.same({ rec.n, rec.sold, rec.share, rec.price }, { 4, 4, 1, 0.9 }, "all four sold, at 90% of the usual price")
    -- deposits lost: 0, 1, 1, 2; listings: 1, 2, 2, 3; days: 30, 630, 630 and 1230 minutes
    H.same({ rec.lost, rec.lists, rec.days }, { 1, 2, 0.4 }, "a deposit a unit, two listings, 0.4 days")
end)

H.test("end record: a listing sold in part leaves the rest unsold, listed again or not", function()
    local _, rec = With({ Post(3000, 4, 1) })
    H.same({ rec.n, rec.sold, rec.share, rec.lost }, { 4, 1, 0.25, 0.75 }, "three came back")
    _, rec = With({ Post(3000, 4, 1), Post(100, 3, 0) })
    H.same({ rec.n, rec.sold, rec.share }, { 4, 1, 0.25 }, "the three are up again: still not sold")
    _, rec = With({ Post(3000, 4, 1), Post(2000, 5, 5) })
    H.same({ rec.n, rec.sold }, { 6, 6 }, "two of the five were new")
    _, rec = With({ Post(3000, 4, 0), Post(2000, 4, 4, { char = "Other" }) })
    H.same({ rec.n, rec.sold, rec.share }, { 8, 4, 0.52 }, "another character's units are others")
    _, rec = With({ Post(8 * DAY + 480, 4, 0), Post(1000, 4, 4) })
    H.same({ rec.n, rec.sold }, { 8, 4 }, "after more than 7 days they are others")
end)

H.test("end record: a fight of quick cancels costs its deposits and is no listing", function()
    -- cancelled after 5 and 10 minutes, then sold; a cancel after an hour is a listing
    local _, rec = With({ Post(1000, 4, 0, { cancels = { 5, 5, 5, 5 } }), Post(990, 4, 0, { cancels = { 10, 10, 10, 10 } }), Post(970, 4, 4) })
    H.same({ rec.n, rec.sold, rec.lost, rec.lists }, { 4, 4, 2, 1 }, "two deposits, one listing")
    _, rec = With({ Post(1000, 4, 0, { cancels = { 60, 60, 60, 60 } }), Post(900, 4, 4) })
    H.same({ rec.sold, rec.lost, rec.lists }, { 4, 1, 2 }, "after an hour: two listings")
    H.eq(select(2, With({ Post(1000, 4, 0, { cancels = { 5, 5, 5, 5 } }) })), nil, "only cancelled in a fight: not known")
end)

H.test("end record: under 4 units, of units not known yet, of a commodity there is none", function()
    H.eq(select(2, With({ Post(3000, 3, 3) })), nil, "three units")
    H.eq(select(2, With({})), nil, "never listed")
    H.eq(select(2, With({ Post(100, 8, 2) })), nil, "two sold, six still up for the first time")
    H.eq(select(2, With({ Post(3000, 8, 8, { kind = "c" }) })), nil, "a commodity")
    H.eq(select(2, With({ Post(1000, 4, 0) }, NOW - 900)), nil, "the time is over, but no mailbox was read since")
    H.eq(select(2, With({ Post(1000, 4, 0) }, NOW - 400)).share, 0, "read since: none sold")
end)

H.test("end record: newer units weigh more, those of over 14 days nothing", function()
    local _, rec = With({ Post(5 * DAY + 600, 4, 0), Post(600, 4, 4, { char = "Other" }) })
    H.eq(rec.share, 0.67, "5 days older weighs half: 4 of 6")
    _, rec = With({ Post(15 * DAY, 4, 0), Post(600, 4, 4) })
    H.same({ rec.n, rec.share }, { 4, 1 }, "15 days ago: out")
end)

---------------------------------------------------------------- what Picks makes of it

H.test("record: its chance, what a unit brings and the deposits lost", function()
    local FM = With({})
    local rec = { n = 16, sold = 16, share = 1, price = 0.87, lost = 4, lists = 4.1, days = 1.9 }
    Near(FM.RecordChance(rec, 0.38), 0.876, "16 of 16 and 38%")
    Near(FM.RecordChance({ n = 33, share = 0 }, 0.5), 2 / 37, "0 of 33 and 50%")
    local row = { key = KEY, usual = 511000 }
    local L = FM.RecordListing({ price = 480000, hours = 8, q = 0.38, dep = 2200, dep8 = 2200 }, row, 1, 0, 393500, rec, {})
    H.same({ L.price, L.sale, L.one, L.lost }, { 480000, 444570, 0.38, 8800 }, "listed at the rule's price, sold at 87% of the usual one")
    Near(FM.ListingBrings(L, 2, L.sale * 0.95 - 393500), 2 * (0.876 * (444570 * 0.95 - 393500) - 8800), "Expected of two")
    L = FM.RecordListing({ price = 400000, hours = 8, q = 0.38, dep = 2200, dep8 = 2200 }, row, 1, 0, 300000, rec, {})
    H.eq(L.sale, 400000, "never above its list price")
    -- no record: nothing changes
    local plain = { price = 480000, hours = 8, q = 0.38, dep = 2200, dep8 = 2200 }
    L = FM.RecordListing(plain, row, 1, 0, 393500, nil, {})
    H.same({ L == plain, L.q, L.sale, L.rec }, { true, 0.38 }, "without a record")
    Near(FM.ListingBrings(L, 2, 50000), 2 * (0.38 * 50000 - 0.62 * 2200), "one listing's Expected")
end)

H.test("record: where the price rule has no price it lists at what they sold for, never under what a unit cost", function()
    local FM = With({})
    FM.PickLength = function(_, _, _, _, o) return { price = o.at, hours = o.hours, q = 0.1, dep = 10, dep8 = 10 } end
    local rec = { n = 8, sold = 8, share = 1, price = 0.9, lost = 0, lists = 1, days = 0.2 }
    local function At(cost) return FM.RecordListing({ price = 1200, hours = 8, q = 0.03, dep8 = 10, why = "mark" }, { key = KEY, usual = 1000 }, 1, 0, cost, rec, {}) end
    H.same({ At(500).price, At(500).why }, { 900 }, "90% of 10s")
    H.eq(At(950).price, 1000, "9s 50c and the cut")
end)

H.test("record: the texts", function()
    local FM = With({})
    local function Money(x) return x .. "c" end
    local rec = { n = 16, sold = 16, share = 1, price = 0.87, lost = 4, lists = 4.1, days = 1.9 }
    H.same({ FM.RecordLines({ rec = rec, q = 0.94, one = 0.38, price = 446000, hours = 8 }, 20000, Money) },
        { "94%: 16 of your last 16 sold, after 4 listings and 2 days on average", "One 8h listing at 446000c: 38%",
            "Expected: about 20000c each (they sold at 87% of the usual price)" }, "the three lines")
    H.eq(FM.RecordText({ n = 33, sold = 0 }), "none of your last 33 sold", "none")
    H.eq(FM.RecordText({ n = 5, sold = 4, lists = 1, days = 0.5 }), "4 of your last 5 sold, after 1 listing and 12 hours on average", "hours")
    H.eq(FM.RecordText({ n = 5, sold = 4, lists = 1, days = 0 }), "4 of your last 5 sold, after 1 listing and under 1 hour on average", "at once")
end)

H.test("record: the days count in the order only while the gold does not pay for both", function()
    local FM = With({})
    Near(FM.RecordSlow({ days = 2 }), 8 / 48, "two days: a sixth")
    H.same({ FM.RecordSlow({ days = 0.3 }), FM.RecordSlow({}), FM.RecordSlow(nil) }, {}, "within one listing, none sold, no record")
    local cache = { { rate = 5, slow = 1 / 6, invest = 400 }, { rate = 2, invest = 300 }, { rate = 1, invest = 10 } }
    local kinds = { { kind = "craft" }, { kind = "craft" }, { kind = "craft" } }
    FM.PicksPlan.P = { budgetLeft = 700 }
    H.eq(FM.PicksFirst(1, cache, kinds, {}), 1, "enough for both: the better one first")
    FM.PicksPlan.P.budgetLeft = 699
    H.eq(FM.PicksFirst(1, cache, kinds, {}), 2, "not enough: the one whose gold is back sooner")
    H.eq(FM.PicksFirst(1, cache, kinds, { [2] = true }), 1, "that one is in the plan already, beside the next one there is enough")
    H.eq(FM.PicksFirst(2, cache, kinds, {}), 2, "a quick one stays first")
    -- and as the count of picks sees it
    local function First(budget)
        local into = {}
        FM.PicksPlan.COUNT.Simulate(budget, { { gold = 400, score = 2000, min = 0, slow = 1 / 6 }, { gold = 300, score = 600, min = 0 } }, 1, 0, nil, into)
        return into[1].r.gold
    end
    H.same({ First(700), First(699) }, { 400, 300 }, "the count's plan too")
end)
