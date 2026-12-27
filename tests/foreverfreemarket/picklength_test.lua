-- ForeverFreeMarket trade/picks/, trade/calc/: how long a pick's listing runs (FRV-830).
-- Rules:
--   * a pick that sells on the AH and is no flip (a craft, a vendor resell, what you hold) lists for 2 or 8 hours by the
--     length rule (FM.ListingLength, FRV-828), never 24: by its share that sells, its margin after the cut and its deposit
--   * a 2h listing sells 0.8 of what an 8h one does (a commodity 0.75), the rest loses the 2h deposit; its Expected, its
--     Deposit line and the plan's deposits count that
--   * a margin under the 8h deposit halves the batch only when it is under the deposit of the pick's own length too; a batch
--     that is whole that way goes up for 2h, unless its own units (what you hold at what it cost you) earn the 8h deposit:
--     then it goes up for 8h, makes or buys new units only up to half the batch, and still lists every unit you hold (FRV-873)
--   * the action, the Sells lines and one line that says why name the length; an 8h pick's numbers and texts stay as before
--   * a flip pick (Underpriced, Buy-out, Dip) lists for 8h, and so do a Dip's units that wait
--   * a plan that is held and "Keep edits" keep a pick's length; a new plan chooses again
--   * the plan log marks a 2h pick; the Sell tab starts an item with its pick's length
-- What the window looks like and that the post goes up for 2 hours is the in-game test's job.

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")
local W = require("holdings")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "ui/RowTips.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000

-- Four deep scan records, 6h apart, each with so many units bought (as picks_test.lua): 4 x perInterval buyers a day
local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3], f[9] = B(10000), B(50), B(360)
        f[10], f[11], f[22] = B(perInterval), B(3), B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- Every item has 108 buyers a day; a unit's deposit is `dep` for 8h and a quarter of it for 2h ({ [key] = dep }, 20s
-- without one)
local function Setup(deposits, settings, gold)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return gold or 1000000 end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(key, n, duration)
        return (n or 1) * ((deposits or {})[key] or 2000) * ({ 0.25, 1, 3 })[duration]
    end
    local r = FM.R()
    for _, key in ipairs({ "301", "302", "303", "304" }) do r.items[key] = { d = Records(27) } end
    for name, value in pairs(settings or {}) do s[name] = value end
    return FM, env, r
end

-- A learned craft of one material at `cost`, sold at 1g: 95s after the cut
local function Craft(key, cost)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" }, learned = true,
        sell = 10000, usual = 10000, cost = cost, profit = 9500 - cost, qty = 50, own = 0, sold12 = 200,
        parts = { { key = "9" .. key, n = 1, unit = cost, src = "ah" } } }
end

local function View(costs)
    return { Get = function(key)
        local cost = costs and costs[key]
        if cost then return { ladder = { { cost, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
end

-- A new plan of these rows: its picks by item, and the table's data
local function Plan(FM, env, rows, view)
    local costs = {}
    for _, row in ipairs(rows.crafts or {}) do costs["9" .. row.key] = row.cost end
    local done = false
    FM.ComputePicks(rows, { view = view or View(costs), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
        set = FM.SetPickList() }, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    local byKey = {}
    for _, p in ipairs(rows.picks) do byKey[p.key] = p end
    return byKey, rows
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The lines of a pick's tooltip with this label (nil: its notes), without their colors
local function Lines(pick, label)
    local found = {}
    for _, l in ipairs(pick.reasons) do
        if l[1] == "l" and label and l[2] == label then found[#found + 1] = Plain(l[3]) end
        if l[1] == "n" and not label then found[#found + 1] = Plain(l[2]) end
    end
    return found
end

local function HasNote(pick, text)
    for _, note in ipairs(Lines(pick)) do
        if note:find(text, 1, true) then return note end
    end
    return nil
end

local function LastStep(pick) return Plain(pick.steps[#pick.steps]) end

-- A pick's Expected before its confidence
local function Raw(pick) return math.floor(pick.expected / pick.conf + 0.5) end

-- What a listing of n units earns: the share q sells at m each, the rest loses the deposit d
local function Listing(n, q, m, d) return math.floor(n * (q * m - (1 - q) * d) + 0.5) end

---------------------------------------------------------------- the picks

H.test("pick length: a craft the rule gives 2h: its Expected, its deposit, its whole batch and its texts", function()
    -- m 15s (1g less the cut, less 80s) under the 8h deposit of 20s, over the 2h one of 5s; 18 units for 36 buyers: 75% in 8h
    local FM, env = Setup()
    local picks, out = Plan(FM, env, { crafts = { Craft("301", 8000) } })
    local p = picks["301"]
    H.same({ p.listHours, p.listUnits, p.deposit, out.pickDeposits }, { 2, 18, 18 * 500, 18 * 500 }, "2h, all 18, 90s of deposits")
    H.eq(math.abs(p.sellShare - 0.75 * 0.8) < 1e-9, true, "60% sells: " .. p.sellShare)
    H.same({ Raw(p), Listing(18, 0.6, 1500, 500) }, { 12600, 12600 }, "Expected: 10.8 x 15s less 7.2 x 5s")
    H.eq(LastStep(p), "list at 1g 00s for 2h", "the action")
    H.same(Lines(p, "Deposit"), { "90s 00c  for 2h" }, "the Deposit line")
    H.same(Lines(p, "Sells"), { "about 60% in 2h", "60% in 2h, 4 of 5 of what 8h would sell: 75% of one listing (18 units for 36 "
        .. "buyers in 8h, listed at its usual price)" }, "the Sells lines, short and under Market")
    H.eq(HasNote(p, "2h: "), "2h: an unsold unit loses " .. Plain(FM.FormatMoney(500)) .. " in place of " .. Plain(FM.FormatMoney(2000))
        .. ", and 4 of 5 sales of a listing come in its first 2 hours", "why")
    H.eq(HasNote(p, ": half"), nil, "the 8h deposit halves nothing")
end)

H.test("pick length: a craft the rule gives 8h: the numbers and texts of before", function()
    local FM, env = Setup()
    local p = Plan(FM, env, { crafts = { Craft("301", 5000) } })["301"]
    H.same({ p.listHours, p.listUnits, p.deposit, p.sellShare }, { 8, 18, 18 * 2000, 0.75 }, "8h, 18, 3g 60s of deposits, 75%")
    H.eq(Raw(p), Listing(18, 0.75, 4500, 2000), "Expected: 13.5 x 45s less 4.5 x 20s")
    H.eq(LastStep(p), "list at 1g 00s for 8h", "the action")
    H.same(Lines(p, "Sells"), { "about 75% in 8h", "75% of one listing (18 units for 36 buyers in 8h, listed at its usual price)" },
        "the Sells lines")
    H.eq(HasNote(p, "2h"), nil, "no line names 2h")
end)

H.test("pick length: a margin under the 2h deposit too halves the batch, and the line names that deposit", function()
    -- 64s for 8h, 16s for 2h against a margin of 15s
    local FM, env = Setup({ ["301"] = 6400 }, nil, 300000)
    local picks, out = Plan(FM, env, { crafts = { Craft("301", 8000) } })
    local p = picks["301"]
    H.eq(p ~= nil, true, "a pick, not " .. Plain(out.pickWhy["301"]))
    H.same({ p.listHours, p.listUnits, p.deposit }, { 2, 9, 9 * 1600 }, "2h, half of 18")
    H.eq(HasNote(p, "Margin"), "Margin 15s 00c under the deposit 16s 00c: half, 9", "against the 2h deposit")
end)

H.test("pick length: a margin under the 8h deposit whose listing goes up for 8h halves the batch as before", function()
    -- 16s for 8h, and the AH has room for 10 (40 circulate a day): so few sell so well that 8h earn more at 15s of margin
    local FM, env = Setup({ ["301"] = 1600 }, nil, 300000)
    local craft = Craft("301", 8000)
    craft.sold12 = 20
    local p = Plan(FM, env, { crafts = { craft } })["301"]
    H.eq((FM.ListingLength("301", { n = 10, price = 10000, cost = 8000, perDay = 108, usual = 10000 })), 2, "the rule: 8h")
    H.same({ p.listHours, p.listUnits, p.deposit }, { 8, 9, 9 * 1600 }, "8h, half of 18")
    H.eq(HasNote(p, "Margin"), "Margin 15s 00c under the deposit 16s 00c: half, 9", "against the 8h deposit")
end)

H.test("pick length: a batch that is whole for its 2h goes up for 2h also where the gold makes it smaller", function()
    -- 18 units at 2h; the rule alone gives 10 of them 8h, but then the 8h deposit would have halved the batch to 9
    local function Of(gold)
        local FM, env = Setup(nil, { tableInvestPct = 100, tableInvestPicks = 1 }, gold)
        local p = Plan(FM, env, { crafts = { Craft("301", 8000) } })["301"]
        local rule = FM.ListingLength("301", { n = p.listUnits, price = 10000, cost = 8000, perDay = 108, usual = 10000 })
        return { p.listUnits, p.listHours, rule }
    end
    H.same(Of(90000), { 10, 2, 2 }, "9g: 10 units for 2h, the rule of 10 alone says 8h")
    H.same(Of(70000)[2], 8, "7g: no more than half the batch, for 8h by the rule")
end)

H.test("pick length: a whole batch whose own units earn more than the 8h deposit goes by the rule alone", function()
    -- one more costs 80s to craft (15s of margin under the 8h deposit of 20s), the 18 you hold cost you 20s each: 75s
    local function Of(paid)
        local FM, env = Setup()
        FM.Owned = function(key) if key == "301" then return 18, 18, 18, 18 end return 0, 0, 0, 0 end
        FM.PaidBasis = function(_, n) return n, n * paid end
        local picks, out = Plan(FM, env, { crafts = { Craft("301", 8000) } })
        local p = picks["301"]
        H.eq(p and p.kind, "stock", "a Stock pick, not " .. Plain(out.pickWhy["301"]))
        H.eq((FM.ListingLength("301", { n = 18, price = 10000, cost = paid, perDay = 108, usual = 10000 })), p.listHours == 2 and 1 or 2,
            "as the rule says for them")
        return { p.listHours, p.listUnits, p.deposit, Raw(p) }
    end
    H.same(Of(2000), { 8, 18, 18 * 2000, Listing(18, 0.75, 7500, 2000) }, "bought at 20s: all 18 for 8h")
    H.same(Of(8000), { 2, 18, 18 * 500, Listing(18, 0.6, 1500, 500) }, "bought at 80s: for 2h")
end)

-- You hold n of 301, bought at `paid` each
local function Hold(FM, n, paid)
    FM.Owned = function(key) if key == "301" then return n, n, n, n end return 0, 0, 0, 0 end
    FM.PaidBasis = function(_, units) return units, units * paid end
end

-- FRV-873's example: one more costs 79s to craft (16s of margin) under the 8h deposit of 60s, over the 2h one of 15s: a
-- batch of 18, its half 9
H.test("pick length: cheap units you hold make no new ones pay for 8h (FRV-873)", function()
    local FM, env = Setup({ ["301"] = 6000 })
    Hold(FM, 12, 1000)
    local picks, out = Plan(FM, env, { crafts = { Craft("301", 7900) } })
    local p = picks["301"]
    H.eq(p ~= nil, true, "a pick, not " .. Plain(out.pickWhy["301"]))
    H.same({ p.kind, p.runs or 0, p.listHours, p.listUnits, p.deposit }, { "stock", 0, 8, 12, 12 * 6000 },
        "the 12 you hold for 8h, none made: they are more than half of 18")
    local q = FM.SellShare(12, 0, 108, false, 10000, 10000, "301")
    H.eq(Raw(p), Listing(12, q, 8500, 6000), "Expected: what the 12 earn alone")
    -- (18 of them, 6 made, brought 13.5 x (85s x 12 + 16s x 6) / 18 less 4.5 x 60s)
    H.eq(Raw(p) > Listing(18, 0.75, (12 * 8500 + 6 * 1600) / 18, 6000), true, "more than with 6 made")
end)

H.test("pick length: with fewer cheap units than half the batch, new ones only up to the half (FRV-873)", function()
    local FM, env = Setup({ ["301"] = 2000 })
    Hold(FM, 5, 1000)
    local p = Plan(FM, env, { crafts = { Craft("301", 8000) } })["301"]
    local q = FM.SellShare(9, 0, 108, false, 10000, 10000, "301")
    H.same({ p.kind, p.runs, p.listHours, p.listUnits, p.deposit }, { "craft", 4, 8, 9, 9 * 2000 }, "4 made and your 5, for 8h")
    H.eq(Raw(p), Listing(9, q, (5 * 8500 + 4 * 1500) / 9, 2000), "Expected")
    H.eq(HasNote(p, "Margin"), "Margin 15s 00c of a new one under the 8h deposit 20s 00c: new ones only up to half, 9", "why")
end)

H.test("pick length: a vendor resell buys new units only up to half the batch too (FRV-873)", function()
    local FM, env = Setup()
    Hold(FM, 5, 1000)
    local function Of()
        local vendor = { key = "301", sell = 10000, usual = 10000, vendorUnit = 8000, offer = { where = "Vendor, Zone" }, qty = 200,
            own = 0, sold12 = 200 }
        local picks, out = Plan(FM, env, { crafts = {}, vendor = { vendor } })
        local p = picks["301"]
        H.eq(p ~= nil, true, "a pick, not " .. Plain(out.pickWhy["301"]))
        return p
    end
    local p = Of()
    H.same({ p.kind, p.invest, p.listHours, p.listUnits, p.deposit }, { "vendor", 4 * 8000, 8, 9, 9 * 2000 }, "4 bought and your 5, for 8h")
    H.eq(HasNote(p, "of a new one under the 8h deposit") ~= nil, true, "why")
end)

-- (review round 1 of PR 514: the 12 you hold were read as 12 to make)
H.test("pick length: a pick that makes none because of its half gives no number to make or buy (FRV-873)", function()
    local function Of(held, kind)
        local FM, env = Setup({ ["301"] = 2000 })
        Hold(FM, held, 1000)
        local vendor = { key = "301", sell = 10000, usual = 10000, vendorUnit = 8000, offer = { where = "Vendor, Zone" }, qty = 200,
            own = 0, sold12 = 200 }
        local rows = kind == "vendor" and { crafts = {}, vendor = { vendor } } or { crafts = { Craft("301", 8000) } }
        local picks, out = Plan(FM, env, rows)
        local function Ctx() return { view = View({ ["9301"] = 8000 }), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES } end
        -- "Add item to Picks..." opens with the plan's own number, else with 1
        local shown = FM.PreviewPick(out, Ctx(), "301", kind)
        -- "Reset total amount" of an accepted pick that never had a number of the plan's
        local old = { key = "301", from = kind, kind = kind, since = env.clock, heldOwn = held }
        local again = FM.RemakeFrozen(out, Ctx(), old, 0, nil)
        -- your number on the pick shown: the plan's own is kept with it
        FM.trade = out
        FM.ReplanPicks = function() return true end
        H.eq(FM.AddSetPick("301", kind, 3), true, "added")
        return { picks["301"].kind, shown.own or false, shown.n, again and again.amount or false, FM.SetPickEntry("301").planAmount or false }
    end
    for _, kind in ipairs({ "craft", "vendor" }) do
        H.same(Of(12, kind), { "stock", false, 1, false, false }, kind .. ", 12 held: none")
        H.same(Of(5, kind), { kind, 4, 4, 4, 4 }, kind .. ", 5 held: 4")
    end
end)

H.test("pick length: the whole batch stays when half of it is no pick (FRV-873)", function()
    -- the 13 made and your 5 earn 6g 20s together, 4 and your 5 only 4g 85s
    local function Of(amount)
        local FM, env = Setup({ ["301"] = 2000 }, { tableProfitManual = true, tableProfitPctOn = false, tableProfitAmount = amount })
        Hold(FM, 5, 1000)
        local picks, out = Plan(FM, env, { crafts = { Craft("301", 8000) } })
        local p = picks["301"]
        H.eq(p ~= nil, true, "a pick, not " .. Plain(out.pickWhy["301"]))
        return { p.kind, p.runs, p.listHours, p.listUnits, HasNote(p, "of a new one") ~= nil }
    end
    H.same(Of(48000), { "craft", 4, 8, 9, true }, "4g 80s a pick at least: up to the half")
    H.same(Of(50000), { "craft", 13, 8, 18, false }, "5g a pick at least: all 18")
end)

H.test("pick length: a number of yours stands over the half (FRV-873)", function()
    local FM, env = Setup({ ["301"] = 2000 })
    Hold(FM, 5, 1000)
    FM.SaveSetPick("301", { n = 10, from = "craft", pos = 1, since = env.clock, at = env.clock, held = 5 })
    local p = Plan(FM, env, { crafts = { Craft("301", 8000) } })["301"]
    H.same({ p.runs, p.amountSet, p.listHours, HasNote(p, "of a new one") }, { 10, true, 8, nil }, "your 10 are made, no word of a half")
end)

H.test("pick length: a commodity sells 3 of 4 of its 8h share in 2h", function()
    local FM, env, r = Setup({ ["304"] = 1600 })
    r.items["304"].d = Records(360) -- 1,440 buyers a day, 480 in 8h: a first batch of 28
    FM.ItemStacks = function(key) return key == "304" end
    local craft = Craft("304", 8000)
    craft.sold12 = 5000
    local picks, out = Plan(FM, env, { crafts = { craft } })
    local p = picks["304"]
    H.eq(p ~= nil, true, "a pick, not " .. Plain(out.pickWhy["304"]))
    local q8 = FM.SellShare(28, 0, 1440, true, 10000, 10000, "304")
    H.same({ p.listHours, p.listUnits, p.deposit }, { 2, 28, 28 * 400 }, "2h, all 28 and their deposit")
    H.eq(math.abs(p.sellShare - q8 * 0.75) < 1e-9, true, "0.75 of " .. q8)
    H.eq(Raw(p), Listing(28, q8 * 0.75, 1500, 400), "Expected")
    H.eq(HasNote(p, "3 of 4 sales of a listing come in its first 2 hours") ~= nil, true, "why, with its own part")
    H.eq(Lines(p, "Sells")[2]:find("in 2h, 3 of 4 of what 8h would sell: ", 1, true) ~= nil, true, Lines(p, "Sells")[2])
end)

H.test("pick length: what you hold and a vendor resell follow the rule too", function()
    local FM, env = Setup()
    FM.Owned = function(key) if key == "301" then return 20, 20, 20, 20 end return 0, 0, 0, 0 end
    local vendor = { key = "302", sell = 10000, usual = 10000, vendorUnit = 8000, offer = { where = "Vendor, Zone" }, qty = 200, own = 0,
        sold12 = 200 }
    local picks, out = Plan(FM, env, { crafts = { Craft("301", 8000) }, vendor = { vendor } })
    local stock, resell = picks["301"], picks["302"]
    H.eq(stock and stock.kind, "stock", "what you hold: " .. Plain(out.pickWhy["301"]))
    H.eq(resell and resell.kind, "vendor", "the vendor resell: " .. Plain(out.pickWhy["302"]))
    for _, p in ipairs({ stock, resell }) do
        H.same({ p.listHours, p.listUnits, p.deposit, Raw(p) }, { 2, 18, 9000, 12600 }, p.kind .. ": 18 for 2h, 90s, 1g 26s")
        H.same(Lines(p, "Deposit"), { "90s 00c  for 2h" }, p.kind .. ": the Deposit line")
        H.eq(HasNote(p, "2h: an unsold unit loses ") ~= nil, true, p.kind .. ": why")
    end
    H.eq(LastStep(stock), "list your 18 at 1g 00s for 2h", "the Stock pick's action")
    H.eq(LastStep(resell), "list at 1g 00s for 2h", "the resell's action")
end)

H.test("pick length: a pick that waits lists for the length of its target price", function()
    -- the 20 of 24% under usual (as picks_test.lua's Fine Leather Pants), 1g now, 1g 31s 57c usually: the target is 1g 25s
    local FM, env, r = Setup({ ["301"] = 8000 })
    local f = {}
    for i, t in ipairs({ 1300, 900, 500, 100 }) do
        f[i] = Records(30):match("[^;]+"):gsub("^[^,]+,[^,]+", "r" .. B(NOW_MINUTES - t) .. "," .. B(13200))
    end
    r.items["301"].d = table.concat(f, ";")
    FM.Owned = function(key) if key == "301" then return 10, 10, 10, 10 end return 0, 0, 0, 0 end
    FM.UsualPrice = function() return 8000 end
    local craft = Craft("301", 8000)
    craft.usual, craft.usualDays = 13157, 7
    local picks, out = Plan(FM, env, { crafts = { craft } }, { Get = function(key)
        if key == "9301" then return { ladder = { { 8000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10001, 8 }, { 12000, 52 } }, qty = 60, own = 0 }
    end })
    local p = picks["301"]
    H.eq(p ~= nil and p.wait ~= nil, true, "it waits, not " .. Plain(out.pickWhy["301"]))
    H.same({ p.listHours, p.listUnits, p.deposit }, { 2, 20, 20 * 2000 }, "20 for 2h and their deposit")
    H.eq((FM.ListingLength("301", { n = 20, price = p.listAt, cost = 8000, perDay = 120, usual = 13157 })), 1, "the rule at the target")
    H.eq(LastStep(p):match("^list 20 at .- for 2h") ~= nil, true, LastStep(p))
    -- 8 of 10 of the 8h share at the target, 84% of them at that price
    H.eq(math.abs(p.sellShare - 0.8 * FM.SellShare(20, 0, 120, false, p.listAt, 13157, "301")) < 1e-9, true, "the share of 2h")
end)

H.test("pick length: a flip pick lists for 8h where the rule gives a listing like it 2h", function()
    local FM, env = Setup({ ["303"] = 16000 })
    local flip = { key = "303", kind = "under", sell = 9999, usual = 10000, top = 4000, units = 5, support = 55, wall = 10000, qty = 60,
        sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true } }
    local picks, out = Plan(FM, env, { flips = { flip } }, { Get = function()
        return { ladder = { { 4000, 5 }, { 10000, 55 } }, qty = 60, own = 0 }
    end })
    local p = picks["303"]
    H.eq(p and p.kind, "flip", "a flip pick, not " .. Plain(out.pickWhy["303"]))
    H.eq((FM.ListingLength("303", { n = 5, price = 9999, cost = 4000, perDay = 108, usual = 10000 })), 1, "the rule: 2h")
    H.same({ p.listHours, p.deposit }, { 8, 5 * 16000 }, "8h and its deposit")
    H.eq(LastStep(p):match("for %d+h$"), "for 8h", LastStep(p))
end)

H.test("pick length: the plan's gold pays the deposit of each pick's length", function()
    -- 9g, all of it for one pick: 11 crafts at 80s, 9 once the 10s of deposit of each come off; with 40s each it would be 5
    local settings = { tableInvestPct = 100, tableInvestPicks = 1 }
    local FM, env = Setup({ ["301"] = 4000 }, settings, 90000)
    local picks, out = Plan(FM, env, { crafts = { Craft("301", 8000) } })
    H.eq(picks["301"] ~= nil, true, "a pick, not " .. Plain(out.pickWhy["301"]))
    H.same({ picks["301"].listUnits, out.pickNeed, out.pickDeposits }, { 9, 72000, 9000 }, "9 crafts, 90s of deposits")
    -- two picks, one of each length: the sum of theirs
    FM, env = Setup()
    picks, out = Plan(FM, env, { crafts = { Craft("301", 8000), Craft("302", 5000) } })
    H.same({ picks["301"].listHours, picks["302"].listHours, out.pickDeposits }, { 2, 8, 9000 + 36000 }, "90s and 3g 60s")
    -- 3 units you hold, 50s of gold: the 45s of their 2h deposit are paid, the 1g 80s of an 8h one would not be
    FM, env = Setup({ ["301"] = 6000 }, settings, 5000)
    FM.Owned = function(key) if key == "301" then return 3, 3, 3, 3 end return 0, 0, 0, 0 end
    picks, out = Plan(FM, env, { crafts = { Craft("301", 8000) } })
    H.same({ picks["301"] and picks["301"].kind, picks["301"] and picks["301"].deposit }, { "stock", 4500 }, "listed, not "
        .. Plain(out.pickWhy["301"]))
end)

---------------------------------------------------------------- kept, logged, posted

H.test("pick length: Keep edits keeps the length your number got, another number chooses again", function()
    local deposits = { ["301"] = 4000 }
    local FM, env = Setup(deposits)
    local function Set(n) FM.SaveSetPick("301", { n = n, from = "craft", pos = 1, since = env.clock, at = env.clock, held = 0 }) end
    local function Of()
        local p = Plan(FM, env, { crafts = { Craft("301", 8000) } })["301"]
        return { p.listHours, p.listUnits, FM.SetPickEntry("301").hours }
    end
    Set(12)
    H.same(Of(), { 2, 12, 2 }, "your 12 go up for 2h, saved with them")
    deposits["301"] = 100
    H.same(Of(), { 2, 12, 2 }, "a deposit of 1s: the next plan keeps the 2h")
    Set(13)
    H.same(Of(), { 8, 13, 8 }, "your 13: chosen again")
    deposits["301"] = 4000
    H.same(Of(), { 8, 13, 8 }, "and kept")
    FM.SaveSetPick("301", nil)
    H.eq(Plan(FM, env, { crafts = { Craft("301", 8000) } })["301"].listHours, 2, "the plan's own pick chooses in every plan")
    -- a broken length is none
    Set(12)
    FM.SetPickEntry("301").hours = 24
    H.eq(FM.SetPickList()[1].hours, nil, "24h is no pick's length")
end)

-- The market of passmarket.lua with 400g and 3 picks (its belt is the third), every item's 8h deposit `d8`
local function Market(d8)
    local files = {}
    for i, file in ipairs(W.FILES) do files[i] = file end
    files[#files + 1] = H.MARKET_TABLE
    local w = W.Load(files)
    w.gold, w.d8, w.d2 = 4000000, d8, nil
    local s = w.FM.GetSettings()
    s.tablePicksDynamic, s.tableInvestPicks = false, 3
    w.FM.Deposit = function(_, n, duration)
        return (n or 1) * (duration == 1 and (w.d2 or w.d8 / 4) or duration == 2 and w.d8 or w.d8 * 3)
    end
    function w.Refresh()
        w.env.clock = w.env.clock + 60
        w.FM.RequestPass("refresh")
        W.Settle(w)
    end
    function w.Belt()
        for _, p in ipairs(w.FM.trade.picks) do
            if p.key == M.BELT then return { p.listHours, p.extra or false, Plain(w.FM.PickStepsText(p)):match("for (%d+h)") } end
        end
    end
    w.Refresh()
    return w
end

H.test("pick length: a plan that is held keeps its picks' lengths, a new plan chooses again", function()
    local w = Market(4000)
    H.same(w.Belt(), { 2, false, "2h" }, "a deposit of 40s against a margin of 17s: 2h")
    local at = w.FM.trade.pickAt
    w.d8 = 300
    w.env.clock = w.env.clock + 60
    W.Loot(w, M.LEATHER, 40)
    H.same({ w.FM.trade.pickAt, W.LastPass(w).flags:find("l", 1, true) ~= nil }, { at, true }, "the plan is held")
    H.same(w.Belt(), { 2, false, "2h" }, "still 2h with a deposit of 3s")
    w.Refresh()
    H.same(w.Belt(), { 8, false, "8h" }, "the new plan: 8h")
    w.d8 = 4000
    w.env.clock = w.env.clock + 60
    W.Loot(w, M.LEATHER, 40)
    H.same(w.Belt(), { 8, false, "8h" }, "held at 8h too")
    w.Refresh()
    H.same(w.Belt(), { 2, false, "2h" }, "the new plan: 2h")
    -- a pick out of scope chooses again also while the plan is held: when only its 2h deposit moved, too
    w.FM.GetSettings().tableInvestPicks = 2
    w.Refresh()
    H.same(w.Belt(), { 2, true, "2h" }, "out of scope, for 2h")
    at, w.d2 = w.FM.trade.pickAt, 3900
    w.env.clock = w.env.clock + 60
    W.Loot(w, M.SPICE, 1) -- (an item no pick reads, so what was judged of the belt would stand)
    H.same({ w.FM.trade.pickAt, W.LastPass(w).flags:find("l", 1, true) ~= nil }, { at, true }, "the plan is held")
    H.eq(w.Belt()[1], 8, "a 2h deposit as large as the 8h one: 8h")
end)

-- The boots are Tester's to learn, too dear to pay back, and Bankalt knows them: the 20 Tester holds are the pick
-- (FRV-622), kept in a plan that is held as any other (review round 1 of PR 337)
H.test("pick length: a held plan keeps the length of units whose recipe is still to learn", function()
    local w = Market(100)
    local chars = w.env.ForeverArtisanLeatherworkingDB.chars
    chars["Bankalt--0000000B"].recipes["Boots"] = { id = 4, itemId = tonumber(M.BOOTS), learned = true, reagents = { { id = 7392, n = 2 } } }
    w.env.ForeverArtisanContactsDB.entries.t1.skills[1].priceCopper = 1000000 -- (within a pick's share, so it is judged)
    local boots = 8000
    w.FM.Deposit = function(key, n, duration)
        return (n or 1) * (key == M.BOOTS and boots or 100) * ({ 0.25, 1, 3 })[duration]
    end
    W.Loot(w, M.BOOTS, 20)
    w.Refresh()
    local function Of()
        for _, p in ipairs(w.FM.trade.picks) do
            if p.key == M.BOOTS then return { p.kind, p.extra or false, p.listHours, p.deposit } end
        end
        return w.FM.trade.pickWhy[M.BOOTS]
    end
    H.same(Of(), { "stock", false, 2, 20 * 2000 }, "a deposit of 80s against a margin of 46s: 2h")
    local at = w.FM.trade.pickAt
    boots = 300
    w.env.clock = w.env.clock + 60
    W.Loot(w, M.LEATHER, 40)
    H.same({ w.FM.trade.pickAt, W.LastPass(w).flags:find("l", 1, true) ~= nil }, { at, true }, "the plan is held")
    H.same(Of(), { "stock", false, 2, 20 * 75 }, "still 2h with a deposit of 3s")
    w.Refresh()
    H.same(Of(), { "stock", false, 8, 20 * 300 }, "the new plan: 8h")
end)

H.test("pick length: the plan log marks a 2h pick, and a plan that only changed a length is logged", function()
    local deposits = { ["301"] = 4000 }
    local FM, env, r = Setup(deposits)
    local row = Craft("301", 8000)
    row.sold12 = 20 -- 40 a day: 10 units whatever the deposit
    Plan(FM, env, { crafts = { row } })
    local f = FM.Split(r.plans[1], ",")
    H.same({ #r.plans, #f, f[5], f[12], f[13] }, { 1, 13, "10", "ppg", "2" }, "one line, its 13th field 2")
    deposits["301"] = 100
    Plan(FM, env, { crafts = { row } })
    f = FM.Split(r.plans[2] or "", ",")
    H.same({ #r.plans, #f, f[5] }, { 2, 12, "10" }, "the same pick for 8h: a line as before")
    Plan(FM, env, { crafts = { row } })
    H.eq(#r.plans, 2, "the same plan again: not logged")
end)

H.test("pick length: the Sell tab starts an item with its pick's length", function()
    local FM, env = Setup()
    local picks, out = Plan(FM, env, { crafts = { Craft("301", 8000), Craft("302", 5000) } })
    FM.trade = out
    -- a margin of 85s: 8h by the rule; at a loss: 2h
    local good = { n = 5, price = 10000, cost = 1000, usual = 10000 }
    local bad = { n = 5, price = 10000, cost = 9900, usual = 10000 }
    local duration, _, why = FM.SellLength("301", good)
    H.same({ duration, FM.LengthWhy(duration, why) }, { 1, "as its pick on the Picks tab" }, "the 2h pick")
    duration, _, why = FM.SellLength("302", bad)
    H.same({ duration, FM.LengthWhy(duration, why) }, { 2, "as its pick on the Picks tab" }, "the 8h pick")
    H.eq((FM.SellLength("303", bad)), 1, "an item with no pick: the rule")
    -- one that lists later, is hidden or is completed gives nothing
    for _, field in ipairs({ "wait", "hiddenNow", "done" }) do
        picks["301"][field] = true
        H.eq((FM.SellLength("301", good)), 2, field .. ": the rule")
        picks["301"][field] = nil
    end
    picks["301"].flipKind = "dip"
    H.eq((FM.SellLength("301", good)), 2, "a Dip waits: the rule")
    picks["301"].flipKind = nil
    H.eq((FM.SellLength("301", good)), 1, "its pick again")
    FM.GetSettings().tableSellLength = "8"
    H.same({ FM.SellLength("301", good) }, { 2, (select(2, FM.SellDuration("301", good))) }, "your setting wins, and says no why")
    FM.trade = nil
    FM.GetSettings().tableSellLength = "auto"
    H.eq((FM.SellLength("301", good)), 2, "no table: the rule")
end)

H.test("pick length: the parts of a listing in words", function()
    local FM = Setup()
    H.eq(Plain(FM.ShortLengthText(10, 40, false)), "2h: an unsold unit loses 10c in place of 40c, and 4 of 5 sales of a listing "
        .. "come in its first 2 hours", "an item")
    H.eq(Plain(FM.ShortLengthText(0.25, 1, true)), "2h: an unsold unit loses under 1c in place of 1c, and 3 of 4 sales of a listing "
        .. "come in its first 2 hours", "a commodity of a few copper")
    FM.SELL_2H.ITEM = 0.82
    H.eq(Plain(FM.ShortLengthText(10, 40, false)):match("and (.-) sales"), "82% of the", "a part that no small numbers say")
end)
