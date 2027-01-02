-- ForeverFreeMarket trade/picks/: the plan, its batch (FRV-103) and the room a pick has on the AH.
-- Rule: a batch is at most cap = round(share x C/24h) units (C/24h = the row's sold12 x 2, share = the setting
-- tableCircPct, default 25%), less what you already list on all your characters; an item whose room is under one
-- craft (the recipe's "makes") or one unit is no pick and says why. Without a record of your own an item's batch is
-- its buyers of 8h, at most 10 and at least 1 (FRV-956). The records below give 4 x perInterval buyers a day, so perInterval
-- 27 is 108 a day, 36 in 8h: Setup gives such an item a record of yours (H.SoldBefore) that plans 18, half of them.
-- Your listings = what your auction lists and posts know; of the units last seen more than 10 minutes before the
-- latest snapshot (2 hours for a feed snapshot) only what can still be in it: the units it holds at exactly your
-- unit prices, marked as yours or not, up to what you listed at each.
-- A view as the scans produce it: ladder = the auctions not marked as yours, own / ownLevels = the marked ones.
-- The plan's gold: the budget row "Picks [Y] Invest [X] % [ ] | [g] [s] [c] [ ]" (FRV-95; "Invest [X] % across [Y]
-- picks" before: tableInvestPct, default 90 and at most 100, FRV-250, 90 before; tableInvestPicks, default 3). The plan has up to Y picks;
-- each gets the budget left divided by the picks still open; a pick outside the plan is sized with one pick's share
-- (the budget / Y).

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/", "ui/RowTips.lua" }
local B = F.Base36
local NOW_MINUTES = 400000 -- minutes since FM.EPOCH
local WHITE, ORANGE = "|cFFFFFFFF", "|cFFFF9933"

-- Four deep scan records, 6h apart, each with `perInterval` units bought at the lowest price:
-- 4 x perInterval buyers a day
local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)        -- lowest price, units listed
        f[9] = B(360)                        -- minutes since the scan before
        f[10], f[11] = B(perInterval), B(3)  -- units gone, in 3 auctions
        f[22] = B(perInterval)               -- of them bought while nothing cheaper stayed
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A learned craft that sells at 1g (or `sell`) and needs one material of 10s per craft
local function Craft(key, circ24, makes, sell)
    makes = makes or 1
    sell = sell or 10000
    return { key = key, craft = { makes = makes, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" },
        learned = true, sell = sell, usual = sell, cost = 1000, profit = sell * makes * 0.95 - 1000, qty = 50, own = 0,
        sold12 = circ24 / 2, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- Loads the AddOn with a market: `buyers` = units bought per 6h by item, the rows by tab; files: other files than FILES.
-- The items sold before (H.SoldBefore: batches of half the buyers of 8h), unless unsold: then a pick is a first batch
local function Setup(buyers, settings, gold, files, unsold, saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or FILES, saved and function(env) env.ForeverMarketDB = saved end)
    if not unsold then H.SoldBefore(FM) end
    H.ListsAtRow(FM)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return gold or 1000000 end -- 100g by default: gold limits nothing then
    FM.Owned = function() return 0, 0, 0 end      -- empty bags and bank
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    -- a deposit of 1c a unit: the test items have no vendor price, and the fallback (4% of the listing price for 8h)
    -- would be paid from the plan's gold since FRV-250, which these plans of 1g are not about
    FM.Deposit = function(_, n) return n or 1 end
    local r = FM.R()
    for key, perInterval in pairs(buyers) do r.items[key] = { d = Records(perInterval) } end
    for key, value in pairs(settings or {}) do FM.GetSettings()[key] = value end
    return FM, env, r
end

-- The market the picks see: the material is plentiful at 10s, every product has 50 units of others at 1g.
-- t = when the snapshot was taken (nil: no snapshot newer than your listings), source = "api" for a feed snapshot
local function View(ladders, t, source)
    return { t = t, source = source, Get = function(key)
        if ladders and ladders[key] then return ladders[key] end
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
end

local function Compute(FM, env, out, view, sources)
    local done = false
    FM.ComputePicks(out, { view = view or View(), sources = sources or { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES },
        function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    local byKey = {}
    for _, pick in ipairs(out.picks) do byKey[pick.key] = pick end
    return byKey
end

local function HasStep(pick, text)
    for _, step in ipairs(pick.steps) do
        if step == text then return true end
    end
    return false
end

-- The note of a pick's tooltip with this text, or nil
local function Reason(pick, text)
    for _, r in ipairs(pick.reasons) do
        if r[1] == "n" and r[2] == text then return r end
    end
    return nil
end

H.test("picks: 43 circulate a day, the default share of 25% caps the pick at 11", function()
    -- 108 buyers a day, 36 in 8h: half of them (18) is the batch before the cap
    local FM, env = Setup({ ["100"] = 27 })
    local picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    H.eq(HasStep(picks["100"], "make 11"), true, "make 11")
    local line = Reason(picks["100"], "C/24h 43, cap 11 (25%), you list 0 -> make 11")
    H.eq(line ~= nil, true, "the tooltip's room line")
    H.eq(line[3], WHITE, "the room line's color")
end)

H.test("picks: the share is a setting", function()
    local FM, env = Setup({ ["100"] = 27 }, { tableCircPct = 10 })
    local picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    H.eq(HasStep(picks["100"], "make 4"), true, "10% of 43 = 4.3: make 4")
    -- a share that allows more than the buyers take leaves the first batch in place (half of the 36 buyers of 8h)
    FM, env = Setup({ ["100"] = 27 }, { tableCircPct = 100 })
    picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    H.eq(HasStep(picks["100"], "make 18"), true, "100%: the buyers' limit, 18")
end)

H.test("picks: a craft of vendor materials alone makes at most 20% of what others list, also with a few of them cheaper on the AH", function()
    -- 108 buyers a day: a batch of 18; others list 50, 20% of them are 10
    local function Made(part)
        local FM, env = Setup({ ["100"] = 27 })
        FM.VendorUnit = function(key) if key == "900" and (part.src ~= "ah" or part.atVendor) then return 1000, { unit = 1000 } end return nil end
        local craft = Craft("100", 200)
        part.key, part.n = "900", 1
        craft.parts = { part }
        local view = View({ ["900"] = { ladder = { { 900, 1 }, { 1500, 500 } }, qty = 501, own = 0 } })
        local pick = Compute(FM, env, { crafts = { craft } }, view)["100"]
        for _, step in ipairs(pick.steps) do
            local n = step:match("^make (%d+)")
            if n then return tonumber(n) end
        end
    end
    H.eq(Made({ unit = 1000, src = "vendor" }), 10, "all from the vendor")
    H.eq(Made({ unit = 980, src = "ah", atVendor = 4, of = 5, vendorUnit = 1000 }), 10, "one unit cheaper on the AH (FRV-887)")
    H.eq(Made({ unit = 1000, src = "ah" }), 18, "from the AH: the batch of its buyers")
end)

H.test("picks: your listings use up the cap, with no room left the item is no pick and says why", function()
    for _, noStock in ipairs({ true, false }) do
        -- 28 circulate a day: cap 7; 10 are listed in your auction list (56 buyers a day would leave 18 to make)
        local FM, env, r = Setup({ ["101"] = 42 })
        FM.FilterSet("picks").noStock = noStock
        r.owned.Tester = { t = env.clock - 3600, list = table.concat({ B(1), "101", B(10), B(10000), "a", B(80000) }, ":") }
        local out = { crafts = { Craft("101", 28) } }
        local picks = Compute(FM, env, out)
        H.eq(picks["101"], nil, "no pick (Exclude stock for crafting " .. tostring(noStock) .. ")")
        H.eq(out.pickWhy["101"], "you list 10 already (last seen 1h ago): the cap is 7 (25% of C/24h 28)", "the reason")
    end
end)

H.test("picks: listings posted after the auction list count, the pick gets only the room that is left", function()
    -- 1000 circulate a day: cap 250, one pick of an item lists at most 100 (FRV-103); 60 were posted an hour ago by
    -- another character, after its list was read
    local FM, env, r = Setup({ ["102"] = 600 })
    r.owned.Banker = { t = env.clock - 7200, list = "" }
    r.posts[1] = table.concat({ B(NOW_MINUTES - 60), "Banker", "102", B(60), B(10000), "3", "c" }, ",")
    local picks = Compute(FM, env, { crafts = { Craft("102", 1000) } })
    H.eq(HasStep(picks["102"], "make 40"), true, "make 40")
    H.eq(Reason(picks["102"], "C/24h 1,000, cap 250 (25%), at most 100 per pick, you list 60 -> make 40") ~= nil, true,
        "the room line")
    H.eq(Reason(picks["102"], "Your listings: 60 posted since; last seen 1h ago, what sold since counts until the AH says so.") ~= nil, true,
        "where the listings are known from")
end)

H.test("picks: units listed before the latest snapshot count only as far as it still shows them", function()
    -- 28 circulate a day: cap 7; 10 were posted 5h ago, the snapshot is 1h old
    local function Run(ownInSnapshot)
        local FM, env, r = Setup({ ["101"] = 42 })
        -- posted at 90s, the others list at 1g
        r.posts[1] = table.concat({ B(NOW_MINUTES - 300), "Tester", "101", B(10), B(9000), "3", "i" }, ",")
        local view = View({ ["101"] = { ladder = { { 10000, 50 } }, qty = 50 + ownInSnapshot, own = ownInSnapshot,
            ownLevels = { [9000] = ownInSnapshot } } }, env.clock - 3600)
        local out = { crafts = { Craft("101", 28) } }
        return Compute(FM, env, out, view), out
    end
    -- the snapshot still shows all 10: no room
    local picks, out = Run(10)
    H.eq(picks["101"], nil, "10 still listed: no pick")
    H.eq(out.pickWhy["101"], "you list 10 already (last seen 5h ago): the cap is 7 (25% of C/24h 28)", "the reason")
    -- it shows 4: 6 sold or ended, room for 3
    picks = Run(4)
    H.eq(HasStep(picks["101"], "make 3"), true, "4 still listed: make 3")
    H.eq(Reason(picks["101"], "C/24h 28, cap 7 (25%), you list 4 -> make 3") ~= nil, true, "the room line")
    H.eq(Reason(picks["101"], "Your listings: 4 of the 10 you listed can still be in the latest snapshot (1h old: what it "
        .. "holds at your prices), the rest sold or ended.") ~= nil, true, "where the number comes from")
    -- it shows none: all sold, the whole cap is free
    picks = Run(0)
    H.eq(HasStep(picks["101"], "make 7"), true, "none left: make 7")
end)

H.test("picks: the seller you undercut by 1c is not you: what sold stops counting", function()
    -- cap 7; 10 were posted 5h ago at 99s 99c, 1c under the others' 1g, and all sold. The 1h old snapshot holds
    -- the others' 50 at 1g, and its mark (within 1c) went to 10 of them: own = 10 at 1g, 40 unmarked at 1g
    local FM, env, r = Setup({ ["101"] = 42 })
    r.posts[1] = table.concat({ B(NOW_MINUTES - 300), "Tester", "101", B(10), B(9999), "3", "i" }, ",")
    local view = View({ ["101"] = { ladder = { { 10000, 40 } }, qty = 50, own = 10, ownLevels = { [10000] = 10 } } },
        env.clock - 3600)
    local picks = Compute(FM, env, { crafts = { Craft("101", 28) } }, view)
    H.eq(HasStep(picks["101"], "make 7"), true, "the whole cap is free")
    H.eq(Reason(picks["101"], "C/24h 28, cap 7 (25%), you list 0 -> make 7") ~= nil, true, "the room line")
end)

H.test("picks: units at your price count as yours only up to what you listed there", function()
    -- cap 7; 10 were posted 5h ago at 1g, 6 sold; the snapshot marks none and holds 4 of yours plus 50 of others
    -- at the same 1g: up to your 10 can be yours, so no room
    local FM, env, r = Setup({ ["101"] = 42 })
    r.posts[1] = table.concat({ B(NOW_MINUTES - 300), "Tester", "101", B(10), B(10000), "3", "i" }, ",")
    local view = View({ ["101"] = { ladder = { { 10000, 54 } }, qty = 54, own = 0 } }, env.clock - 3600)
    local out = { crafts = { Craft("101", 28) } }
    local picks = Compute(FM, env, out, view)
    H.eq(picks["101"], nil, "no pick")
    -- 3 unmarked units at your price: at most those 3 are yours
    view = View({ ["101"] = { ladder = { { 10000, 3 }, { 10500, 50 } }, qty = 53, own = 0 } }, env.clock - 3600)
    picks = Compute(FM, env, { crafts = { Craft("101", 28) } }, view)
    H.eq(HasStep(picks["101"], "make 4"), true, "3 can be yours: make 4")
end)

H.test("picks: units the snapshot holds at your price count as yours, whoever it marks", function()
    -- 600 circulate a day: cap 150. 200 were posted 5h ago in one auction at 9s 99c; the 1h old snapshot gave the
    -- mark to another seller's 20 at 10s (own = 20 at 10s)
    local function Run(ladder, ownLevels, own)
        local FM, env, r = Setup({ ["102"] = 600 })
        r.posts[1] = table.concat({ B(NOW_MINUTES - 300), "Tester", "102", B(200), B(999), "3", "c" }, ",")
        local view = View({ ["102"] = { ladder = ladder, qty = 300, own = own or 20, ownLevels = ownLevels or { [1000] = 20 } } },
            env.clock - 3600)
        -- the others list at 11s here, far under the craft's usual 1g: no usual price, so the test is no dip to wait out
        local craft = Craft("102", 600)
        craft.usual = nil
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view), out
    end
    -- your 200 stand unmarked at 9s 99c: they are yours
    local picks, out = Run({ { 999, 200 }, { 1100, 80 } })
    H.eq(picks["102"], nil, "200 at your price: no pick")
    H.eq(out.pickWhy["102"], "you list 200 already (last seen 5h ago): one pick lists at most 100", "the reason")
    -- nothing at your price any more: the marked 20 at 10s are the other seller's, the whole cap is free and the
    -- pick stops at its 100 units
    picks = Run({ { 1100, 280 } })
    H.eq(Reason(picks["102"], "C/24h 600, cap 150 (25%), at most 100 per pick, you list 0 -> make 100") ~= nil, true,
        "nothing of yours left")
    -- 60 marked at exactly your price and nothing unmarked there: 60 of yours are left, 40 to make
    picks = Run({ { 1100, 240 } }, { [999] = 60 }, 60)
    H.eq(Reason(picks["102"], "C/24h 600, cap 150 (25%), at most 100 per pick, you list 60 -> make 40") ~= nil, true,
        "60 left: make 40")
end)

H.test("picks: a feed snapshot can lack what was posted in the 2 hours before its time, a deep scan 10 minutes", function()
    -- cap 7; 10 posted 90 minutes ago, the 1h old snapshot holds none at your price
    local function Run(source)
        local FM, env, r = Setup({ ["101"] = 42 })
        r.posts[1] = table.concat({ B(NOW_MINUTES - 90), "Tester", "101", B(10), B(9000), "3", "i" }, ",")
        local out = { crafts = { Craft("101", 28) } }
        return Compute(FM, env, out, View(nil, env.clock - 3600, source)), out
    end
    local picks, out = Run("api")
    H.eq(picks["101"], nil, "feed: the post counts in full, no pick")
    H.eq(out.pickWhy["101"], "you list 10 already (last seen 1h ago): the cap is 7 (25% of C/24h 28)", "the reason")
    picks = Run("fm")
    H.eq(HasStep(picks["101"], "make 7"), true, "deep scan: it would hold them, they sold")
end)

H.test("picks: units posted after the latest snapshot count in full, whatever it shows", function()
    -- cap 7; 10 posted 30 min ago, the snapshot is 1h old and cannot know them
    local FM, env, r = Setup({ ["101"] = 42 })
    r.posts[1] = table.concat({ B(NOW_MINUTES - 30), "Tester", "101", B(10), B(10000), "3", "i" }, ",")
    local out = { crafts = { Craft("101", 28) } }
    local picks = Compute(FM, env, out, View(nil, env.clock - 3600))
    H.eq(picks["101"], nil, "no pick")
    H.eq(out.pickWhy["101"], "you list 10 already (last seen 30m ago): the cap is 7 (25% of C/24h 28)", "the reason")
end)

H.test("picks: the snapshot alone adds no listing your lists and posts do not know", function()
    -- the snapshot marks 10 as yours, but no list and no post of the last 24h holds them: they ran out
    local FM, env = Setup({ ["101"] = 42 })
    local view = View({ ["101"] = { ladder = { { 10000, 50 } }, qty = 60, own = 10 } }, env.clock - 3600)
    local picks = Compute(FM, env, { crafts = { Craft("101", 28) } }, view)
    H.eq(HasStep(picks["101"], "make 7"), true, "the whole cap")
end)

H.test("picks: a cap under one craft is no pick", function()
    -- 12 circulate a day: cap 3, one craft makes 5
    local FM, env = Setup({ ["103"] = 27 })
    local out = { crafts = { Craft("103", 12, 5) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["103"], nil, "no pick")
    H.eq(out.pickWhy["103"], "too little circulation: C/24h 12, your share (25%) is 3, one craft makes 5", "the reason")
end)

H.test("picks: the reason names the share as it is, never rounded up to one craft", function()
    -- 18.4 circulate a day: the share is 4.6, one craft makes 5
    local FM, env = Setup({ ["103"] = 27 })
    local out = { crafts = { Craft("103", 18.4, 5) } }
    Compute(FM, env, out)
    H.eq(out.pickWhy["103"], "too little circulation: C/24h 18, your share (25%) is 4.6, one craft makes 5", "the reason")
    -- 19.9 a day: the share is 4.975, shown cut to 4.9
    out = { crafts = { Craft("103", 19.9, 5) } }
    Compute(FM, env, out)
    H.eq(out.pickWhy["103"], "too little circulation: C/24h 20, your share (25%) is 4.9, one craft makes 5", "just under one craft")
end)

H.test("picks: a share under one unit is no pick (half a unit a day is not rounded up)", function()
    local FM, env = Setup({ ["100"] = 27 })
    local out = { crafts = { Craft("100", 2) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["100"], nil, "no pick")
    H.eq(out.pickWhy["100"], "too little circulation: C/24h 2, your share (25%) is <1", "the reason")
end)

H.test("picks: without a measured circulation an item is no pick", function()
    local FM, env = Setup({ ["100"] = 27 })
    local row = Craft("100", 43)
    row.sold12 = nil
    local out = { crafts = { row } }
    local picks = Compute(FM, env, out)
    H.eq(picks["100"], nil, "no pick")
    H.eq(out.pickWhy["100"], "circulation not known yet (C/24h)", "the reason")
end)

-- FRV-638: Winter Boots, the first days of the Feast of Winter Veil: no scan knew them before today, the maintainer sold
-- his first ones within minutes and Picks said "circulation not known yet"
-- soldOf = { posted, sold }: a post of an hour ago at 2g 50s, his list read right after it, then the AH's word of each sale
local function Boots(soldOf, settings)
    local FM, env, r = Setup({}, settings)
    local f = {}
    for k = 1, 22 do f[k] = "" end
    -- one scan has them: 65 units in 65 auctions from 2g 35s, the item new to it, no buy
    f[1], f[2], f[3], f[9], f[11] = "r" .. B(NOW_MINUTES - 30), B(23500), B(65), B(60), B(0)
    r.items["34086"] = { d = table.concat(f, ",") }
    r.names["34086"] = "Winter Boots"
    if soldOf then
        r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - 60), "Tester", "34086", B(soldOf[1]), B(25000), "2", "i", "b1" }, ",")
        local rows = {}
        for i = 1, soldOf[1] do rows[i] = table.concat({ "b" .. i, "34086", "1", B(25000), "a", B(28700) }, ":") end
        r.owned.Tester = { t = env.clock - 59 * 60, v = 2, list = table.concat(rows, ",") }
        for i = 1, soldOf[2] do
            r.events[#r.events + 1] = table.concat({ B(NOW_MINUTES - 50 + i), "Tester", "nsold", "Winter Boots", "b" .. i, "5" }, ",")
        end
    end
    local row = Craft("34086", 0, 1, 23499)
    row.sold12, row.usual, row.cost, row.profit, row.qty = nil, nil, 10600, 11724, 65
    local out = { crafts = { row } }
    local view = View({ ["34086"] = { ladder = { { 23500, 40 }, { 24000, 15 }, { 25000, 10 } }, qty = 65, own = 0 } },
        env.clock - 30 * 60)
    return Compute(FM, env, out, view)["34086"], out.pickWhy["34086"]
end

H.test("picks: a new product you sold yourself is a pick by your own sales, its circulation not known yet (FRV-638)", function()
    local pick, why = Boots({ 4, 4 })
    H.eq(why, nil, "no reason against it")
    -- 4 sold over the hour listed: at least 2 hours count, so 48 a day: 25% of them is 12, his proven 4 x 1.25 = 5 is less
    H.eq(HasStep(pick, "make 5"), true, "make 5")
    H.eq(Reason(pick, "C/24h 48 (your own sales: the AH's are not known yet), cap 12 (25%), you list 0 -> make 5") ~= nil, true,
        "the room line says whose sales")
    H.eq(Boots({ 2, 2 }) ~= nil, true, "two sold are enough")
end)

H.test("picks: a new product: nothing sold yet stays out with its reason, the units still listed count (FRV-638)", function()
    local pick, why = Boots(nil)
    H.eq(pick, nil, "never sold")
    H.eq(why, "circulation not known yet (C/24h)", "the reason")
    pick, why = Boots({ 4, 0 })
    H.eq(pick, nil, "listed, none sold")
    H.eq(why, "circulation not known yet (C/24h)", "the reason")
    -- 4 of 8 sold: 4 still listed, one listing holds 0.75 x 4 = 3
    pick, why = Boots({ 8, 4 })
    H.eq(pick, nil, "what he lists covers it")
    H.eq(why, "you list 4 already (last seen 59m ago): one listing sells 3 (0.75 x the 4 you sold within 8h)", "the 4 the AH said sold are off")
    -- a share of it no craft fits in says whose sales it read
    pick, why = Boots({ 2, 1 }, { tableCircPct = 5 })
    H.eq(pick, nil, "no room")
    H.eq(why, "too little circulation: C/24h 12 by your own sales, your share (5%) is <1", "the reason names them")
end)

-- FRV-280: a flip is sized by the flip rule (its cheap units, whole price levels), not by the room on the AH; its tooltip
-- says so in a Size section with the rule's numbers
H.test("picks: vendor resells are capped by the room, flips are sized by the flip rule", function()
    -- both: 20 circulate a day, cap 5; 108 buyers a day
    local FM, env = Setup({ ["104"] = 27, ["105"] = 27 })
    local vendor = { key = "104", sell = 10000, usual = 10000, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 200,
        own = 0, sold12 = 10 }
    -- the flip row as FM.FlipPlan makes it (FRV-172): the 5 cheap units of 60 listed, listed under the 1g that stays
    local flip = { key = "105", kind = "under", sell = 9999, usual = 10000, top = 4000, units = 5, support = 55, wall = 10000, qty = 60,
        sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true, conf = 0.8 } }
    local view = View({
        ["104"] = { ladder = { { 10000, 200 } }, qty = 200, own = 0 },
        ["105"] = { ladder = { { 4000, 5 }, { 10000, 55 } }, qty = 60, own = 0 }
    })
    local picks = Compute(FM, env, { vendor = { vendor }, flips = { flip } }, view)
    H.eq(picks["104"].invest, 5 * 1000, "the vendor resell buys 5 (40 would be 20% of what others list)")
    H.eq(picks["105"].invest, 5 * 4000, "the flip buys the 5 cheap units")
    H.eq(picks["105"].listAt, 9999, "and lists them under the 1g of the others")
    H.eq(Reason(picks["104"], "C/24h 20, cap 5 (25%), you list 0 -> buy 5") ~= nil, true, "the vendor pick's room line")
    H.eq(Reason(picks["105"], "C/24h 20, cap 5 (25%), you list 0 -> buy 5"), nil, "no room line for the flip")
    H.eq(Reason(picks["105"], "One listing sells about 18 (half of the 36 buyers of 8h)") ~= nil, true, "the rule's batch")
    H.eq(Reason(picks["105"], "The buy is every cheap unit under the listing that stays: 5") ~= nil, true, "the flip's size")
end)

-- Rule (FRV-477, the maintainer's of 2026-12-09): a plan step that buys at a vendor at a price your Legacy perk Bartering
-- lowered (the offer's barter, trade/sources/) names the discount, 5% a rank: a craft's buy step "(9s each, -10%)" and
-- its material's line in the tooltip, a vendor resell's step; at rank 0 (a price it did not lower) neither
-- trade/Legacy.lua and trade/sources/Vendors.lua (FM.BarterSuffix) on top of Setup's files; FM.VendorUnit stays the test's
local function WithSources(FM, env)
    local vendorUnit = FM.VendorUnit
    local files = H.FolderFiles("addons/ForeverFreeMarket", "trade/sources/")
    table.insert(files, 1, "trade/Legacy.lua")
    for _, file in ipairs(files) do
        local chunk = assert(loadfile("addons/ForeverFreeMarket/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    FM.VendorUnit = vendorUnit
end

H.test("picks: Bartering names its discount in the steps that buy at a vendor, rank 0 none", function()
    local function Run(rank)
        local FM, env = Setup({ ["101"] = 27, ["104"] = 27 })
        WithSources(FM, env)
        local offer = { where = "Drac Roughcut, Duskwood", barter = rank > 0 and rank or nil }
        FM.VendorUnit = function(key) if key == "804" then return 900, offer end return nil end
        -- a craft of 1 from the AH at 10s and 2 from the vendor at 9s: the vendor's is its main purchase
        local craft = Craft("101", 43)
        craft.parts = { { key = "900", n = 1, unit = 1000, src = "ah" }, { key = "804", n = 2, unit = 900, src = "vendor" } }
        craft.cost, craft.profit = 2800, 10000 * 0.95 - 2800
        local vendor = { key = "104", sell = 10000, usual = 10000, vendorUnit = 1000, qty = 200, own = 0, sold12 = 10,
            offer = { where = "Vendor, Zone", barter = rank > 0 and rank or nil } }
        return Compute(FM, env, { crafts = { craft }, vendor = { vendor } }, View({
            ["104"] = { ladder = { { 10000, 200 } }, qty = 200, own = 0 } }))
    end
    local with, without = Run(2), Run(0)
    local step = with["101"].steps[with["101"].buyStep]
    H.eq(step:find("^buy %d+ item:804 at vendor %(.- each, %-10%%%) %(%+1 more%)$") ~= nil, true, "the craft's: " .. step)
    H.eq(with["101"].mats["804"].barterPct, 10, "its material's line: 10%")
    H.eq(with["104"].steps[1]:find("each, -10%)", 1, true) ~= nil, true, "the vendor resell's: " .. with["104"].steps[1])
    local plain = without["101"].steps[without["101"].buyStep]
    H.eq(plain:find("%", 1, true), nil, "rank 0, the craft's: " .. plain)
    H.eq(without["101"].mats["804"].barterPct, nil, "rank 0, its material's line")
    H.eq(without["104"].steps[1]:find("%", 1, true), nil, "rank 0, the vendor resell's: " .. without["104"].steps[1])
end)

-- Rule (FRV-327): the Flip tab's Vendor flips are sized by a vendor pick's demand rules (FM.VendorFlipSizer): the room,
-- one listing's batch, the stock listed by others; not by the plan's gold, budget or minimum profit. Where those rules
-- leave nothing, no units and why
H.test("picks: the Flip tab's Vendor flips take a vendor pick's units, whatever your gold", function()
    local FM, env = Setup({ ["104"] = 27, ["106"] = 1 }, nil, 100) -- 1s of gold: the plan could buy none
    local view = View({
        ["104"] = { ladder = { { 10000, 200 } }, qty = 200, own = 0 },
        ["106"] = { ladder = { { 10000, 3000 } }, qty = 3000, own = 0 },
    })
    local size = FM.VendorFlipSizer({ view = view, now = env.clock, nowMinutes = NOW_MINUTES })
    local vendor = { key = "104", sell = 10000, usual = 10000, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 200,
        own = 0, sold12 = 10 }
    local f = size(vendor)
    H.eq(f.max, 5, "5, as the vendor resell pick buys with 100g (the room: 25% of C/24h 20)")
    vendor.flipMax, vendor.flipDep, vendor.flipCommodity, vendor.flipAt, vendor.flipChance = f.max, f.dep, f.commodity, f.price, f.chance
    local row = FM.VendorFlipRow(vendor)
    H.same({ row.units, row.cost, row.strategy, row.sell, row.chance }, { 5, 5000, "Vendor flip", f.price, f.chance }, "the Flip row buys them")
    vendor.offer.limited = 3
    H.eq(size(vendor).max, 3, "never more than the vendor's limited stock")
    vendor.offer.limited = 0
    H.same({ size(vendor) }, { nil, "the vendor has none" }, "a vendor with none left")
    vendor.offer.limited = nil
    local slow = { key = "106", sell = 10000, usual = 10000, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 3000,
        own = 0, sold12 = 1 }
    local none, why = size(slow)
    H.same({ none, type(why) }, { nil, "string" }, "3000 listed for 4 buyers a day: no units, and why")
end)

-- Rule (FRV-172): a flip pick never lists above a listing of others that stays after its buy. The flip row buys every
-- cheap level and lists under the level above; a pick whose gold or room buys fewer units takes fewer whole levels and
-- lists under the level above those when that still earns the margin, else it is no pick and the reason names the
-- listings that would stay. Units of the item you hold, with nothing bought, list under the cheapest listing too.
local function Uncolored(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The value of a tooltip line of a pick by its label
local function LineOf(pick, label)
    for _, r in ipairs(pick.reasons) do
        if r[1] == "l" and r[2] == label then return Uncolored(r[3]) end
    end
    return nil
end

-- The first line of a pick's Confidence section (FRV-1022)
local function ConfidenceOf(pick)
    for i, r in ipairs(pick.reasons) do
        if r[1] == "h" and r[2] == "Confidence" then return Uncolored(pick.reasons[i + 1][2]) end
    end
    return nil
end

H.test("picks: a flip with gold for one of four cheap units is no pick, the reason names the listings that would stay", function()
    -- the report's Green Dragonscale Leggings at a tenth of their price, with 16 listed above: the row buys the 2 at
    -- 50s and the 2 at 51s and lists under the 1g 05s that stays; 90s of gold buy one unit
    local FM, env = Setup({ ["105"] = 27 }, { tableInvestPicks = 1 }, 10000)
    local ladder = { { 5000, 2 }, { 5100, 2 }, { 10500, 16 } }
    local flip = { key = "105", kind = "under", sell = 10499, usual = 10000, top = 5100, units = 4, support = 16, wall = 10500, qty = 20, sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 20, swing = 0.2, fresh = true, conf = 0.8 } }
    local out = { flips = { flip } }
    local picks = Compute(FM, env, out, View({ ["105"] = { ladder = ladder, qty = 20, own = 0 } }))
    H.eq(picks["105"], nil, "no pick: it would list at 1g 04s 99c over the 50s and the two at 51s it cannot buy")
    H.eq(Uncolored(out.pickWhy["105"]), "3 cheaper listings would stay under 1g 4s 99c: this pick can buy 1 of the 4", "the reason")
    -- with the gold for all four it is the flip row's buy at the flip row's price
    FM, env = Setup({ ["105"] = 27 }, { tableInvestPicks = 1 }, 1000000)
    out = { flips = { flip } }
    picks = Compute(FM, env, out, View({ ["105"] = { ladder = ladder, qty = 20, own = 0 } }))
    H.eq(picks["105"].invest, 2 * 5000 + 2 * 5100, "all four units")
    H.eq(picks["105"].listAt, 10499, "listed under the 1g 05s that stays")
    H.eq(picks["105"].steps[1], "buy 4 up to " .. FM.FormatMoney(5100), "its buy step")
    H.eq(LineOf(picks["105"], "List at"), "1g 4s 99c  next: 16 at 1g 5s 0c", "the tooltip names the cheapest listing that stays")
end)

H.test("picks: a flip that can buy only the cheapest level lists under the level that stays", function()
    -- 40s, 80s, then 18 at 1g 05s: the row buys both cheap units and lists under 1g 05s; 90s of gold buy the first
    local FM, env = Setup({ ["105"] = 27 }, { tableInvestPicks = 1 }, 10000)
    local ladder = { { 4000, 1 }, { 8000, 1 }, { 10500, 18 } }
    local flip = { key = "105", kind = "under", sell = 10499, usual = 10000, top = 8000, units = 2, support = 18, wall = 10500, qty = 20, sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 20, swing = 0.2, fresh = true, conf = 0.8 } }
    local out = { flips = { flip } }
    local picks = Compute(FM, env, out, View({ ["105"] = { ladder = ladder, qty = 20, own = 0 } }))
    local pick = picks["105"]
    H.eq(pick ~= nil, true, "a pick: " .. tostring(out.pickWhy and out.pickWhy["105"]))
    H.eq(pick.invest, 4000, "it buys the unit at 40s")
    H.eq(pick.listAt, 7999, "and lists it under the 80s that stays, not at the row's 1g 04s 99c")
    H.eq(pick.steps[1], "buy 1 up to " .. FM.FormatMoney(4000), "its buy step")
    H.eq(LineOf(pick, "List at"), "79s 99c  next: 1 at 80s 0c, 18 more up to 1g 5s 0c", "the tooltip names what waits above")
    H.eq(LineOf(pick, "Gold needed"), nil, "the gold of the smaller buy: the Invest column, no line (FRV-547)")
    H.eq(LineOf(pick, "Profit per item"), Uncolored(FM.MoneyShort and FM.MoneyShort(7999 * 0.95 - 4000) or FM.FormatMoney(7999 * 0.95 - 4000))
        .. "  at the list price", "the profit per item at the lower price")
    -- FRV-280: the expected profit per item is what the Profit minimum and the status check
    H.eq(math.abs(pick.unitProfit * pick.listUnits - pick.expected) < 1e-6, true, "unitProfit = expected per item")
    H.eq(pick.unitProfit < 7999 * 0.95 - 4000, true, "under the margin at the list price")
    -- the listings of others after its buy: none under its list price
    H.eq(ladder[2][1] > pick.listAt, true, "the cheapest listing that stays is above it")
end)

H.test("picks: units of a flip's item you hold, with no gold to buy more, list under the cheapest listing of others", function()
    local FM, env = Setup({ ["105"] = 27 }, { tableInvestPicks = 1 }, 100) -- 1s of gold: nothing can be bought
    FM.Owned = function(key) if key == "105" then return 3, 3, 3, 3 end return 0, 0, 0, 0 end
    local ladder = { { 9000, 2 }, { 9100, 2 }, { 20000, 16 } }
    local flip = { key = "105", kind = "under", sell = 11000, usual = 10000, top = 9100, units = 4, support = 16, wall = 20000, qty = 20, sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 20, swing = 0.2, fresh = true, conf = 0.8 } }
    local out = { flips = { flip } }
    local picks = Compute(FM, env, out, View({ ["105"] = { ladder = ladder, qty = 20, own = 0 } }))
    -- units without a known cost count at the 90s one more costs now: under the 90s of others they earn nothing
    H.eq(picks["105"], nil, "no pick at the flip's 1g 10s above the listings that stay")
    H.eq(Uncolored(out.pickWhy["105"]), "under your minimum profit per item, 10% = 9s 0c", "judged at the price under them")
    -- units you paid 50s for earn their profit under the 90s too
    FM, env = Setup({ ["105"] = 27 }, { tableInvestPicks = 1 }, 100)
    FM.Owned = function(key) if key == "105" then return 3, 3, 3, 3 end return 0, 0, 0, 0 end
    FM.PaidBasis = function(_, n) return n, n * 5000 end
    out = { flips = { flip } }
    picks = Compute(FM, env, out, View({ ["105"] = { ladder = ladder, qty = 20, own = 0 } }))
    local pick = picks["105"]
    H.eq(pick ~= nil, true, "a pick: " .. tostring(out.pickWhy and out.pickWhy["105"]))
    H.eq(FM.PickKind(pick), "stock", "a Stock pick")
    H.eq(pick.listAt, 8999, "listed under the 90s of others, not at the flip's 1g 10s above them")
end)

-- FRV-280: a flip pick is sized by the flip rule (FRV-279), not by Picks' batch, first batch or room: they no longer cut
-- or refuse it (only the gold may, and then the pick says so); the Profit minimum is checked on the expected profit per
-- item; the tooltip's Size section has the rule's numbers only

-- Three deep records 8h apart, 5, 5 and 4 bought: the 14 buyers a day of the Thick War Axe
local function Records14()
    local list = {}
    for i, sold in ipairs({ 5, 5, 4 }) do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - (3 - i) * 480)
        f[2], f[3] = B(1100), B(4)
        f[9], f[10], f[11], f[22] = B(480), B(sold), B(3), B(sold)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The maintainer's Thick War Axe (FRV-279): 4 listings at 11s 00c and nothing else, usual 29s 21c, 14 buyers a day; a
-- C/24h of 8, whose 25% is 2. The row as the Flip tab makes it (FM.FlipRule on its signals)
local AXE_LADDER = { { 1100, 4 } }
local function AxeRow(FM)
    local st = { u72 = 2921, buyers = 14, listed72 = 8, swing = 0.25, fresh = true, conf = 0.8, floor = 100 }
    local f = FM.FlipRule(AXE_LADDER, st)
    f.key, f.st, f.usual, f.qty, f.own, f.sold12 = "120", st, f.U, 4, 0, 4
    return f
end

-- 2g of gold: the minimum score of a plan of 3 picks stays at 2s (with 100g it is 1% of a 30g share)
local function AxeSetup(settings, gold)
    local FM, env, r = Setup({}, settings, gold or 20000)
    r.items["120"] = { d = Records14() }
    FM.ItemStacks = function() return false end
    return FM, env
end

local function AxeView()
    return View({ ["120"] = { ladder = AXE_LADDER, qty = 4, own = 0 } })
end

-- Any note or line of a pick's tooltip that holds a text
local function Mentions(pick, text)
    for _, r in ipairs(pick.reasons) do
        if (r[1] == "n" or r[1] == "h") and tostring(r[2]):find(text, 1, true) then return r[2] end
        if r[1] == "l" and (tostring(r[2]) .. " " .. tostring(r[3])):find(text, 1, true) then return r[2] end
    end
    return nil
end

H.test("flip picks: the Thick War Axe is a Buy-out of all 4, sized by the rule and not by the room", function()
    local FM, env = AxeSetup()
    local row = AxeRow(FM)
    H.same({ row.kind, row.units, row.sell }, { "buyout", 4, 2774 }, "the row: a Buy-out of all 4, listed at 27s 74c")
    local out = { flips = { row } }
    local picks = Compute(FM, env, out, AxeView())
    local pick = picks["120"]
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["120"]))
    H.same({ pick.flipKind, pick.invest, pick.listAt, pick.steps[1] }, { "buyout", 4400, 2774, "buy 4 up to " .. FM.FormatMoney(1100) },
        "buy 4 up to 11s 00c, invest 44s 00c, list at 27s 74c")
    H.eq(pick.steps[2], "list at " .. FM.FormatMoney(2774) .. " for 8h", "listed now: no wait")
    H.eq(Reason(pick, "One listing sells about 2 (half of the 5 buyers of 8h)") ~= nil, true, "the rule's batch")
    H.eq(Mentions(pick, "The buy is every unit under " .. FM.FormatMoney(2774) .. ": 4 (two listings' worth at most: 4)") ~= nil, true, "the buy")
    H.eq(Mentions(pick, "Room on the AH") ~= nil, true, "the section is Room on the AH (Size until 1.150, FRV-547)")
    for _, text in ipairs({ "at least 10 for a first batch", "first batch", "C/24h", "cap " }) do
        H.eq(Mentions(pick, text), nil, "no " .. text .. " for a flip")
    end
    H.eq(Uncolored(LineOf(pick, "List at")), Uncolored(FM.FormatMoney(2774)) .. "  nothing of others stays", "nothing of others stays")
end)

H.test("flip picks: units of a Buy-out's item you hold go with the buy, they do not cut it", function()
    local FM, env = AxeSetup()
    FM.Owned = function(key) if key == "120" then return 1, 1, 1, 1 end return 0, 0, 0, 0 end
    local out = { flips = { AxeRow(FM) } }
    local pick = Compute(FM, env, out, AxeView())["120"]
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["120"]))
    H.same({ pick.invest, pick.held, pick.listUnits }, { 4400, 1, 5 }, "still all 4 bought, 5 listed")
end)

H.test("flip picks: gold that pays for 2 of the 4 is no pick and says why; the empty places' gold makes it one of all 4", function()
    -- Picks 1, 26s of gold: the pick's share buys 2 of the 4; no part of a Buy-out and no Dip in its place
    local FM, env = AxeSetup({ tableInvestPicks = 1, tableInvestPct = 100 }, 2600)
    local out = { flips = { AxeRow(FM) } }
    local picks = Compute(FM, env, out, AxeView())
    H.eq(picks["120"], nil, "no pick")
    H.eq(Uncolored(out.pickWhy["120"]), "2 cheaper listings would stay under 27s 74c: this pick can buy 2 of the 4", "the reason")
    -- Picks 5, 1g 20s: a share (24s) buys 2; as the only candidate it gets the gold of the empty places (FRV-243)
    FM, env = AxeSetup({ tableInvestPicks = 5, tableInvestPct = 100 }, 12000)
    out = { flips = { AxeRow(FM) } }
    local pick = Compute(FM, env, out, AxeView())["120"]
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["120"]))
    H.same({ pick.invest, pick.wideShare ~= nil }, { 4400, true }, "all 4, with the empty places' gold")
end)

H.test("flip picks: a commodity whose first batch is under one unit is a pick of the rule's flip", function()
    -- Runn Tum Tuber Surprise (FRV-137's case): 6 at 10s 94c under 25 at 32s; C/24h 20, a first batch at most 2% = 0.4
    local FM, env = Setup({ ["106"] = 27 }, nil, 30000)
    FM.ItemStacks = function(key) return key == "106" end
    local ladder = { { 1094, 6 }, { 3200, 25 } }
    local st = { commodity = true, u72 = 1682.5, u7d = 1847, buyers = 394.0799, listed72 = 305.5, swing = 0.529, fresh = true, conf = 0.8,
        dep8 = 129.5 }
    local row = FM.FlipRule(ladder, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "106", st, row.U, 31, 0, 10
    local out = { flips = { row } }
    local pick = Compute(FM, env, out, View({ ["106"] = { ladder = ladder, qty = 31, own = 0 } }))["106"]
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["106"]))
    H.same({ pick.flipKind, pick.invest, pick.listAt }, { "under", 6 * 1094, 1850 }, "all 6, listed under the 32s that stays")
    H.eq(Reason(pick, "One listing sells about 7 (6% of the 131 buyers of 8h)") ~= nil, true, "a commodity's batch: 6%")
    H.eq(Reason(pick, "The buy is every cheap unit under the listing that stays: 6") ~= nil, true, "Underpriced's size")
end)

-- Review round 1 of PR 112: units you hold of a commodity whose Picks batch is under one unit still go with the buy
-- (one at least), and a short share is never refused with the first batch, which is no reason for a flip
H.test("flip picks: a unit you hold of a commodity with a first batch under one unit goes with the buy", function()
    local function Pass(gold, settings)
        local FM, env = Setup({ ["106"] = 27 }, settings, gold)
        FM.ItemStacks = function(key) return key == "106" end
        FM.Owned = function(key) if key == "106" then return 1, 1, 1, 1 end return 0, 0, 0, 0 end
        local ladder = { { 1094, 6 }, { 3200, 25 } }
        local st = { commodity = true, u72 = 1682.5, u7d = 1847, buyers = 394.0799, listed72 = 305.5, swing = 0.529,
            fresh = true, conf = 0.8, dep8 = 129.5 }
        local row = FM.FlipRule(ladder, st)
        row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "106", st, row.U, 31, 0, 10
        local out = { flips = { row } }
        return Compute(FM, env, out, View({ ["106"] = { ladder = ladder, qty = 31, own = 0 } }))["106"], out
    end
    local pick, out = Pass(30000)
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["106"]))
    H.same({ pick.invest, pick.held, pick.listUnits }, { 6 * 1094, 1, 7 }, "all 6 bought, the one you hold listed with them")
    -- 40s of gold for Picks 1: the share does not pay for the 6; never "a first batch is <1"
    pick, out = Pass(4000, { tableInvestPicks = 1, tableInvestPct = 100 })
    local why = Uncolored(pick and "" or tostring(out.pickWhy["106"]))
    H.eq(why:find("first batch", 1, true), nil, "no first batch in the reason: " .. why)
end)

-- A commodity in a dip after a slide: 30 at 70s and 50 at 80s, usual 1g, 94s the day before, 240 buyers a day: one listing
-- (4) bought, 76 of others under the 95s target (7.6 hours of buyers after a slide: 78% back within 2 days, FRV-852); no
-- wall of the real market, so no Underpriced flip with a number you set either. Its margin at the target is 29% of the 70s,
-- its Expected 11% (FRV-341: the price back 4 x (0.98 x 90s 25c - 0.4 x 6s 65c) - 2g 80s = 63s 14c, not back 4 x (0.85 x 66s
-- 50c - 6s 65c) - 2g 80s = -80s 50c; 0.78 x the first + 0.22 x the second = 31s 54c, 7s 89c per item)
-- day = 10000: no slide before it, a clean Dip of two batches (8), 72 left (7.2 hours: 89%, 9 hours; FRV-853)
local function DipCommodity(FM, day)
    local ladder = { { 7000, 30 }, { 8000, 50 } }
    local st = { commodity = true, u72 = 10000, buyers = 240, listed72 = 80, swing = 0.3, fresh = true, conf = 0.8, dep8 = 665, med24 = day or 9400 }
    local row = FM.FlipRule(ladder, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "107", st, row.U, 80, 0, 50
    return row, ladder
end

local function DipSetup(settings)
    local FM, env = Setup({ ["107"] = 27 }, settings, 100000)
    FM.ItemStacks = function(key) return key == "107" end
    FM.FilterSet("picks").noDip = false
    return FM, env
end

H.test("flip picks: the Profit minimum is checked on the expected profit per item", function()
    local FM, env = DipSetup({ tableProfitPct = 25 })
    local row, ladder = DipCommodity(FM)
    H.same({ row.kind, row.units, row.depth, row.chance }, { "dip", 4, 76, 0.78 }, "the row: a Dip of 4, 76 under its target")
    H.eq(row.expected, 3154, "its Expected: 31s 54c")
    local view = View({ ["107"] = { ladder = ladder, qty = 80, own = 0 } })
    local out = { flips = { row } }
    local picks = Compute(FM, env, out, view)
    H.eq(picks["107"], nil, "Profit 25%: no pick, although the margin at its target is 29%")
    H.eq(Uncolored(out.pickWhy["107"]), "expected 7s 88c per item (11.3%) is under your minimum profit per item, 25% = 17s 50c",
        "the reason: the expected profit per item, its percent and the minimum")
    FM, env = DipSetup({ tableProfitPct = 5 })
    row = DipCommodity(FM)
    out = { flips = { row } }
    local pick = Compute(FM, env, out, view)["107"]
    H.eq(pick ~= nil and pick.flipKind, "dip", "Profit 5%: a pick, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
end)

H.test("flip picks: an amount you set under the Profit minimum stays a pick, its status warns", function()
    local FM, env = DipSetup({ tableProfitPct = 25 })
    local row, ladder = DipCommodity(FM)
    FM.SaveSetPick("107", { n = 4, from = "flip", pos = 1, at = env.clock })
    local out = { flips = { row } }
    FM.ComputePicks(out, { view = View({ ["107"] = { ladder = ladder, qty = 80, own = 0 } }), sources = { profs = {} },
        now = env.clock, nowMinutes = NOW_MINUTES, set = FM.SetPickList() }, function() end)
    env.FlushTimers()
    local pick
    for _, p in ipairs(out.picks) do if p.key == "107" then pick = p end end
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
    H.eq(pick.amountSet, true, "your number")
    H.eq(FM.PickStatus(pick, nil, out.pickProfit), "warn", "the status warns: under your minimum profit")
end)

-- FRV-282: his plan with Auto-refresh (2026-11-30, the character with no professions: only flips; 41g 20s, Invest 100%,
-- Profit 10%, a dynamic count). After five of its flips were bought, the search of the sixth (its cheap listings gone)
-- made the plan again, and it was empty: the dynamic count found no count that fills all its places and took 1 place,
-- whose minimum score (1% of the budget) none of the small flips left reached. Rules: a plan made again keeps every pick
-- whose own item still qualifies; the picks it drops are named with why (out.pickLeft, the summary). Profit 8% here since
-- FRV-356: the Talisman's Underpriced listing counts 55% sold, 8.2% per item, under his 10%
local GOLD_282 = 412092
local function Rows282(FM)
    local function Row(key, ladder, st, qty)
        local f = FM.FlipRule(ladder, st)
        f.key, f.st, f.usual, f.qty, f.own, f.sold12 = key, st, f.U, qty, 0, 20
        return f
    end
    return {
        -- Glowing Green Talisman: 2 at 61s under 9 at 80s (his saved data)
        Row("5002", { { 6100, 2 }, { 8000, 9 }, { 10000, 1 } },
            { u72 = 7240, u7d = 7020, buyers = 25.61, listed72 = 8, swing = 0.352, fresh = true, conf = 0.8, floor = 100 }, 12),
        -- Hunting Bow: 3 at 5s 55c and 5s 97c under 12s 97c
        Row("8180", { { 555, 2 }, { 597, 1 }, { 1297, 1 }, { 1298, 2 }, { 1299, 1 }, { 1300, 6 }, { 1500, 1 } },
            { u72 = 1225, u7d = 930.87, buyers = 42.11, listed72 = 56.5, swing = 1.074, fresh = true, conf = 0.8, floor = 100 }, 14),
        -- the sixth pick, searched: 3 at 10s under 20 at 20s
        Row("211855", { { 1000, 3 }, { 2000, 20 } },
            { u72 = 2000, buyers = 30, listed72 = 23, swing = 0.3, fresh = true, conf = 0.8, floor = 100 }, 23),
    }
end

H.test("picks: a plan made again after a search keeps the picks whose listings are still there (FRV-282)", function()
    local FM, env = Setup({ ["5002"] = 27, ["8180"] = 27, ["211855"] = 27 },
        { tablePicksDynamic = true, tableInvestPct = 100, tableProfitPct = 8 }, GOLD_282)
    FM.ItemStacks = function() return false end
    local view = View({
        ["5002"] = { ladder = { { 6100, 2 }, { 8000, 9 }, { 10000, 1 } }, qty = 12, own = 0 },
        ["8180"] = { ladder = { { 555, 2 }, { 597, 1 }, { 1297, 1 }, { 1298, 2 }, { 1299, 1 }, { 1300, 6 }, { 1500, 1 } }, qty = 14, own = 0 },
        ["211855"] = { ladder = { { 1000, 3 }, { 2000, 20 } }, qty = 23, own = 0 },
    }, env.clock - 100)
    local first = { flips = Rows282(FM) }
    local picks = Compute(FM, env, first, view)
    H.eq(picks["5002"] ~= nil and picks["8180"] ~= nil and picks["211855"] ~= nil, true, "the plan has all three: "
        .. tostring(first.pickWhy["5002"]) .. " / " .. tostring(first.pickWhy["8180"]))
    H.eq(first.pickPlan, 3, "three in the plan")
    FM.trade = first
    -- the sixth pick's search: its cheap units are gone; the plan is made again (Auto-refresh)
    FM.live = { ["211855"] = { t = env.clock - 5, ladder = { { 2020, 20 } }, qty = 20 } }
    local again = { flips = Rows282(FM) }
    picks = Compute(FM, env, again, view)
    H.eq(picks["5002"] ~= nil and not picks["5002"].extra, true, "the Talisman stays in the plan: " .. tostring(again.pickWhy["5002"]))
    H.eq(picks["8180"] ~= nil and not picks["8180"].extra, true, "the Bow stays in the plan: " .. tostring(again.pickWhy["8180"]))
    H.eq(picks["211855"], nil, "the searched one leaves")
    H.eq(again.pickPlan, 2, "two in the plan")
    -- it is named with why: never a silent wipe
    H.eq(#(again.pickLeft or {}), 1, "one pick left the plan")
    H.eq(again.pickLeft[1].key, "211855", "the searched one")
    H.eq(again.pickLeft[1].why:find("^its cheap listings are gone") ~= nil, true, "why: " .. tostring(again.pickLeft[1].why))
    -- a plan made again with the same picks names none
    FM.trade = again
    local third = { flips = Rows282(FM) }
    Compute(FM, env, third, view)
    H.eq(third.pickLeft, nil, "nothing left this time")
    -- review round 1 of PR 112: a plan made again after an edit writes into the plan shown itself (FM.ReplanPicks):
    -- what it drops is named, and an earlier line does not stay
    FM.trade = third
    FM.live["5002"] = { t = env.clock - 5, ladder = { { 8000, 9 }, { 10000, 1 } }, qty = 10 }
    third.flips = Rows282(FM)
    Compute(FM, env, third, view)
    H.same({ #(third.pickLeft or {}), third.pickLeft and third.pickLeft[1].key }, { 1, "5002" }, "the Talisman left, named")
    Compute(FM, env, third, view)
    H.eq(third.pickLeft, nil, "made again once more: the line goes")
end)

H.test("picks: the tooltip says when your auctions were never read, or how old the list is", function()
    local FM, env, r = Setup({ ["100"] = 27 })
    local picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    local never = Reason(picks["100"], "Your auctions were never read: open the Auction House once. Until then only what "
        .. "you posted in the last 24h counts.")
    H.eq(never ~= nil, true, "never read")
    H.eq(never[3], ORANGE, "never read is orange")

    r.owned.Tester = { t = env.clock - 3 * 3600, list = "" }
    picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    H.eq(Reason(picks["100"], "Your listings: none known (auctions last read 3h ago, posts since counted).") ~= nil, true,
        "a list read 3h ago")

    r.owned.Tester = { t = env.clock - 3 * 86400, list = "" }
    picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    local old = Reason(picks["100"], "Your auctions were last read 3d ago (opening the Auction House reads them): only what you "
        .. "posted since counts.")
    H.eq(old ~= nil, true, "a list older than the longest auction")
    H.eq(old[3], ORANGE, "an old list is orange")
end)

---------------------------------------------------------------- Invest [X] % across [Y] picks

-- Four crafts with plenty of buyers and circulation (cap 100 each), dearer ones rank first: 5g, 4g, 3g, 2g
local function FourCrafts()
    return { Craft("201", 400, 1, 50000), Craft("202", 400, 1, 40000), Craft("203", 400, 1, 30000), Craft("204", 400, 1, 20000) }
end
local FOUR_BUYERS = { ["201"] = 600, ["202"] = 600, ["203"] = 600, ["204"] = 600 }

H.test("picks: the plan has up to Y picks, each with its share of the gold that is left", function()
    -- 1g, 90% across 3: the plan's gold is 90s, each craft costs 10s. First pick: 90s / 3 = 30s, make 3; second:
    -- 60s / 2 = 30s, make 3; third: 30s / 1, make 3. The fourth craft is out of scope, sized with one share (30s)
    local FM, env = Setup(FOUR_BUYERS, nil, 10000)
    local out = { crafts = FourCrafts() }
    local picks = Compute(FM, env, out)
    H.eq(out.pickPlan, 3, "picks in the plan")
    H.eq(out.pickNeed, 9000, "the plan needs all of its 90s")
    for _, key in ipairs({ "201", "202", "203" }) do
        H.eq(picks[key].extra, nil, key .. " is in the plan")
        H.eq(picks[key].invest, 3000, key .. " invests a third")
        H.eq(HasStep(picks[key], "make 3"), true, key .. " makes 3")
    end
    H.eq(picks["204"].extra, true, "the fourth is out of scope")
    H.eq(picks["204"].invest, 3000, "sized with one pick's share")
    H.eq(picks["204"].rank, 4, "ranks run on without a gap")
end)

H.test("picks: across 1 puts the plan's gold into the best pick, across 5 takes what there is", function()
    local FM, env = Setup(FOUR_BUYERS, { tableInvestPicks = 1 }, 10000)
    local out = { crafts = FourCrafts() }
    local picks = Compute(FM, env, out)
    H.eq(out.pickPlan, 1, "one pick")
    H.eq(picks["201"].invest, 9000, "with all 90s")
    H.eq(picks["202"].extra, true, "the others are out of scope")
    H.eq(picks["202"].invest, 9000, "each sized with the one pick's share, 90s")

    -- across 5 with four good crafts: 90s / 5 = 18s, make 1 (10s); then 80s / 4 = 20s, make 2; 60s / 3 = 20s,
    -- make 2; 40s / 2 = 20s, make 2. Up to 5: four is what there is, so the plan is planned again with 4 places
    -- (FRV-240): 90s / 4 = 22s 50c, make 2; 70s / 3 = 23s 33c, make 2; 50s / 2 = 25s, make 2; the last gets the 30s left
    FM, env = Setup(FOUR_BUYERS, { tableInvestPicks = 5 }, 10000)
    out = { crafts = FourCrafts() }
    picks = Compute(FM, env, out)
    H.eq(out.pickPlan, 4, "four picks, there is no fifth")
    H.eq(picks["201"].invest, 2000, "22s 50c pay two crafts")
    H.eq(picks["202"].invest, 2000, "then 20s")
    H.eq(picks["203"].invest, 2000, "and 20s")
    H.eq(picks["204"].invest, 3000, "the last makes 3 with what is left")
    H.eq(out.pickNeed, 9000, "the plan uses its 90s")
    H.same({ out.pickSlots, out.pickPlaces }, { 5, 4 }, "Picks 5, shared over the 4 places it filled")
end)

H.test("picks: what a pick does not use goes to the later ones", function()
    -- 1g, 90% across 3. The best craft sells at 10g but only 8 circulate a day: cap 2, it uses 20s of its 30s.
    -- The second gets 70s / 2 = 35s: make 3 (30s). The third gets the 40s left: make 4
    local FM, env = Setup({ ["301"] = 27, ["302"] = 600, ["303"] = 600 }, nil, 10000)
    local out = { crafts = { Craft("301", 8, 1, 100000), Craft("302", 400, 1, 20000), Craft("303", 400, 1, 10000) } }
    local picks = Compute(FM, env, out)
    H.eq(out.pickPlan, 3, "picks in the plan")
    H.eq(HasStep(picks["301"], "make 2"), true, "the capped pick makes 2")
    H.eq(HasStep(picks["302"], "make 3"), true, "the second makes 3")
    H.eq(HasStep(picks["303"], "make 4"), true, "the third makes 4 with what the first left")
    H.eq(out.pickNeed, 9000, "the plan still uses its 90s")
end)

-- Rule (FRV-240): when the plan fills fewer places than Picks with gold left, the shares of the empty places go to the
-- picks it found: it is planned again with the places it filled, each pick's share being the gold left over the places
-- still open. A pick that cannot use more (here its room on the AH) keeps its size and the others share the rest, wherever
-- it ranks. A plan that fills its places is the plan of before. Budget 10g (an amount set by hand), Picks 5; every craft
-- needs one material at 10s, so a pick of n crafts invests n x 10s

local TEN_GOLD = { tableInvestPicks = 5, tableInvestManual = true, tableInvestPctOn = false, tableInvestAmount = 100000 }

H.test("picks: three picks for Picks 5 share the 10g, about 3g 33s each, not 2g each", function()
    -- each can use 4g (40 circulate a day x 25%: 40 crafts). First pass: 2g each, 4g left; again with 3 places: 10g / 3 =
    -- 3g 33s (33 crafts), 6g 70s / 2 = 3g 35s (33), the last the 3g 40s left (34). A fourth craft needs 3g a craft: no
    -- pick with a share of 2g, out of scope after the plan, judged with the plan's share of 3g 33s
    local FM, env = Setup({ ["401"] = 600, ["402"] = 600, ["403"] = 600, ["404"] = 600 }, TEN_GOLD, 1000000)
    local dear = Craft("404", 160, 1, 40000)
    dear.cost, dear.parts[1].key, dear.parts[1].unit = 30000, "901", 30000
    local out = { crafts = { Craft("401", 160, 1, 50000), Craft("402", 160, 1, 40000), Craft("403", 160, 1, 30000), dear } }
    local view = View({ ["901"] = { ladder = { { 30000, 1000 } }, qty = 1000, own = 0 } })
    local picks = Compute(FM, env, out, view)
    H.eq(out.pickPlan, 3, "three picks")
    H.same({ picks["401"].invest, picks["402"].invest, picks["403"].invest }, { 33000, 33000, 34000 }, "about 3g 33s each")
    H.same({ picks["401"].rank, picks["402"].rank, picks["403"].rank }, { 1, 2, 3 }, "in the order of before")
    H.eq(out.pickNeed, 100000, "the plan invests the 10g")
    H.same({ out.pickSlots, out.pickPlaces, out.pickShort }, { 5, 3, "none" }, "3 of 5 picks, why as the first pass found it")
    H.same({ picks["404"].extra, picks["404"].invest }, { true, 30000 }, "out of scope with one craft of the plan's share")
    H.eq(Uncolored(picks["404"].reasons[1][2]), "Not in the plan: its 3 picks earn more per gold put in.", "why")
end)

H.test("picks: a pick its room keeps at 1g stays at 1g, the other two share the rest, 4g 50s each", function()
    -- the two first can use 5g (50 crafts), the last only 1g (10 circulate a day x 25%: 10 crafts). First pass: 2g, 2g
    -- and 1g; again with 3 places, keeping the last one's 1g: 9g / 2 = 4g 50s, then 4g 50s, the last its 1g
    local FM, env = Setup({ ["401"] = 600, ["402"] = 600, ["403"] = 600 }, TEN_GOLD, 1000000)
    local out = { crafts = { Craft("401", 200, 1, 50000), Craft("402", 200, 1, 40000), Craft("403", 40, 1, 30000) } }
    local picks = Compute(FM, env, out)
    H.same({ picks["401"].invest, picks["402"].invest, picks["403"].invest }, { 45000, 45000, 10000 }, "4g 50s, 4g 50s and 1g")
    H.same({ picks["401"].rank, picks["402"].rank, picks["403"].rank }, { 1, 2, 3 }, "the 1g pick ranks last all the same")
    H.eq(out.pickNeed, 100000, "the plan invests the 10g")
end)

H.test("picks: five good candidates for Picks 5 make the plan of before, 2g each", function()
    local FM, env = Setup({ ["401"] = 600, ["402"] = 600, ["403"] = 600, ["404"] = 600, ["405"] = 600 }, TEN_GOLD, 1000000)
    local out = { crafts = { Craft("401", 160, 1, 50000), Craft("402", 160, 1, 40000), Craft("403", 160, 1, 30000),
        Craft("404", 160, 1, 25000), Craft("405", 160, 1, 20000) } }
    local picks = Compute(FM, env, out)
    for _, key in ipairs({ "401", "402", "403", "404", "405" }) do H.eq(picks[key].invest, 20000, key .. ": 10g / 5") end
    H.same({ out.pickPlan, out.pickPlaces, out.pickShort }, { 5, 5, nil }, "one pass, every place filled")
end)

---------------------------------------------------------------- dynamic picks count (FRV-268)
-- Rule: with "Let the plan choose the number of picks" on (the default) a new plan reads every candidate on its own with the whole budget
-- and FM.PicksCount chooses its count (pickscount_test.lua has the rule); the plan is then made with that count in
-- place of Y. While the count is dynamic a plan that fills every place is planned again too when one of its picks could
-- not use more and another could: the gold flows to the picks that can use it, wherever they rank. Every craft needs
-- one material at 10s, so a pick of n crafts invests n x 10s; a craft whose item circulates 40 a day has room for 10

local function Budget(gold, more)
    local s = { tablePicksDynamic = true, tableInvestManual = true, tableInvestPctOn = false, tableInvestAmount = gold * 10000 }
    for k, v in pairs(more or {}) do s[k] = v end
    return s
end

-- Four crafts held at 1g by their room, one far better than the others
local function HeldSmall()
    return { Craft("401", 40, 1, 50000), Craft("402", 40, 1, 15000), Craft("403", 40, 1, 14000), Craft("404", 40, 1, 13000) }
end
local HELD_BUYERS = { ["401"] = 600, ["402"] = 600, ["403"] = 600, ["404"] = 600 }

H.test("dynamic count: four crafts held at 1g each and a budget of 10g: all four are in the plan, every good candidate", function()
    local FM, env = Setup(HELD_BUYERS, Budget(10), 1000000)
    local out = { crafts = HeldSmall() }
    local picks = Compute(FM, env, out)
    H.eq(out.pickPlan, 4, "four picks")
    for _, key in ipairs({ "401", "402", "403", "404" }) do H.eq(picks[key].invest, 10000, key .. ": its room's 1g") end
    H.same({ out.pickDynamic, out.pickSlots, out.pickCountWhy }, { true, 4, "all" }, "the count the plan chose, and why")
    -- the count set by hand, Picks 3: one of them stays out of scope, no count of the plan's own
    FM, env = Setup(HELD_BUYERS, Budget(10, { tablePicksDynamic = false, tableInvestPicks = 3 }), 1000000)
    out = { crafts = HeldSmall() }
    picks = Compute(FM, env, out)
    H.same({ out.pickPlan, picks["404"].extra }, { 3, true }, "Picks 3: three, the fourth out of scope")
    H.same({ out.pickDynamic, out.pickCountWhy, out.pickSlots }, { nil, nil, 3 }, "no dynamic fields")
end)

H.test("dynamic count: the same crafts with a budget for one of them: one pick, it uses the budget", function()
    local FM, env = Setup(HELD_BUYERS, Budget(1), 1000000)
    local out = { crafts = HeldSmall() }
    local picks = Compute(FM, env, out)
    H.eq(out.pickPlan, 1, "one pick")
    H.same({ picks["401"].rank, picks["401"].invest }, { 1, 10000 }, "the best craft takes the 1g")
    H.same({ out.pickSlots, out.pickCountWhy }, { 1, "gold" }, "the count is 1: the gold is used")
end)

-- A craft that can use 30g (a material of 1g a craft, it circulates 1,200 a day: room for its 100 at most) next to two
-- held at 1g; sell decides its rank
local function BigAndSmall(bigSell)
    local big = Craft("411", 1200, 1, bigSell)
    big.cost, big.parts[1].key, big.parts[1].unit = 10000, "902", 10000
    return { big, Craft("412", 40, 1, 30000), Craft("413", 40, 1, 15000) }
end
-- the big craft's sell price: 10g, it ranks first; 7g, after the best one held at 1g. Both plans have 2 picks (the count
-- chose them: the second craft held at 1g adds under 5%)
local BIG_FIRST, BIG_LAST = 100000, 70000
local BIG_VIEW = { ["902"] = { ladder = { { 10000, 100000 } }, qty = 100000, own = 0 } }
local BIG_BUYERS = { ["411"] = 6000, ["412"] = 600, ["413"] = 600 }

H.test("dynamic count: gold flows back: the craft that can use more gets what the two held at 1g leave, first or last", function()
    local sizes = {}
    for _, sell in ipairs({ BIG_FIRST, BIG_LAST }) do
        local FM, env = Setup(BIG_BUYERS, Budget(30), 1000000)
        local out = { crafts = BigAndSmall(sell) }
        local picks = Compute(FM, env, out, View(BIG_VIEW))
        local big = picks["411"]
        H.eq(big ~= nil and not big.extra, true, sell .. ": the big craft is in the plan")
        H.eq(out.pickNeed >= 300000 - 1000, true, sell .. ": the plan needs (nearly) the whole 30g, not " .. tostring(out.pickNeed))
        local small = 0
        for _, key in ipairs({ "412", "413" }) do
            if picks[key] and not picks[key].extra then
                H.eq(picks[key].invest, 10000, sell .. ": " .. key .. " keeps its 1g")
                small = small + 1
            end
        end
        H.eq(big.invest, 300000 - small * 10000, sell .. ": the big one takes what the others leave")
        sizes[#sizes + 1] = { out.pickPlan, big.invest, big.rank }
    end
    H.eq(sizes[1][3] < sizes[2][3], true, "the big pick ranks first in one plan and later in the other")
    H.same({ sizes[1][1], sizes[1][2] }, { sizes[2][1], sizes[2][2] }, "the same sizes either way")
end)

H.test("dynamic count: the same candidates with the count set by hand: the big pick is cut at one share", function()
    local FM, env = Setup(BIG_BUYERS, Budget(30), 1000000)
    local out = { crafts = BigAndSmall(BIG_FIRST) }
    Compute(FM, env, out, View(BIG_VIEW))
    local n = out.pickPlan
    FM, env = Setup(BIG_BUYERS, Budget(30, { tablePicksDynamic = false, tableInvestPicks = n }), 1000000)
    out = { crafts = BigAndSmall(BIG_FIRST) }
    local picks = Compute(FM, env, out, View(BIG_VIEW))
    H.eq(picks["411"].rank, 1, "the big pick first")
    H.eq(picks["411"].invest, math.floor(300000 / n / 10000) * 10000, "cut at one share of 30g / " .. n)
    H.eq(out.pickNeed < 300000 - 50000, true, "the rest of the gold unplanned: needs " .. tostring(out.pickNeed))
end)

H.test("dynamic count: picks that all take their share and leave less than one craft get no further pass", function()
    -- three crafts that could each use 30g and a budget of 10g: each takes its share, a rest under one craft is left
    local FM, env = Setup({ ["421"] = 6000, ["422"] = 6000, ["423"] = 6000 }, Budget(10), 1000000)
    local passes = 0
    local compute = FM.ComputePicks
    FM.ComputePicks = function(...)
        passes = passes + 1
        return compute(...)
    end
    local out = { crafts = { Craft("421", 1200, 1, 50000), Craft("422", 1200, 1, 45000), Craft("423", 1200, 1, 40000) } }
    local done = false
    FM.ComputePicks(out, { view = View(), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES },
        function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the plan finished")
    H.eq(passes, 1, "one pass")
    H.eq(100000 - out.pickNeed < 1000 * out.pickPlan, true, "under one craft per pick left: " .. tostring(100000 - out.pickNeed))
end)

H.test("dynamic count: a pick's share that does not pay for a craft names no fewer picks: you do not set the count", function()
    local FM, env = Setup({ ["201"] = 600, ["202"] = 600, ["203"] = 600 }, Budget(1), 10000)
    local dear = Craft("203", 400, 1, 60000)
    dear.cost, dear.parts[1].key, dear.parts[1].unit = 6000, "901", 6000
    local out = { crafts = { Craft("201", 400, 1, 50000), Craft("202", 400, 1, 45000), dear } }
    Compute(FM, env, out, View({ ["901"] = { ladder = { { 6000, 1000 } }, qty = 1000, own = 0 } }))
    local why = out.pickWhy["203"]
    if why then H.eq(why:find("fewer picks", 1, true), nil, "no fewer picks: " .. why) end
end)

H.test("picks: X is the share of your gold the whole plan may use, at most 100%", function()
    local function Need(pct)
        local FM, env = Setup(FOUR_BUYERS, { tableInvestPct = pct, tableInvestPicks = 1 }, 10000)
        local out = { crafts = FourCrafts() }
        Compute(FM, env, out)
        return out.pickNeed, out.pickBudget, out.pickDeposits
    end
    H.eq(Need(50), 5000, "50% of 1g")
    H.eq(Need(90), 9000, "90% of 1g")
    -- FRV-250: 100% is the whole 1g; 10 crafts of 10s and their deposit (1c a unit) would need 1g 0s 10c
    local need, budget, deposits = Need(100)
    H.same({ budget, need, deposits }, { 10000, 9000, 9 }, "100%: the 1g, 9 crafts and their 9c of deposits")
    H.eq(Need(150), 9000, "above 100 counts as 100")
end)

H.test("picks: a craft one pick's share cannot pay for says so, not that the gold is gone", function()
    -- 1g, 90% across 3: one share is 30s. The material costs 40s a craft
    local dear = View({ ["900"] = { ladder = { { 4000, 100000 } }, qty = 100000, own = 0 } })
    local FM, env = Setup({ ["201"] = 600 }, nil, 10000)
    local out = { crafts = { Craft("201", 400, 1, 50000) } }
    local picks = Compute(FM, env, out, dear)
    -- FRV-243: refused for its share with places empty, it is judged again with their 90s: make 2, and it says so
    H.eq(HasStep(picks["201"], "make 2"), true, "a pick of the empty places' gold")
    H.eq(Mentions(picks["201"], "One pick's share"), nil, "its tooltip has no note of it (FRV-547): the summary names it")
    H.same({ out.pickWide.got["201"], out.pickWhy["201"] }, { 3000, nil }, "the summary knows, no reason for no pick")
    -- across 1 the share is the plan's 90s: it pays for two crafts
    FM, env = Setup({ ["201"] = 600 }, { tableInvestPicks = 1 }, 10000)
    out = { crafts = { Craft("201", 400, 1, 50000) } }
    picks = Compute(FM, env, out, dear)
    H.eq(HasStep(picks["201"], "make 2"), true, "across 1: make 2")
    -- a material at 1g a craft: not even the whole plan pays for one
    FM, env = Setup({ ["201"] = 600 }, { tableInvestPicks = 1 }, 10000)
    out = { crafts = { Craft("201", 400, 1, 50000) } }
    Compute(FM, env, out, View({ ["900"] = { ladder = { { 10000, 100000 } }, qty = 100000, own = 0 } }))
    H.eq(out.pickWhy["201"]:find("^the plan's gold %(") ~= nil, true, "the reason names the plan's gold: " .. out.pickWhy["201"])
end)

H.test("picks: a pick must earn 1% of its share, not of the whole plan", function()
    -- 100g, 90% across 10: one share is 9g, so a pick needs 9s expected. A craft that sells at 12s with a 10s
    -- material earns 1s 40c each (12s less the 5% cut, less 10s); 80 circulate a day: cap 20, 20 x 1s 40c = 28s,
    -- of which 89% sells, about 25s: a pick. Across 1 the share is 90g and it
    -- must earn 90s: no pick of the plan, but out of scope, where 1% of a twelfth of the 90g is enough (FRV-1141). 900g:
    -- that is 75s, no pick there either
    local function Run(slots, gold)
        local FM, env = Setup({ ["401"] = 600 }, { tableInvestPicks = slots }, gold)
        local out = { crafts = { Craft("401", 80, 1, 1200) } }
        return Compute(FM, env, out), out
    end
    local picks = Run(10)
    H.eq(HasStep(picks["401"], "make 20"), true, "across 10: a pick")
    H.eq(picks["401"].extra, nil, "of the plan")
    local out
    picks, out = Run(1)
    H.same({ out.pickPlan, picks["401"].extra, picks["401"].reasons[1][2] },
        { 0, true, "Not in the plan: the plan earns more per time without it." }, "across 1: out of scope")
    picks, out = Run(1, 10000000)
    H.eq(picks["401"], nil, "900g: none")
    local why = Uncolored(out.pickWhy["401"])
    H.eq(why:find("^one 8h listing would bring about 24s %d+c %(20 crafts, 89%% Confidence%)") ~= nil and why:find(", a pick needs 75s 0c$") ~= nil, true,
        "across 1: " .. why)
end)

H.test("picks: why a craft is too small a pick names what its listing would bring as planned (FRV-1143, FRV-1022)", function()
    -- the row counts its material at 30s, a Profit of 5s; the plan's own ladder has it at 10s, which earns 85s a craft (until
    -- 1.257 the text had at most the row's Profit)
    local FM, env = Setup({ ["402"] = 600 }, { tableInvestPicks = 1 }, 20000000) -- (1800g: out of scope a pick needs 1g 50s)
    local row = Craft("402", 4)
    row.cost, row.profit, row.parts[1].unit = 3000, 500, 3000
    local out = { crafts = { row } }
    H.eq(Compute(FM, env, out)["402"], nil, "no pick")
    H.eq(Uncolored(out.pickWhy["402"]), "one 8h listing would bring about 76s 46c (1 craft, 90% Confidence), a pick needs 1g 50s 0c",
        "90% of its 85s, less a deposit")
end)

-- Items that stack (commodities, FRV-71: FM.ItemStacks)
local function Commodities(FM, keys)
    local set = {}
    for _, key in ipairs(keys) do set[key] = true end
    FM.ItemStacks = function(key) return set[key] or false end
end

---------------------------------------------------------------- your own listings (FRV-103, trade/Listings.lua)
-- Rule: one listing = one post. An item post (kind i) sold the larger of its sale mails (1 unit at its unit price,
-- each once) and its distinct auctions with an osold at that buyout; a commodity post (kind c) sold n less what came
-- back (an ocancel, else the expiry mail of its end, else an ogone), sold out when none came back and it is over,
-- while running the larger of its opart units and its purchase entries; it is over once its character's auction list
-- was read after its end (before that it is still taken as running). proven = the most of your units sold within 8h
-- of a post of the last 72h, ranOut = your units were gone in that time

local DURATION = { [2] = "1", [8] = "2", [24] = "3" }

-- A post of yours `ago` minutes before now: n units at unit, for `hours`, kind "i" or "c", the auction's ID
local function Post(r, key, ago, n, unit, hours, kind, aid)
    r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - ago), "Tester", key, B(n), B(unit), DURATION[hours or 24],
        kind or "i", aid or "" }, ",")
end

-- An event of your auctions `ago` minutes before now, its list before `prevAgo` minutes before now
local function Event(r, kind, key, ago, qty, buyout, aid, prevAgo)
    r.events[#r.events + 1] = table.concat({ B(NOW_MINUTES - ago), "Tester", kind, key, B(qty), B(buyout), aid or "",
        prevAgo and B(NOW_MINUTES - prevAgo) or "" }, ",")
end

-- A sale mail of `qty` (1) units for `total`, sent `ago` minutes before now
local function SaleMail(FM, r, key, ago, total, qty)
    r.invoices[#r.invoices + 1] = table.concat({ B(NOW_MINUTES - ago), "Tester", "seller", FM.GetName(key), "",
        B(qty or 1), B(total), B(qty or 1), "0", "0", B(NOW_MINUTES - ago + 5) }, ",")
end

-- The expiry mail of `count` units (none: one unit), sent `ago` minutes before now
local function ExpiryMail(FM, r, key, ago, count)
    r.events[#r.events + 1] = table.concat({ B(NOW_MINUTES - ago), "Tester", "mexpired",
        FM.GetName(key) .. (count and string.format(" (%d)", count) or "") }, ",")
end

local function Book(FM)
    return FM.ListingsRecord(NOW_MINUTES)
end

-- Your auction list, read `ago` minutes before now, with no auction running
local function ListRead(FM, r, ago)
    r.owned.Tester = { t = FM.EPOCH + (NOW_MINUTES - ago) * 60, list = "", v = 2 }
end

H.test("listings: a commodity post's false sold lines count nothing, its expiry mail tells what came back", function()
    -- 155 posted 30h ago for 24h at 5s: opart 1, 24 and 54, osold 130 at the unit price twice (the list's mark),
    -- the expiry mail of 23 at its end, ogone 23: sold 132 (the raw lines add up to 339)
    local FM, _, r = Setup({})
    Post(r, "850", 1800, 155, 500, 24, "c", "c1")
    Event(r, "opart", "850", 1700, 1, 500, "c1", 1710)
    Event(r, "opart", "850", 1600, 24, 500, "c1", 1610)
    Event(r, "osold", "850", 1500, 130, 500, "c1", 1510)
    Event(r, "osold", "850", 1400, 130, 500, "c1", 1410)
    Event(r, "opart", "850", 1300, 54, 500, "c1", 1310)
    ExpiryMail(FM, r, "850", 1800 - 1440 - 5, 23)
    Event(r, "ogone", "850", 300, 23, 500, "c1", 310)
    local L = Book(FM).byKey["850"][1]
    H.same({ L.sold, L.expired, L.cancelled, L.open }, { 132, 23, 0, nil }, "sold 132, 23 expired")
end)

H.test("listings: a commodity post that sold nothing, one that sold part, one cancelled, one without a sign", function()
    local FM, _, r = Setup({})
    -- 120: osold 120 at the unit price, ogone 120, the expiry mail of 120
    Post(r, "851", 1800, 120, 500, 24, "c", "c1")
    Event(r, "osold", "851", 1500, 120, 500, "c1", 1510)
    Event(r, "ogone", "851", 300, 120, 500, "c1", 310)
    ExpiryMail(FM, r, "851", 1800 - 1440, 120)
    -- 80: osold 80 at the unit price, opart 70, osold 10 at the unit price, the expiry mail of 10, ogone 10
    Post(r, "852", 1800, 80, 500, 24, "c", "c2")
    Event(r, "osold", "852", 1700, 80, 500, "c2", 1710)
    Event(r, "opart", "852", 1600, 70, 500, "c2", 1610)
    Event(r, "osold", "852", 1500, 10, 500, "c2", 1510)
    ExpiryMail(FM, r, "852", 1800 - 1440 + 10, 10)
    Event(r, "ogone", "852", 300, 10, 500, "c2", 310)
    -- 102: opart 4 and 26, ocancel 72
    Post(r, "853", 1800, 102, 500, 24, "c", "c3")
    Event(r, "opart", "853", 1700, 4, 500, "c3", 1710)
    Event(r, "opart", "853", 1600, 26, 500, "c3", 1610)
    Event(r, "ocancel", "853", 1500, 72, 500, "c3", 1510)
    -- 100, over, no event and no mail, your auction list read after its end
    Post(r, "854", 1800, 100, 500, 24, "c", "c4")
    ListRead(FM, r, 300)
    local book = Book(FM)
    H.eq(book.byKey["851"][1].sold, 0, "nothing sold")
    H.eq(book.byKey["852"][1].sold, 70, "70 sold")
    H.same({ book.byKey["853"][1].sold, book.byKey["853"][1].cancelled }, { 30, 72 }, "30 sold, 72 cancelled")
    H.eq(book.byKey["853"][1].finish, NOW_MINUTES - 1500, "the cancel ends it")
    H.eq(book.byKey["854"][1].sold, 100, "sold out")
    -- the same post, your auction list last read before its end: not known to be sold, taken as running
    FM, _, r = Setup({})
    Post(r, "854", 1800, 100, 500, 24, "c", "c4")
    Event(r, "opart", "854", 1700, 30, 500, "c4", 1710)
    ListRead(FM, r, 1600)
    local L = Book(FM).byKey["854"][1]
    H.same({ L.sold, L.open }, { 30, true }, "over by the clock, no list since: what is known to have sold")
end)

H.test("listings: a commodity post's purchase entries count while it runs, sold out once it is over", function()
    -- 120 at 5s: opart 105, 9 and 4; an osold of 51 whose buyout is 51 x 5s (one purchase's total)
    local function Run(ago)
        local FM, _, r = Setup({})
        Post(r, "855", ago, 120, 500, 24, "c", "c1")
        Event(r, "opart", "855", ago - 30, 105, 500, "c1", ago - 40)
        Event(r, "opart", "855", ago - 60, 9, 500, "c1", ago - 70)
        Event(r, "opart", "855", ago - 90, 4, 500, "c1", ago - 100)
        Event(r, "osold", "855", ago - 100, 51, 51 * 500, "c1", ago - 110)
        ListRead(FM, r, 60)
        return Book(FM).byKey["855"][1]
    end
    local L = Run(1800)
    H.same({ L.sold, L.open }, { 120, nil }, "over without a return: sold out")
    L = Run(120)
    H.same({ L.sold, L.open }, { 118, true }, "running: the larger of the parts (118) and the purchases (51)")
end)

H.test("listings: an item post sold its sale mails, or its sold auctions when the list knows more", function()
    -- 15 at 14s 34c: 3 osold, 12 ogone, 15 sale mails within 9 minutes
    local FM, _, r = Setup({})
    Post(r, "856", 600, 15, 1434, 24, "i")
    for i = 1, 3 do Event(r, "osold", "856", 590, 1, 1434, "a" .. i, 600) end
    for i = 4, 15 do Event(r, "ogone", "856", 300, 1, 1434, "a" .. i, 310) end
    for i = 1, 15 do SaleMail(FM, r, "856", 600 - math.floor(i * 9 / 15), 1434) end
    -- 6: 6 osold, 4 sale mails
    Post(r, "857", 600, 6, 1000, 24, "i")
    for i = 1, 6 do Event(r, "osold", "857", 500, 1, 1000, "b" .. i, 520) end
    for _ = 1, 4 do SaleMail(FM, r, "857", 550, 1000) end
    local book = Book(FM)
    local L = book.byKey["856"][1]
    H.eq(L.sold, 15, "15 sold")
    H.eq(#L.times, 15, "each sale's moment from its mail")
    H.eq(L.times[15][1] - L.t <= 9, true, "all within 9 minutes")
    L = book.byKey["857"][1]
    H.eq(L.sold, 6, "6 sold: 4 mails, 2 auctions the list shows sold")
    H.eq(L.times[5][1], NOW_MINUTES - 510, "an auction without its mail sold between the two list reads")
end)

-- Rule (FRV-109, kept): an osold line without "s" of an auction that is in its character's newest list after all is
-- no sale: the list before it came back incomplete
H.test("listings: an auction merely gone from a list that is running in the newest one is not sold", function()
    local FM, _, r = Setup({})
    Post(r, "861", 600, 3, 1000, 24, "i")
    Event(r, "osold", "861", 500, 1, 1000, "d1", 510)  -- gone from a list while you were away
    Event(r, "osold", "861", 480, 1, 1000, "d2", 490)
    r.events[#r.events] = r.events[#r.events] .. ",s" -- d2: a sold row the list showed
    r.owned.Tester = { t = FM.EPOCH + (NOW_MINUTES - 400) * 60, v = 2,
        list = table.concat({ "d1", "861", B(1), B(1000), "a", B(50000) }, ":") }
    H.eq(Book(FM).byKey["861"][1].sold, 1, "d1 runs in the newest list: only d2 sold")
end)

H.test("listings: proven is the most sold within 8h of a post of yours, ranOut whether your units were gone", function()
    -- posts of 6, 4 and 15 within 2.5h, each sold within 11 minutes: proven 25, your units ran out
    local FM, _, r = Setup({})
    for _, p in ipairs({ { 1800, 6 }, { 1740, 4 }, { 1650, 15 } }) do
        Post(r, "858", p[1], p[2], 1000, 24, "i")
        for i = 1, p[2] do SaleMail(FM, r, "858", p[1] - 1 - (i % 11), 1000) end
    end
    -- 100 posted, 12 sold within 8h, 88 expired: proven 12, units were left
    Post(r, "859", 2400, 100, 1000, 24, "i")
    for i = 1, 12 do SaleMail(FM, r, "859", 2400 - i * 30, 1000) end
    local book = Book(FM)
    local p = book.Proven("858")
    H.same({ p.proven, p.ranOut, p.at, p.sold72 }, { 25, true, NOW_MINUTES - 1800, 25 }, "proven 25, ran out")
    p = book.Proven("859")
    H.same({ p.proven, p.ranOut }, { 12, false }, "proven 12, units left")
    H.eq(book.byKey["859"][1].expired, 88, "88 expired")
    H.same(book.Proven("860"), { proven = 0, ranOut = false, sold72 = 0 }, "an item never posted")
end)

---------------------------------------------------------------- the batch (FRV-103)
-- Rule: proven x 1.25 when your units ran out (an item under half its buyers of 8h: x 2, at most to that half, FRV-956),
-- x 0.75 when units were left; without your own record a first batch (an item: its buyers of 8h, at most 10 and at least
-- 1, FRV-956; a commodity: 6% of them, at most the first batch share of C/24h);
-- half when the margin is under the 8h deposit, twice for a commodity whose margin is 4 deposits or more; at most the
-- room (share of C/24h) and 100 units (item) or 200 (commodity); what you list comes off, what you hold is inside it

-- One craft of `key` for the batch: sells at `sell`, one material per craft at `cost` now, the 8h deposit `dep`
local function BatchMarket(FM, key, sell, cost, dep, circ, makes)
    FM.Deposit = function() return dep end
    local craft = Craft(key, circ, makes, sell)
    craft.cost, craft.parts[1].unit = cost, cost
    craft.profit = sell * (makes or 1) * 0.95 - cost
    return craft, View({ ["900"] = { ladder = { { cost, 100000 } }, qty = 100000, own = 0 } })
end

-- Your units of an item in your bags
local function Hold(FM, key, n)
    FM.Owned = function(k) if k == key then return n, n, n, n end return 0, 0, 0 end
end

-- A post 30h ago of n items at unit, all sold within 8h (your units ran out), or `sold` of them (units were left)
local function ProvenItem(FM, r, key, n, unit, sold)
    Post(r, key, 1800, n, unit, 24, "i")
    for i = 1, sold or n do SaleMail(FM, r, key, 1800 - 2 - (i % 400), unit) end
end

-- A commodity post 40h ago of n units at unit with aid; opart events of `sold` units within its first 8h; the expiry
-- mail of what was left
local function ProvenCommodity(FM, r, key, n, unit, sold, hours)
    Post(r, key, 2400, n, unit, hours or 24, "c", "p" .. key)
    local left, step = sold, 1
    while left > 0 do
        local q = math.min(left, 50)
        Event(r, "opart", key, 2400 - step * 60, q, unit, "p" .. key, 2400 - step * 60 - 10)
        left, step = left - q, step + 1
    end
    if sold < n then ExpiryMail(FM, r, key, 2400 - (hours or 24) * 60, n - sold) end
    -- your auction list read after its end, before what is listed now
    ListRead(FM, r, 900)
end

local function Steps(pick)
    return table.concat(pick.steps, " > ")
end

-- The first note of a pick's tooltip that starts with `prefix`, or nil
local function NoteWith(pick, prefix)
    for _, l in ipairs(pick.reasons) do
        if l[1] == "n" and l[2]:sub(1, #prefix) == prefix then return l[2] end
    end
    return nil
end

local function Mo(FM, copper)
    return (FM.MoneyShort or FM.FormatMoney)(copper)
end

-- the Expected of a pick in whole copper
local function Raw(pick)
    return math.floor(pick.expected + 0.5)
end

-- Your proven Hillman's Cloak listing: 6, 4 and 15 posted within 2.5h 30h ago, each sold within 11 minutes
local function HillmanRecord(FM, r, key, unit)
    for _, p in ipairs({ { 1800, 6 }, { 1740, 4 }, { 1650, 15 } }) do
        Post(r, key, p[1], p[2], unit, 24, "i")
        for i = 1, p[2] do SaleMail(FM, r, key, p[1] - 1 - (i % 11), unit) end
    end
end

H.test("batch: proven 25 and your units ran out: one listing of 31, what you hold is part of it (Hillman's Cloak)", function()
    -- m 5s 47c (20s less the cut, less 13s 53c), d 2s 05c, 20 in your bags; C/24h 664: cap 166. 60 buyers in 8h: half of
    -- them (30) is no more than 25 x 1.25, so it does not grow faster (FRV-956)
    local FM, env, r = Setup({ ["801"] = 45 }, nil, 100000)
    local craft, view = BatchMarket(FM, "801", 2000, 1353, 205, 664)
    HillmanRecord(FM, r, "801", 2000)
    Hold(FM, "801", 20)
    local pick = Compute(FM, env, { crafts = { craft } }, view)["801"]
    H.eq(HasStep(pick, "make 11"), true, Steps(pick))
    H.eq(HasStep(pick, "list 31 at " .. Mo(FM, 2000) .. " for 8h (20 you hold)"), true, "list 31, 20 of them yours")
    H.eq(pick.batch, 31, "the batch")
    H.eq(pick.kind, "craft", "Craft and sell")
    -- Expected (FRV-441): 31 units for the 60 buyers of 8h (180 a day), a load of 0.52, at its usual price: 75% sells in one
    -- listing; your 25 units all sold at once (FRV-1359): (25 + 4 x 0.746) / 29 = 96.5%, 31 x 0.965 x 5s 47c = 1g 63s 63c, for 8h
    H.eq(Raw(pick), 16363, "Expected")
    H.eq(pick.listHours, 8, "8h")
    H.eq(Reason(pick, "Proven: 25 sold within 8h (" .. os.date("%m/%d %H:%M", FM.EPOCH + (NOW_MINUTES - 1800) * 60)
        .. "), your units ran out: one listing 31 (x 1.25)") ~= nil, true, "the batch line")
    H.eq(ConfidenceOf(pick), "96%: 25 of your last 25 sold, after 1 listing and under 1 hour on average", "its Confidence section")
    H.eq(NoteWith(pick, "One 8h listing") ~= nil, true, "the one listing under it")
    -- C/24h 80: the room's cap of 20 is under the 31
    FM, env, r = Setup({ ["801"] = 45 }, nil, 100000)
    craft, view = BatchMarket(FM, "801", 2000, 1353, 205, 80)
    HillmanRecord(FM, r, "801", 2000)
    Hold(FM, "801", 20)
    pick = Compute(FM, env, { crafts = { craft } }, view)["801"]
    H.eq(pick.batch, 20, "the room caps it at 20")
end)

H.test("batch: a margin under the deposit halves it: a Stock pick of 15 of the 20 you hold", function()
    -- m 1s 28c (20s less the cut, less 17s 72c) against d 2s 05c: 31.25 x 0.5 = 15.6. The margin is 7% of the unit's
    -- cost: the Profit of the Picks row is set to 5% (its default 10% would leave no pick, FRV-126)
    local FM, env, r = Setup({ ["802"] = 45 }, { tableProfitPct = 5 }, 100000)
    local craft, view = BatchMarket(FM, "802", 2000, 1772, 205, 664)
    HillmanRecord(FM, r, "802", 2000)
    Hold(FM, "802", 20)
    local pick = Compute(FM, env, { crafts = { craft } }, view)["802"]
    H.eq(pick.kind, "stock", "Stock")
    H.eq(HasStep(pick, "list your 15 at " .. Mo(FM, 2000) .. " for 8h"), true, Steps(pick))
    H.eq(Reason(pick, string.format("Margin %s under the deposit %s: half, 15", Mo(FM, 128), Mo(FM, 205))) ~= nil, true,
        "the margin line")
end)

H.test("batch: a first batch is at most 10 units, half of it under the deposit; an item never doubles by its margin", function()
    local function Make(key, perInterval, sell, cost, dep, gold)
        -- (1%: one unit of the thin margins is expected to bring less than the default 10%, FRV-957)
        local FM, env = Setup({ [key] = perInterval }, { tableProfitPct = 1 }, gold or 100000, nil, true)
        local craft, view = BatchMarket(FM, key, sell, cost, dep, 400)
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)[key], out
    end
    -- 440 buyers a day (146.7 in 8h), m 25s 60c, d 41s: half of the 10
    H.eq(Make("803", 110, 6000, 3140, 4100, 1000000).batch, 5, "half of a first batch under the deposit")
    -- 8 buyers a day (2.7 in 8h), m 39s 10c, d 11s 65c (Shadowskin Gloves): as many as buy it in 8h, whole units
    H.eq(Make("804", 2, 10000, 5590, 1165).batch, 2, "the buyers of 8h")
    -- 112 buyers a day (37.3 in 8h), m 3s 59c, d 20c: 18 deposits, an item is never doubled
    H.eq(Make("805", 28, 10000, 5910, 200, 1000000).batch, 10, "no boost for an item")
    -- m exactly the deposit: not halved
    H.eq(Make("814", 15, 10000, 8500, 1000, 1000000).batch, 10, "a margin as big as the deposit is not under it")
end)

-- An item with b8 buyers in 8h (the buyers a day = 3 x b8) that sells at 10g (a single unit earns enough), d 1c, C/24h
-- 400 (room 100), one unit of others listed (more would be days of stock for so few buyers); sold: units of a post 30h
-- ago that all sold within 8h, left: that many more that did not. Returns its pick and the pass
local function Buyers8(key, b8, makes, sold, left)
    local FM, env, r = Setup({ [key] = 27 }, nil, 1000000, nil, true)
    local buyers = FM.Buyers
    FM.Buyers = function(records, now)
        local b = buyers(records, now)
        b.perDay = 3 * b8
        return b
    end
    if sold then ProvenItem(FM, r, key, sold + (left or 0), 100000, sold) end
    if left then ListRead(FM, r, 300) end
    local craft = BatchMarket(FM, key, 100000, 1000 * (makes or 1), 1, 400, makes)
    craft.qty = 1
    local view = View({ ["900"] = { ladder = { { 1000 * (makes or 1), 100000 } }, qty = 100000, own = 0 },
        [key] = { ladder = { { 100000, 1 } }, qty = 1, own = 0 } })
    local out = { crafts = { craft } }
    return Compute(FM, env, out, view)[key], out
end

-- FRV-956 (measured in FRV-951: his first batches of more units than buyers of 8h lost gold): an item's first batch is
-- its buyers of 8h, at most 10 and at least 1; the texts name the bound that set it
H.test("batch: an item's first batch is its buyers of 8h, at most 10 and at least 1 (FRV-956)", function()
    local most = "No sales of your own yet: at most 10 for a first batch (%d buyers of 8h); more once it ran out"
    local cases = {
        -- Nightscape Headband: 91 units planned on 22 Dec, 66 on 25 Dec
        { 182, 10, most:format(182) },
        { 164, 10, most:format(164) },
        { 30, 10, most:format(30) },
        { 12, 10, most:format(12) },
        { 10, 10, most:format(10) },
        { 9.9, 9, "No sales of your own yet: a first batch, the buyers of 8h = 9; more once it ran out" },
        { 4, 4, "No sales of your own yet: a first batch, the buyers of 8h = 4; more once it ran out" },
        { 1, 1, "No sales of your own yet: a first batch, the buyers of 8h = 1; more once it ran out" },
        { 0.5, 1, "No sales of your own yet: a first batch of 1 (the buyers of 8h are under one)" },
    }
    for i, c in ipairs(cases) do
        local key = tostring(820 + i)
        local pick, out = Buyers8(key, c[1])
        H.eq(pick and pick.batch, c[2], c[1] .. " buyers of 8h: " .. tostring(pick and "" or out.pickWhy and out.pickWhy[key]))
        H.eq(pick and Reason(pick, c[3]) ~= nil, true, c[1] .. " buyers of 8h: the tooltip's line")
    end
    -- the reason of a batch under one craft names the bound that set it
    local function Why(key, b8, makes)
        local pick, out = Buyers8(key, b8, makes)
        H.eq(pick, nil, b8 .. " buyers of 8h, one craft makes " .. makes .. ": no pick")
        return Uncolored(tostring(out.pickWhy and out.pickWhy[key]))
    end
    H.eq(Why("830", 6, 10), "a first batch is 6 (the buyers of 8h), one craft makes 10", "the buyers")
    H.eq(Why("831", 0.2, 2), "a first batch is 1 (at least 1: the buyers of 8h are fewer), one craft makes 2", "at least 1")
    H.eq(Why("832", 30, 20), "a first batch is 10 (at most 10 until you sold some), one craft makes 20", "at most 10")
end)

-- FRV-956: a batch that ran out is followed by the larger of x 1.25 and the smaller of x 2 and half the buyers of 8h; one
-- with units left holds as before (x 0.75)
H.test("batch: an item that ran out far under its buyers doubles, up to half the buyers of 8h, then x 1.25 (FRV-956)", function()
    local cases = {
        -- buyers of 8h, sold, left, the next batch, how the tooltip words it
        { 182, 10, nil, 20, "your units ran out: one listing 20 (x 2: still under half of the 182 buyers of 8h)" },
        { 182, 20, nil, 40, "your units ran out: one listing 40 (x 2: still under half of the 182 buyers of 8h)" },
        { 182, 40, nil, 80, "your units ran out: one listing 80 (x 2: still under half of the 182 buyers of 8h)" },
        { 182, 80, nil, 100, "your units ran out: one listing 100 (x 1.25)" }, -- (half of the buyers, 91, is less)
        { 182, 60, nil, 91, "your units ran out: one listing 91 (half of the 182 buyers of 8h)" },
        { 30, 10, nil, 15, "your units ran out: one listing 15 (half of the 30 buyers of 8h)" },
        { 12, 10, nil, 12, "your units ran out: one listing 12 (x 1.25)" },
        { 182, 12, 8, 9, "units were left: one listing 9 (x 0.75)" },
    }
    for i, c in ipairs(cases) do
        local key = tostring(840 + i)
        local what = c[1] .. " buyers of 8h, " .. c[2] .. " sold" .. (c[3] and ", some left" or "")
        local pick, out = Buyers8(key, c[1], nil, c[2], c[3])
        H.eq(pick and pick.batch, c[4], what .. " " .. tostring(pick and "" or out.pickWhy and out.pickWhy[key]))
        local line = pick and NoteWith(pick, "Proven: ") or ""
        H.eq(line:sub(-#c[5]), c[5], what .. ": the tooltip's line")
        H.eq(pick and NoteWith(pick, "not sold by you yet"), nil, what .. ": no first batch's confidence")
    end
    -- the reason of a batch under one craft words the growth too
    local function Why(key, b8, makes, sold)
        local pick, out = Buyers8(key, b8, makes, sold)
        H.eq(pick, nil, b8 .. " buyers of 8h, one craft makes " .. makes .. ": no pick")
        return Uncolored(tostring(out.pickWhy and out.pickWhy[key]))
    end
    H.eq(Why("850", 182, 50, 10), "one listing sells 20 (2 x the 10 you sold within 8h), one craft makes 50", "x 2")
    H.eq(Why("851", 30, 50, 10), "one listing sells 15 (half of the 30 buyers of 8h, you sold 10 within 8h), one craft makes 50",
        "half of the buyers")
end)

H.test("batch: a commodity that ran out still grows by a quarter (FRV-956 is for items)", function()
    -- 4,400 buyers a day (1,467 in 8h), 40 sold, m 1s 50c against d 1s: neither halved nor doubled
    local FM, env, r = Setup({ ["852"] = 1100 }, nil, 1000000, nil, true)
    Commodities(FM, { "852" })
    ProvenCommodity(FM, r, "852", 40, 1000, 40, 8)
    local craft, view = BatchMarket(FM, "852", 1000, 800, 100, 10000)
    local out = { crafts = { craft } }
    local pick = Compute(FM, env, out, view)["852"]
    H.eq(pick and pick.batch, 50, "40 x 1.25 " .. tostring(out.pickWhy and out.pickWhy["852"]))
end)

H.test("batch: a commodity's first batch is 6% of the buyers of 8h, twice with a margin of 4 deposits or more", function()
    local function Make(key, perInterval, cost, dep, circ, gold)
        local FM, env = Setup({ [key] = perInterval }, nil, gold or 1000000)
        Commodities(FM, { key })
        local craft, view = BatchMarket(FM, key, 1000, cost, dep, circ or 10000)
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)[key], out
    end
    -- 4,400 buyers a day (1,467 in 8h), m 3s 38c, d 2c (Darkclaw Lobster): 88 x 2 = 176
    H.eq(Make("806", 1100, 612, 2).batch, 176, "88 x 2")
    -- 1,756 buyers a day (585 in 8h), m 1s 37c, d 15c: 35.1 x 2 = 70
    H.eq(Make("807", 439, 813, 15, nil, 300000).batch, 70, "35.1 x 2")
    -- m exactly 4 deposits (4s against 1s): twice
    H.eq(Make("815", 1100, 550, 100).batch, 176, "4 deposits: twice")
    -- the first batch share of C/24h (2%) stays its upper limit: C/24h 1,000 allows 20
    local pick = Make("816", 1100, 612, 2, 1000, 300000)
    H.eq(pick.batch, 20, "2% of C/24h 1,000")
    H.eq(Reason(pick, "C/24h 1,000, cap 250 (25%), a first batch at most 2% of C/24h (20), you list 0 -> make 20") ~= nil,
        true, "the room line names the limit")
end)

H.test("batch: a commodity's proven listing, units left or run out, less what you list; at most 200", function()
    local function Make(key, n, sold, cost, dep, listed, gold, hours)
        local FM, env, r = Setup({ [key] = 90 }, nil, gold or 1000000)
        Commodities(FM, { key })
        local craft, view = BatchMarket(FM, key, 1000, cost, dep, 2000)
        ProvenCommodity(FM, r, key, n, 1000, sold, hours)
        if listed then Post(r, key, 60, listed, 1000, 24, "c", "l" .. key) end
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)[key], out
    end
    -- proven 197, units were left, m 1s 87c, d 1s, 35 listed (Cured Thick Hide): 147.75 - 35 = 112
    H.eq(Make("808", 232, 197, 763, 100, 35, 300000).batch, 112, "147.75 less your 35")
    -- proven 12, units left: 9 (m 12s 60c, d 6s: the spec's 1s 26c and 60c earn under the minimum score)
    local FM9, env9, r9 = Setup({ ["809"] = 90 }, nil, 300000)
    Commodities(FM9, { "809" })
    local craft9, view9 = BatchMarket(FM9, "809", 10000, 8240, 600, 2000)
    ProvenCommodity(FM9, r9, "809", 30, 10000, 12)
    H.eq(Compute(FM9, env9, { crafts = { craft9 } }, view9)["809"].batch, 9, "0.75 x 12")
    -- proven 224, your units ran out (an 8h post sold out), m 1s 30c, d 15c: 280 x 2 = 560, at most 200
    local pick = Make("810", 224, 224, 820, 15, nil, 1000000, 8)
    H.eq(pick.batch, 200, "the 200 limit")
end)

H.test("batch: what you list comes off, a batch under one craft or one unit is no pick and says why", function()
    local function Make(key, listed, makes, circ, provenSold)
        local FM, env, r = Setup({ [key] = 9 }, nil, 100000)
        local craft, view = BatchMarket(FM, key, 1000, 500 * (makes or 1), 50, circ or 400, makes)
        if provenSold ~= false then ProvenItem(FM, r, key, provenSold and 10 or 44, 1000, provenSold) end
        if listed then Post(r, key, 60, listed, 1000, 24, "i") end
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)[key], out
    end
    -- proven 44, your units ran out: one listing of 55; 30 listed: 25
    H.eq(Make("811", 30).batch, 25, "55 less your 30")
    local pick, out = Make("811", 70)
    H.eq(pick, nil, "70 listed: no pick")
    H.eq(out.pickWhy["811"], "you list 70 already (last seen 1h ago): one listing sells 55 (1.25 x the 44 you sold within 8h)",
        "the reason")
    -- a craft that makes 5: a batch of 7 (C/24h 28) is one craft
    pick = Make("812", nil, 5, 28, false)
    H.eq(HasStep(pick, "make 5"), true, "one craft")
    -- proven 3, units left: 2, under one craft of 5
    pick, out = Make("813", nil, 5, 400, 3)
    H.eq(pick, nil, "no pick")
    H.eq(out.pickWhy["813"], "one listing sells 2 (0.75 x the 3 you sold within 8h), one craft makes 5", "the reason")
end)

H.test("expected: of one 8h listing 40% of a commodity sells, what does not loses its deposit", function()
    -- proven 80, your units ran out: 100; m 1s against d 1s: 40 x 1s - 60 x 1s = -20s
    local function Make(key, cost)
        local FM, env, r = Setup({ [key] = 90 }, nil, 300000)
        Commodities(FM, { key })
        local craft, view = BatchMarket(FM, key, 1000, cost, 100, 2000)
        ProvenCommodity(FM, r, key, 80, 1000, 80, 8)
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)[key], out
    end
    local pick, out = Make("817", 850)
    H.eq(pick, nil, "no pick")
    H.eq(out.pickWhy["817"], "the deposits of what does not sell eat the profit: its Confidence is 40%",
        "the reason")
    -- m 2s 05c: 100 x (0.4 x 2s 05c - 0.6 x 1s) = 22s
    pick = Make("818", 745)
    H.eq(pick.batch, 100, "100")
    H.eq(Raw(pick), 2200, "22s")
end)

---------------------------------------------------------------- the Confidence of its listing (FRV-1022)
-- Rule: Expected = units x (Confidence x (0.95 x price - cost) - (1 - Confidence) x deposit), the Confidence of the pick's own
-- units. The price rule and what the Confidence reads: picksconfidence_test.lua. A Dip's Expected goes by its own outcome
-- (FM.FlipOutcome)

H.test("confidence: a pick's Expected counts what sells at the profit and the rest at the deposit", function()
    -- 20 units of m 5s 47c, d 2s 05c, 48% of them sell: 20 x (0.48 x 5s 47c - 0.52 x 2s 05c) = 31s 19c
    local FM, env = Setup({ ["830"] = 30 }, nil, 100000)
    local craft, view = BatchMarket(FM, "830", 2000, 1353, 205, 664)
    craft.usual = 1600
    local out = { crafts = { craft } }
    local pick = Compute(FM, env, out, view)["830"]
    H.eq(pick ~= nil and pick.kind, "craft", "Craft and sell, not " .. tostring(out.pickWhy and out.pickWhy["830"]))
    H.eq(pick.batch, 20, "the batch")
    H.eq(math.abs(pick.conf - 0.48) < 1e-9, true, "its Confidence")
    H.eq(Raw(pick), 3119, "Expected")
    H.eq(math.abs(pick.score - pick.expected * pick.conf) < 1e-6, true, "the order counts the Confidence once more")
    H.eq(ConfidenceOf(pick), "48% at 20s 0c for 8h", "its section")
end)

H.test("confidence: the one of a pick whose amount you set follows your number", function()
    -- your 60 for the 40 buyers of 8h: a load of 1.5, 56% sells (the first batch of 20 would sell 75%)
    local FM, env = Setup({ ["831"] = 30 }, nil, 100000)
    local craft, view = BatchMarket(FM, "831", 2000, 1353, 205, 664)
    FM.SaveSetPick("831", { n = 60, from = "craft", pos = 1, since = env.clock, at = env.clock })
    local out = { crafts = { craft } }
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
        set = FM.SetPickList() }, function() end)
    env.FlushTimers()
    local pick
    for _, p in ipairs(out.picks) do if p.key == "831" then pick = p end end
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["831"]))
    H.same({ pick.amountSet, pick.listUnits }, { true, 60 }, "your 60")
    H.eq(math.abs(pick.conf - 0.5625) < 1e-9, true, "0.9 / (1 + 1.5 / 2.5)")
    H.eq(Raw(pick), math.floor(60 * (0.5625 * 547 - 0.4375 * 205) + 0.5), "Expected")
end)

---------------------------------------------------------------- Craft and wait (FRV-103)
-- Rule: the cheapest price of others p at most 85% of the usual price U, a record of the last 24h at 95% of U or more
-- (fresh), and waiting pays (gain = P48 x (T / p - 1) - (1 - P48) x 0.15 >= 0.05, T = 95% of U): units you hold are
-- "Stock, wait"; with materials at most 15% over their usual cost (FRV-346), and when the upside outweighs the downside
-- 3 times, "Craft and wait" (make now, list at T later); else no pick. The score counts 8 / (8 + hours). Only a usual
-- price with a price on all 7 of its days makes a dip (FRV-781)

-- Deep scan records at `points` = { { minutes ago, the lowest price } }, perInterval bought each
local function PricedRecords(perInterval, points)
    local list = {}
    for _, pt in ipairs(points) do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - pt[1])
        f[2], f[3] = B(pt[2]), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- Fine Leather Pants: usual 18s 45c, the cheapest of others 13s 99c (8 of the 60 listed, you list at 13s 98c), the
-- records of the last 24h at 1g (fresh); one material per craft at `cost` now, usually `usualCost`; ladder replaces
-- the item's ladder
local function DipMarket(FM, key, cost, usualCost, ladder, sell)
    FM.Deposit = function() return 50 end
    FM.UsualPrice = function(k) if k == "900" then return usualCost end return nil end
    sell = sell or 1398
    local craft = Craft(key, 400, 1, sell)
    craft.usual, craft.usualDays = 1845, 7
    craft.cost, craft.parts[1].unit = cost, cost
    craft.profit = sell * 0.95 - cost
    ladder = ladder or { { 1399, 8 }, { 1600, 52 } }
    local listed = 0
    for _, l in ipairs(ladder) do listed = listed + l[2] end
    return craft, View({ [key] = { ladder = ladder, qty = listed, own = 0 },
        ["900"] = { ladder = { { cost, 100000 } }, qty = 100000, own = 0 } })
end

local function WaitText(FM, w, hoursText)
    return string.format("wait until the price is %s (%s; waits until %s at the latest)", Mo(FM, w.T), hoursText,
        os.date("%H:%M", w.freshUntil) .. " tomorrow")
end

H.test("wait: Fine Leather Pants 24% under usual, 20 you hold: Stock, wait, its score x 8 / 18", function()
    local FM, env = Setup({ ["820"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "820", 1357, 1328)
    Hold(FM, "820", 20)
    local pick = Compute(FM, env, { crafts = { craft } }, view)["820"]
    H.eq(pick.kind, "stock", "a held stock")
    local w = pick.wait
    H.eq(w ~= nil, true, "it waits")
    -- the cell of an item with 8 of 60 at the dip price (5 to 25%), no flood: 84%, 10h (FRV-346)
    H.same({ w.P48, w.hours, w.T, math.floor(w.gain * 1000 + 0.5) }, { 0.84, 10, 1752, 188 }, "P48 0.84, 10h, 17s 52c, gain 0.188")
    H.eq(FM.PickKind(pick), "swait", "Stock, wait")
    H.eq(Steps(pick), WaitText(FM, w, "estimated 10h, 84% within 2 days") .. " > list your 20 at " .. Mo(FM, 1752) .. " for 8h",
        "wait, then list at the target")
    H.eq(math.abs(pick.brings - pick.expected * 8 / 18) < 1e-6, true, "what counts of it x 8 / 18")
    H.eq(math.abs(pick.score - pick.brings * pick.conf) < 1e-6, true, "in the order x its Confidence")
end)

-- FRV-346: crafting at the dip earned more than waiting up to 15% over the materials' usual cost
H.test("wait: nothing held, the materials 20% over their usual cost: no pick, wait and craft later", function()
    local FM, env = Setup({ ["821"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "821", 1200, 1000) -- 12s now against 10s usually (1.20)
    local out = { crafts = { craft } }
    local picks = Compute(FM, env, out, view)
    H.eq(picks["821"], nil, "no pick")
    H.eq(out.pickWhy["821"], "wait, craft later: the price is 24% under usual and comes back in about 10h (about 84% within 2 "
        .. "days, measured on the author's realm); the materials cost more than 15% over their usual cost now", "the reason")
end)

H.test("wait: a usual price from fewer than 7 days makes no dip (FRV-781)", function()
    -- the same dip: with 7 days it waits (the tests around this one), with 6 it is judged at the price now
    local FM, env = Setup({ ["832"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "832", 1100, 1000)
    craft.usualDays = 6
    local out = { crafts = { craft } }
    local pick = Compute(FM, env, out, view)["832"]
    H.same({ pick.kind, pick.listAt, pick.wait }, { "craft", 1398, nil }, "6 days: Craft and sell at the price now")
    -- too little earned now: 7 days make it a wait, 6 no pick and no wait
    for _, days in ipairs({ 7, 6 }) do
        FM, env = Setup({ ["833"] = 30 }, nil, 100000)
        craft, view = DipMarket(FM, "833", 1300, 1300)
        craft.usualDays = days
        out = { crafts = { craft } }
        pick = Compute(FM, env, out, view)["833"]
        H.eq(pick and pick.kind, days == 7 and "wait" or nil, days .. " days: " .. tostring(out.pickWhy and out.pickWhy["833"]))
    end
    H.eq(out.pickWhy["833"]:find("under your minimum profit", 1, true) ~= nil, true, out.pickWhy["833"])
    -- units you hold
    FM, env = Setup({ ["834"] = 30 }, nil, 100000)
    craft, view = DipMarket(FM, "834", 1357, 1328)
    craft.usualDays = 4
    Hold(FM, "834", 20)
    out = { crafts = { craft } }
    pick = Compute(FM, env, out, view)["834"]
    H.eq(pick and pick.wait, nil, "4 days: no Stock, wait")
    -- the Gloves of the Greatfather, 19 December 2026: usual 5g from 4 days, the cheapest 4g 25s 47c, materials 2g 94s
    FM, env = Setup({ ["17721"] = 2 }, nil, 10000000)
    craft, view = DipMarket(FM, "17721", 29400, 29400, { { 42547, 3 }, { 50000, 5 } }, 42546)
    craft.usual, craft.usualDays = 50000, 4
    out = { crafts = { craft } }
    pick = Compute(FM, env, out, view)["17721"]
    H.eq(pick and pick.wait, nil, "the Gloves: no wait pick")
end)

H.test("no loss: a risen price is checked at the average of the last days (FRV-780)", function()
    local function Risen(history, usual, capped)
        local FM, env = Setup({ ["835"] = 30 }, nil, 100000)
        local craft, view = DipMarket(FM, "835", 1100, 1100, { { (capped or 2000) + 1, 60 } }, 1500)
        -- (buyers enough for half the rise to count, whatever the batch: FRV-784)
        craft.history, craft.usual, craft.capped, craft.sellSrc, craft.buyers8 = history, usual, capped or 2000, "blend", 1000
        craft.sell = FM.CountAt(craft, 1)
        craft.profit = craft.sell * 0.95 - craft.cost
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)["835"], out.pickWhy and out.pickWhy["835"]
    end
    local pick, why = Risen(1000, 1600)
    H.same({ pick, why and Uncolored(why) }, { nil, "could lose money at its average price of the last 7 days (10s 0c)" },
        "9s 50c for what costs 11s, whatever its usual price says")
    pick, why = Risen(1400, 1000)
    H.eq(pick ~= nil and pick.kind, "craft", "13s 30c for it: kept, not " .. tostring(why))
    H.same({ pick.marketAt, pick.listAt }, { 1700, 1700 }, "half way from 14s to 20s")
    H.eq(LineOf(pick, "Worst case per item"):find("at 14s 0c", 1, true) ~= nil, true, LineOf(pick, "Worst case per item"))
end)

-- FRV-784: a pick into a risen market. Materials of 10s, the price now 27s, its last days 11s, a first batch of 10, your
-- minimum 10%: a unit counts at 11s + 0.5 x guard x 16s, the guard by `buyers` (the units bought in the last 8 hours) per
-- unit of the pick. opts: change(row, FM), gold, held (units you hold), set (your number), carry, crafted
local function RisenPlan(buyers, opts)
    opts = opts or {}
    local FM, env = Setup({ ["836"] = 10 }, opts.settings, opts.gold or 60000)
    if opts.held then Hold(FM, "836", opts.held) end
    if opts.crafted then FM.CraftedSince = function(key) return key == "836" and opts.crafted or 0 end end
    local row = Craft("836", 400, 1, 1100)
    row.usual, row.usualDays, row.history, row.avgN, row.rawMin, row.rawMax = 2200, 7, 1100, 4, 1100, 1200
    row.capped, row.buyers8, row.sellSrc = 2700, buyers, "blend"
    row.sell, row.listAt = FM.CountAt(row, 1), FM.RisenListPrice(2700, 1100)
    if opts.change then opts.change(row, FM) end
    row.profit = row.sell * 0.95 - row.cost
    if opts.set then FM.SaveSetPick("836", { n = opts.set, from = "craft", pos = 1, at = env.clock }) end
    local out, done = { crafts = { row } }, false
    FM.ComputePicks(out, { view = View({ ["836"] = { ladder = { { 2701, 20 } }, qty = 20, own = 0 } }), sources = { profs = {} },
        now = env.clock, nowMinutes = NOW_MINUTES, carry = opts.carry, set = opts.set and FM.SetPickList() or nil },
        function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    local pick
    for _, p in ipairs(out.picks) do if p.key == "836" then pick = p end end
    return pick, Uncolored(out.pickWhy["836"] or ""), FM, out
end

H.test("risen market: a pick at the first of the plan's batch, 3 units and 1 that earns the minimum (FRV-784)", function()
    -- { units made, what each counts at, what it lists at }
    local function Size(pick) return { pick and pick.made, pick and pick.marketAt, pick and pick.listAt } end
    local pick, why = RisenPlan(20)
    H.same(Size(pick), { 10, 1260, 1650 }, "20 buyers, 2 a unit: the batch of 10 " .. why)
    H.eq(LineOf(pick, "Price risen"), nil, "its whole batch: nothing to explain")
    pick, why = RisenPlan(9)
    H.same(Size(pick), { 3, 1260, 1650 }, "9 buyers: 10 units count at 11s and earn too little, 3 of them do " .. why)
    H.eq(LineOf(pick, "Price risen"), "kept to 3 units  (cheapest now 27s 0c, its week 11s 0c, 9 buyers in 8 hours)", "the tooltip")
    H.eq(Uncolored(Steps(pick)), "buy 3 item:900 up to 10s 0c > make 3 > list at 16s 50c for 8h", "its steps")
    H.eq(math.abs(pick.unitProfit - (1650 * 0.95 - 1000)) < 1e-6, true, "its profit at the price it lists at")
    pick, why = RisenPlan(5)
    H.same(Size(pick), { 1, 1420, 1650 }, "5 buyers: only 1 " .. why)
    H.eq(LineOf(pick, "Price risen"), "kept to 1 unit  (cheapest now 27s 0c, its week 11s 0c, 5 buyers in 8 hours)", "the tooltip")
    -- 2 buyers: 1 unit counts at 12s 60c; 1 buyer: nothing of the rise counts
    pick, why = RisenPlan(2)
    H.same(Size(pick), { 1, 1260, 1650 }, "2 buyers " .. why)
    pick, why = RisenPlan(1)
    H.same({ pick, why }, { nil, "under your minimum profit per item, 10% = 1s 0c" }, "1 buyer: the usual reason")
end)

H.test("risen market: at or under its last days a pick is sized as before", function()
    local pick, why = RisenPlan(0, { change = function(row)
        row.capped, row.buyers8, row.listAt, row.sellSrc, row.sell, row.history = nil, nil, nil, "ah", 1260, 1300
    end })
    H.same({ pick and pick.made, pick and pick.marketAt, pick and pick.listAt }, { 10, 1260, 1260 }, "the batch at its price now " .. why)
    H.eq(LineOf(pick, "Price risen"), nil, "no line")
end)

H.test("risen market: the gold bounds the first try, it is judged at the units it can pay for", function()
    -- 40s of materials for one pick: 4 units, 2.25 buyers for each
    local pick, why = RisenPlan(9, { gold = 4100, settings = { tableInvestPicks = 1, tableInvestPct = 100 } })
    H.same({ pick and pick.made, pick and pick.marketAt }, { 4, 1260 }, "4 units, not 3 " .. why)
end)

H.test("risen market: units you hold are all listed while the list price earns", function()
    -- (at what 10 of them count at, 11s, they earn under the minimum; at the 16s 50c they list at they earn)
    local pick, why = RisenPlan(9, { held = 10 })
    H.same({ pick and pick.kind, pick and pick.listUnits, pick and pick.marketAt, pick and pick.listAt }, { "stock", 10, 1100, 1650 },
        "the 10 " .. why)
    H.eq(Uncolored(Steps(pick)), "list your 10 at 16s 50c for 8h", "its step")
    -- 2 held: with 1 more they are the 3
    pick, why = RisenPlan(9, { held = 2 })
    H.same({ pick and pick.kind, pick and pick.made, pick and pick.listUnits }, { "craft", 1, 3 }, "1 more " .. why)
end)

H.test("risen market: a carried pick keeps no more of its target than earns, your number stays yours", function()
    local carry = { ["836"] = { target = 10, since = 1, held = 0 } }
    local pick, why = RisenPlan(9, { carry = carry, crafted = 4 })
    H.same({ pick and pick.made, pick and pick.target }, { 3, 7 }, "4 made, 3 more " .. why)
    local out, FM
    pick, why, FM, out = RisenPlan(9, { set = 10 })
    H.same({ pick and pick.made, pick and pick.marketAt }, { 10, 1100 }, "10 as you set it, the price for 10 " .. why)
    H.eq(FM.PickStatus(pick, nil, out.pickProfit), nil, "it earns your minimum at the price it lists at")
end)

H.test("risen market: the status moves with the market's price, from the one of the plan", function()
    local pick, _, FM, out = RisenPlan(9)
    local status, expected, unit = FM.PickStatus(pick, 1260, out.pickProfit)
    H.same({ status, expected, unit }, { nil, pick.expected, pick.unitProfit }, "a newer scan at the same price moves nothing")
    -- 16s 50c x 0.95 - 10s = 5s 67.5c a piece at the plan's 12s 60c; at its week, 11s, 1s 52c less
    H.same({ (FM.PickStatus(pick, 1100, out.pickProfit)), math.floor(select(3, FM.PickStatus(pick, 1100, out.pickProfit)) * 10 + 0.5) },
        { nil, 4155 }, "back at its week: 4s 15.5c, over the minimum")
    H.eq((FM.PickStatus(pick, 760, out.pickProfit)), "warn", "7s 60c: under it")
end)

H.test("wait: the materials 10% over their usual cost: Craft and wait (FRV-346)", function()
    local FM, env = Setup({ ["828"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "828", 1100, 1000) -- 11s now against 10s usually (1.10)
    local out = { crafts = { craft } }
    local pick = Compute(FM, env, out, view)["828"]
    H.eq(pick ~= nil and pick.kind, "wait", "Craft and wait, not " .. tostring(out.pickWhy and out.pickWhy["828"]))
    H.eq(pick.listAt, 1752, "listed at 17s 52c")
    H.eq(HasStep(pick, "make 20"), true, Steps(pick))
    -- the same materials at 13s 57c against 13s 28c (1.02), the case that waited until 1.96: crafted now too
    FM, env = Setup({ ["829"] = 30 }, nil, 100000)
    craft, view = DipMarket(FM, "829", 1357, 1328)
    out = { crafts = { craft } }
    pick = Compute(FM, env, out, view)["829"]
    H.eq(pick ~= nil and pick.kind, "wait", "1.02: Craft and wait, not " .. tostring(out.pickWhy and out.pickWhy["829"]))
end)

-- FRV-412 (review round 1): with Master Chef the 15% allowance compares the materials per unit at the average yield on
-- both sides. Since FRV-477 the 20 units are 20 crafts at the sure yield, 30 units on average: per sure unit the
-- materials cost 1.5 x what they make on average
H.test("wait: Master Chef 5/5, the materials 10% over their usual cost: still Craft and wait, 110% in Why wait", function()
    local FM, env = Setup({ ["830"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "830", 1100, 1000) -- 11s now against 10s usually (1.10)
    craft.craft.profName, craft.craft.yield, craft.craft.chefRank = "Cooking", 1.5, 5
    local out = { crafts = { craft } }
    local pick = Compute(FM, env, out, view)["830"]
    H.eq(pick ~= nil and pick.kind, "wait", "Craft and wait, not " .. tostring(out.pickWhy and out.pickWhy["830"]))
    H.eq(HasStep(pick, "make 20 (+50%)"), true, Steps(pick))
    H.same({ pick.runs, pick.bonus, pick.listUnits }, { 20, 10, 30 }, "20 crafts, 10 more on average, listed with them")
    local materials
    for _, line in ipairs(pick.reasons) do if line[2] == "Materials" then materials = line[3] end end
    H.eq(materials ~= nil and materials:find("(110%)", 1, true) ~= nil, true, "Why wait's Materials line: " .. tostring(materials))
end)

H.test("wait: the materials 11% under their usual cost: Craft and wait, listed at 17s 52c for 8h", function()
    local FM, env = Setup({ ["822"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "822", 1180, 1328) -- 11s 80c against 13s 28c (0.89)
    local pick = Compute(FM, env, { crafts = { craft } }, view)["822"]
    H.eq(pick.kind, "wait", "Craft and wait")
    H.eq(pick.listAt, 1752, "listed at 17s 52c")
    H.eq(HasStep(pick, "make 20"), true, Steps(pick))
    H.eq(HasStep(pick, WaitText(FM, pick.wait, "estimated 10h, 84% within 2 days")), true, "the wait step")
    H.eq(HasStep(pick, "list at " .. Mo(FM, 1752) .. " for 8h"), true, "then list")
    -- up 484c, down -50c: EVu 399c; Expected 20 x (q x 399 - (1 - q) x 50), q the share of 20 units for the 40 buyers
    -- of 8h (a load of 0.5) at 17s 52c against the usual 18s 45c (FRV-441: 83%)
    H.eq(math.floor(pick.unitProfit + 0.5), 484, "up")
    local q = 0.9 / (1 + 0.5 / 2.5) * (1845 / 1752) ^ 2
    H.eq(Raw(pick), math.floor(20 * (q * (0.84 * 484.4 + 0.16 * (1399 * 0.85 * 0.95 - 1180)) - (1 - q) * 50) + 0.5), "Expected")
    H.eq(math.abs(pick.conf - 0.84 * q) < 1e-9, true, "its Confidence: that the price comes back, then that its listing sells")
    H.eq(ConfidenceOf(pick), "70%: 84% that the price comes back, then 83% at 17s 52c for 8h", "both named")
    local why
    for _, l in ipairs(pick.reasons) do if l[1] == "h" and l[2] == "Why wait" then why = true end end
    H.eq(why, true, "the tooltip says why it waits")
end)

H.test("wait: cheap materials that cost more than the target earns, a small dip, no fresh price, no usual price", function()
    -- cheap against their usual 19s, but 17s: up = 17s 52c x 0.95 - 17s < 0
    local FM, env = Setup({ ["823"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "823", 1700, 1900)
    H.eq(Compute(FM, env, { crafts = { craft } }, view)["823"], nil, "no pick")
    -- 16s 24c is 12% under usual: no wait, Craft and sell at 16s 23c
    FM, env = Setup({ ["824"] = 30 }, nil, 100000)
    craft, view = DipMarket(FM, "824", 1000, 1328, { { 1624, 8 }, { 1700, 52 } }, 1623)
    local pick = Compute(FM, env, { crafts = { craft } }, view)["824"]
    H.same({ pick.kind, pick.listAt, pick.wait }, { "craft", 1623, nil }, "Craft and sell at 16s 23c")
    -- no price at 95% of usual in the last 24h: no wait
    local r
    FM, env, r = Setup({ ["825"] = 30 }, nil, 100000)
    r.items["825"] = { d = PricedRecords(30, { { 1080, 1399 }, { 720, 1399 }, { 360, 1399 }, { 0, 1399 } }) }
    craft, view = DipMarket(FM, "825", 1000, 1328)
    pick = Compute(FM, env, { crafts = { craft } }, view)["825"]
    H.same({ pick.kind, pick.listAt }, { "craft", 1398 }, "not fresh: Craft and sell at 13s 98c")
    -- no usual price: never wait
    FM, env = Setup({ ["826"] = 30 }, nil, 100000)
    craft, view = DipMarket(FM, "826", 1000, 1328)
    craft.usual = nil
    pick = Compute(FM, env, { crafts = { craft } }, view)["826"]
    H.same({ pick.kind, pick.wait }, { "craft", nil }, "no usual price")
end)

H.test("wait: a commodity with 30% of the listed units at the dip price and a flood: 78% within 2 days, 19h", function()
    local FM, env = Setup({ ["827"] = 250 }, nil, 100000)
    Commodities(FM, { "827" })
    local craft, view = DipMarket(FM, "827", 800, 1328, { { 1399, 30 }, { 1600, 70 } })
    Hold(FM, "827", 20)
    local pick = Compute(FM, env, { crafts = { craft } }, view)["827"]
    H.same({ pick.wait.P48, pick.wait.hours, pick.wait.flood }, { 0.78, 19, true }, "the table's row")
    H.eq(pick.steps[1], WaitText(FM, pick.wait, "estimated 19h, 78% within 2 days"), "the wait step")
end)

-- FRV-344: the units of a Dip you hold wait as a Stock, wait whose Expected is the Dip's own (FM.FlipOutcome: once the
-- price is back a unit of its listing brings FLIP.BACK's share of the target after the cut, less its deposits; else 85%
-- of the price now less the deposit), so buying a Dip pick's units changes its Expected only by what they cost. A wait
-- of Picks' own (a craft's price) keeps counting the share of a listing that sells
H.test("wait: a commodity Dip's 4 units you hold: Stock, wait with the Dip pick's Expected, 31s 54c (FRV-344)", function()
    local FM, env = DipSetup()
    FM.Deposit = function(_, n) return 665 * (n or 1) end -- the Dip's 8h deposit of 6s 65c a unit
    local row, ladder = DipCommodity(FM)
    H.eq(row.expected, 3154, "the Dip pick of the 4: 31s 54c")
    Hold(FM, "107", 4)
    local out = { flips = { row } }
    local pick = Compute(FM, env, out, View({ ["107"] = { ladder = ladder, qty = 80, own = 0 } }))["107"]
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "Stock, wait, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
    H.same({ pick.held, pick.listAt, pick.invest }, { 4, 9500, 0 }, "the 4 wait at 95s, nothing bought")
    -- 4 x (0.78 x (0.98 x 95s x 0.95 - 0.4 x 6s 65c - 70s) + 0.22 x (0.85 x 70s x 0.95 - 6s 65c - 70s)) = 31s 54c
    H.eq(Raw(pick), 3154, "the Dip's own Expected")
    local sells = LineOf(pick, "Once back")
    H.eq(sells, "as a Dip's listing in the backtest: 98% of " .. Uncolored(Mo(FM, 9500))
        .. " after the cut, less 0.4 deposits per unit", "no share sold in 8h: " .. tostring(sells))
end)

-- FRV-853: a commodity's clean Dip buys two batches. What you hold of it fills them first; bought in full both wait, also
-- once the market allows one batch only (a slide since, more listings), and count as the Dip pick did
H.test("wait: a commodity's clean Dip: the units you hold fill its two batches, both wait, after a slide too (FRV-853)", function()
    local function Of(day, held)
        local FM, env = DipSetup({ tableProfitPct = 5 })
        FM.Deposit = function(_, n) return 665 * (n or 1) end
        local row, ladder = DipCommodity(FM, day)
        if held > 0 then Hold(FM, "107", held) end
        local out = { flips = { row } }
        local pick = Compute(FM, env, out, View({ ["107"] = { ladder = ladder, qty = 80, own = 0 } }))["107"]
        H.eq(pick ~= nil, true, held .. " held: a pick, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
        return pick, row, FM
    end
    -- 4 x 85s 78.5c + 4 x (0.96 x 88s 44.5c - 2s 66c) - 5g 60s = 1g 12s 13.2c once it is back, 8 x -20s 12.5c = -1g 61s if not
    local want = math.floor(0.89 * (4 * (0.98 * 9025 - 266) + 4 * (0.96 * 0.98 * 9025 - 266) - 56000)
        + 0.11 * (8 * (0.85 * 6650 - 665) - 56000) + 0.5)
    local pick, row, FM = Of(10000, 0)
    H.same({ row.units, row.batches, row.depth, row.chance, row.hours, row.expected }, { 8, 2, 72, 0.89, 9, want }, "the row: two batches")
    H.same({ FM.PickKind(pick), pick.amount, Raw(pick) }, { "flip", 8, want }, "the pick buys both")
    pick = Of(10000, 5)
    H.same({ pick.flipKind, pick.held, pick.amount, pick.listUnits }, { "dip", 5, 3, 8 }, "5 held: the 3 its two batches still have room for")
    H.eq(NoteWith(pick, "The buy is "):find("The buy is 3, at most two batches: a short wait and no slide before it.", 1, true), 1, "its amount line")
    pick = Of(10000, 8)
    H.same({ FM.PickKind(pick), pick.held, pick.invest, Raw(pick) }, { "swait", 8, 0, want }, "8 held: they wait, with the pick's Expected")
    H.eq(LineOf(pick, "Once back"), "as a Dip's listing in the backtest: 98% of " .. Uncolored(Mo(FM, 9500))
        .. " after the cut, less 0.4 deposits per unit; the units over one batch (4) at 96% of that", "its Once back line")
    -- after a slide the Dip buys one batch: 3 held leave room for one more, 4 are it, and 8 bought before wait all
    pick = Of(9400, 3)
    H.same({ pick.flipKind, pick.held, pick.amount }, { "dip", 3, 1 }, "3 held after a slide: one more")
    pick = Of(9400, 4)
    H.same({ FM.PickKind(pick), pick.held, pick.invest, Raw(pick) }, { "swait", 4, 0, 3154 }, "4 held after a slide")
    H.eq(LineOf(pick, "Once back"):find("over one batch", 1, true), nil, "one batch: nothing counts at 96%")
    pick = Of(9400, 8)
    H.same({ FM.PickKind(pick), pick.held, pick.invest }, { "swait", 8, 0 }, "8 held after a slide: all of them wait")
    H.eq(Raw(pick), math.floor(0.78 * (4 * (0.98 * 9025 - 266) + 4 * (0.96 * 0.98 * 9025 - 266) - 56000)
        + 0.22 * (8 * (0.85 * 6650 - 665) - 56000) + 0.5), "by the chances after a slide")
end)

-- FRV-1235: a clean Dip whose second batch takes it under the Profit minimum, or adds nothing to its Expected, buys one batch: it never
-- leaves Picks for its second. 60 at `price`, usual 2g, 300 buyers a day, no slide: a batch is 6; at 1g 44s two are expected to
-- earn 1g 40s 07c, 8.1% of their gold, one 87s 23c, 10.1% (flip_cases.txt, dear_commodity_second_batch_adds)
H.test("flip picks: a clean Dip buys one batch where two are under the Profit minimum or earn no more (FRV-1235)", function()
    local function Of(pct, held, ladder, gold)
        local FM, env = Setup({ ["107"] = 27 }, { tableProfitPct = pct }, gold or 2000000)
        FM.ItemStacks = function(key) return key == "107" end
        FM.FilterSet("picks").noDip = false
        FM.Deposit = function(_, n) return 1330 * (n or 1) end
        ladder = ladder or { { 14400, 60 - held }, { 20000, 100 } }
        local st = { commodity = true, u72 = 20000, buyers = 300, listed72 = 160, swing = 0.3, fresh = true, conf = 0.8, med24 = 20000, dep8 = 1330 }
        local row = FM.FlipRule(ladder, st)
        row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "107", st, row.U, 160 - held, 0, 50
        if held > 0 then Hold(FM, "107", held) end
        local out = { flips = { row } }
        local pick = Compute(FM, env, out, View({ ["107"] = { ladder = ladder, qty = 160 - held, own = 0 } }))["107"]
        -- the plan held and read again after something of yours changed (FM.LightPass): the pick with its own number
        local function Again(change)
            local pin, again, ready = FM.PlanPin(pick, 1, env.clock), { flips = { row } }, false
            if change then change(pin) end
            FM.ComputePicks(again, { view = View({ ["107"] = { ladder = ladder, qty = 160 - held, own = 0 } }), sources = { profs = {} },
                now = env.clock, nowMinutes = NOW_MINUTES, set = { pin }, dynamic = false, slots = out.pickSlots, minSlots = out.pickMinSlots,
                formula = out.pickFormula, light = { only = {}, stock = {}, after = {}, share = out.pickShare, places = out.pickPlaces,
                    changed = {}, beats = 1 } }, function() ready = true end)
            env.FlushTimers()
            H.eq(ready, true, "read again")
            return again.picks[1]
        end
        return pick, FM, Uncolored(tostring(out.pickWhy and out.pickWhy["107"])), row, Again
    end
    local ONE = "one batch: with a second one it would be under your minimum profit."
    local pick, FM, why, row = Of(8, 0)
    H.same({ row.batches, pick and pick.amount }, { 2, 12 }, "at least 8%: both batches, not " .. why)
    pick, FM, why = Of(10, 0)
    H.same({ pick and pick.flipKind, pick and pick.amount, pick and Raw(pick) }, { "dip", 6, 8723 }, "at least 10%: one, not " .. why)
    H.eq(NoteWith(pick, "The buy is "):find("The buy is 6, one batch: with a second one it would be under your minimum profit. Under your "
        .. "price stay 54 of others", 1, true), 1, "its amount line: " .. NoteWith(pick, "The buy is "))
    -- an AH search that counts the others again writes the line anew
    FM.SetPickDepth(pick, 50, FM.Now())
    H.eq(NoteWith(pick, "The buy is "):find("one batch: with a second one it would be under your minimum profit. Under your price stay 50", 1, true) ~= nil,
        true, "and after a search")
    -- FRV-1347: the 60 lie right under the 2g, more than one listing sells: read again with its own number, or with yours, the Dip is no
    -- Underpriced flip of 60 that the number is too small for
    local clean, _, _, _, Once = Of(8, 0)
    for what, change in pairs({ ["a held plan"] = false, ["your number"] = function(pin) pin.pin = nil end }) do
        local read = Once(change or nil)
        H.same({ read and read.flipKind, read and read.amount, read and Raw(read) }, { "dip", 12, Raw(clean) }, what .. ": the Dip of 12 stays")
    end
    local few = Once(function(pin) pin.pin, pin.n = nil, 4 end)
    H.same({ few and few.flipKind, few and few.amount }, { "dip", 4 }, "your 4: a Dip of 4")
    -- a held plan read again keeps the pick and why it is one batch, twice over; with more units than that batch it is no longer so
    local between = { { 14400, 60 }, { 16000, 20 }, { 20000, 100 } }
    local two, _, _, _, Twice = Of(8, 0, between)
    H.eq(NoteWith(two, "The buy is "):find("The buy is 12, two batches", 1, true), 1, "two batches")
    H.eq(NoteWith(Twice(), "The buy is "):find("The buy is 12, two batches", 1, true), 1, "and read again")
    local one, _, _, _, Again = Of(10, 0, between)
    local again = Again()
    H.same({ again.amount, Raw(again) }, { 6, Raw(one) }, "read again: the same pick")
    H.eq(NoteWith(again, "The buy is "), NoteWith(one, "The buy is "), "its line stays")
    H.eq(NoteWith(again, "The buy is "):find("The buy is 6, " .. ONE, 1, true), 1, "why it is one: " .. NoteWith(again, "The buy is "))
    H.same(again.dipOne, { why = "minimum", batch = 6 }, "and the next time")
    again = Again(function(pin) pin.n = 9 end)
    H.eq(NoteWith(again, "The buy is "):find(ONE, 1, true), nil, "9 are more than one batch: " .. NoteWith(again, "The buy is "))
    -- your number says so itself; "Reset total amount" finds the reason on the pick
    again = Again(function(pin) pin.pin, pin.n = nil, 4 end)
    H.eq(NoteWith(again, "The number you set "), "The number you set decides the buy: 4", "your number")
    H.same(again.dipOne, { why = "minimum", batch = 6 }, "the plan's reason stays on it")
    pick, FM, why = Of(12, 0)
    H.eq(pick, nil, "at least 12%: none")
    H.eq(why:find("(8.1%)", 1, true) ~= nil, true, "the reason of its two batches: " .. why)
    -- what you hold of it: the batch is full, or over one: it waits, nothing is bought
    for _, held in ipairs({ 6, 8 }) do
        pick, FM, why = Of(10, held)
        H.same({ pick and FM.PickKind(pick), pick and pick.held, pick and pick.invest }, { "swait", held, 0 }, held .. " held: they wait, not " .. why)
    end
    pick, FM, why = Of(10, 2)
    H.same({ pick and pick.held, pick and pick.amount }, { 2, 4 }, "2 held: 4 more make the one batch, not " .. why)
    -- at 1g 64s the second adds nothing to its Expected: the rule itself says one (commodity_shallow_dip_lot_5_to_10g)
    pick, FM, why, row = Of(0, 0, { { 16400, 10 }, { 16600, 40 }, { 20000, 100 } }, 500000)
    H.same({ row.batches, row.expected, pick and pick.amount }, { 1, 965, 6 }, "the rule's one batch, not " .. why)
    H.eq(NoteWith(pick, "The buy is "):find("The buy is 6, one batch: a second one would not add to its expected profit.", 1, true), 1,
        "its amount line")
end)

-- FRV-1347, review round 1: an Underpriced pick of 4 in a held plan, then 12 at its price (more than one listing sells: a Dip). The plan's
-- own number is none of yours, so Exclude dip flips, on by default, ends the pick; a number of yours keeps the Dip. Round 2: the same for
-- the plan's own total of an accepted pick ("Reset total amount", FM.RemakeFrozen), also once your number had made it a Dip
H.test("flip picks: a held plan's Underpriced flip becomes no Dip while dip flips are excluded (FRV-1347)", function()
    local function Again(noDip, yours)
        local FM, env = Setup({ ["810"] = 27 }, { tableProfitPct = 5 }, 1000000)
        FM.ItemStacks = function() return false end
        FM.FilterSet("picks").noDip = noDip
        FM.Deposit = function(_, n) return 400 * (n or 1) end
        local st = { commodity = false, u72 = 10000, buyers = 30, listed72 = 30, swing = 0.3, fresh = true, conf = 0.8, med24 = 10000, dep8 = 400 }
        local function Read(cheap)
            local ladder = { { 7000, cheap }, { 10000, 20 } }
            local row = FM.FlipRule(ladder, st)
            row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "810", st, row.U, cheap + 20, 0, 5
            return row, View({ ["810"] = { ladder = ladder, qty = cheap + 20, own = 0 } })
        end
        local row, view = Read(4)
        local out = { flips = { row } }
        local pick = Compute(FM, env, out, view)["810"]
        H.same({ pick and pick.flipKind, pick and pick.amount }, { "under", 4 }, "the plan's pick, not "
            .. tostring(out.pickWhy and out.pickWhy["810"]))
        local pin, again, ready = FM.PlanPin(pick, 1, env.clock), nil, false
        if yours then pin.pin = nil end
        row, view = Read(12)
        again = { flips = { row } }
        FM.ComputePicks(again, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, set = { pin },
            dynamic = false, slots = out.pickSlots, minSlots = out.pickMinSlots, formula = out.pickFormula, light = { only = {}, stock = {},
                after = {}, share = out.pickShare, places = out.pickPlaces, changed = {}, beats = 1 } }, function() ready = true end)
        env.FlushTimers()
        H.eq(ready, true, "read again")
        local read = again.picks[1]
        local function Total(of, n, own)
            return FM.RemakeFrozen(again, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, of, 0, n, nil, own)
        end
        return read and read.flipKind, read and read.amount, tostring((again.pickSetDropped or {})["810"]), Total, pick
    end
    local kind, n, why = Again(true)
    H.same({ kind, n }, {}, "excluded: no Dip")
    H.eq(why:find("dip flips are off (Exclude dip flips)", 1, true) ~= nil, true, "its reason: " .. why)
    local function Three(a, b, c) return { a, b, c } end
    H.same(Three(Again(true, true)), { "dip", 4, "nil" }, "your number keeps it")
    H.same(Three(Again(false)), { "dip", 4, "nil" }, "not excluded: a Dip of 4")
    local _, _, _, Total, pick = Again(true)
    local all, three = Total(pick, 12), Total(pick, 3)
    H.same({ all and all.flipKind, all and all.amount }, { "under", 12 }, "accepted, your 12: every cheap one")
    H.same({ three and three.flipKind, three and three.amount, three and three.amountSet }, { "dip", 3, true }, "your 3: a Dip")
    for what, old in pairs({ ["the plan's pick"] = pick, ["your 12"] = all, ["your Dip of 3"] = three }) do
        local own, reason = Total(old, 4, true)
        H.same({ own or false, reason }, { false, "dip flips are off (Exclude dip flips)" }, "reset from " .. what)
    end
    _, _, _, Total, pick = Again(false)
    local own = Total(pick, 4, true)
    H.same({ own and own.flipKind, own and own.amount, own and own.amountSet }, { "dip", 4 }, "not excluded: reset to a Dip of 4")
end)

-- Review round 1 of FRV-852's pull request: units of a Dip you hold buy nothing, so every unit of others under the target is
-- before them. 93 at 70s, usual 1g, 300 buyers a day, no slide: the Dip buys 12 and waits behind 81 (6.5 hours of buyers:
-- 89%, 9 hours). Once they are bought the 81 are still there; less the 12 the rule would buy again they were 69 (5.5 hours:
-- 97%, 6 hours)
H.test("wait: a Dip's units you hold wait behind every unit of others under the target (FRV-852)", function()
    local FM, env = DipSetup({ tableProfitPct = 5 })
    FM.Deposit = function(_, n) return 665 * (n or 1) end
    local function Row(n)
        local ladder = { { 7000, n }, { 10000, 100 } }
        local st = { commodity = true, u72 = 10000, buyers = 300, listed72 = 193, swing = 0.3, fresh = true, conf = 0.8, med24 = 10000, dep8 = 665 }
        local row = FM.FlipRule(ladder, st)
        row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "107", st, row.U, n + 100, 0, 50
        return row, ladder
    end
    local bought = Row(93)
    H.same({ bought.units, bought.depth, bought.chance, bought.hours }, { 12, 81, 0.89, 9 }, "the Dip before its buy")
    local row, ladder = Row(81)
    H.same({ row.units, row.depth, row.chance, row.hours }, { 12, 69, 0.97, 6 }, "the row once the 12 are bought: 12 more")
    Hold(FM, "107", 12)
    local out = { flips = { row } }
    local pick = Compute(FM, env, out, View({ ["107"] = { ladder = ladder, qty = 181, own = 0 } }))["107"]
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "Stock, wait, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
    H.same({ pick.held, pick.invest, pick.wait.P48, pick.wait.hours }, { 12, 0, 0.89, 9 }, "behind the 81: 89%, 9 hours")
    H.eq(Raw(pick), bought.expected, "the Expected of the Dip pick that bought them")
end)

H.test("wait: an item Dip's 18 units you hold: Stock, wait with the Dip's own Expected (FRV-344)", function()
    local FM, env = Setup({ ["810"] = 27 }, nil, 1000000)
    FM.ItemStacks = function() return false end
    FM.FilterSet("picks").noDip = false
    FM.Deposit = function(_, n) return 400 * (n or 1) end
    -- 3 at 60s and 40 at 65s, usual 1g: a Dip of one listing (18), 25 of others under its 95s target (the near cell, 95%)
    local st = { u72 = 10000, buyers = 108, listed72 = 43, swing = 0.3, fresh = true, conf = 0.8, floor = 100 }
    local ladder = { { 6000, 3 }, { 6500, 40 } }
    local row = FM.FlipRule(ladder, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "810", st, row.U, 43, 0, 20
    H.same({ row.kind, row.units, row.rp, row.p48 }, { "dip", 18, 6000, 0.95 }, "the row")
    Hold(FM, "810", 18)
    local out = { flips = { row } }
    local pick = Compute(FM, env, out, View({ ["810"] = { ladder = ladder, qty = 43, own = 0 } }))["810"]
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "Stock, wait, not " .. tostring(out.pickWhy and out.pickWhy["810"]))
    -- 18 x (0.95 x (0.94 x 95s x 0.95 - 0.9 x 4s - 60s) + 0.05 x (0.85 x 60s x 0.95 - 4s - 60s)) = 3g 49s 12c (FRV-375;
    -- by FRV-341's 0.90 and 1.1 2g 73s 71c; by the share of 1.96: 18 x (0.75 x (0.95 x 95s + 0.05 x 0.85 x 60s) x 0.95
    -- - 0.75 x 60s - 0.25 x 4s) = 3g 62s 05c)
    H.eq(Raw(pick), math.floor(18 * (0.95 * (0.94 * 9500 * 0.95 - 0.9 * 400 - 6000) + 0.05 * (0.85 * 6000 * 0.95 - 400 - 6000)) + 0.5),
        "the Dip's own Expected")
    H.eq(Raw(pick), 34912, "3g 49s 12c")
    H.eq(LineOf(pick, "Once back"):find("as a Dip's listing in the backtest: 94% of ", 1, true) == 1, true,
        "an item's share of the target")
end)

-- FRV-375: a commodity's shallow Dip has its own pair (FLIP.BACK.shallow: 100% of the target, 0.3 deposits): its units
-- you hold count by it too. 10 at 82s, 40 at 85s (over the 84% it buys up to) and 100 at 1g, usual 1g, 300
-- buyers a day, the day before at 1g: a shallow Dip of the 10 at 82s, up to two listings of 6, behind 40 of others (97%, 4 hours)
H.test("wait: a commodity shallow Dip's 12 units you hold: Stock, wait with the shallow Dip's own pair (FRV-375)", function()
    local FM, env = DipSetup()
    FM.Deposit = function(_, n) return 665 * (n or 1) end
    local ladder = { { 8200, 10 }, { 8500, 40 }, { 10000, 100 } }
    local st = { commodity = true, u72 = 10000, buyers = 300, listed72 = 150, swing = 0.3, fresh = true, conf = 0.8, med24 = 10000, dep8 = 665 }
    local row = FM.FlipRule(ladder, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "107", st, row.U, 150, 0, 50
    H.same({ row.kind, row.shallow, row.units, row.p48, row.expected }, { "dip", true, 10, 0.97, 3994 }, "the row: 39s 94c")
    Hold(FM, "107", 12) -- (two batches: with 10 its two listings have room for 2 more)
    local out = { flips = { row } }
    local pick = Compute(FM, env, out, View({ ["107"] = { ladder = ladder, qty = 150, own = 0 } }))["107"]
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "Stock, wait, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
    -- 0.97 x (6 x (1.00 x 95s x 0.95 - 0.3 x 6s 65c) + 6 x (0.96 x 95s x 0.95 - 0.3 x 6s 65c) - 9g 84s) + 0.03 x (12 x
    -- (0.85 x 82s x 0.95 - 6s 65c) - 9g 84s) = 43s 72c
    H.eq(Raw(pick), 4372, "the shallow Dip's own Expected")
    H.eq(LineOf(pick, "Once back"), "as a Dip's listing in the backtest: 100% of " .. Uncolored(Mo(FM, 9500))
        .. " after the cut, less 0.3 deposits per unit; the units over one batch (6) at 96% of that", "its pair")
end)

-- Review round 1 of FRV-375's pull request: the plan's shallow Dip pick is remembered with its flag (R.dipWaits' s), so
-- the units bought for it keep the shallow Dip's pair once the item leaves the Flip tab (FRV-248's Stock, wait); an
-- entry saved before 1.110 has none and counts by the commodity's
H.test("wait: units bought for a commodity's shallow Dip pick keep its pair after the item leaves the Flip tab (FRV-375)", function()
    local FM, env = DipSetup({ tableProfitPct = 5 })
    FM.Deposit = function(_, n) return 665 * (n or 1) end
    local ladder = { { 8200, 10 }, { 8300, 40 }, { 10000, 100 } }
    local st = { commodity = true, u72 = 10000, buyers = 300, listed72 = 150, swing = 0.3, fresh = true, conf = 0.8, med24 = 10000, dep8 = 665 }
    local row = FM.FlipRule(ladder, st)
    row.key, row.st, row.usual, row.qty, row.own, row.sold12 = "107", st, row.U, 150, 0, 50
    local out = { flips = { row } }
    local pick = Compute(FM, env, out, View({ ["107"] = { ladder = ladder, qty = 150, own = 0 } }))["107"]
    H.same({ pick and pick.flipKind, pick and pick.shallow }, { "dip", true },
        "the shallow Dip pick, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
    local id = "107@" .. FM.PlayerName()
    local e = FM.R().dipWaits and FM.R().dipWaits[id]
    H.same({ e and e.z, e and e.s, e and e.h, e and e.p }, { 9500, true, 4, 0.97 }, "remembered with its flag, its hours and its chance")
    -- its 6 bought at 82s; the next scan has the price at 90% of usual, so the item is no Flip row
    Hold(FM, "107", 6)
    local boughtAt = env.clock + 10
    env.clock = env.clock + 60
    FM.BoughtSince = function(key, since) return key == "107" and since <= boughtAt and 6 or 0 end
    FM.PaidBasis = function(key, n) if key == "107" then return n, n * 8200 end return 0, 0 end
    local after = View({ ["107"] = { ladder = { { 9000, 50 }, { 10000, 100 } }, qty = 150, own = 0 } })
    out = { flips = {} }
    pick = Compute(FM, env, out, after)["107"]
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "Stock, wait, not " .. tostring(out.pickWhy and out.pickWhy["107"]))
    H.eq(LineOf(pick, "Once back"), "as a Dip's listing in the backtest: 100% of " .. Uncolored(Mo(FM, 9500))
        .. " after the cut, less 0.3 deposits per unit; the units over one batch (2) at 96% of that", "the shallow Dip's pair")
    -- two batches of them wait (FRV-853; one by its records now, 36 buyers of 8h: 2): 0.97 x (2 x (1.00 x 95s x 0.95 - 0.3 x
    -- 6s 65c - 82s) + 2 x (0.96 x 95s x 0.95 - 0.3 x 6s 65c - 82s)) + 0.03 x 4 x (0.85 x 90s x 0.95 - 6s 65c - 82s) = 15s 35c
    H.same({ pick.held, Raw(pick) }, { 4, 1535 }, "4 units' Expected, 15s 35c")
    -- an entry saved before 1.110 has no flag: by the commodity's 0.98 and 0.4 the same units expect 5s 91c (the gap the
    -- flag closes)
    FM.R().dipWaits[id].s = nil
    out = { flips = {} }
    pick = Compute(FM, env, out, after)["107"]
    H.same({ pick and pick.held, pick and Raw(pick) }, { 4, 591 }, "not " .. tostring(out.pickWhy and out.pickWhy["107"]))
end)

H.test("wait: a craft's Stock, wait (no Dip) still counts the share of a listing that sells (FRV-344)", function()
    local FM, env = Setup({ ["820"] = 30 }, nil, 100000)
    local craft, view = DipMarket(FM, "820", 1357, 1328)
    Hold(FM, "820", 20)
    local pick = Compute(FM, env, { crafts = { craft } }, view)["820"]
    H.same({ FM.PickKind(pick), pick.wait.dip }, { "swait", nil }, "Picks' own wait")
    -- 20 x (q x (0.84 x 17s 52c + 0.16 x 0.85 x 13s 99c) x 0.95 - q x paid - (1 - q) x 50c), q the share of the 20
    -- for the 40 buyers of 8h at the target 17s 52c against the usual 18s 45c (FRV-441: 83%)
    local q, paid = 0.9 / (1 + 0.5 / 2.5) * (1845 / 1752) ^ 2, pick.unitCost
    H.eq(Raw(pick), math.floor(20 * (q * (0.84 * 1752 + 0.16 * 0.85 * 1399) * 0.95 - q * paid - (1 - q) * 50) + 0.5),
        "the share's Expected")
    H.same({ LineOf(pick, "Once back"), ConfidenceOf(pick) }, { nil, "70%: 84% that the price comes back, then 83% at 17s 52c for 8h" }, "no backtest's line: the Confidence of its listing")
end)

H.test("wait: it ends a day after the price was last at 95% of usual, then the pick is judged at the price now", function()
    -- the last record at 1g is 23h20m old: waiting holds for 40 more minutes
    local function Run(cost, later)
        local FM, env, r = Setup({ ["828"] = 30 }, nil, 100000)
        r.items["828"] = { d = PricedRecords(30, { { 1400, 10000 }, { 1000, 1399 }, { 500, 1399 }, { 0, 1399 } }) }
        local craft, view = DipMarket(FM, "828", cost, 1328)
        Hold(FM, "828", 20)
        local minutes = NOW_MINUTES + (later or 0)
        env.clock = FM.EPOCH + minutes * 60
        local out, done = { crafts = { craft } }, false
        FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = minutes },
            function() done = true end)
        env.FlushTimers()
        H.eq(done, true, "the pass finished")
        for _, p in ipairs(out.picks) do if p.key == "828" then return p, out, FM end end
        return nil, out, FM
    end
    local pick, _, FM = Run(1357)
    H.eq(pick.wait.freshUntil, FM.EPOCH + (NOW_MINUTES + 40) * 60, "until 40 minutes from now")
    H.eq(pick.steps[1]:find("waits until " .. os.date("%H:%M", pick.wait.freshUntil), 1, true) ~= nil, true, pick.steps[1])
    local why
    for _, l in ipairs(pick.reasons) do
        if l[1] == "n" and l[2]:find("^Waits until ") then why = l[2] end
    end
    H.eq(why ~= nil, true, "the tooltip says until when it waits")
    -- 40 minutes later the dip is a day old: judged at 13s 98c, under what the units cost (13s 57c): no pick
    local out
    pick, out = Run(1357, 40)
    H.eq(pick, nil, "no pick while the price is under the units' cost")
    H.eq(out.pickWhy["828"], "under your minimum profit per item, 10% = " .. Mo(FM, 136), "the reason: 10% of 13s 57c")
    -- units that cost 10s: a Stock pick at the price now
    pick = Run(1000, 40)
    H.same({ pick.kind, pick.wait, pick.listAt }, { "stock", nil, 1398 }, "Stock at 13s 98c")
end)

---------------------------------------------------------------- no factors beside the Confidence (FRV-1022)
-- Rule: a scarce material, days of stock of others, a price that swung and a first batch change nothing of a pick's Confidence
-- by themselves, and no line of its tooltip names them

H.test("confidence: scarce materials, days of stock and a swing are no factors of their own any more", function()
    local function Pick(key, buyers, view, change)
        local FM, env = Setup({ [key] = buyers })
        H.ListsAtRow(FM, 0.8)
        local craft = Craft(key, 400)
        if change then change(craft) end
        local out = { crafts = { craft } }
        local pick = Compute(FM, env, out, view)[key]
        H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy[key]))
        for _, text in ipairs({ "few ", "days of stock", "price swung", "not sold by you yet", "little price history" }) do
            H.eq(NoteWith(pick, text), nil, key .. ": no note " .. text)
        end
        return pick.conf
    end
    H.eq(Pick("840", 27), 0.8, "the share of its listing")
    -- 8 of the material within 5% of its cheapest price
    H.eq(Pick("841", 27, View({ ["900"] = { ladder = { { 1000, 8 }, { 2000, 100000 } }, qty = 100008, own = 0 } })), 0.8, "a scarce material")
    -- 8 buyers a day and 50 listed by others: 6 days of stock
    H.eq(Pick("842", 2), 0.8, "days of stock")
    H.eq(Pick("843", 27, nil, function(craft) craft.avgN, craft.rawMin, craft.rawMax = 5, 8000, 12000 end), 0.8, "a 40% swing")
end)

---------------------------------------------------------------- the order and the plan log (FRV-103)

H.test("order: the plan takes the best score per gold, a cheap pick counts as needing a quarter of one share", function()
    -- 1000g across 12: one share 75g. A earns 50s a unit on 8g of materials (score about 7g 9s, invest 72g); B earns
    -- 45s a unit on 50s (score about 2g 36s, invest 5g counted as 18g 75s): B first although A's score is higher
    local FM, env = Setup({ ["830"] = 5, ["831"] = 5 }, { tableInvestPicks = 12 }, 10000000)
    FM.Deposit = function() return 1 end
    local a = Craft("830", 400, 1, 100000)
    a.cost, a.parts[1].unit, a.profit = 80000, 80000, 15000
    a.parts[1].key = "940"
    local b = Craft("831", 400, 1, 10000)
    b.cost, b.parts[1].unit, b.profit = 5000, 5000, 4500
    local view = View({ ["940"] = { ladder = { { 80000, 1000 } }, qty = 1000, own = 0 },
        ["900"] = { ladder = { { 5000, 100000 } }, qty = 100000, own = 0 } })
    local picks = Compute(FM, env, { crafts = { a, b } }, view)
    H.eq(picks["830"].score > picks["831"].score, true, "A has the higher score")
    H.same({ picks["831"].rank, picks["830"].rank }, { 1, 2 }, "B first")
end)

H.test("plan log: a plan's picks are logged, the same plan again after an hour, lines older than 14 days go", function()
    local FM, env, r = Setup({ ["100"] = 27 })
    local function Run(later)
        local minutes = NOW_MINUTES + (later or 0)
        env.clock = FM.EPOCH + minutes * 60
        local done = false
        FM.ComputePicks({ crafts = { Craft("100", 43) } }, { view = View(), sources = { profs = {} }, now = env.clock,
            nowMinutes = minutes }, function() done = true end)
        env.FlushTimers()
        H.eq(done, true, "the pass finished")
    end
    Run()
    H.eq(#r.plans, 1, "one pick logged")
    local f = FM.Split(r.plans[1], ",")
    H.same({ FM.Dec(f[1]), f[2], f[3], f[4], f[5], f[9], f[10] }, { NOW_MINUTES, FM.PlayerName(), "100", "craft", "11", "1", "" },
        "time, character, item, kind, batch, rank, in the plan")
    H.eq(tonumber(f[8]), 80, "its Confidence in %")
    Run(30)
    H.eq(#r.plans, 1, "the same plan within the hour: not again")
    table.insert(r.plans, 1, table.concat({ B(NOW_MINUTES - 15 * 1440), "Tester", "100", "craft", "5", "0", "0", "70", "1", "" }, ","))
    Run(61)
    H.eq(#r.plans, 2, "logged again after the hour, the line of 15 days ago gone")
    H.eq(FM.Dec(FM.Split(r.plans[1], ",")[1]), NOW_MINUTES, "the oldest line left is the first plan's")
end)

-- FRV-891. Rule: the plan a character logged last counts over a /reload and a login too (it is saved with the realm's data),
-- each character's own; a plan that changed is logged at once, the same one after an hour; the line of a pick made again
-- alone (FM.RemakePick) does not count as the plan logged last
local function Copied(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copied(x) end
    return out
end

-- A session on this saved data (nil: a new player's), as this character (nil: the test's own)
local function LogSession(saved, name)
    local FM, env, r = Setup({ ["100"] = 27 }, nil, nil, nil, nil, saved and Copied(saved))
    if name then FM.PlayerName = function() return name end end
    -- a plan so many minutes after the first one, its craft with so many circulating a day (nil: 43); the lines logged by it
    local function Run(later, circulate)
        local before = #(r.plans or {})
        env.clock = FM.EPOCH + (NOW_MINUTES + later) * 60
        local out = { crafts = { Craft("100", circulate or 43) } }
        local done = false
        FM.ComputePicks(out, { view = View(), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES + later,
            set = FM.SetPickList() }, function() done = true end)
        env.FlushTimers()
        H.eq(done, true, "the pass finished")
        return #r.plans - before, out
    end
    return Run, env, FM, r
end

H.test("plan log: the same plan again after a /reload is logged only after an hour, another plan at once (FRV-891)", function()
    local Run, env = LogSession()
    H.eq(Run(0), 1, "the first session's plan")
    for i = 1, 3 do
        Run, env = LogSession(env.ForeverMarketDB)
        H.eq(Run(i * 10), 0, "the same plan after /reload " .. i)
    end
    Run = LogSession(env.ForeverMarketDB)
    H.eq(Run(40, 20), 1, "a different plan after a /reload: at once")
    Run, env = LogSession(env.ForeverMarketDB)
    H.eq(Run(61), 1, "the same plan more than an hour after its lines: logged")
    H.eq(Run(90), 0, "and its hour starts again")
end)

H.test("plan log: each character's last plan is its own, over a change of the character too (FRV-891)", function()
    local Run, env = LogSession(nil, "Anna")
    H.eq(Run(0), 1, "Anna's plan")
    local Bert, env2 = LogSession(env.ForeverMarketDB, "Bert")
    H.eq(Bert(5), 1, "the same picks as Bert's plan")
    local r
    Run, env, _, r = LogSession(env2.ForeverMarketDB, "Anna")
    H.eq(Run(10), 0, "Anna again, the same plan")
    H.eq(Run(70, 20), 1, "a new one after the hour")
    H.same({ r.planLast.Anna ~= nil, r.planLast.Bert }, { true, nil }, "an entry is kept for its hour")
    -- a clock behind the entry's (another PC, a wrong clock) and broken data are no plan logged last
    Run, env = LogSession(env.ForeverMarketDB, "Anna")
    H.eq(Run(30, 20), 1, "an entry of the future")
    for _, broken in ipairs({ "x", { Anna = 5 }, { Anna = { sig = 1, at = "y" } }, { [3] = {} } }) do
        Run, env, _, r = LogSession(env.ForeverMarketDB, "Anna")
        r.planLast = broken
        H.eq(Run(31, 20), 1, "broken: logged")
        H.eq(type(r.planLast.Anna.at), "number", "and mended")
    end
end)

H.test("plan log: a pick made again for an amount of yours does not make the plan before it count as new (FRV-891)", function()
    local Run, env, FM, r = LogSession()
    local lines, out = Run(0)
    H.eq(lines, 1, "the plan's pick")
    out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
    r.last, FM.trade, FM.sources = { t = env.clock, fp = {} }, out, { profs = {} }
    local replan = FM.ReplanPicks
    FM.ReplanPicks = function(edited, shown, extra, place) return replan(edited, shown or View(), extra, place) end
    local function Set(n)
        local before = #r.plans
        H.eq(FM.SetPickAmount("100", n), true, "set to " .. tostring(n))
        env.FlushTimers()
        return #r.plans - before
    end
    H.eq(Set(5), 1, "your 5: its own line")
    H.eq(FM.Split(r.plans[#r.plans], ",")[10], "e", "marked as yours")
    Set(nil)
    H.eq(Run(10), 0, "your number taken away: the plan logged 10 minutes ago")
    Run = LogSession(env.ForeverMarketDB)
    H.eq(Run(20), 0, "after a /reload too")
end)

-- FRV-44: what Shift-click and the row menu send to the sniper. Rule: every AH purchase of the plan with its planned
-- units and its highest AH price, the units the steps line names; a material bought at a vendor never goes to it
H.test("picks: the sniper gets the plan's AH purchases with their units, never its vendor purchases", function()
    local FM, env = Setup({ ["600"] = 27 })
    FM.VendorUnit = function(key) if key == "901" then return 300, { where = "Drac Roughcut, Elwynn" } end end
    local craft = Craft("600", 43)
    craft.parts[2] = { key = "901", n = 1, unit = 300, src = "vendor" } -- cheaper at the vendor than on the AH
    local picks = Compute(FM, env, { crafts = { craft } })
    local pick = picks["600"]
    H.eq(HasStep(pick, "make 11"), true, "make 11, as the room allows")
    H.same(pick.buys, { { key = "900", ah = 11, top = 1000 } }, "only the AH material, 11 up to 10s")
    H.eq(pick.mainKey, "900", "the window opens on it")
end)

-- FRV-78: a material you can craft is bought or crafted run by run, whichever is cheaper for those units.
-- Rule: one craft run of the material (its materials from what is left of their ladders) against buying the units
-- it gives next on the AH, by the table's rule FM.CraftBeatsBuying (FRV-69: buy when (buying - crafting) / crafting
-- is at most the allowance = seconds of crafting per unit x tableTimePct %; no cast time known: the cheaper route).
-- A material it buys says why in its line: what crafting those units would cost (and, when buying is dearer, by how
-- much and the time it saves), or why it cannot be crafted; one it crafts says how much dearer buying would be.
-- The market of these tests: Salt (912) at a vendor for 45c; a Cured Hide is 1 Hide + 3 Salt.
local FM_Money
local function Money(copper) return FM_Money(copper) end

local function SaltAtVendor(FM)
    FM.VendorUnit = function(key) if key == "912" then return 45, { where = "Drac Roughcut, Elwynn" } end end
end

-- A craft that sells at 1g and needs 2 of one intermediate per craft
local function IntermediateCraft(key, part)
    local craft = Craft(key, 60) -- C/24h 60: room for 15
    craft.parts = { part }
    return craft
end

-- Money as a tooltip line shows it once its colors are gone
local function Coins(copper) return Uncolored(FM_Money(copper)) end

-- The tooltip's material line of a key (FRV-68: the Materials section of ui/RowTips.lua, written from pick.mats):
-- where its units come from (of the grey line under it) and what is still to do about it, then each other note after " | ";
-- nil when the section has no line for it. Every text measures 0 here, so each pad (a texture) splits the cells: name, has
-- and needs, price, what to do
local function MaterialLine(FM, pick, key)
    FM.MoneyShort = FM.FormatMoney
    FM.TipTextWidth = function() return 0 end
    local lines = {}
    FM.TipMaterials({ AddLine = function(_, text) lines[#lines + 1] = text end }, pick.row, pick)
    local function CellsOf(text)
        local cells = {}
        for cell in Uncolored(text):gsub("|T.-|t", "\t"):gmatch("[^\t]+") do cells[#cells + 1] = cell end
        return cells
    end
    local name = FM.GetName(key)
    for i, text in ipairs(lines) do
        local cells = CellsOf(text)
        if cells[3] and cells[1] == name then
            local out = { cells[4] and cells[4]:gsub(", enough for %d+$", "") or "" }
            for k = i + 1, #lines do
                local note = CellsOf(lines[k])
                if #note ~= 1 then break end
                if k == i + 1 then
                    local from = note[1]:match("; (your .*)$") or note[1]:match("; (none of .*)$") or note[1]:match("; (from .*)$")
                    if from then out[1] = from .. (out[1] ~= "" and ", " .. out[1] or "") end
                else
                    out[#out + 1] = note[1]
                end
            end
            return table.concat(out, " | ")
        end
    end
    return nil
end

H.test("picks: a craftable material the table buys is bought while the AH is cheaper, then crafted", function()
    local FM, env = Setup({ ["700"] = 27 })
    FM_Money = FM.FormatMoney
    SaltAtVendor(FM)
    -- the table bought it (a batch of 5 crafts gets the 10 cheap units at 13s); crafting one costs 13s 42c + 3 x 45c
    local craft = IntermediateCraft("700", { key = "910", n = 2, unit = 1300, src = "ah",
        craftAlt = { unit = 1477, src = "craft", makes = 1, parts = {
            { key = "911", n = 1, unit = 1342, src = "ah" }, { key = "912", n = 3, unit = 45, src = "vendor" } } } })
    local view = View({ ["910"] = { ladder = { { 1300, 10 }, { 1766, 100 } }, qty = 110, own = 0 },
        ["911"] = { ladder = { { 1342, 1000 } }, qty = 1000, own = 0 } })
    local pick = Compute(FM, env, { crafts = { craft } }, view)["700"]
    H.eq(HasStep(pick, "make 15"), true, "make 15: 30 Cured Hides")
    -- 13s is under 14s 77c: the 10 cheap ones are bought; 17s 66c is not: the other 20 are crafted
    H.same(pick.buys, { { key = "911", ah = 20, top = 1342 }, { key = "910", ah = 10, top = 1300 } },
        "the AH buys 20 Hides and the 10 cheap Cured Hides, never the dear ones")
    -- buying the crafted ones at 17s 66c: 19.6% dearer than 14s 77c
    -- (FRV-547: no "bought: crafting costs 14s 77c each", the line's own craft price says it)
    H.eq(MaterialLine(FM, pick, "910"), "craft 20, buy 10 up to " .. Coins(1300) .. " | crafted: buying 20% dearer",
        "the line: the split, why the rest is crafted")
    H.eq(MaterialLine(FM, pick, "911"), "buy 20 up to " .. Coins(1342), "the Hides under it")
    H.eq(MaterialLine(FM, pick, "912"), "buy 60 at a vendor", "the Salt under it")
    H.same(FM.ShoppingList("pick", pick), { "911", "910" }, "the shopping list: the plan's AH purchases, no Salt, no product")
end)

H.test("picks: a material the table crafts is bought once crafting it gets dearer than the AH", function()
    local FM, env = Setup({ ["701"] = 27 })
    FM_Money = FM.FormatMoney
    SaltAtVendor(FM)
    -- 20 Hides at 13s 42c, then 25s: crafting costs 14s 77c, then 26s 35c; the AH sells it at 17s
    local craft = IntermediateCraft("701", { key = "920", n = 2, unit = 1477, src = "craft", makes = 1, parts = {
        { key = "921", n = 1, unit = 1342, src = "ah" }, { key = "912", n = 3, unit = 45, src = "vendor" } } })
    local view = View({ ["920"] = { ladder = { { 1700, 100 } }, qty = 100, own = 0 },
        ["921"] = { ladder = { { 1342, 20 }, { 2500, 1000 } }, qty = 1020, own = 0 } })
    local pick = Compute(FM, env, { crafts = { craft } }, view)["701"]
    H.eq(HasStep(pick, "make 15"), true, "make 15")
    H.same(pick.buys, { { key = "921", ah = 20, top = 1342 }, { key = "920", ah = 10, top = 1700 } },
        "20 crafted from the cheap Hides, the last 10 bought: no Hide at 25s")
    -- the crafted ones at 14s 77c against 17s: 15.1%
    H.eq(MaterialLine(FM, pick, "920"), "craft 20, buy 10 up to " .. Coins(1700) .. " | bought: crafting costs " .. Coins(2635)
        .. " each | crafted: buying 15% dearer", "the line says what crafting the bought ones would have cost")
end)

H.test("picks: a craftable material without a usable recipe is bought and the line says why", function()
    local FM, env = Setup({ ["702"] = 27, ["703"] = 27 })
    FM_Money = FM.FormatMoney
    local unlearned = IntermediateCraft("702", { key = "930", n = 1, unit = 1000, src = "ah", noCraft = "recipe not learned" })
    local missing = IntermediateCraft("703", { key = "931", n = 1, unit = 1000, src = "ah", noCraft = { missing = "932" } })
    local plenty = { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 }
    local picks = Compute(FM, env, { crafts = { unlearned, missing } }, View({ ["930"] = plenty, ["931"] = plenty }))
    H.eq(MaterialLine(FM, picks["702"], "930"), "buy 15 up to " .. Coins(1000) .. " | bought: recipe not learned", "recipe not learned")
    H.eq(MaterialLine(FM, picks["703"], "931"), "buy 15 up to " .. Coins(1000) .. " | bought: no price for " .. FM.GetName("932"),
        "a material of its recipe has no price")
end)

H.test("picks: a material without a recipe has no reason in its line", function()
    local FM, env = Setup({ ["704"] = 27 })
    FM_Money = FM.FormatMoney
    local pick = Compute(FM, env, { crafts = { Craft("704", 60) } })["704"]
    H.eq(MaterialLine(FM, pick, "900"), "buy 15 up to " .. Coins(1000), "just what the plan buys")
end)

-- The table's price of a material (FM.MaterialUnit, trade/calc/Prices.lua): bought or crafted for a batch by
-- FM.CraftBeatsBuying; a bought one keeps its craft for the plan (craftAlt), or why it has none (noCraft)
H.test("materials: a bought material keeps its craft, a crafted one its purchase, an unlearned recipe says so", function()
    local FM = Setup({})
    SaltAtVendor(FM)
    local cured = { learned = true, makes = 1, recipe = "Cured Hide", reagents = { { key = "911", n = 1 }, { key = "912", n = 3 } } }
    local function Unit(ladder910)
        local view = View({ ["910"] = { ladder = ladder910, qty = 100, own = 0 },
            ["911"] = { ladder = { { 1342, 1000 } }, qty = 1000, own = 0 } })
        return FM.MaterialUnit("910", 10, view, 0, { ["910"] = cured })
    end
    local m = Unit({ { 1300, 100 } })
    H.eq(m.src, "ah", "13s on the AH beats crafting at 14s 77c")
    H.eq(m.craftAlt and m.craftAlt.unit, 1477, "the craft is kept for the plan")
    H.eq(m.craftAlt and m.craftAlt.parts[1].key, "911", "with its materials")
    m = Unit({ { 1766, 100 } })
    H.eq(m.src, "craft", "17s 66c on the AH: crafted")
    H.eq(m.buy and m.buy.unit, 1766, "the purchase is kept")
    cured.learned = false
    m = Unit({ { 1300, 100 } })
    H.eq(m.craftAlt, nil, "no craft")
    H.eq(m.noCraft, "recipe not learned", "an unlearned recipe")
end)

-- FRV-79: the shopping list of a row click holds only what you would buy on the AH
H.test("shopping list: a craft lists its AH materials, intermediates replaced by theirs, never vendor items or itself", function()
    local FM = Setup({})
    local row = { key = "800", learned = true, parts = {
        { key = "801", n = 8, src = "ah" },
        { key = "802", n = 2, src = "craft", parts = {
            { key = "803", n = 1, src = "ah" },
            { key = "804", n = 3, src = "vendor" },
            { key = "805", n = 1, src = "craft", parts = { { key = "806", n = 2, src = "ah" }, { key = "804", n = 1, src = "vendor" } } } } },
        { key = "807", n = 1, src = "vendor" },
        { key = "808", n = 1, src = "last" }, -- on the AH, none listed now
        { key = "801", n = 1, src = "ah" },   -- once in the list
    } }
    H.same(FM.ShoppingList("craft", row), { "801", "803", "806", "808" }, "the AH materials, two levels deep")
    row.learned, row.patternKey, row.patternPrice = false, "809", 1200
    row.craft = { learnAll = { { kind = "ah", key = "809", req = 0 } } }
    H.same({ unpack(FM.ShoppingList("craft", row)) }, { "809", "801", "803", "806", "808" }, "a recipe to learn: its pattern on the AH first")
end)

H.test("shopping list: a flip, a vendor resell or an item without a craft is the item itself", function()
    local FM = Setup({})
    H.same(FM.ShoppingList("item", { key = "810" }), { "810" }, "a flip or vendor resell row")
    H.same(FM.ShoppingList("pick", { key = "811", kind = "flip" }), { "811" }, "a flip or vendor resell pick")
    H.same(FM.ShoppingList("craft", { key = "812" }), { "812" }, "an item without priced materials")
end)

H.test("shopping list: a pick learning its recipe from the AH pattern has the pattern, then its purchases", function()
    local FM, env = Setup({ ["720"] = 27 })
    local row = Craft("720", 60)
    row.learned = false
    row.craft.learn = { { kind = "ah", key = "721", req = 0 } } -- the pattern on the AH for 1g
    local pick = Compute(FM, env, { crafts = { row } })["720"]
    H.eq(pick and pick.kind, "learn", "a pick that learns the recipe")
    H.same(FM.ShoppingList("pick", pick), { "721", "900" }, "the pattern, then the material")
end)

H.test("shopping list: a pick that learns at a cheaper vendor lists the pattern too, its Invest as without it (FRV-1333)", function()
    local function Learns(ah)
        local FM, env = Setup({ ["720"] = 27 })
        local row = Craft("720", 60)
        local vendor = { kind = "vendor", npc = "Gina MacGregor", price = 400, where = "Gina MacGregor, Westfall", req = 0 }
        row.learned = false
        row.craft.learn = { vendor, ah and { kind = "ah", key = "721", req = 0 } or nil }
        row.craft.learnAll = row.craft.learn
        row.patternKey, row.patternPrice = ah and "721" or nil, ah and 10000 or nil
        local out = { crafts = { row } }
        local pick = Compute(FM, env, out)["720"]
        FM.LearnRowOf = function() return row end
        return FM, pick
    end
    local FM, pick = Learns(true)
    local _, plain = Learns(false)
    H.eq(pick and pick.kind, "learn", "a pick that learns the recipe")
    H.same({ pick.invest, pick.profit, pick.shopping }, { plain.invest, plain.profit, plain.shopping }, "the plan is the same")
    local list = FM.ShoppingList("pick", pick)
    H.same({ list[1], list[2], #list }, { "721", "900", 2 }, "the pattern, then the material")
end)

-- FRV-69: the rule itself. Buy when (buying - crafting) / crafting <= seconds of crafting per unit x tableTimePct / 100
-- (default 2 %/s); the cast time not known or the rate 0: the cheaper route
H.test("buy or craft: buying within the allowance of the crafting time it saves, else crafting", function()
    local FM = Setup({})
    H.eq(FM.GetSettings().tableTimePct, 2, "the default rate: 2% per second")
    H.eq(FM.BuyAllowance(3), 0.06, "a 3 s craft allows 6%")
    H.eq(FM.CraftBeatsBuying(1000, 1060, 3), false, "6% dearer, 3 s per unit: bought")
    H.eq(FM.CraftBeatsBuying(1000, 1061, 3), true, "6.1% dearer: crafted")
    H.eq(FM.CraftBeatsBuying(1000, 1000, 3), false, "the same price: bought")
    H.eq(FM.CraftBeatsBuying(1000, 999, 3), false, "buying cheaper: bought")
    H.eq(FM.CraftBeatsBuying(1000, 1001, nil), true, "no cast time known: the cheaper route, crafted")
    H.eq(FM.CraftBeatsBuying(1000, 1000, nil), false, "no cast time known, the same price: bought")
    FM.GetSettings().tableTimePct = 0
    H.eq(FM.BuyAllowance(3), 0, "rate 0: no allowance")
    H.eq(FM.CraftBeatsBuying(1000, 1001, 3), true, "rate 0: the cheaper route, crafted")
    H.eq(FM.CraftBeatsBuying(1000, 1000, 3), false, "rate 0, the same price: bought")
    FM.GetSettings().tableTimePct = 5
    H.eq(FM.CraftBeatsBuying(1000, 1150, 3), false, "5%/s: a 3 s craft allows 15%, bought")
end)

H.test("buy or craft: the reason texts of the material lines", function()
    local FM = Setup({})
    H.eq(FM.BuyPremiumText(1477, 1500, 3, true), "buying 2% dearer, saves 3s per unit", "bought: dearer and the time saved")
    H.eq(FM.BuyPremiumText(1477, 1766, 3.5, false), "buying 20% dearer", "crafted: only how much dearer buying is")
    H.eq(FM.BuyPremiumText(1000, 1040, 1.5, true), "buying 4% dearer, saves 1.5s per unit", "decimal seconds")
    H.eq(FM.BuyPremiumText(1000, 1002, 3, true), "buying under 1% dearer, saves 3s per unit", "under half a percent")
    H.eq(FM.BuyPremiumText(1000, 1040, nil, true), "buying 4% dearer", "no cast time known: no seconds")
    H.eq(FM.BuyPremiumText(1000, 1000, 3, true), nil, "buying not dearer: no reason")
    H.eq(FM.BuyPremiumText(1000, 900, 3, true), nil, "buying cheaper: no reason")
end)

H.test("materials: the table buys a craftable material within the allowance, crafts it above, cheaper route without a cast time", function()
    local FM = Setup({})
    SaltAtVendor(FM)
    -- Cured Hide: 13s 42c + 3 x 45c = 14s 77c to craft, a 3 s craft (6% at 2%/s)
    local cured = { learned = true, makes = 1, recipe = "Cured Hide", spell = 1, reagents = { { key = "911", n = 1 }, { key = "912", n = 3 } } }
    local secs = { [1] = 3 }
    FM.CraftSeconds = function(c) return secs[c.spell] end
    local function Unit(price)
        local view = View({ ["910"] = { ladder = { { price, 100 } }, qty = 100, own = 0 },
            ["911"] = { ladder = { { 1342, 1000 } }, qty = 1000, own = 0 } })
        return FM.MaterialUnit("910", 10, view, 0, { ["910"] = cured })
    end
    local m = Unit(1500)
    H.eq(m.src, "ah", "15s: 1.6% dearer, within 6%: bought")
    H.eq(m.craftAlt and m.craftAlt.secs, 3, "the craft keeps its seconds")
    m = Unit(1580)
    H.eq(m.src, "craft", "15s 80c: 7% dearer, above 6%: crafted")
    secs[1] = nil
    m = Unit(1500)
    H.eq(m.src, "craft", "no cast time known: the cheaper route, crafted at 14s 77c")
    secs[1] = 3
    FM.GetSettings().tableTimePct = 0
    m = Unit(1500)
    H.eq(m.src, "craft", "rate 0: the cheaper route, crafted")
    m = Unit(1477)
    H.eq(m.src, "ah", "rate 0, the same price: bought")
end)

H.test("picks: a craft a little cheaper than the AH is bought within the allowance, and the line says so", function()
    local FM, env = Setup({ ["705"] = 27 })
    FM_Money = FM.FormatMoney
    SaltAtVendor(FM)
    -- crafting at 14s 77c in 3 s, the AH at 15s: buying 1.6% dearer, within 6%
    local craft = IntermediateCraft("705", { key = "940", n = 2, unit = 1500, src = "ah",
        craftAlt = { unit = 1477, src = "craft", makes = 1, secs = 3, parts = {
            { key = "941", n = 1, unit = 1342, src = "ah" }, { key = "912", n = 3, unit = 45, src = "vendor" } } } })
    local view = View({ ["940"] = { ladder = { { 1500, 100 } }, qty = 100, own = 0 },
        ["941"] = { ladder = { { 1342, 1000 } }, qty = 1000, own = 0 } })
    local pick = Compute(FM, env, { crafts = { craft } }, view)["705"]
    H.same(pick.buys, { { key = "940", ah = 30, top = 1500 } }, "all 30 bought")
    H.eq(MaterialLine(FM, pick, "940"), "buy 30 up to " .. Coins(1500) .. " | bought: crafting costs " .. Coins(1477)
        .. " each, buying 2% dearer, saves 3s per unit", "the line says why")
    -- rate 0: the cheaper route, all crafted
    FM, env = Setup({ ["705"] = 27 }, { tableTimePct = 0 })
    SaltAtVendor(FM)
    pick = Compute(FM, env, { crafts = { craft } }, view)["705"]
    H.same(pick.buys, { { key = "941", ah = 30, top = 1342 } }, "rate 0: 30 crafted from Hides")
    H.eq(MaterialLine(FM, pick, "940"), "craft 30 | crafted: buying 2% dearer", "rate 0: the line says how much dearer buying is")
end)

H.test("picks: the plan buys up the AH ladder while the premium stays within the allowance, crafts the rest", function()
    local FM, env = Setup({ ["708"] = 27 })
    FM_Money = FM.FormatMoney
    SaltAtVendor(FM)
    -- crafting at 14s 77c in 5 s (10% at 2%/s); the AH: 10 at 15s (1.6%), 10 at 16s (8.3%), then 17s (15.1%)
    local craft = IntermediateCraft("708", { key = "970", n = 2, unit = 1500, src = "ah",
        craftAlt = { unit = 1477, src = "craft", makes = 1, secs = 5, parts = {
            { key = "971", n = 1, unit = 1342, src = "ah" }, { key = "912", n = 3, unit = 45, src = "vendor" } } } })
    local view = View({ ["970"] = { ladder = { { 1500, 10 }, { 1600, 10 }, { 1700, 100 } }, qty = 120, own = 0 },
        ["971"] = { ladder = { { 1342, 1000 } }, qty = 1000, own = 0 } })
    local pick = Compute(FM, env, { crafts = { craft } }, view)["708"]
    H.eq(HasStep(pick, "make 15"), true, "make 15: 30 Cured Hides")
    H.same(pick.buys, { { key = "970", ah = 20, top = 1600 }, { key = "971", ah = 10, top = 1342 } },
        "20 bought up to 16s, the other 10 crafted")
    H.eq(MaterialLine(FM, pick, "970"), "craft 10, buy 20 up to " .. Coins(1600) .. " | bought: crafting costs " .. Coins(1477)
        .. " each, buying 8% dearer, saves 5s per unit | crafted: buying 15% dearer", "the line: both reasons")
end)

H.test("picks: a recipe that makes 3 is weighed per unit, its spare units go to the next crafts", function()
    local FM, env = Setup({ ["706"] = 27 })
    FM_Money = FM.FormatMoney
    -- one run of 30s makes 3 (10s each), the AH sells it at 14s; the product needs 1 per craft
    local craft = IntermediateCraft("706", { key = "950", n = 1, unit = 1000, src = "craft", makes = 3, parts = {
        { key = "951", n = 1, unit = 3000, src = "ah" } } })
    local view = View({ ["950"] = { ladder = { { 1400, 100 } }, qty = 100, own = 0 },
        ["951"] = { ladder = { { 3000, 1000 } }, qty = 1000, own = 0 } })
    local pick = Compute(FM, env, { crafts = { craft } }, view)["706"]
    H.eq(HasStep(pick, "make 15"), true, "make 15")
    H.same(pick.buys, { { key = "951", ah = 5, top = 3000 } }, "5 runs crafted, none bought at 14s")
    H.eq(MaterialLine(FM, pick, "950"), "craft 15 | crafted: buying 40% dearer", "the spare units of its own crafts are not yours")
    H.eq(MaterialLine(FM, pick, "951"), "buy 5 up to " .. Coins(3000), "the material of its 5 runs")
    -- each product craft uses one unit at 10s: 95s after the cut - 10s; the spare units are not counted twice
    H.eq(pick.unitProfit, 8500, "profit per item: 85s")
    H.eq(pick.invest, 15000, "the gold of the 5 runs: 1g 50s")
end)

H.test("picks: bought, then crafted, then bought again: the line gives the reason of the dear units", function()
    local FM, env = Setup({ ["707"] = 36 })
    FM_Money = FM.FormatMoney
    SaltAtVendor(FM)
    -- 10 Cured Hides at 13s, then 17s; Hides 20 at 13s 42c, then 25s: crafting costs 14s 77c, then 26s 35c
    local craft = Craft("707", 80) -- C/24h 80: room for 20, 40 Cured Hides
    craft.parts = { { key = "960", n = 2, unit = 1300, src = "ah",
        craftAlt = { unit = 1477, src = "craft", makes = 1, parts = {
            { key = "961", n = 1, unit = 1342, src = "ah" }, { key = "912", n = 3, unit = 45, src = "vendor" } } } } }
    local view = View({ ["960"] = { ladder = { { 1300, 10 }, { 1700, 100 } }, qty = 110, own = 0 },
        ["961"] = { ladder = { { 1342, 20 }, { 2500, 1000 } }, qty = 1020, own = 0 } })
    local pick = Compute(FM, env, { crafts = { craft } }, view)["707"]
    H.eq(HasStep(pick, "make 20"), true, "make 20")
    H.same(pick.buys, { { key = "960", ah = 20, top = 1700 }, { key = "961", ah = 20, top = 1342 } },
        "the 10 cheap ones and the last 10 bought, 20 crafted from the cheap Hides")
    H.eq(MaterialLine(FM, pick, "960"), "craft 20, buy 20 up to " .. Coins(1700) .. " | bought: crafting costs " .. Coins(2635)
        .. " each | crafted: buying 15% dearer", "the reason of the units at 17s: crafting them would cost 26s 35c")
end)

-- FRV-90: "Exclude stock for crafting" unchecked (the default), the plan uses the materials you hold first and buys
-- only the rest; its steps and tooltip say what comes from your bags or bank; the buy step, Invest and the shopping
-- list count only what is bought. Checked, every material is bought.
-- The market of these tests: a craft that needs 10 Heavy Leather (990, 1s on the AH) and sells at 1g; 108 buyers a
-- day (a first batch of 18), C/24h 48: room for 12 crafts, 120 Heavy Leather.
local function LeatherCraft(key)
    local craft = Craft(key, 48)
    craft.parts = { { key = "990", n = 10, unit = 100, src = "ah" } }
    return craft
end

local function Leather()
    return View({ ["990"] = { ladder = { { 100, 100000 } }, qty = 100000, own = 0 } })
end

-- What you own: all, sellable, sellable in bags, all in bags (FM.Owned) by key
local function Own(FM, byKey)
    FM.Owned = function(key)
        local o = byKey[key]
        if not o then return 0, 0, 0, 0 end
        return o[1], o[2], o[3], o[4]
    end
end

local function StepStarting(pick, prefix)
    for _, step in ipairs(pick.steps) do
        if step:sub(1, #prefix) == prefix then return step end
    end
    return nil
end

H.test("picks: 120 Heavy Leather needed, 9 in your bags: the plan buys 111 and says it uses your 9", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 9, 9, 9, 9 } })
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(HasStep(pick, "make 12"), true, "make 12: 120 Heavy Leather")
    H.eq(HasStep(pick, "use 9 Heavy Leather from your bags"), true, "the use step")
    H.eq(HasStep(pick, "buy 111 Heavy Leather up to " .. Money(100)), true, "the buy step: 111")
    H.same(pick.buys, { { key = "990", ah = 111, top = 100 } }, "the sniper gets 111")
    H.eq(pick.invest, 111 * 100, "Invest: the 111 bought")
    H.same(FM.ShoppingList("pick", pick), { "990" }, "the shopping list")
    H.eq(MaterialLine(FM, pick, "990"), "your 9, buy 111 up to " .. Coins(100), "the tooltip's material line")
    -- the steps in order: use before buy, make, list
    H.eq(pick.steps[1], "use 9 Heavy Leather from your bags", "use first")
end)

H.test("picks: your materials in the bank, or in both, are named so", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 9, 9, 0, 0 } })
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(HasStep(pick, "use 9 Heavy Leather from your bank"), true, "all in the bank")
    FM, env, r = Setup({ ["130"] = 27 })
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 9, 9, 4, 4 } })
    pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(HasStep(pick, "use 9 Heavy Leather from your bags and bank"), true, "4 in the bags, 5 in the bank")
end)

H.test("picks: Exclude stock for crafting buys every material and has no use step", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 9, 9, 9, 9 } })
    FM.FilterSet("picks").noStock = true
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.same(pick.buys, { { key = "990", ah = 120, top = 100 } }, "all 120 bought")
    H.eq(pick.invest, 120 * 100, "Invest: 120")
    H.eq(StepStarting(pick, "use "), nil, "no use step")
    H.eq(MaterialLine(FM, pick, "990"), "buy 120 up to " .. Coins(100), "nothing of yours in the line")
end)

-- FRV-309: what waits in your mail (FM.InMail, trade/sources/Owned.lua: the mailbox as last seen and your AH purchases
-- since, mailheld_test.lua) is yours too: used after your bags and bank, and units only in your mail are a pickup
-- ("take ... from the mailbox"), never bought again
local function InMail(FM, byKey)
    FM.InMail = function(key)
        local n = byKey[key] or 0
        return n, n, n
    end
end

H.test("picks: materials only in your mail are taken from the mailbox, not bought again", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    InMail(FM, { ["990"] = 90 })
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(HasStep(pick, "make 12"), true, "make 12: 120 Heavy Leather")
    H.eq(pick.steps[1], "take 90 Heavy Leather from the mailbox", "the pickup first, before the buy and make steps")
    H.eq(StepStarting(pick, "use "), nil, "nothing from your bags")
    H.eq(HasStep(pick, "buy 30 Heavy Leather up to " .. Money(100)), true, "only the rest is bought")
    H.same(pick.buys, { { key = "990", ah = 30, top = 100 } }, "the sniper gets 30")
    H.eq(pick.invest, 30 * 100, "Invest: the 30 bought")
    H.eq(MaterialLine(FM, pick, "990"), "from the mailbox 90, buy 30 up to " .. Coins(100), "the tooltip's material line")
end)

H.test("picks: materials in your bags, bank and mail are used in that order and named so", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 14, 14, 9, 9 } }) -- 9 in the bags, 5 in the bank
    InMail(FM, { ["990"] = 90 })
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(pick.steps[1], "use 104 Heavy Leather from your bags, bank and mailbox", "one use step names the three places")
    H.eq(StepStarting(pick, "take "), nil, "no pickup step: the units are not only in the mail")
    H.eq(HasStep(pick, "buy 16 Heavy Leather up to " .. Money(100)), true, "the rest is bought")
    H.eq(MaterialLine(FM, pick, "990"), "your 14 (bags and bank), from the mailbox 90, buy 16 up to " .. Coins(100),
        "the tooltip names the mailbox on its own")
end)

H.test("picks: Exclude stock for crafting leaves what waits in your mail out too", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    InMail(FM, { ["990"] = 90 })
    FM.FilterSet("picks").noStock = true
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.same(pick.buys, { { key = "990", ah = 120, top = 100 } }, "all 120 bought")
    H.eq(StepStarting(pick, "take "), nil, "no pickup step")
end)

-- FRV-11: what your other characters hold (FM.OtherCharsStock, scan/Characters.lua, characters_test.lua: by character,
-- the most first, empty while "Count my other characters" is off) is yours too with "Stock of all characters" checked
-- (FRV-622, Picks' filter allStock, off by default): their materials are used after your bags, bank and mail and before
-- anything is bought, and a step says who mails what to whom. Unchecked: only the stock of the character that crafts it
local function OnChars(FM, byKey, own)
    FM.FilterSet("picks").allStock = not own
    FM.OtherCharsStock = function(key)
        local list, all, free = {}, 0, 0
        for _, c in ipairs(byKey[key] or {}) do
            list[#list + 1] = { char = c[1], name = c[1], all = c[2], free = c[3] or c[2] }
            all, free = all + c[2], free + (c[3] or c[2])
        end
        return list, all, free
    end
end

H.test("picks: materials only on your other characters are taken from them, not bought (FRV-11)", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    OnChars(FM, { ["990"] = { { "Bankalt", 20 } } })
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(HasStep(pick, "make 12"), true, "make 12: 120 Heavy Leather")
    H.eq(pick.steps[1], "mail 20 Heavy Leather from Bankalt to Tester", "who mails them to whom")
    H.eq(StepStarting(pick, "use "), nil, "nothing of this character's")
    H.same(pick.buys, { { key = "990", ah = 100, top = 100 } }, "only the rest is bought")
    H.eq(pick.invest, 100 * 100, "Invest: the 100 bought")
    H.eq(MaterialLine(FM, pick, "990"), "from Bankalt 20, 20 on Bankalt, buy 100 up to " .. Coins(100), "the tooltip's material line")
end)

H.test("picks: your own materials first, then your mail, then your other characters, the most first (FRV-11)", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 9, 9, 9, 9 } })
    OnChars(FM, { ["990"] = { { "Bankalt", 20 }, { "Miner", 5 } } })
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(pick.steps[1], "use 9 Heavy Leather from your bags", "your own")
    H.eq(pick.steps[2], "mail 25 Heavy Leather from Bankalt and Miner to Tester", "one mail step for theirs")
    H.same(pick.buys, { { key = "990", ah = 86, top = 100 } }, "the rest bought")
    H.eq(MaterialLine(FM, pick, "990"), "your 9, from Bankalt and Miner 25, 25 on Bankalt and Miner, buy 86 up to " .. Coins(100), "each named")
    -- more on them than the plan needs: yours and your mail are used up first, then only the character with the most
    FM, env, r = Setup({ ["130"] = 27 })
    r.names["990"] = "Heavy Leather"
    InMail(FM, { ["990"] = 90 })
    OnChars(FM, { ["990"] = { { "Bankalt", 200 }, { "Miner", 5 } } })
    pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(pick.steps[1], "take 90 Heavy Leather from the mailbox", "the mailbox's 90")
    H.eq(pick.steps[2], "mail 30 Heavy Leather from Bankalt to Tester", "then 30 of Bankalt's")
    H.eq(StepStarting(pick, "buy "), nil, "nothing bought")
    H.eq(MaterialLine(FM, pick, "990"), "from the mailbox 90, from Bankalt 30, 30 on Bankalt", "the tooltip")
end)

-- FRV-12: a pick of another character's recipe is done on that character (its steps "On Bankalt: ..."), so its use
-- step names the places from its side: its own units are "your bags", the logged-in character's are mailed to it
-- (FRV-622); the tooltip's material lines stay the logged-in character's view
H.test("picks: another character's recipe names its materials from that character's side (FRV-12)", function()
    local function AltPick(own, chars)
        local FM, env, r = Setup({ ["130"] = 27 })
        FM_Money = FM.FormatMoney
        r.names["990"] = "Heavy Leather"
        if own then Own(FM, { ["990"] = own }) end
        OnChars(FM, { ["990"] = chars })
        local row = LeatherCraft("130")
        row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt"
        FM.GetSettings().tableChar = "all"
        return Compute(FM, env, { crafts = { row } }, Leather())["130"], FM
    end
    local pick, FM = AltPick({ 9, 9, 9, 9 }, { { "Bankalt", 20 }, { "Miner", 5 } })
    local me = FM.PlayerName()
    H.eq(pick.char, "Bankalt", "Bankalt's pick")
    H.eq(pick.steps[1], "use 20 Heavy Leather from your bags", "Bankalt's own are its bags")
    H.eq(pick.steps[2], "mail 14 Heavy Leather from " .. me .. " and Miner to Bankalt", "the others' are mailed to it")
    H.eq(MaterialLine(FM, pick, "990"), "your 9, from Bankalt and Miner 25, 25 on Bankalt and Miner, buy 86 up to " .. Coins(100),
        "the tooltip as before")
    pick = AltPick({ 9, 9, 9, 9 }, {})
    H.eq(pick.steps[1], "mail 9 Heavy Leather from " .. me .. " to Bankalt", "only the logged-in character's: mailed to it")
    H.eq(StepStarting(pick, "use "), nil, "nothing of Bankalt's own")
    pick = AltPick(nil, { { "Bankalt", 20 } })
    H.eq(pick.steps[1], "use 20 Heavy Leather from your bags", "only Bankalt's: used where it is")
    H.eq(StepStarting(pick, "mail "), nil, "nothing to mail")
end)

-- FRV-622: "Stock of all characters" unchecked (the default)
H.test("picks: without Stock of all characters a pick uses only the stock of the character that crafts it", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    H.eq(FM.FilterSet("picks").allStock, false, "unchecked by default")
    Own(FM, { ["990"] = { 9, 9, 9, 9 } })
    OnChars(FM, { ["990"] = { { "Bankalt", 20 }, { "Miner", 5 } } }, true)
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(pick.steps[1], "use 9 Heavy Leather from your bags", "yours")
    H.eq(StepStarting(pick, "mail "), nil, "nobody mails anything")
    H.same(pick.buys, { { key = "990", ah = 111, top = 100 } }, "the rest bought")
    H.eq(MaterialLine(FM, pick, "990"), "your 9, buy 111 up to " .. Coins(100), "the tooltip")
    -- Bankalt's recipe: Bankalt's 20 alone
    FM, env, r = Setup({ ["130"] = 27 })
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 9, 9, 9, 9 } })
    OnChars(FM, { ["990"] = { { "Bankalt", 20 }, { "Miner", 5 } } }, true)
    FM.GetSettings().tableChar = "all"
    local row = LeatherCraft("130")
    row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt"
    pick = Compute(FM, env, { crafts = { row } }, Leather())["130"]
    H.eq(pick.steps[1], "use 20 Heavy Leather from your bags", "Bankalt's")
    H.same(pick.buys, { { key = "990", ah = 100, top = 100 } }, "the rest bought, though you hold 9")
    H.eq(MaterialLine(FM, pick, "990"), "from Bankalt 20, 20 on Bankalt, buy 100 up to " .. Coins(100), "the tooltip")
end)

-- FILES with what the units you hold cost (trade/Pool.lua)
local WITH_POOLS = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Vendor.lua", "trade/Places.lua",
    "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Crafts.lua",
    "trade/Cost.lua", "trade/Pool.lua", "ui/RowTips.lua" }

-- FRV-892: units another character holds cost what that character's own pool says (R.pool), not the logged-in one's.
-- Bankalt's recipe of item 160 and 5 of it in its bags; pools: what the 5 of each character cost (nil: none of it); all:
-- "Stock of all characters" checked; own: your recipe
local function HeldByBankalt(pools, stockOnly, all, own)
    local FM, env, r = Setup({ ["160"] = 27 }, nil, nil, WITH_POOLS)
    local t = env.clock - 86400
    r.pool = {}
    for _, who in ipairs({ "Tester", "Bankalt" }) do
        r.pool[who] = { t = t, items = { ["160"] = pools[who] and string.format("5|%d|c:%d:5:%d", pools[who], t, pools[who]) } }
    end
    if pools.Tester then Own(FM, { ["160"] = { 5, 5, 5, 5 } }) end
    OnChars(FM, { ["160"] = { { "Bankalt", 5 } } }, not all)
    FM.GetSettings().tableChar = "all"
    FM.FilterSet("picks").noCraft = stockOnly or false
    local row = Craft("160", 400)
    if not own then row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt" end
    local out = { crafts = { row } }
    return Compute(FM, env, out)["160"], FM, out
end

H.test("picks: another character's held units count at what they cost that character (FRV-892)", function()
    -- listed at 1g a unit brings 95s after the cut: Bankalt's cost 90s each, so each earns 5s; yours cost 5s
    for _, yours in ipairs({ 2500, false }) do
        local pick, FM = HeldByBankalt({ Tester = yours or nil, Bankalt = 45000 })
        H.same({ pick.char, pick.held }, { "Bankalt", 5 }, "Bankalt's pick lists its 5")
        local money = FM.MoneyShort or FM.FormatMoney
        H.eq(Uncolored(LineOf(pick, "Your 5 held")), Uncolored("+" .. money(500) .. "  per item against " .. money(9000) .. ": you paid"), yours and "though yours cost 5s" or "also when you hold none")
    end
end)

H.test("picks: another character's Stock pick is held to your minimum profit at what its units cost it (FRV-892)", function()
    -- 5s on 90s are under the 10%, whatever yours cost
    local pick, _, out = HeldByBankalt({ Tester = 2500, Bankalt = 45000 }, true)
    H.eq(pick, nil, "no pick: " .. tostring(out.pickWhy["160"]))
    pick = HeldByBankalt({ Tester = 45000, Bankalt = 2500 }, true)
    H.same({ pick and pick.kind, pick and pick.char, pick and pick.listUnits }, { "stock", "Bankalt", 5 }, "at 5s each: its 5 are listed")
end)

H.test("picks: your own units of another character's recipe keep the note of the item tooltip's Sell at least (FRV-892)", function()
    -- you hold 5: 2 cost 98s each, 3 were looted; all: Bankalt holds bankalt more of it and everyone's stock counts
    local function Note(all, bankalt)
        local FM, env, r = Setup({ ["160"] = 27 }, nil, nil, WITH_POOLS)
        local t = env.clock - 86400
        r.pool = { Tester = { t = t, items = { ["160"] = string.format("5|19600|c:%d:2:19600;l:%d:3:0", t, t) } },
            Bankalt = { t = t, items = {} } }
        Own(FM, { ["160"] = { 5, 5, 5, 5 } })
        OnChars(FM, { ["160"] = bankalt and { { "Bankalt", bankalt } } or nil }, not all)
        FM.FilterSet("picks").noCraft = true
        local row = Craft("160", 400)
        row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt"
        local pick = Compute(FM, env, { crafts = { row } })["160"]
        for _, line in ipairs(pick and pick.reasons or {}) do
            local text = type(line[2]) == "string" and Uncolored(line[2]) or ""
            if text:find("Sell at least of your", 1, true) then return text:match("the Sell at least of your .-%)"), pick end
        end
        return nil, pick
    end
    local want = "the Sell at least of your 5 on the item tooltip (what the 2 of them that cost gold cost you, after the cut)"
    local note, pick = Note(false)
    H.same({ pick and pick.kind, pick and pick.char, pick and pick.held }, { "stock", nil, 5 }, "a Stock pick of your 5")
    H.eq(note, want, "as for an item of your own recipe")
    H.eq((Note(true)), want, "also with Stock of all characters while only you hold it")
    H.eq((Note(true, 5)), nil, "none once Bankalt's units are among them: the item tooltip is about yours")
end)

-- FRV-550: what disenchanting gives is only ever words on a pick: which picks, their units, prices and Expected are the
-- same with an enchanter and without; without one the module changes nothing at all
H.test("picks: an enchanter changes no number of a plan, only what the Sell at least note names (FRV-550)", function()
    local files = { unpack(WITH_POOLS) }
    files[#files + 1], files[#files + 2] = "trade/DisenchantData.lua", "trade/Disenchant.lua"
    -- 5 pieces held that cost 10s each, 2 crafts; enchanter nil: without the module
    local function Plan(enchanter)
        local FM, env, r = Setup({ ["160"] = 27, ["161"] = 27 }, nil, nil, enchanter ~= nil and files or WITH_POOLS)
        local t = env.clock - 86400
        r.pool = { Tester = { t = t, items = { ["160"] = string.format("5|5000|c:%d:5:5000", t) } } }
        Own(FM, { ["160"] = { 5, 5, 5, 5 } })
        FM.VendorPays = function() return 9700 end
        if enchanter ~= nil then
            FM.HasEnchanter = function() return enchanter end
            FM.IsGear = function() return true end
            env.C_Item = env.C_Item or {}
            env.C_Item.GetItemInfo = function() return "Vest", "", 2, 10, 1, "", "", 1, "", 0, 9700, 4, 0, 2 end
            FM.DisenchantValue = function() return 20000, {} end
        end
        local byKey = Compute(FM, env, { crafts = { Craft("160", 400), Craft("161", 400) } })
        local numbers, notes = {}, {}
        for _, key in ipairs({ "160", "161" }) do
            local p = byKey[key]
            numbers[#numbers + 1] = p and { p.key, p.kind, p.rank, p.units, p.listUnits, p.listAt, p.expected, p.spend } or key
            for _, line in ipairs(p and p.reasons or {}) do
                local text = type(line[2]) == "string" and Uncolored(line[2]) or ""
                notes[#notes + 1] = text:match("the Sell at least of your .-%)")
            end
        end
        return numbers, notes
    end
    local numbers, notes = Plan(nil)
    H.eq(type(numbers[1]) == "table" and type(numbers[2]) == "table", true, "both are picks")
    H.same(notes, { "the Sell at least of your 5 on the item tooltip (what a vendor pays, after the cut)" }, "a vendor's price named")
    local numbers2, notes2 = Plan(false)
    H.same({ numbers2, notes2 }, { numbers, notes }, "no enchanter: the same plan and the same words")
    local numbers3, notes3 = Plan(true)
    H.same(numbers3, numbers, "an enchanter: the same plan")
    H.same(notes3, { "the Sell at least of your 5 on the item tooltip (disenchanting gives ~2g 0s 0c, after the cut)" }, "which names it")
end)

H.test("picks: with Stock of all characters the units of another character's pick count by whose they are (FRV-892)", function()
    local function Line(pools, own)
        local pick, FM = HeldByBankalt(pools, false, true, own)
        local money = FM.MoneyShort or FM.FormatMoney
        local line = LineOf(pick, "Your " .. pick.held .. " held")
        return line and Uncolored(line), function(earns, cost)
            return Uncolored("+" .. money(earns) .. "  per item against " .. money(cost) .. ": you paid")
        end
    end
    local line, Text = Line({ Bankalt = 45000 })
    H.eq(line, Text(500, 9000), "Bankalt's 5 at the 90s they cost it, you hold none")
    line, Text = Line({ Bankalt = 45000, Tester = 2500 })
    H.eq(line, Text(4750, 4750), "10: Bankalt's 5 at 90s, yours at 5s")
    H.eq((Line({ Bankalt = 45000 }, true)), nil, "a pick of your own recipe reads your pool alone, as before")
    local pick = HeldByBankalt({ Bankalt = 45000 }, true, true)
    H.eq(pick, nil, "a Stock pick of them is held to your minimum profit at 90s")
    pick = HeldByBankalt({ Bankalt = 2500 }, true, true)
    H.same({ pick and pick.kind, pick and pick.listUnits }, { "stock", 5 }, "at 5s each: listed")
end)

H.test("picks: Stock of all characters is off while Exclude stock for crafting is checked", function()
    local FM, env, r = Setup({ ["132"] = 27 })
    r.names["132"] = "Hillman's Cloak"
    OnChars(FM, { ["132"] = { { "Bankalt", 20 } } })
    FM.FilterSet("picks").noStock = true
    local pick = Compute(FM, env, { crafts = { Craft("132", 400) } })["132"]
    H.eq(HasStep(pick, "make 18"), true, "Bankalt's finished units do not count either")
end)

H.test("picks: Exclude stock for crafting leaves your other characters' materials out too; none counted, as before (FRV-11)", function()
    local FM, env, r = Setup({ ["130"] = 27 })
    r.names["990"] = "Heavy Leather"
    OnChars(FM, { ["990"] = { { "Bankalt", 20 } } })
    FM.FilterSet("picks").noStock = true
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.same(pick.buys, { { key = "990", ah = 120, top = 100 } }, "all 120 bought")
    H.eq(StepStarting(pick, "take "), nil, "no pickup step")
    -- "Count my other characters" off: the reader returns nobody, the plan is the one of before
    FM, env, r = Setup({ ["130"] = 27 })
    r.names["990"] = "Heavy Leather"
    OnChars(FM, {})
    pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.same(pick.buys, { { key = "990", ah = 120, top = 100 } }, "all 120 bought")
    H.eq(pick.steps[1]:sub(1, 4), "buy ", "no use or take step")
end)

H.test("picks: the materials you bought for a pick are held by the next plan: it makes as many with the gold left", function()
    -- 1g 50s: the plan buys the 120 Heavy Leather of 12 crafts for 1g 20s
    local FM, env, r = Setup({ ["130"] = 27 }, nil, 15000)
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    local pick = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(HasStep(pick, "make 12"), true, "make 12")
    H.eq(HasStep(pick, "buy 120 Heavy Leather up to " .. Money(100)), true, "all 120 bought")
    -- you bought them: 30s of gold left, the 120 wait in your mail (FM.InMail counts the purchase at once)
    env.GetMoney = function() return 3000 end
    InMail(FM, { ["990"] = 120 })
    local again = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(HasStep(again, "make 12"), true, "still make 12: the pick did not shrink for the gold spent on it")
    H.eq(again.steps[1], "take 120 Heavy Leather from the mailbox", "taken from the mailbox")
    H.eq(StepStarting(again, "buy "), nil, "no buy for what was bought")
    H.eq(again.invest, 0, "nothing more to spend")
    -- without the mail (the plan before FRV-309) the 30s left would buy the leather of 2 crafts at most
    InMail(FM, {})
    local before = Compute(FM, env, { crafts = { LeatherCraft("130") } }, Leather())["130"]
    H.eq(before == nil or not HasStep(before, "make 12"), true, "the pick would shrink or drop")
end)

H.test("picks: an intermediate you hold is used before it is crafted or bought", function()
    local FM, env, r = Setup({ ["131"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["950"] = "Cured Heavy Hide"
    Own(FM, { ["950"] = { 4, 4, 4, 4 } })
    -- crafting one costs 9s, the AH sells it at 14s: crafted; room for 15 crafts
    local craft = IntermediateCraft("131", { key = "950", n = 1, unit = 900, src = "craft", makes = 1, parts = {
        { key = "951", n = 1, unit = 900, src = "ah" } } })
    local view = View({ ["950"] = { ladder = { { 1400, 100 } }, qty = 100, own = 0 },
        ["951"] = { ladder = { { 900, 1000 } }, qty = 1000, own = 0 } })
    local pick = Compute(FM, env, { crafts = { craft } }, view)["131"]
    H.eq(HasStep(pick, "make 15"), true, "make 15")
    H.eq(MaterialLine(FM, pick, "950"), "your 4, craft 11 | crafted: buying 56% dearer", "your 4, then 11 crafted")
    H.same(pick.buys, { { key = "951", ah = 11, top = 900 } }, "the materials of 11 crafts only")
    H.eq(HasStep(pick, "use 4 Cured Heavy Hide from your bags"), true, "the use step")
end)

-- FRV-89: units of the pick's own item you hold are the pick's: it makes that many fewer and lists them with the
-- new ones; when they cover it, the pick stays ("Stock": list them). 18 buyers a day, C/24h 400: room for 100.
H.test("picks: making one unit of a pick lowers how many it plans, the pick stays", function()
    local FM, env = Setup({ ["132"] = 27 })
    local pick = Compute(FM, env, { crafts = { Craft("132", 400) } })["132"]
    H.eq(HasStep(pick, "make 18"), true, "nothing held: make 18")
    FM, env = Setup({ ["132"] = 27 })
    Own(FM, { ["132"] = { 1, 1, 1, 1 } })
    pick = Compute(FM, env, { crafts = { Craft("132", 400) } })["132"]
    H.eq(pick and pick.kind, "craft", "still a craft pick")
    H.eq(HasStep(pick, "make 17"), true, "one held: make 17")
    H.eq(StepStarting(pick, "list 18 at ") ~= nil, true, "it lists all 18")
    H.eq(StepStarting(pick, "list 18 at "):sub(-13), " (1 you hold)", "and says one is yours")
end)

H.test("picks: what you hold covers the pick: it stays as Stock, nothing to make or buy", function()
    local FM, env = Setup({ ["132"] = 27 })
    Own(FM, { ["132"] = { 30, 30, 30, 30 } })
    local out = { crafts = { Craft("132", 400) } }
    local pick = Compute(FM, env, out)["132"]
    H.eq(pick and pick.kind, "stock", "a Stock pick")
    H.eq(pick.invest, 0, "no gold needed")
    H.eq(#pick.steps, 1, "one step")
    H.eq(pick.steps[1]:sub(1, 16), "list your 18 at ", "list 18 of your 30: what the buyers take")
    H.same(FM.ShoppingList("pick", pick), {}, "nothing to buy")
end)

H.test("picks: soulbound units you hold are no stock to sell", function()
    local FM, env = Setup({ ["132"] = 27 })
    Own(FM, { ["132"] = { 5, 0, 0, 5 } }) -- 5 in your bags, none sellable
    local pick = Compute(FM, env, { crafts = { Craft("132", 400) } })["132"]
    H.eq(HasStep(pick, "make 18"), true, "make 18")
end)

H.test("picks: units for sale on your other characters count like yours, mailed before they are listed (FRV-11)", function()
    local FM, env, r = Setup({ ["132"] = 27 })
    r.names["132"] = "Hillman's Cloak"
    Own(FM, { ["132"] = { 10, 10, 10, 10 } })
    OnChars(FM, { ["132"] = { { "Bankalt", 20 } } })
    local pick = Compute(FM, env, { crafts = { Craft("132", 400) } })["132"]
    H.eq(pick and pick.kind, "stock", "a Stock pick: the 30 cover it")
    H.eq(pick.steps[1], "mail 8 Hillman's Cloak from Bankalt to Tester", "your 10 first, 8 of Bankalt's")
    H.eq(pick.steps[2]:sub(1, 16), "list your 18 at ", "then list 18")
end)

H.test("picks: soulbound units on your other characters are no stock to sell (FRV-11)", function()
    local FM, env = Setup({ ["132"] = 27 })
    OnChars(FM, { ["132"] = { { "Bankalt", 20, 0 } } }) -- 20 held, none sellable
    local pick = Compute(FM, env, { crafts = { Craft("132", 400) } })["132"]
    H.eq(HasStep(pick, "make 18"), true, "make 18")
    H.eq(StepStarting(pick, "mail "), nil, "nothing to mail")
end)

-- FRV-89: "Exclude already listed items": an item is no pick once your listings reach its thresholds. FRV-389: four
-- of them, each in use by its box in the Picks filters (FRV-587): count (on), value at your listing prices (off),
-- share of C/8h (on, 15%) and share of C/24h (off, 5%); every one in use must be reached. These first tests turn the
-- share of C/8h off: then a count of 1 excludes any listing, as before 1.107
local function ListThree(r)
    -- 3 posted an hour ago at 1g each, for 24h
    r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - 60), "Tester", "133", B(3), B(10000), "3", "c" }, ",")
end

H.test("picks: Exclude already listed items with only the count of 1: an item you list is no pick and says why", function()
    local FM, env, r = Setup({ ["133"] = 27 }, { tableListedShare8On = false })
    ListThree(r)
    FM.FilterSet("picks").noListed = true
    local out = { crafts = { Craft("133", 400) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["133"], nil, "no pick")
    H.eq(out.pickWhy["133"], "you list 3 already (Exclude already listed items)", "the reason")
end)

H.test("picks: Exclude already listed items with a count threshold of 5: 3 listed can still be a pick", function()
    local FM, env, r = Setup({ ["133"] = 27 }, { tableListedShare8On = false })
    ListThree(r)
    local set = FM.FilterSet("picks")
    set.noListed, set.listedCount = true, 5
    local picks = Compute(FM, env, { crafts = { Craft("133", 400) } })
    H.eq(HasStep(picks["133"], "make 15"), true, "18 less your 3 listed: make 15")
end)

H.test("picks: Exclude already listed items: the value threshold counts too while it is in use", function()
    local VALUE_ONLY = { tableListedValueOn = true, tableListedShare8On = false }
    local FM, env, r = Setup({ ["133"] = 27 }, VALUE_ONLY)
    ListThree(r)
    local set = FM.FilterSet("picks")
    set.noListed, set.listedValue = true, 30001
    H.eq(Compute(FM, env, { crafts = { Craft("133", 400) } })["133"] ~= nil, true, "3g listed, 3g 0s 1c needed: still a pick")
    FM, env, r = Setup({ ["133"] = 27 }, VALUE_ONLY)
    ListThree(r)
    set = FM.FilterSet("picks")
    set.noListed, set.listedValue = true, 30000
    local out = { crafts = { Craft("133", 400) } }
    H.eq(Compute(FM, env, out)["133"], nil, "3g needed: excluded")
    H.eq(out.pickWhy["133"], "you list 3 already, worth " .. FM.FormatMoney(30000) .. " (Exclude already listed items: from "
        .. FM.FormatMoney(30000) .. " worth)", "the reason names its value and the threshold")
    -- the value threshold not in use: a stored 3g 0s 1c holds nothing back
    FM, env, r = Setup({ ["133"] = 27 }, { tableListedShare8On = false })
    ListThree(r)
    set = FM.FilterSet("picks")
    set.noListed, set.listedValue = true, 30001
    H.eq(Compute(FM, env, { crafts = { Craft("133", 400) } })["133"], nil, "value off: the count of 1 excludes it")
end)

-- FRV-389: the shares. C/8h = sold12 x 8 / 12, C/24h = sold12 x 2 (Craft(key, C/24h) sets sold12 = C/24h / 2); a share
-- is reached when your listed units x 100 >= X x C. The reason names the item's numbers and the thresholds in use
local function ListedOut(FM, env, r, circ24, settings, filters)
    if r then ListThree(r) end
    local set = FM.FilterSet("picks")
    set.noListed = true
    for key, value in pairs(filters or {}) do set[key] = value end
    for key, value in pairs(settings or {}) do FM.GetSettings()[key] = value end
    local out = { crafts = { Craft("133", circ24) } }
    local picks = Compute(FM, env, out)
    return picks["133"], out.pickWhy["133"]
end

H.test("picks: Exclude already listed items with the defaults: count 1 and 15% of C/8h", function()
    -- 3 listed of C/8h 133 (C/24h 400): 2%, under 15%: still a pick, the 3 used up from its batch of 18
    local FM, env, r = Setup({ ["133"] = 27 })
    local pick, why = ListedOut(FM, env, r, 400)
    H.eq(pick and HasStep(pick, "make 15"), true, "3 of C/8h 133: make 15")
    -- 3 listed of C/8h 6 (C/24h 18): 50%
    FM, env, r = Setup({ ["133"] = 27 })
    pick, why = ListedOut(FM, env, r, 18)
    H.eq(pick, nil, "3 of C/8h 6: no pick")
    H.eq(why, "you list 3 already, 50% of its C/8h (Exclude already listed items: from 15% of C/8h)", "the reason")
    -- exactly 15%: reached (20 x 100 = 15 x C/8h 133.3, C/24h 400) with 20 listed of an item sold in batches of 18
    FM, env, r = Setup({ ["133"] = 27 })
    r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - 60), "Tester", "133", B(20), B(10000), "20", "c" }, ",")
    pick, why = ListedOut(FM, env, nil, 400)
    H.eq(pick, nil, "20 of C/8h 133.3: reached")
    H.eq(why, "you list 20 already, 15% of its C/8h (Exclude already listed items: from 15% of C/8h)", "15%, not 14%")
end)

H.test("picks: Exclude already listed items: every threshold in use must be reached", function()
    -- a count of 5 next to the share: 3 listed reach 50% of C/8h but not 5 units
    local FM, env, r = Setup({ ["133"] = 27 })
    local _, why = ListedOut(FM, env, r, 18, nil, { listedCount = 5 })
    H.eq(why == nil or not why:find("Exclude already listed items", 1, true), true, "count 5 not reached: not excluded")
    FM, env, r = Setup({ ["133"] = 27 })
    _, why = ListedOut(FM, env, r, 18, nil, { listedCount = 3 })
    H.eq(why, "you list 3 already, 50% of its C/8h (Exclude already listed items: from 3 units and 15% of C/8h)",
        "count 3 and the share reached: both named")
    -- both shares in use: 50% of C/8h and 16% of C/24h; the stricter one decides
    FM, env, r = Setup({ ["133"] = 27 })
    _, why = ListedOut(FM, env, r, 18, { tableListedShare24On = true })
    H.eq(why, "you list 3 already, 50% of its C/8h, 16% of its C/24h (Exclude already listed items: from 15% of C/8h "
        .. "and 5% of C/24h)", "both shares reached")
    FM, env, r = Setup({ ["133"] = 27 })
    _, why = ListedOut(FM, env, r, 18, { tableListedShare24On = true }, { listedShare24 = 20 })
    H.eq(why == nil or not why:find("Exclude already listed items", 1, true), true, "16% of C/24h under 20%: not excluded")
    FM, env, r = Setup({ ["133"] = 27 })
    _, why = ListedOut(FM, env, r, 18, { tableListedShare24On = true }, { listedShare8 = 60 })
    H.eq(why == nil or not why:find("Exclude already listed items", 1, true), true, "50% of C/8h under 60%: not excluded")
end)

H.test("picks: Exclude already listed items with no threshold in use, or one not in use with a stored value", function()
    local NONE = { tableListedCountOn = false, tableListedValueOn = false, tableListedShare8On = false, tableListedShare24On = false }
    local FM, env, r = Setup({ ["133"] = 27 })
    local pick, why = ListedOut(FM, env, r, 400, NONE)
    H.eq(pick, nil, "none in use: any listing excludes it")
    H.eq(why, "you list 3 already (Exclude already listed items)", "the reason")
    -- the share of C/8h not in use: its stored 100% holds nothing back; the count of 1 decides
    FM, env, r = Setup({ ["133"] = 27 })
    pick, why = ListedOut(FM, env, r, 18, { tableListedShare8On = false }, { listedShare8 = 100, listedCount = 10 })
    H.eq(why == nil or not why:find("Exclude already listed items", 1, true), true, "count 10 in use, not reached")
    FM, env, r = Setup({ ["133"] = 27 })
    pick, why = ListedOut(FM, env, r, 400, { tableListedShare8On = false }, { listedShare8 = 100 })
    H.eq(why, "you list 3 already (Exclude already listed items)", "the share off: its 100% is not asked")
end)

H.test("picks: Exclude already listed items: a share of an item whose circulation is not known, or is 0", function()
    -- sold12 not known: a share in use is not reached; the room rule then says why the item is no pick
    local FM, env, r = Setup({ ["133"] = 27 })
    ListThree(r)
    FM.FilterSet("picks").noListed = true
    local row = Craft("133", 400)
    row.sold12 = nil
    local out = { crafts = { row } }
    H.eq(Compute(FM, env, out)["133"], nil, "no pick")
    H.eq(out.pickWhy["133"], "circulation not known yet (C/24h)", "the room's reason, not the filter's")
    -- C/8h 0: any listing reaches its share
    FM, env, r = Setup({ ["133"] = 27 })
    local pick, why = ListedOut(FM, env, r, 0)
    H.eq(pick, nil, "C/8h 0: excluded")
    H.eq(why, "you list 3 already, its C/8h is 0 (Exclude already listed items: from 15% of C/8h)", "the reason")
    -- the value in use with the share: both named
    FM, env, r = Setup({ ["133"] = 27 })
    pick, why = ListedOut(FM, env, r, 18, { tableListedValueOn = true }, { listedValue = 20000 })
    H.eq(why, "you list 3 already, worth " .. FM.FormatMoney(30000) .. ", 50% of its C/8h (Exclude already listed items: from "
        .. FM.FormatMoney(20000) .. " worth and 15% of C/8h)", "value and share")
end)

-- FRV-1087: "Exclude already listed items" in Settings > Picks: every ticked threshold has to be reached ("all", the
-- default) or one of them ("any"). FRV-1122: an item that stacks has a count of its own once one is set. Each rule for a
-- craft, a vendor flip and an AH flip: `units` of the item posted an hour ago at `price` each; returns why the filter
-- leaves it out, or nil while it does not
local LISTED_KINDS = { "crafts", "vendor", "flips" }
local function WhyListed(kind, units, price, settings, filters, stacks, circ24)
    local FM, env, r = Setup({ ["133"] = 27 }, settings)
    FM.ItemStacks = function(key) return key == "133" and stacks or false end
    r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - 60), "Tester", "133", B(units), B(price), "3", "c" }, ",")
    local set = FM.FilterSet("picks")
    set.noListed = true
    for key, value in pairs(filters or {}) do set[key] = value end
    local sold12 = (circ24 or 400) / 2
    local rows = { crafts = Craft("133", 400),
        vendor = { key = "133", sell = 10000, usual = 10000, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 200, own = 0 },
        flips = { key = "133", kind = "under", sell = 9999, usual = 10000, top = 4000, units = 5, support = 55, wall = 10000,
            qty = 60, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true, conf = 0.8 } } }
    rows[kind].sold12 = sold12
    if circ24 == false then rows[kind].sold12 = nil end
    local out = { [kind] = { rows[kind] } }
    local pick = Compute(FM, env, out)["133"]
    local why = out.pickWhy["133"]
    if why and why:find("Exclude already listed items", 1, true) then
        H.eq(pick, nil, "left out, so no pick")
        return why
    end
    return nil
end
local COUNT_VALUE = { tableListedCountOn = true, tableListedValueOn = true, tableListedShare8On = false }
local function Mode(mode, changes)
    local s = { tableListedLogic = mode }
    for key, value in pairs(changes or COUNT_VALUE) do s[key] = value end
    return s
end

H.test("picks: Exclude already listed items: all ticked thresholds or at least one, 5 units and 100g (FRV-1087)", function()
    local FM = Setup({})
    local M = FM.FormatMoney
    local filters = { listedCount = 5, listedValue = 1000000 }
    -- units, the price of one, left out with all / with at least one, and its reason then
    local rows = {
        { 1, 1200000, false, true, "you list 1 already, worth " .. M(1200000) .. " (Exclude already listed items: from " .. M(1000000) .. " worth)" },
        { 6, 5000, false, true, "you list 6 already (Exclude already listed items: from 5 units)" },
        { 3, 133333, false, false },
        { 5, 300000, true, true, "you list 5 already, worth " .. M(1500000) .. " (Exclude already listed items: from 5 units or "
            .. M(1000000) .. " worth)" },
    }
    for _, kind in ipairs(LISTED_KINDS) do
        for _, row in ipairs(rows) do
            local name = kind .. ", " .. row[1] .. " units at " .. row[2] .. "c: "
            local all, any = WhyListed(kind, row[1], row[2], Mode("all"), filters), WhyListed(kind, row[1], row[2], Mode("any"), filters)
            H.same({ all ~= nil, any ~= nil }, { row[3], row[4] }, name .. "all, at least one")
            H.eq(any, row[5], name .. "the reason names what was reached")
            if all then H.eq(all, (row[5]:gsub("units or ", "units and ")), name .. "the reason with all") end
        end
    end
    H.eq(WhyListed("crafts", 1, 1200000, COUNT_VALUE, filters), nil, "no choice made: all, as before")
end)

H.test("picks: Exclude already listed items: one threshold ticked, or none, is the same in both modes (FRV-1087)", function()
    local NONE = { tableListedCountOn = false, tableListedValueOn = false, tableListedShare8On = false }
    local COUNT = { tableListedCountOn = true, tableListedShare8On = false }
    for _, kind in ipairs(LISTED_KINDS) do
        for _, mode in ipairs({ "all", "any" }) do
            local name = kind .. ", " .. mode .. ": "
            H.eq(WhyListed(kind, 4, 10000, Mode(mode, COUNT), { listedCount = 5 }), nil, name .. "4 of 5 units")
            H.eq(WhyListed(kind, 5, 10000, Mode(mode, COUNT), { listedCount = 5 }),
                "you list 5 already (Exclude already listed items: from 5 units)", name .. "5 of 5 units")
            H.eq(WhyListed(kind, 1, 10000, Mode(mode, NONE), { listedCount = 5 }),
                "you list 1 already (Exclude already listed items)", name .. "none ticked: any auction")
        end
    end
end)

H.test("picks: Exclude already listed items: at least one, with the shares and the lowest values (FRV-1087)", function()
    -- the defaults: a count of 1 is reached by every listing, and then says so; 3 of C/8h 6 reach the share too
    H.eq(WhyListed("crafts", 3, 10000, Mode("any", {})), "you list 3 already (Exclude already listed items: from 1 unit)", "count 1")
    H.eq(WhyListed("crafts", 3, 10000, Mode("all", {})), nil, "all: 3 of C/8h 133 are under 15%")
    H.eq(WhyListed("vendor", 3, 10000, Mode("any", {}), nil, nil, 18),
        "you list 3 already, 50% of its C/8h (Exclude already listed items: from 1 unit or 15% of C/8h)", "the share too")
    H.eq(WhyListed("vendor", 3, 10000, Mode("any", {}), { listedCount = 5 }, nil, 18),
        "you list 3 already, 50% of its C/8h (Exclude already listed items: from 15% of C/8h)", "the share alone")
    -- a circulation that is not known reaches no share; the other ticked ones still decide
    H.eq(WhyListed("crafts", 3, 10000, Mode("any", {}), { listedCount = 5 }, nil, false), nil, "no share, 3 of 5 units")
    H.eq(WhyListed("crafts", 5, 10000, Mode("any", {}), { listedCount = 5 }, nil, false),
        "you list 5 already (Exclude already listed items: from 5 units)", "no share, 5 of 5 units")
    H.eq(WhyListed("crafts", 5, 10000, Mode("all", {}), { listedCount = 5 }, nil, false), nil, "all: the share holds it back")
    local FM = Setup({})
    H.eq(WhyListed("crafts", 3, 10000, Mode("any", { tableListedCountOn = false, tableListedValueOn = true })),
        "you list 3 already (Exclude already listed items: from " .. FM.FormatMoney(1) .. " worth)", "worth 1c: every listing")
end)

H.test("picks: Exclude already listed items: 5 units, 200 of an item that stacks (FRV-1122)", function()
    local COUNT = { tableListedCountOn = true, tableListedShare8On = false }
    local both, first = { listedCount = 5, listedCountStack = 200 }, { listedCount = 5 }
    local STACK = "you list 200 already (Exclude already listed items: from 200 units of an item that stacks)"
    for _, kind in ipairs(LISTED_KINDS) do
        for _, mode in ipairs({ "all", "any" }) do
            local name, s = kind .. ", " .. mode .. ": ", Mode(mode, COUNT)
            H.eq(WhyListed(kind, 50, 100, s, both, true), nil, name .. "50 of an item that stacks stay")
            H.eq(WhyListed(kind, 199, 100, s, both, true), nil, name .. "199 too")
            H.eq(WhyListed(kind, 200, 100, s, both, true), STACK, name .. "200 are left out")
            H.eq(WhyListed(kind, 4, 100, s, both, false), nil, name .. "4 of a single item stay")
            H.eq(WhyListed(kind, 5, 100, s, both, false), "you list 5 already (Exclude already listed items: from 5 units)",
                name .. "5 are left out")
            for _, stacks in ipairs({ true, false }) do
                H.eq(WhyListed(kind, 5, 100, s, first, stacks), "you list 5 already (Exclude already listed items: from 5 units)",
                    name .. "no second number: the first holds, stacks " .. tostring(stacks))
            end
        end
    end
    -- next to the value: with all both have to be reached, with at least one either
    local filters = { listedCount = 5, listedCountStack = 200, listedValue = 10000 }
    local FM = Setup({})
    H.eq(WhyListed("crafts", 50, 1000, Mode("all"), filters, true), nil, "all: worth 5g, but 50 of 200 units")
    H.eq(WhyListed("crafts", 50, 1000, Mode("any"), filters, true), "you list 50 already, worth " .. FM.FormatMoney(50000)
        .. " (Exclude already listed items: from " .. FM.FormatMoney(10000) .. " worth)", "at least one: the value alone")
    -- the row's box unticked: neither number is used
    local OFF = { tableListedCountOn = false, tableListedValueOn = true, tableListedShare8On = false }
    for _, mode in ipairs({ "all", "any" }) do
        for _, stacks in ipairs({ true, false }) do
            H.eq(WhyListed("crafts", 300, 1, Mode(mode, OFF), filters, stacks), nil, mode .. ": 300 units, worth 3s, stacks " .. tostring(stacks))
        end
    end
end)

-- FRV-364: "Crafting diversity [N]" (a Picks filter, default 12 since FRV-453, 8 before and in these tests; 0 = no limit): your crafted items on the AH plus the
-- plan's new craft items stay at most N. A craft pick of an item you list crafted already is a refill and takes no
-- place; Stock picks, vendor resells and flips are not limited. A good candidate the limit keeps out is shown out of
-- scope and says why; the summary says the limit made the plan smaller. Which listings count as crafted is
-- FM.PostedCrafted's rule (trade/Pool.lua, tested in pool_test.lua): here a stub says it for the keys given
local function ListCrafted(FM, r, crafted, bought)
    FM.FilterSet("picks").craftDiversity = 8 -- the default until FRV-453: these tests are about a limit of 8
    local set = {}
    for _, key in ipairs(crafted) do set[key] = true end
    FM.CraftedKeys = function() return {} end
    FM.PostedCrafted = function(key) return set[key] == true end
    local function Post(key, char)
        r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - 60), char, key, B(1), B(10000), "3", "c" }, ",")
    end
    for i, key in ipairs(crafted) do Post(key, i == 1 and "Bankalt" or "Tester") end -- one of another character's
    for _, key in ipairs(bought or {}) do Post(key, "Tester") end
end

local function Keys(from, to)
    local list = {}
    for i = from, to do list[#list + 1] = tostring(i) end
    return list
end

-- crafts that circulate 400 a day with plenty of buyers, dearer first: 5g, 4g 50s, 4g, ...
local function NewCrafts(from, to)
    local list, buyers = {}, {}
    for i = from, to do
        local key = tostring(i)
        list[#list + 1] = Craft(key, 400, 1, 50000 - (i - from) * 5000)
        buyers[key] = 600
    end
    return list, buyers
end

H.test("crafting diversity: 8 crafted items listed, a limit of 8: no new craft; refills, Stock and vendor resells stay", function()
    local crafts, buyers = NewCrafts(601, 602)
    buyers["501"], buyers["132"], buyers["104"] = 600, 27, 27
    local FM, env, r = Setup(buyers, { tableInvestPicks = 5 })
    ListCrafted(FM, r, Keys(501, 508))
    Own(FM, { ["132"] = { 30, 30, 30, 30 } })
    crafts[#crafts + 1] = Craft("501", 400) -- a refill of an item you list crafted
    crafts[#crafts + 1] = Craft("132", 400) -- one you hold 30 of: a Stock pick
    local vendor = { key = "104", sell = 10000, usual = 10000, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 200,
        own = 0, sold12 = 10 }
    local out = { crafts = crafts, vendor = { vendor } }
    local picks = Compute(FM, env, out, View({ ["104"] = { ladder = { { 10000, 200 } }, qty = 200, own = 0 } }))
    H.same({ picks["501"] and picks["501"].kind, picks["501"] and picks["501"].extra }, { "craft", nil }, "the refill is a pick")
    H.same({ picks["132"] and picks["132"].kind, picks["132"] and picks["132"].extra }, { "stock", nil }, "the Stock pick too")
    H.same({ picks["104"] and picks["104"].kind, picks["104"] and picks["104"].extra }, { "vendor", nil }, "and the vendor resell")
    for _, key in ipairs({ "601", "602" }) do
        H.eq(picks[key] and picks[key].extra, true, key .. ": out of scope")
        H.eq(Uncolored(picks[key].reasons[1][2]), "Not in the plan: you list 8 crafted items already (Crafting diversity 8).",
            key .. ": why")
    end
    H.same({ out.pickPlan, out.pickShort }, { 3, "diversity" }, "3 of 5 picks: the summary names the limit")
    -- the limit 0: no limit, the plan of before 1.107
    FM, env, r = Setup(buyers, { tableInvestPicks = 5 })
    ListCrafted(FM, r, Keys(501, 508))
    FM.FilterSet("picks").craftDiversity = 0
    crafts = NewCrafts(601, 602)
    picks = Compute(FM, env, { crafts = crafts })
    H.same({ picks["601"].extra, picks["602"].extra }, { nil, nil }, "0: both new crafts are picks")
    -- Exclude crafting: nothing to limit
    FM, env, r = Setup(buyers, { tableInvestPicks = 5 })
    ListCrafted(FM, r, Keys(501, 508))
    FM.FilterSet("picks").noCraft = true
    out = { crafts = { Craft("132", 400) } }
    Own(FM, { ["132"] = { 30, 30, 30, 30 } })
    picks = Compute(FM, env, out)
    H.eq(picks["132"] and picks["132"].kind, "stock", "the Stock pick")
end)

H.test("crafting diversity: 5 crafted items listed and 8: at most 3 new crafts, the best of the plan's order", function()
    local crafts, buyers = NewCrafts(601, 605)
    local FM, env, r = Setup(buyers, { tableInvestPicks = 6 })
    ListCrafted(FM, r, Keys(501, 505), { "506", "507", "508" }) -- 3 more listed, bought or gathered: not counted
    local out = { crafts = crafts }
    local picks = Compute(FM, env, out)
    for _, key in ipairs({ "601", "602", "603" }) do H.eq(picks[key] and not picks[key].extra, true, key .. " in the plan") end
    for _, key in ipairs({ "604", "605" }) do
        H.eq(picks[key] and picks[key].extra, true, key .. ": out of scope")
        H.eq(Uncolored(picks[key].reasons[1][2]), "Not in the plan: you list 5 crafted items and the plan crafts 3 new "
            .. "ones (Crafting diversity 8).", key .. ": why")
    end
    H.same({ out.pickPlan, out.pickShort }, { 3, "diversity" }, "the summary")
    -- a limit of 6: one place
    FM, env, r = Setup(buyers, { tableInvestPicks = 6 })
    ListCrafted(FM, r, Keys(501, 505))
    FM.FilterSet("picks").craftDiversity = 6
    picks = Compute(FM, env, { crafts = NewCrafts(601, 605) })
    H.same({ picks["601"].extra, picks["602"].extra }, { nil, true }, "the best new craft only")
    H.eq(Uncolored(picks["602"].reasons[1][2]), "Not in the plan: you list 5 crafted items and the plan crafts 1 new one "
        .. "(Crafting diversity 6).", "why")
end)

H.test("crafting diversity: the dynamic count follows the limit", function()
    -- four crafts held at 1g each by their room: all four with no limit (the dynamic count test above), two places here
    local FM, env, r = Setup(HELD_BUYERS, Budget(10), 1000000)
    ListCrafted(FM, r, Keys(501, 506))
    local out = { crafts = HeldSmall() }
    local picks = Compute(FM, env, out)
    H.same({ out.pickSlots, out.pickPlan, out.pickCountWhy }, { 2, 2, "diversity" }, "two places: the limit's")
    H.same({ picks["401"].extra, picks["402"].extra, picks["403"].extra, picks["404"].extra }, { nil, nil, true, true },
        "the two best in the plan")
    -- no place free at all: one place, the reason still the limit's
    FM, env, r = Setup(HELD_BUYERS, Budget(10), 1000000)
    ListCrafted(FM, r, Keys(501, 508))
    out = { crafts = HeldSmall() }
    picks = Compute(FM, env, out)
    H.same({ out.pickPlan, out.pickCountWhy }, { 0, "diversity" }, "no pick: the limit's")
    H.eq(picks["401"] and picks["401"].extra, true, "the best one out of scope")
end)

-- FRV-453: a craft (Craft and sell, Craft and wait) whose materials your bags, bank and mail cover buys nothing: it joins
-- the plan whatever Crafting diversity says, crafting only what your materials cover after the picks ranked above it
-- took theirs, and still takes a place. A recipe to learn never does, nothing does with Exclude stock for crafting
local HELD_NOTE = "Crafting diversity does not limit it: your bags, bank and mail hold its materials, it buys nothing."

H.test("crafting diversity: a craft whose materials you hold buys nothing and joins whatever the limit says", function()
    -- the limit full (8 listed, 8): two new crafts of 100 each, their material in your bags
    local crafts, buyers = NewCrafts(601, 602)
    local FM, env, r = Setup(buyers, { tableInvestPicks = 5 })
    ListCrafted(FM, r, Keys(501, 508))
    Own(FM, { ["900"] = { 250, 250, 250, 250 } })
    local out = { crafts = crafts }
    local picks = Compute(FM, env, out)
    for _, key in ipairs({ "601", "602" }) do
        local pick = picks[key]
        H.same({ pick and pick.kind, pick and pick.extra, pick and pick.made, pick and pick.invest }, { "craft", nil, 100, 0 },
            key .. ": in the plan, its 100 from your materials, nothing bought")
        H.eq(Uncolored(pick.reasons[1][2]), HELD_NOTE, key .. ": its tooltip says why")
    end
    H.eq(out.pickShort ~= "diversity", true, "the limit made the plan no smaller")
    -- with nothing held the same two stay out, as before
    FM, env, r = Setup(buyers, { tableInvestPicks = 5 })
    ListCrafted(FM, r, Keys(501, 508))
    picks = Compute(FM, env, { crafts = NewCrafts(601, 602) })
    H.same({ picks["601"].extra, picks["602"].extra }, { true, true }, "nothing held: both out of scope")
end)

H.test("crafting diversity: materials you hold go to the picks by rank, a pick crafts only what they cover", function()
    local crafts, buyers = NewCrafts(601, 603)
    -- a recipe to learn of the same material: never let in by what you hold
    local learn = Craft("604", 400, 1, 50000)
    learn.learned = false
    learn.craft.learn = { { kind = "trainer", req = 0, price = 100, level = 0, where = "Bob, Town" } }
    crafts[#crafts + 1] = learn
    buyers["604"] = 600
    local FM, env, r = Setup(buyers, { tableInvestPicks = 6 })
    ListCrafted(FM, r, Keys(501, 508))
    Own(FM, { ["900"] = { 150, 150, 150, 150 } })
    local picks = Compute(FM, env, { crafts = crafts })
    H.same({ picks["601"].extra, picks["601"].made, picks["601"].invest }, { nil, 100, 0 }, "the best: its whole batch")
    H.same({ picks["602"].extra, picks["602"].made, picks["602"].invest }, { nil, 50, 0 },
        "the next: the 50 left, nothing bought (no double counting)")
    H.eq(picks["603"] and picks["603"].extra, true, "the third: nothing left, out of scope")
    -- its note (FRV-547: one sentence, the cause and the pick it came after): the limit, which counts the held picks'
    -- places
    H.eq(Uncolored(picks["603"].reasons[1][2]), "Not in the plan: after pick #2 you list 8 crafted items and the plan crafts "
        .. "2 new ones (Crafting diversity 8).", "the third: after the two picks, the limit")
    H.eq(picks["604"] and picks["604"].extra, true, "the recipe to learn: out of scope")
    -- one craft's material of a batch of 100: one craft
    FM, env, r = Setup(buyers, { tableInvestPicks = 6 })
    ListCrafted(FM, r, Keys(501, 508))
    Own(FM, { ["900"] = { 1, 1, 1, 1 } })
    picks = Compute(FM, env, { crafts = NewCrafts(601, 601) })
    H.same({ picks["601"].extra, picks["601"].made, picks["601"].invest }, { nil, 1, 0 }, "one held: one craft, in the plan")
end)

H.test("crafting diversity: Exclude stock for crafting lets no held craft in; the default is 12", function()
    local crafts, buyers = NewCrafts(601, 602)
    local FM, env, r = Setup(buyers, { tableInvestPicks = 5 })
    H.same({ FM.FILTER_DEFAULTS.craftDiversity, FM.FilterSet("picks").craftDiversity }, { 12, 12 }, "12 by default")
    ListCrafted(FM, r, Keys(501, 508))
    FM.FilterSet("picks").noStock = true
    Own(FM, { ["900"] = { 1000, 1000, 1000, 1000 } })
    local picks = Compute(FM, env, { crafts = crafts })
    H.same({ picks["601"].extra, picks["602"].extra }, { true, true }, "your stock counts for no craft: both out of scope")
end)

-- FRV-782: a craft that earns too little at the AH's material prices while you hold materials for at least one of it is
-- judged from those alone, at what they bring sold back after the cut. The Gloves: 5g 34s 47c a craft on the AH, yours
-- bring 5g 07s 61c a craft sold back
local GLOVES_VIEW = { ["900"] = { ladder = { { 53434, 100000 } }, qty = 100000, own = 0 } }

local function Gloves(sell, key)
    local row = Craft(key or "711", 400, 1, sell)
    row.cost, row.parts[1].unit, row.profit = 53447, 53447, sell * 0.95 - 53447
    return row
end

-- The plan of one Gloves row at `sell` with `n` of its material in your bags. opts: settings, filters, carry, crafted (the
-- units its carry has made), rows (more craft rows), finished (Gloves you hold), soldBack (pickSoldBack of the plan before)
local function GlovesPlan(sell, n, opts)
    opts = opts or {}
    local FM, env = Setup({ ["711"] = 600, ["712"] = 600 }, opts.settings)
    for k, v in pairs(opts.filters or {}) do FM.FilterSet("picks")[k] = v end
    local made = opts.finished or 0
    Own(FM, { ["900"] = { n, n, n, n }, ["711"] = { made, made, made, made } })
    if opts.crafted then FM.CraftedSince = function(key) return key == "711" and opts.crafted or 0 end end
    local row = Gloves(sell)
    if opts.change then opts.change(row, FM) end
    local out, done = { crafts = { row } }, false
    for _, r in ipairs(opts.rows or {}) do table.insert(out.crafts, r) end
    FM.ComputePicks(out, { view = View(GLOVES_VIEW), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
        carry = opts.carry, soldBack = opts.soldBack }, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    local byKey = {}
    for _, pick in ipairs(out.picks) do byKey[pick.key] = pick end
    return byKey["711"], out.pickWhy["711"], out, byKey
end

local function Summary(pick)
    return { pick and pick.kind, pick and pick.extra, pick and pick.made, pick and pick.invest, pick and pick.fromHeld }
end

H.test("held materials: under the minimum at the AH's prices, they earn it sold back: a pick of the crafts you hold", function()
    local pick = GlovesPlan(60000, 9)
    H.same(Summary(pick), { "craft", nil, 9, 0, true }, "9 from your materials, nothing bought")
    H.eq(Uncolored(pick.reasons[1][2]), "Crafted from the materials you hold, counted at what they bring sold back: at the "
        .. "AH's material prices it would not earn your minimum profit.", "its tooltip says why")
    H.eq(math.floor(pick.unitCost), 50761, "at what they bring sold back")
    H.eq(StepStarting(pick, "buy"), nil, "no buy step")
    -- the batch stays the limit: 400 circulate a day, 100 at most
    pick = GlovesPlan(60000, 500)
    H.same(Summary(pick), { "craft", nil, 100, 0, true }, "never more than the batch")
end)

H.test("held materials: they bring more sold back: no pick, the reason names the crafts and both numbers", function()
    local pick, why = GlovesPlan(52252, 9)
    H.eq(pick, nil, "no pick")
    H.eq(Uncolored(why), "You hold materials for 9: sold back they bring 5g 7s 61c a craft, crafted 4g 96s 39c after the cut", "the reason")
    -- crafting brings more, but not your minimum: the reason adds it
    pick, why = GlovesPlan(56000, 9)
    H.eq(pick, nil, "no pick")
    H.eq(Uncolored(why), "You hold materials for 9: sold back they bring 5g 7s 61c a craft, crafted 5g 32s 0c after the cut; "
        .. "under your minimum profit per item, 10% = 50s 76c", "both numbers and the minimum")
end)

H.test("held materials: nothing held (or stock excluded, another profession, crafting off) is dropped as before", function()
    local _, today = GlovesPlan(60000, 0)
    H.eq(Uncolored(today), "under your minimum profit per item, 10% = 53s 45c", "nothing held")
    local pick, why = GlovesPlan(60000, 9, { filters = { noStock = true } })
    H.same({ pick, why }, { nil, today }, "Exclude stock for crafting")
    pick, why = GlovesPlan(60000, 9, { filters = { noCraft = true } })
    H.eq(pick, nil, "Exclude crafting")
    H.eq(Uncolored(why), "crafting is off (Exclude crafting)", "its reason")
    pick, why = GlovesPlan(60000, 9, { change = function(row) row.learned = false end })
    H.eq(pick, nil, "a recipe to learn is never judged from held materials")
    -- two a craft and one held: no whole craft
    pick, why = GlovesPlan(60000, 1, { change = function(row)
        row.parts[1].n, row.parts[1].unit = 2, 26723
    end })
    H.same({ pick, why }, { nil, today }, "materials for less than one craft")
end)

H.test("held materials: a carried pick goes on from them, without them it is judged as before", function()
    local carry = { ["711"] = { target = 9, since = 1, held = 0 } }
    local pick = GlovesPlan(60000, 5, { carry = carry, crafted = 4 })
    H.same({ pick and pick.made, pick and pick.target, pick and pick.invest }, { 5, 9, 0 }, "4 made, 5 to go")
    -- fewer than its target asks for: the target is what they cover, the make step asks for no more
    pick = GlovesPlan(60000, 3, { carry = carry, crafted = 4 })
    H.same({ pick and pick.made, pick and pick.target }, { 3, 7 }, "3 more, of 7")
    local none, why = GlovesPlan(60000, 0, { carry = carry, crafted = 4 })
    H.same({ none, Uncolored(why) }, { nil, "under your minimum profit per item, 10% = 53s 45c" }, "nothing held: as before")
end)

H.test("held materials: all crafted: the plan still lists the units you hold, at what the materials brought (FRV-792)", function()
    local pick, _, out = GlovesPlan(60000, 9)
    local soldBack = out.pickSoldBack
    H.same({ soldBack["711"].cost, soldBack["711"].units }, { pick.unitCost, 9 }, "the plan keeps what its Gloves cost")
    pick, _, out = GlovesPlan(60000, 0, { finished = 9, soldBack = soldBack })
    H.same({ pick and pick.kind, pick and pick.extra, pick and pick.listUnits, pick and pick.invest }, { "stock", nil, 9, 0 }, "a Stock pick")
    H.same({ math.floor(pick.unitCost), pick.profitUnits }, { 50761, 9 }, "at the cost of the pick that made them")
    local text = ""
    for _, line in ipairs(pick.reasons) do
        if line[2] == "Profit per item" then text = Uncolored(line[3]) end
    end
    H.eq(text, "62s 39c  against 5g 7s 61c: what the materials you held brought sold back", "its tooltip")
    -- some of them listed or sold: the pick's profit is still of all 9, and it goes on in the plan after
    pick, _, out = GlovesPlan(60000, 0, { finished = 4, soldBack = out.pickSoldBack })
    H.same({ pick and pick.listUnits, pick and pick.profitUnits, out.pickSoldBack["711"].units }, { 4, 9, 9 }, "4 left to list")
    -- the last one gone: forgotten, judged as before
    local none, why
    none, why, out = GlovesPlan(60000, 0, { soldBack = out.pickSoldBack })
    H.same({ none, Uncolored(why), next(out.pickSoldBack) }, { nil, "under your minimum profit per item, 10% = 53s 45c" }, "none held")
    -- units you hold that no such pick made: no pick, as before
    none, why = GlovesPlan(60000, 0, { finished = 9 })
    H.same({ none, Uncolored(why) }, { nil, "under your minimum profit per item, 10% = 53s 45c" }, "bought Gloves")
end)

H.test("held materials: finished units with some materials left or in progress (FRV-792)", function()
    local soldBack = { ["711"] = { cost = 50761, units = 9 } }
    -- materials for 3 more: the craft goes on and lists the finished ones with them
    local pick = GlovesPlan(60000, 3, { finished = 6, soldBack = soldBack })
    H.same({ pick and pick.kind, pick and pick.made, pick and pick.listUnits }, { "craft", 3, 9 }, "3 more, all 9 listed")
    -- the price fell and the materials bring more sold back than crafted: no craft, and the finished ones earn less than
    -- your minimum. Made of cheaper materials the finished ones reach it
    local none, why = GlovesPlan(55000, 3, { finished = 6, soldBack = soldBack })
    H.eq(none, nil, "under your minimum for them too")
    H.eq(Uncolored(why):find("You hold materials for 3", 1, true), 1, "the reason is the craft's: " .. tostring(why))
    pick = GlovesPlan(55000, 3, { finished = 6, soldBack = { ["711"] = { cost = 45000, units = 9 } } })
    H.same({ pick and pick.kind, pick and pick.listUnits }, { "stock", 6 }, "made when the materials were cheaper: listed")
    -- a pick in progress whose materials you sold: the 4 made are listed
    pick = GlovesPlan(60000, 0, { finished = 4, crafted = 4, carry = { ["711"] = { target = 9, since = 1, held = 0 } }, soldBack = soldBack })
    H.same({ pick and pick.kind, pick and pick.listUnits }, { "stock", 4 }, "the 4 made")
    -- Exclude crafting: units to list stay a pick
    pick = GlovesPlan(60000, 0, { finished = 9, soldBack = soldBack, filters = { noCraft = true } })
    H.same({ pick and pick.kind, pick and pick.listUnits }, { "stock", 9 }, "Exclude crafting")
end)

H.test("held materials: in a risen market a pick of as many as earn (FRV-784)", function()
    -- its week 5g 75s, the cheapest now 7g 25s, 9 buyers: 9 crafts count at 5g 75s, 3 at 5g 90s, 1 at 6g 5s
    local function Risen(row, FM)
        row.history, row.usual, row.capped, row.buyers8, row.sellSrc = 57500, 70000, 72500, 9, "blend"
        row.sell, row.listAt = FM.CountAt(row, 1), FM.RisenListPrice(72500, 57500)
        row.profit = row.sell * 0.95 - row.cost
    end
    local pick, why = GlovesPlan(60500, 9, { change = Risen })
    H.same(Summary(pick), { "craft", nil, 3, 0, true }, "3 of the 9 " .. Uncolored(why or ""))
    H.same({ pick.marketAt, pick.listAt }, { 59000, 65000 }, "sized at 5g 90s, listed at 6g 50s")
    pick = GlovesPlan(60500, 2, { change = Risen })
    H.same(Summary(pick), { "craft", nil, 2, 0, true }, "materials for 2: both")
end)

H.test("held materials: a better craft takes them first", function()
    -- 712 earns at the AH's prices too and uses the same material: its batch takes all 9, nothing is left for 711
    local better = Gloves(90000, "712")
    local pick, _, _, byKey = GlovesPlan(60000, 9, { rows = { better }, settings = { tableInvestPicks = 1 } })
    H.eq(byKey["712"] and byKey["712"].extra, nil, "the better one is in the plan")
    H.eq(pick and not pick.extra or false, false, "the other is not")
end)

H.test("held materials: the Profit's amount is of the whole pick of the crafts they cover", function()
    local both = { tableProfitManual = true, tableProfitAmount = 10000, tableProfitLogic = "both" }
    local pick = GlovesPlan(60000, 9, { settings = both })
    H.same(Summary(pick), { "craft", nil, 9, 0, true }, "9 crafts earn over 1g together")
    local none, why = GlovesPlan(60000, 1, { settings = both })
    H.eq(none, nil, "one craft earns 62s")
    H.eq(Uncolored(why), "You hold materials for 1: sold back they bring 5g 7s 61c a craft, crafted 5g 70s 0c after the cut; it "
        .. "earns 62s 39c on its 1 unit, under 1g 0s 0c per pick", "the reason")
end)

H.test("held materials: a craft in a dip whose wait gives no pick is judged from them too", function()
    -- 24% under usual, but the price was never back in the last days: no wait; the material costs 13s 57c, yours bring
    -- `back` a craft sold back, crafted 13s 28c after the cut
    local function Dip(ladder, n)
        local FM, env, r = Setup({ ["820"] = 30 }, nil, 100000)
        r.items["820"] = { d = PricedRecords(30, { { 1440, 1398 }, { 1080, 1398 }, { 720, 1398 }, { 360, 1398 } }) }
        local craft, view = DipMarket(FM, "820", 1357, 1328)
        local get = view.Get
        view.Get = function(key)
            if key == "900" then return { ladder = { { ladder, 100000 } }, qty = 100000, own = 0 } end
            return get(key)
        end
        Own(FM, { ["900"] = { n, n, n, n } })
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)["820"], out.pickWhy["820"]
    end
    H.same(Summary((Dip(1250, 9))), { "craft", nil, 9, 0, true }, "11s 86c sold back: a pick of 9")
    local none, why = Dip(1350, 9)
    H.eq(none, nil, "12s 82c sold back: under the minimum")
    H.eq(Uncolored(why):find("You hold materials for 9: sold back they bring 12s 82c a craft, crafted 13s 28c", 1, true), 1,
        "the reason: " .. tostring(why))
    none, why = Dip(1250, 0)
    H.eq(none, nil, "nothing held")
    H.eq(Uncolored(why):find("under your minimum", 1, true), 1, "as before: " .. tostring(why))
end)

-- FRV-91: a recipe above your character level is no candidate unless "Over character level" allows it; then it is
-- "Level for" information (never a step of the plan): it cannot be learned yet. Learned recipes never are affected.
local function LevelRecipe(key, level, req)
    local row = Craft(key, 60)
    row.learned = false
    row.craft.learn = { { kind = "trainer", req = req or 0, price = 100, level = level, where = "Bob, Town" } }
    return row
end

local function HasLevel(out, key)
    for _, p in ipairs(out.pickLevels or {}) do
        if p.key == key then return true end
    end
    return false
end

H.test("picks: at level 43 a recipe that needs level 45 is no pick, the reason names the option", function()
    local FM, env = Setup({ ["134"] = 27, ["135"] = 27 })
    env.UnitLevel = function() return 43 end
    local out = { crafts = { LevelRecipe("134", 45), Craft("135", 60) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["134"], nil, "no pick")
    H.eq(HasLevel(out, "134"), false, "no Level for row")
    H.eq(out.pickWhy["134"], "needs level 45, you are 43 (Over character level is off)", "the reason")
    H.eq(picks["135"] ~= nil, true, "a learned recipe is never held back by the level")
end)

H.test("picks: Over character level with a cap of 2: the level 45 recipe is Level for information", function()
    local FM, env = Setup({ ["134"] = 27 })
    env.UnitLevel = function() return 43 end
    local set = FM.FilterSet("picks")
    set.overLevel, set.overLevelCap = true, 2
    local out = { crafts = { LevelRecipe("134", 45) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["134"], nil, "not in the plan: it cannot be learned yet")
    H.eq(HasLevel(out, "134"), true, "a Level for row")
    H.eq(out.pickWhy["134"], "needs level 45 (you are 43), one of the best recipes to level for", "the reason")
    -- a cap of 1 is not enough
    FM, env = Setup({ ["134"] = 27 })
    env.UnitLevel = function() return 43 end
    set = FM.FilterSet("picks")
    set.overLevel, set.overLevelCap = true, 1
    out = { crafts = { LevelRecipe("134", 45) } }
    Compute(FM, env, out)
    H.eq(out.pickWhy["134"], "needs level 45, you are 43 (Over character level cap is 1)", "over the cap")
end)

-- FRV-534: a trainer's recipe of a trainer you have not opened yet (an estimated skill, no price) is never a pick, as
-- no estimated route is
H.test("picks: a recipe of a trainer not opened yet is no pick: its price and skill are not known yet", function()
    local FM, env = Setup({ ["134"] = 27, ["135"] = 27 })
    local row = Craft("134", 60)
    row.learned = false
    row.craft.learn = { { kind = "trainer", unvisited = true, req = 1, est = true, where = "a Blacksmithing trainer" } }
    local out = { crafts = { row, Craft("135", 60) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["134"], nil, "no pick")
    H.eq(out.pickWhy["134"], "recipe price or skill requirement not known yet", "the reason")
    H.eq(picks["135"] ~= nil, true, "the learned recipe still is one")
end)

-- FRV-533, FRV-535: a vendor paid in items counts at the pass's price of them (row.learnPrices) and the pick names
-- them; one paid in something without a price, and a plan that only drops, are no pick, the reason names them
H.test("picks: a recipe paid in items is learned at their price; Merchant's Favor and a drop are no pick", function()
    local function Plan(route, price)
        local FM, env = Setup({ ["134"] = 27 })
        WithSources(FM, env)
        local row = Craft("134", 60)
        row.learned, row.craft.profName = false, "Blacksmithing"
        row.craft.learn = { route }
        row.learnPrices = { [route] = price }
        local out = { crafts = { row } }
        return Compute(FM, env, out)["134"], out.pickWhy["134"]
    end
    local pick = Plan({ kind = "vendor", req = 0, where = "Gorhak, Desolace", npc = "Gorhak", gold = 0,
        costs = { { name = "Carved Centaur Totem", n = 15, key = "254432" } } }, 100)
    H.eq(pick and pick.kind, "learn", "15 totems for 1s: learn and make")
    H.eq(Uncolored(pick.steps[1]), "learn at Gorhak (15 Carved Centaur Totem, 1s 0c)", "the step names them")
    H.eq(pick.shopping[1], "254432", "a click searches them first")
    local none, why = Plan({ kind = "vendor", req = 0, where = "Stondry Darkhammer, Three Corners", npc = "Stondry Darkhammer",
        gold = 0, costs = { { name = "Merchant's Favor", n = 30 } } })
    H.same({ none, why }, { nil, "its plan costs 30 Merchant's Favor at Stondry Darkhammer" }, "no price: no pick")
    none, why = Plan({ kind = "vendor", req = 0, where = "Gorhak, Desolace", npc = "Gorhak", gold = 0,
        repReq = { faction = "Magram Clan Centaur", standing = 6 },
        costs = { { name = "Carved Centaur Totem", n = 15, key = "254432" } } }, 100)
    H.same({ none, why }, { nil, "needs Honored with Magram Clan Centaur (you have no standing yet)" },
        "a standing you lack: no totems bought for it")
    none, why = Plan({ kind = "drop", req = 0, where = "drops from Gilnid (The Deadmines)", npc = "Gilnid",
        sources = { list = { { kind = "npc", name = "Gilnid", zone = "The Deadmines" } }, more = 0 } })
    H.same({ none, why }, { nil, "its plan only drops: Gilnid (The Deadmines)" }, "a drop: no pick")
end)

H.test("picks: a recipe your level allows is a pick that learns it", function()
    local FM, env = Setup({ ["134"] = 27 })
    env.UnitLevel = function() return 45 end
    local pick = Compute(FM, env, { crafts = { LevelRecipe("134", 45) } })["134"]
    H.eq(pick and pick.kind, "learn", "learn and make")
end)

-- FRV-477: learning a vendor's pattern at a price your Bartering lowered names the discount in the learn step, as a
-- purchase at a vendor does; a trainer's price has none
H.test("picks: learning at a vendor with Bartering 2/2 names its -10%, at a trainer nothing", function()
    local function Learn(route)
        local FM, env = Setup({ ["134"] = 27 })
        WithSources(FM, env)
        env.UnitLevel = function() return 45 end
        local row = LevelRecipe("134", 45)
        row.craft.learn = { route }
        local pick = Compute(FM, env, { crafts = { row } })["134"]
        H.eq(pick and pick.kind, "learn", "learn and make")
        return pick.steps[1]
    end
    local vendor = Learn({ kind = "vendor", req = 0, price = 100, level = 45, where = "Drac Roughcut, Duskwood", barter = 2 })
    H.eq(vendor:find("^learn at Drac Roughcut %(.-, %-10%%%)$") ~= nil, true, "the vendor's: " .. vendor)
    local trainer = Learn({ kind = "trainer", req = 0, price = 100, level = 45, where = "Bob, Town", barter = 2 })
    H.eq(trainer:find("%", 1, true), nil, "the trainer's: " .. trainer)
end)

-- FRV-12: another character's level not known (never saved by this version, none in ForeverArtisan): no limit, as on
-- Craft and Learn, never the logged-in character's level in its place
H.test("picks: another character's recipe at an unknown level is not held back by your level", function()
    local FM, env = Setup({ ["134"] = 27 })
    env.UnitLevel = function() return 30 end
    local recipe = LevelRecipe("134", 45)
    recipe.craft.other, recipe.craft.char, recipe.craft.charName = true, "Bankalt", "Bankalt"
    FM.GetSettings().tableChar = "all"
    local out = { crafts = { recipe } }
    local pick = Compute(FM, env, out)["134"]
    H.eq(pick and pick.kind, "learn", "learn and make on Bankalt: your level 30 does not count")
end)

-- FRV-12: another character's recipe counts that character's level (craft.charLevel), its pick names the character
H.test("picks: another character's recipe counts its own level, its pick names the character", function()
    local FM, env = Setup({ ["134"] = 27, ["135"] = 27 })
    env.UnitLevel = function() return 60 end
    local recipe = LevelRecipe("134", 45)
    recipe.craft.other, recipe.craft.char, recipe.craft.charName, recipe.craft.charLevel = true, "Bankalt", "Bankalt", 40
    local known = Craft("135", 60)
    known.craft.other, known.craft.char, known.craft.charName, known.craft.charClass = true, "Bankalt", "Bankalt", "MAGE"
    local out = { crafts = { recipe, known } }
    Compute(FM, env, out)
    H.eq(out.pickWhy["135"], "a recipe of another of your characters (Character)", "the logged-in one chosen: not Bankalt's")
    FM.GetSettings().tableChar = "all"
    local picks = Compute(FM, env, out)
    H.eq(picks["134"], nil, "Bankalt is 40: no pick, though you are 60")
    H.eq(out.pickWhy["134"], "needs level 45, Bankalt is 40 (Over character level is off)", "the reason names Bankalt")
    H.eq(picks["135"] and picks["135"].char, "Bankalt", "the pick of Bankalt's recipe names it")
    H.eq(picks["135"].charClass, "MAGE", "in its class color")
end)

-- FRV-89: "Over skill level" on Picks: a recipe above your skill is Level for information up to the cap only. The skill
-- is the recipe's own (craft.skillNow, its character's skill: FRV-12), as trade/sources/ makes it
local function SkillRecipe(key, req)
    local row = LevelRecipe(key, 0, req)
    row.craft.skillNow = 280
    return row
end

H.test("picks: a recipe above your skill is Level for within Over skill level's cap, else no candidate", function()
    local profs = { profs = { { short = "lw", skill = 280 } } }
    local FM, env = Setup({ ["136"] = 27 })
    local out = { crafts = { SkillRecipe("136", 290) } }
    Compute(FM, env, out, nil, profs)
    H.eq(HasLevel(out, "136"), true, "10 above with the default cap 10: Level for")
    H.eq(out.pickWhy["136"], "needs skill 290 (you have 280), one of the best recipes to level for", "the reason")
    FM, env = Setup({ ["136"] = 27 })
    FM.FilterSet("picks").overSkillCap = 5
    out = { crafts = { SkillRecipe("136", 290) } }
    Compute(FM, env, out, nil, profs)
    H.eq(out.pickWhy["136"], "needs skill 290, you have 280 (Over skill level cap is 5)", "over the cap")
    FM, env = Setup({ ["136"] = 27 })
    FM.FilterSet("picks").overSkill = false
    out = { crafts = { SkillRecipe("136", 290) } }
    Compute(FM, env, out, nil, profs)
    H.eq(out.pickWhy["136"], "needs skill 290, you have 280 (Over skill level is off)", "off")
end)

-- FRV-622 (review round 1 of PR 231): the units the character chosen holds of an item another character crafts stay a
-- Stock pick also when the chosen one has the recipe still to learn itself, whatever keeps it from learning it
H.test("picks: units you hold of another character's craft stay a Stock pick while your own recipe is unlearned", function()
    local profs = { profs = { { short = "lw", skill = 280 } } }
    -- yours to learn at skill req next to Bankalt's learned craft, 10 units in your bags (held false: none)
    local function Run(req, change, held)
        local FM, env = Setup({ ["136"] = 27 })
        local mine, theirs = SkillRecipe("136", req), Craft("136", 60)
        theirs.craft.other, theirs.craft.char, theirs.craft.charName = true, "Bankalt", "Bankalt"
        mine.variants = { mine, theirs }
        theirs.variants = mine.variants
        if change then change(FM, mine) end
        if held ~= false then Own(FM, { ["136"] = { 10, 10, 10, 10 } }) end
        local out = { crafts = { theirs } }
        return Compute(FM, env, out, nil, profs)["136"], out
    end
    local function Stock(pick, why)
        H.same({ pick and pick.kind, pick and pick.listUnits, pick and pick.char }, { "stock", 10, nil }, why)
    end
    Stock(Run(295, function(_, mine) mine.craft.later = true end), "above your skill: Learn's only")
    Stock(Run(295), "over Over skill level's cap of 10")
    Stock(Run(0, function(FM) FM.FilterSet("picks").learn = false end), "Include not learned recipes off")
    Stock(Run(290), "within the cap: listed, not only a recipe to level for")
    -- without units nothing changes: the reason is your own recipe's
    local pick, out = Run(295, nil, false)
    H.eq(pick, nil, "no units: no pick")
    H.eq(out.pickWhy["136"], "needs skill 295, you have 280 (Over skill level cap is 10)", "the reason")
    pick, out = Run(290, nil, false)
    H.eq(HasLevel(out, "136"), true, "within the cap: Level for")
    -- one you can learn now is the pick that learns it; at a price that does not pay back the units are the pick again
    -- (review round 2), and without units the reason is the recipe's
    local function Dear(_, mine) mine.craft.learn[1].price = 150000 end
    H.eq(Run(0).kind, "learn", "learned now: learn and make")
    Stock(Run(0, Dear), "learning it does not pay back")
    pick, out = Run(0, function(_, mine) mine.craft.learn[1].price = 400000 end, false)
    H.eq(pick, nil, "over one pick's share, no units: no pick")
    -- (with all the gold left it would not pay back either: that is what stops it, FRV-747)
    H.eq(Uncolored(out.pickWhy["136"]), "with all 90g 0s 0c left: the recipe would not pay back within 3 days of sales",
        "the reason is the recipe's")
    -- nobody else knows it: as before, no pick
    H.eq(Run(0, function(_, mine) Dear(nil, mine) mine.variants[2] = nil end), nil, "no other character knows it")
end)

-- The same with "All characters": Bankalt knows it but a filter leaves its craft out, you could learn it at a price that
-- does not pay back (review round 2 of PR 231)
H.test("picks: All characters, a known craft filtered out and a recipe that does not pay back leave the units a Stock pick", function()
    local FM, env = Setup({ ["136"] = 27 })
    local mine, theirs = SkillRecipe("136", 0), Craft("136", 60)
    mine.craft.learn[1].price = 290000 -- of one pick's 30g: ten crafts' materials are left, three days of theirs bring 25g 50s
    theirs.craft.other, theirs.craft.char, theirs.craft.charName = true, "Bankalt", "Bankalt"
    mine.variants = { mine, theirs }
    theirs.variants = mine.variants
    FM.GetSettings().tableChar = "all"
    FM.FilterSet("picks").skillUp = 1
    FM.SkillUpPasses = function(craft) return craft.char ~= "Bankalt" end
    FM.SkillUpLevel, FM.SkillUpWhenLearned, FM.SKILL_UP_NAMES = function() return nil end, function() return nil end, {}
    OnChars(FM, { ["136"] = { { "Bankalt", 10 } } }, true)
    local pick = Compute(FM, env, { crafts = { theirs } }, nil, { profs = { { short = "lw", skill = 280 } } })["136"]
    H.same({ pick and pick.kind, pick and pick.listUnits, pick and pick.char }, { "stock", 10, "Bankalt" },
        "Bankalt's units, Bankalt lists them")
end)

H.test("picks: Include not learned recipes off leaves recipes to learn out", function()
    local FM, env = Setup({ ["134"] = 27 })
    FM.FilterSet("picks").learn = false
    local out = { crafts = { LevelRecipe("134", 0) } }
    Compute(FM, env, out)
    H.eq(out.pickWhy["134"], "recipes to learn are off (Include not learned recipes)", "the reason")
end)

-- FRV-209: "Exclude crafting" and "Exclude AH flips" (Picks only, both off by default) next to "Exclude vendor flips".
-- Rule: Exclude crafting takes no pick that crafts (Craft and sell, Craft and wait, a recipe to learn or to level for);
-- the units of a craft you hold stay a Stock pick (review round 3: listing them crafts nothing); Exclude AH flips no
-- flip of the Flip tab; the other kinds stay, and an
-- excluded item's reason names the option. With all three checked the set excludes every kind (FM.PicksAllExcluded).
local function AllKinds()
    local vendor = { key = "104", sell = 10000, usual = 10000, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 200,
        own = 0, sold12 = 10 }
    local flip = { key = "105", kind = "under", sell = 9999, usual = 10000, top = 4000, units = 5, support = 55, wall = 10000, qty = 60,
        sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true, conf = 0.8 } }
    local view = View({
        ["104"] = { ladder = { { 10000, 200 } }, qty = 200, own = 0 },
        ["105"] = { ladder = { { 4000, 5 }, { 10000, 55 } }, qty = 60, own = 0 }
    })
    return { crafts = { Craft("100", 43), LevelRecipe("134", 0) }, vendor = { vendor }, flips = { flip } }, view
end

local KINDS_BUYERS = { ["100"] = 27, ["104"] = 27, ["105"] = 27, ["134"] = 27 }

H.test("picks: all four kinds are picks with the defaults, both new options start unchecked", function()
    local FM, env = Setup(KINDS_BUYERS)
    local set = FM.FilterSet("picks")
    H.eq(set.noCraft, false, "Exclude crafting off")
    H.eq(set.noFlip, false, "Exclude AH flips off")
    local out, view = AllKinds()
    local picks = Compute(FM, env, out, view)
    H.eq(picks["100"] and picks["100"].kind, "craft", "Craft and sell")
    H.eq(picks["134"] and picks["134"].kind, "learn", "a recipe to learn")
    H.eq(picks["104"] and picks["104"].kind, "vendor", "a vendor flip")
    H.eq(picks["105"] and picks["105"].kind, "flip", "an AH flip")
    H.eq(FM.PicksAllExcluded(), false, "not every kind excluded")
end)

-- Rule (FRV-68): a craft pick's tooltip has the sections it shares with the Craft tab (ui/RowTips.lua) in the Craft
-- tab's order, a vendor resell Sell and Market as on the Vendor flips, between their own; the plan's data goes with
-- them (pick.mats, pick.matRuns, pick.demand) and a pick keeps its row for their numbers. A flip keeps its own layout.
-- Result per craft has the profit and On AH the units listed: no Profit per item or Listed by others of its own
local function Sections(pick)
    local order = {}
    for _, r in ipairs(pick.reasons) do
        if r[1] == "s" or r[1] == "h" then order[#order + 1] = r[1] .. ":" .. r[2] end
    end
    return order
end

H.test("picks: a craft's and a vendor resell's tooltips have the shared sections in order, a flip its own", function()
    local FM, env = Setup(KINDS_BUYERS)
    local out, view = AllKinds()
    local picks = Compute(FM, env, out, view)
    local craft, learn, vendor = picks["100"], picks["134"], picks["104"]
    H.same(Sections(craft), { "s:recipe", "h:One listing", "s:materials", "s:result", "s:sell", "s:market",
        "h:Room on the AH", "h:Confidence" }, "Craft and sell")
    H.same(Sections(learn), { "s:recipe", "h:Learn it", "h:One listing", "s:materials", "s:result", "s:sell", "s:market",
        "h:Room on the AH", "h:Confidence" }, "a recipe to learn: Learn it after the recipe")
    H.same(Sections(vendor), { "h:One listing", "s:sell", "s:market", "h:Room on the AH", "h:Confidence" }, "a vendor resell")
    for _, line in ipairs(picks["105"].reasons) do H.eq(line[1] ~= "s", true, "a flip: no shared section") end
    H.eq(craft.row and craft.row.key, "100", "the row kept for the sections' numbers")
    H.eq(vendor.row and vendor.row.key, "104", "a vendor resell's row")
    H.eq(craft.matRuns, craft.runs, "the plan's crafts for the Materials header")
    H.eq(type(craft.mats) == "table" and next(craft.mats) ~= nil, true, "what the plan does with each material")
    H.eq(craft.demand and craft.demand.perDay ~= nil, true, "the plan's buyers for Market")
    H.eq(vendor.demand and vendor.demand.perDay ~= nil, true, "a vendor resell's")
    for _, pick in ipairs({ craft, learn, vendor }) do
        H.eq(LineOf(pick, "Profit per item"), nil, pick.key .. ": Result per craft has the profit")
        H.eq(LineOf(pick, "Listed by others"), nil, pick.key .. ": On AH has the units listed")
        H.eq(LineOf(pick, "Sells"), nil, pick.key .. ": what sells is its Confidence (FRV-1022)")
    end
    H.eq(LineOf(craft, "Deposit") ~= nil, true, "the deposit in the plan's lines")
end)

H.test("picks: Exclude crafting leaves out crafts and recipes, vendor and AH flips stay", function()
    local FM, env = Setup(KINDS_BUYERS)
    FM.FilterSet("picks").noCraft = true
    local out, view = AllKinds()
    local picks = Compute(FM, env, out, view)
    H.eq(picks["100"], nil, "no craft pick")
    H.eq(picks["134"], nil, "no recipe to learn")
    H.eq(out.pickWhy["100"], "crafting is off (Exclude crafting)", "the craft's reason")
    H.eq(out.pickWhy["134"], "crafting is off (Exclude crafting)", "the recipe's reason")
    H.eq(picks["104"] and picks["104"].kind, "vendor", "the vendor flip stays")
    H.eq(picks["105"] and picks["105"].kind, "flip", "the AH flip stays")
    -- no "Level for" information either: a recipe above your level is a crafting pick too
    FM, env = Setup({ ["136"] = 27 })
    env.UnitLevel = function() return 43 end
    set = FM.FilterSet("picks")
    set.overLevel, set.noCraft = true, true
    out = { crafts = { LevelRecipe("136", 45) } }
    Compute(FM, env, out)
    H.eq(HasLevel(out, "136"), false, "no Level for row")
    H.eq(out.pickWhy["136"], "crafting is off (Exclude crafting)", "its reason")
end)

H.test("picks: Exclude crafting keeps the Stock pick of a craft you hold, it makes nothing", function()
    local FM, env = Setup({ ["100"] = 27 })
    FM.Owned = function(key) if key == "100" then return 30, 30, 30, 30 end return 0, 0, 0 end
    local picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    H.eq(picks["100"] and picks["100"].kind, "stock", "the units you hold are a Stock pick")
    FM, env = Setup({ ["100"] = 27 })
    FM.Owned = function(key) if key == "100" then return 30, 30, 30, 30 end return 0, 0, 0 end
    FM.FilterSet("picks").noCraft = true
    picks = Compute(FM, env, { crafts = { Craft("100", 43) } })
    H.eq(picks["100"] and picks["100"].kind, "stock", "still a Stock pick: listing what you hold crafts nothing")
    H.eq(picks["100"].makeStep, nil, "no make step")
    -- what you do not hold is no pick
    FM, env = Setup({ ["100"] = 27 })
    FM.FilterSet("picks").noCraft = true
    local out = { crafts = { Craft("100", 43) } }
    picks = Compute(FM, env, out)
    H.eq(picks["100"], nil, "nothing held: no pick")
    H.eq(out.pickWhy["100"], "crafting is off (Exclude crafting)", "the reason")
end)

H.test("picks: Exclude AH flips leaves out the flip, crafts and vendor flips stay", function()
    local FM, env = Setup(KINDS_BUYERS)
    FM.FilterSet("picks").noFlip = true
    local out, view = AllKinds()
    local picks = Compute(FM, env, out, view)
    H.eq(picks["105"], nil, "no AH flip")
    H.eq(out.pickWhy["105"], "AH flips are off (Exclude AH flips)", "its reason")
    H.eq(picks["100"] and picks["100"].kind, "craft", "the craft stays")
    H.eq(picks["104"] and picks["104"].kind, "vendor", "the vendor flip stays")
end)

H.test("picks: all three exclusions leave no pick and say so, in Picks' set", function()
    local FM, env = Setup(KINDS_BUYERS)
    local set = FM.FilterSet("picks")
    set.noCraft, set.noVendor, set.noFlip = true, true, false
    H.eq(FM.PicksAllExcluded(), false, "two of three: not all")
    set.noFlip = true
    H.eq(FM.PicksAllExcluded(), true, "all three")
    local out, view = AllKinds()
    Compute(FM, env, out, view)
    H.eq(#out.picks, 0, "no pick, none out of scope")
    -- another tab's set does not count
    set.noFlip = false
    local craft = FM.FilterSet("latest")
    craft.noCraft, craft.noVendor, craft.noFlip = true, true, true
    H.eq(FM.PicksAllExcluded(), false, "Craft's set with all three: Picks' decides")
    set.noFlip = true
    -- a craft you hold is no Stock pick then either: the plan is empty (review round 5)
    FM, env = Setup({ ["100"] = 27 })
    FM.Owned = function(key) if key == "100" then return 30, 30, 30, 30 end return 0, 0, 0 end
    set = FM.FilterSet("picks")
    set.noCraft, set.noVendor, set.noFlip = true, true, true
    out = { crafts = { Craft("100", 43) } }
    Compute(FM, env, out)
    H.eq(#out.picks, 0, "units you hold: still no pick")
end)

H.test("picks: Picks' own filters count, never another tab's", function()
    local FM, env = Setup({ ["134"] = 27 })
    FM.FilterSet("latest").learn = false -- Craft's own: not Picks'
    local out = { crafts = { LevelRecipe("134", 0) } }
    H.eq(Compute(FM, env, out)["134"] ~= nil, true, "Craft's filters leave Picks as it is")
    FM, env = Setup({ ["134"] = 27 })
    FM.FilterSet("picks").learn = false
    out = { crafts = { LevelRecipe("134", 0) } }
    Compute(FM, env, out)
    H.eq(out.pickWhy["134"], "recipes to learn are off (Include not learned recipes)", "Picks' own set")
end)

-- FRV-278: Picks' Rarities. Rule: an item of a quality unchecked on Picks is no candidate (the crafted item of a craft
-- or a recipe, the item a vendor or AH flip resells), the plan fills from the others; the materials of any quality are
-- still bought; the selection of Craft, Vendor and Flip does not reach Picks; with every quality checked nothing changes
local RARITY_OF = { ["100"] = 2, ["134"] = 2, ["104"] = 1, ["105"] = 1, ["900"] = 1 } -- the material 900 is Common

local function SetupRarities()
    local FM, env = Setup(KINDS_BUYERS)
    FM.ItemQuality = function(key) return RARITY_OF[key] end
    return FM, env
end

H.test("picks: with Common unchecked no pick is of a Common item, an Uncommon craft of Common materials stays", function()
    local FM, env = SetupRarities()
    H.eq(FM.SetTableRarity("picks", 1, false), true, "Common unchecked on Picks")
    local out, view = AllKinds()
    local picks = Compute(FM, env, out, view)
    H.eq(picks["104"], nil, "no vendor flip of a Common item")
    H.eq(picks["105"], nil, "no AH flip of a Common item")
    H.eq(out.pickWhy["104"], "Common items are hidden (Rarities)", "the vendor flip's reason")
    H.eq(out.pickWhy["105"], "Common items are hidden (Rarities)", "the AH flip's reason")
    H.eq(picks["100"] and picks["100"].kind, "craft", "the Uncommon craft whose material is Common stays")
    H.eq(picks["134"] and picks["134"].kind, "learn", "the Uncommon recipe to learn stays")
    -- Uncommon unchecked too: the crafts go as well
    FM.SetTableRarity("picks", 2, false)
    out, view = AllKinds()
    picks = Compute(FM, env, out, view)
    H.eq(picks["100"], nil, "no craft of an Uncommon item")
    H.eq(out.pickWhy["100"], "Uncommon items are hidden (Rarities)", "its reason")
end)

H.test("picks: the Rarities of Craft, Vendor and Flip do not reach Picks; all checked changes nothing", function()
    local FM, env = SetupRarities()
    for _, tab in ipairs({ "latest", "vendor", "flips" }) do FM.SetTableRarity(tab, 1, false) end
    local out, view = AllKinds()
    local picks = Compute(FM, env, out, view)
    H.eq(picks["104"] and picks["104"].kind, "vendor", "the vendor flip stays a pick")
    H.eq(picks["105"] and picks["105"].kind, "flip", "the AH flip stays a pick")
    -- checked again: as with the defaults
    FM, env = SetupRarities()
    FM.SetTableRarity("picks", 1, false)
    FM.SetTableRarity("picks", 1, true)
    H.same(FM.GetSettings().tableRarities.picks, {}, "nothing unchecked is saved")
    out, view = AllKinds()
    picks = Compute(FM, env, out, view)
    for key, kind in pairs({ ["100"] = "craft", ["134"] = "learn", ["104"] = "vendor", ["105"] = "flip" }) do
        H.eq(picks[key] and picks[key].kind, kind, key .. " as with the defaults")
    end
end)

-- The limits of a tab's filters for recipes still to learn (Craft and Learn, trade/calc/): one way to learn it must
-- fit both the skill and the character level
H.test("recipes: one way to learn it must fit both limits; without a known way it passes", function()
    local FM = Setup({})
    local F = FM.FilterSet("latest")
    local skill, level = FM.RecipeLimits(F, 280, 43)
    H.eq(skill, 290, "the skill limit: 10 above by default")
    H.eq(level, 43, "the level limit: yours by default")
    F.overLevel, F.overLevelCap = true, 5
    H.eq(select(2, FM.RecipeLimits(F, 280, 43)), 48, "Over character level 5: 48")
    F.overSkill = false
    H.eq(FM.RecipeLimits(F, 280, 43), 280, "Over skill level off: your skill")
    H.eq(select(2, FM.RecipeLimits(F, 280, nil)), math.huge, "your level unknown: no level limit")
    local craft = { learnAll = { { req = 290, level = 45 }, { req = 300, level = 0 } } }
    H.eq(FM.RecipeFits(craft, 290, 43), false, "the first needs level 45, the second skill 300")
    H.eq(FM.RecipeFits(craft, 290, 45), true, "level 45 allowed")
    H.eq(FM.RecipeFits(craft, 300, 43), true, "skill 300 allowed")
    H.eq(FM.RecipeFits({ learnAll = { { req = 0 } } }, 0, 1), true, "an unknown level counts as none")
    H.eq(FM.RecipeFits({ learnAll = {} }, 0, 1), true, "no known way")
end)

H.test("picks: Exclude already listed items with the defaults also excludes a listing whose price is not known", function()
    -- a bid only auction in your auction list, no post of it: its value is not known
    local function Setup137(valueMin)
        local FM, env, r = Setup({ ["137"] = 27 }, { tableListedValueOn = true, tableListedShare8On = false })
        r.owned.Tester = { t = env.clock - 3600, list = table.concat({ B(1), "137", B(1), B(0), "a", B(80000) }, ":") }
        local set = FM.FilterSet("picks")
        set.noListed, set.listedValue = true, valueMin
        return FM, env
    end
    local FM, env = Setup137(1)
    local out = { crafts = { Craft("137", 400) } }
    H.eq(Compute(FM, env, out)["137"], nil, "1c: any listing excludes it")
    H.eq(out.pickWhy["137"], "you list 1 already (Exclude already listed items)", "the reason: a value of 1c is no threshold to name")
    FM, env = Setup137(2)
    H.eq(Compute(FM, env, { crafts = { Craft("137", 400) } })["137"] ~= nil, true, "2c: a listing worth nothing known stays a pick")
end)

---------------------------------------------------------------- the budget (FRV-95) and whose gold (FRV-36)
-- Rule: "%" checked (the default), the budget is X % of your gold, X from 1 to 100 (FRV-250: a larger X counts as
-- 100; 1 to 90 until 1.75); "Invest" checked, it is the amount set, capped at your gold (at 90% of it until 1.75).
-- "Allow picks budget over current gold" (settings panel): X up to 999, the amount uncapped, the plan sized as if you
-- had that gold. Without it the deposits of the plan's listings are paid from your gold too: what a pick buys and its
-- deposit fit in the gold the picks before it left.

H.test("budget: % of your gold, or the amount set, capped at your gold unless the option allows more", function()
    local FM = Setup({})
    local function Budget(settings, gold)
        local s = {}
        for k, v in pairs(settings) do s[k] = v end
        return FM.PicksBudget(gold or 10000, s)
    end
    local b = Budget({ tableInvestPct = 75 })
    H.eq(b.mode, "pct", "% checked")
    H.eq(b.budget, 7500, "75% of 1g")
    H.eq(Budget({ tableInvestPct = 95 }).budget, 9500, "95% stays 95% (FRV-250)")
    H.eq(Budget({ tableInvestPct = 99 }).budget, 9900, "99% too")
    H.eq(Budget({ tableInvestPct = 100 }).budget, 10000, "100%: all of your gold")
    H.same({ Budget({ tableInvestPct = 150 }).budget, Budget({ tableInvestPct = 150 }).pct }, { 10000, 100 }, "150 counts as 100")
    H.eq(Budget({ tableInvestPct = 150 }).cap, 10000, "the cap is your gold")
    H.eq(Budget({ tableInvestPct = 0 }).budget, 100, "at least 1%")
    H.eq(Budget({ tableInvestPct = 150, tablePicksOverGold = true }).budget, 15000, "over your gold: 150%")
    H.eq(Budget({ tableInvestPct = 5000, tablePicksOverGold = true }).pct, 999, "at most 999%")
    b = Budget({ tableInvestManual = true, tableInvestAmount = 5000, tableInvestPct = 10 })
    H.eq(b.mode, "manual", "Invest checked")
    H.eq(b.budget, 5000, "the 50s set, the % does not count")
    H.eq(b.capped, nil, "under your gold: not capped")
    b = Budget({ tableInvestManual = true, tableInvestAmount = 10000 })
    H.same({ b.budget, b.capped }, { 10000, nil }, "1g set with 1g of gold: all of it, not capped")
    b = Budget({ tableInvestManual = true, tableInvestAmount = 20000 })
    H.eq(b.budget, 10000, "2g set with 1g of gold: capped at the 1g")
    H.eq(b.capped, true, "and says so")
    H.eq(b.amount, 20000, "the amount set stays known")
    b = Budget({ tableInvestManual = true, tableInvestAmount = 20000, tablePicksOverGold = true })
    H.eq(b.budget, 20000, "over your gold: the 2g set")
    H.eq(b.capped, nil, "not capped")
end)

H.test("budget: the plan uses the amount set, and with the option a plan for more gold than you have", function()
    -- the amount alone checked (FRV-126: the two boxes are no longer one choice)
    local function Need(settings)
        local s = { tableInvestPicks = 1, tableInvestPctOn = not settings.tableInvestManual }
        for k, v in pairs(settings) do s[k] = v end
        local FM, env = Setup(FOUR_BUYERS, s, 10000)
        local out = { crafts = FourCrafts() }
        Compute(FM, env, out)
        return out.pickNeed, out.pickFunds
    end
    local need, funds = Need({})
    H.eq(need, 9000, "% checked: as before, 90% of 1g")
    H.eq(funds.mode, "pct", "the plan knows its budget")
    need, funds = Need({ tableInvestManual = true, tableInvestAmount = 5000 })
    H.eq(need, 5000, "50s set: 5 crafts of 10s")
    H.eq(funds.budget, 5000, "the plan's budget")
    need, funds = Need({ tableInvestManual = true, tableInvestAmount = 20000 })
    H.eq(need, 9000, "2g set, capped at the 1g: 9 crafts, a tenth with the deposits would need 1g 0s 10c")
    H.eq(funds.capped, true, "the plan says it was capped")
    need = Need({ tableInvestManual = true, tableInvestAmount = 20000, tablePicksOverGold = true })
    H.eq(need, 20000, "over your gold: 20 crafts for the 2g set")
    need = Need({ tableInvestPct = 150, tablePicksOverGold = true })
    H.eq(need, 15000, "150% of 1g: 15 crafts")
end)

-- FRV-250: a plan of all your gold pays its listings' deposits from it too (until 1.75 10% of it stayed free for them):
-- what the plan buys and its deposits never need more gold than you have when you post; with "Allow picks budget over
-- current gold" the plan is sized as if you had the budget and holds nothing back
H.test("budget: a plan of all your gold leaves the deposits of its listings covered", function()
    local function Plan(settings)
        local FM, env = Setup(FOUR_BUYERS, settings, 10000)
        FM.Deposit = nil -- the fallback deposit: 4% of the listing price for 8h, 20s a unit at 5g
        local out = { crafts = FourCrafts() }
        Compute(FM, env, out)
        return out
    end
    for _, n in ipairs({ 1, 3 }) do
        local out = Plan({ tableInvestPct = 100, tableInvestPicks = n })
        H.eq(out.pickPlan > 0, true, n .. " picks: a plan")
        H.eq(out.pickDeposits > 0, true, n .. " picks: its listings have deposits")
        H.eq(out.pickNeed + out.pickDeposits <= 10000, true, string.format("%d picks: buys %d + deposits %d within the 1g",
            n, out.pickNeed, out.pickDeposits))
        for _, p in ipairs(out.picks) do
            if not p.extra then
                H.eq(p.deposit, math.floor(p.listUnits * p.listAt * 0.04 + 0.5), n .. " picks: " .. p.key .. "'s deposit, its units at 4%")
            end
        end
    end
    local over = Plan({ tableInvestPct = 100, tableInvestPicks = 1, tablePicksOverGold = true })
    H.eq(over.pickNeed + over.pickDeposits > 10000, true, "with the option the deposits are not held back: the plan is sized for the budget")
end)

-- A Stock pick lists what you hold: with less gold than its deposit it cannot be posted, so it is none and says why
H.test("budget: units you hold whose deposit your gold does not pay are no pick", function()
    local ladder = { { 9000, 2 }, { 9100, 2 }, { 20000, 16 } }
    local flip = { key = "105", kind = "under", sell = 11000, usual = 10000, top = 9100, units = 4, support = 16, wall = 20000, qty = 20, sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 20, swing = 0.2, fresh = true, conf = 0.8 } }
    local function Plan(gold)
        local FM, env = Setup({ ["105"] = 27 }, { tableInvestPicks = 1 }, gold)
        FM.Owned = function(key) if key == "105" then return 3, 3, 3, 3 end return 0, 0, 0, 0 end
        FM.PaidBasis = function(_, n) return n, n * 5000 end
        local out = { flips = { flip } }
        local picks = Compute(FM, env, out, View({ ["105"] = { ladder = ladder, qty = 20, own = 0 } }))
        return picks["105"], out, FM
    end
    local pick, out = Plan(2) -- 2c of gold, the deposit of the 3 units is 3c
    H.eq(pick, nil, "no pick")
    H.eq(Uncolored(out.pickWhy["105"] or ""):find("^your gold left %(2c%) does not pay for it with the deposit of its listing %(3c%)") ~= nil,
        true, "why: " .. tostring(out.pickWhy["105"]))
    local FM
    pick, out, FM = Plan(3)
    H.eq(pick ~= nil and FM.PickKind(pick) or nil, "stock", "3c pay it: the Stock pick")
end)

-- Rule (FRV-36): with "Gold of all characters" (a Picks filter, default off) your gold is the logged-in character's
-- now plus the other characters' of this realm and faction as last recorded; the % applies to that sum. A character
-- forgotten with /ffm forget does not count.
H.test("budget: Gold of all characters adds your other characters' last recorded gold, a forgotten one does not count", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/Ledger.lua", "scan/Characters.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" })
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 10000 end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return n or 1 end -- 1c a unit, as Setup
    local r = FM.R()
    for key, perInterval in pairs(FOUR_BUYERS) do r.items[key] = { d = Records(perInterval) } end
    FM.GetSettings().tableInvestPicks = 1
    r.chars.Alt, r.chars.Banker = "HUNTER", "MAGE"
    r.goldLast = { Alt = { t = env.clock - 7200, copper = 30000 }, Banker = { t = env.clock - 60, copper = 60000 } }
    local function Plan()
        local out = { crafts = FourCrafts() }
        Compute(FM, env, out)
        return out
    end
    local out = Plan()
    H.eq(out.pickGold, 10000, "off: this character's gold")
    H.eq(out.pickNeed, 9000, "the plan as before")
    H.eq(#out.pickFunds.chars, 1, "one character counted")
    FM.FilterSet("picks").allGold = true
    out = Plan()
    H.eq(out.pickGold, 100000, "on: 1g + 3g + 6g")
    H.eq(out.pickFunds.all, true, "the summary says all characters")
    H.eq(#out.pickFunds.chars, 3, "three characters")
    H.eq(out.pickFunds.chars[1].current, true, "yours first")
    H.eq(out.pickFunds.chars[1].copper, 10000, "your gold now")
    local alt
    for _, c in ipairs(out.pickFunds.chars) do if c.key == "Alt" then alt = c end end
    H.eq(alt.copper, 30000, "the alt's gold")
    H.eq(alt.t, env.clock - 7200, "and when it was recorded")
    H.eq(out.pickBudget, 90000, "90% of the sum")
    H.eq(out.pickNeed, 90000, "the plan uses it")
    FM.ForgetCharacter("Banker")
    out = Plan()
    H.eq(out.pickGold, 40000, "the forgotten character's gold is gone")
    H.eq(#out.pickFunds.chars, 2, "two characters")
end)

-- Rule (FRV-98): units of yours an earlier pick of the plan uses are named in the material line, so the number does
-- not read as all you hold: "your 30 (bank; of your 150, pick #1 uses 120)"
H.test("picks: a material an earlier pick uses says what that pick takes of yours", function()
    local FM
    local function Plan(held)
        local env, r
        FM, env, r = Setup({ ["130"] = 27, ["133"] = 27 })
        FM_Money = FM.FormatMoney
        r.names["990"] = "Heavy Leather"
        Own(FM, { ["990"] = { held, held, 0, 0 } }) -- all in the bank
        local first = Craft("133", 48, 1, 12000) -- sells dearer: pick #1
        first.parts = { { key = "990", n = 10, unit = 100, src = "ah" } }
        return Compute(FM, env, { crafts = { first, LeatherCraft("130") } }, Leather())
    end
    local picks = Plan(150)
    H.eq(picks["133"].rank, 1, "the dearer craft is pick #1")
    H.eq(MaterialLine(FM, picks["133"], "990"), "your 120 (bank)", "pick #1 takes 120 of your 150")
    H.eq(MaterialLine(FM, picks["130"], "990"), "your 30 (bank; of your 150, pick #1 uses 120), buy 90 up to " .. Coins(100),
        "pick #2: the 30 left, and why only 30")
    picks = Plan(100)
    H.eq(MaterialLine(FM, picks["133"], "990"), "your 100 (bank), buy 20 up to " .. Coins(100), "pick #1 takes all 100")
    H.eq(MaterialLine(FM, picks["130"], "990"), "none of your 100 (pick #1 uses 100), buy 120 up to " .. Coins(100),
        "pick #2 says where yours went")
end)

-- FRV-337: a later pick's units come after those the earlier picks use (bags, then bank, then mail): 50 Heavy Leather in
-- your bags and 90 in your mail, pick #1 uses the 50, pick #2 takes its 90 from the mailbox
H.test("picks: a later pick's units come after those an earlier pick uses, its pickup from the mailbox", function()
    local FM, env, r = Setup({ ["130"] = 27, ["133"] = 27 })
    FM_Money = FM.FormatMoney
    r.names["990"] = "Heavy Leather"
    Own(FM, { ["990"] = { 50, 50, 50, 50 } }) -- all 50 in your bags
    InMail(FM, { ["990"] = 90 })
    local first = Craft("133", 20, 1, 50000) -- sells at 5g: pick #1, room for 5 crafts (50 Heavy Leather)
    first.parts = { { key = "990", n = 10, unit = 100, src = "ah" } }
    local picks = Compute(FM, env, { crafts = { first, LeatherCraft("130") } }, Leather())
    H.eq(picks["133"].rank, 1, "the dearer craft is pick #1")
    H.eq(picks["133"].steps[1], "use 50 Heavy Leather from your bags", "pick #1 uses your bags' 50")
    H.eq(picks["130"].rank, 2, "pick #2")
    H.eq(picks["130"].steps[1], "take 90 Heavy Leather from the mailbox", "pick #2 takes the mail's 90, not the bags' 50 again")
    H.eq(StepStarting(picks["130"], "use "), nil, "no use step: none of its units are in your bags")
    H.eq(MaterialLine(FM, picks["130"], "990"), "from the mailbox 90 (of your 140, pick #1 uses 50), buy 30 up to "
        .. Coins(100), "the tooltip names the mailbox too")
end)

-- FRV-354: a pick of another character's recipe takes that character's own units first, and the picks after it skip
-- those units: you and Bankalt hold 50 Heavy Leather each, pick #1 (Bankalt's recipe) uses Bankalt's 50 and pick #2
-- (yours) your own 50, not "take 50 from <you>" on Bankalt and then "take 50 from Bankalt" for you
H.test("picks: another character's pick uses its own materials first, a later pick of yours your own (FRV-354)", function()
    local function TwoPicks(onBankalt)
        local FM, env, r = Setup({ ["130"] = 27, ["133"] = 27 })
        FM_Money = FM.FormatMoney
        r.names["990"] = "Heavy Leather"
        Own(FM, { ["990"] = { 50, 50, 50, 50 } }) -- all 50 in your bags
        OnChars(FM, { ["990"] = { { "Bankalt", onBankalt } } })
        local first = Craft("133", 20, 1, 50000) -- sells at 5g: pick #1, room for 5 crafts (50 Heavy Leather)
        first.parts = { { key = "990", n = 10, unit = 100, src = "ah" } }
        first.craft.other, first.craft.char, first.craft.charName = true, "Bankalt", "Bankalt"
        FM.GetSettings().tableChar = "all"
        return Compute(FM, env, { crafts = { first, LeatherCraft("130") } }, Leather()), FM
    end
    local picks, FM = TwoPicks(50)
    local me = FM.PlayerName()
    H.eq(picks["133"].char, "Bankalt", "pick #1 is Bankalt's")
    H.eq(picks["133"].rank, 1, "the dearer craft is pick #1")
    H.eq(picks["133"].steps[1], "use 50 Heavy Leather from your bags", "Bankalt uses its own 50")
    H.eq(StepStarting(picks["133"], "mail "), nil, "nothing mailed by " .. me)
    H.eq(MaterialLine(FM, picks["133"], "990"), "from Bankalt 50, 50 on Bankalt", "its tooltip from your side: Bankalt's units")
    H.eq(picks["130"].rank, 2, "pick #2 is yours")
    H.eq(picks["130"].steps[1], "use 50 Heavy Leather from your bags", "you use your own 50")
    H.eq(StepStarting(picks["130"], "mail "), nil, "nothing mailed by Bankalt")
    H.eq(MaterialLine(FM, picks["130"], "990"), "your 50 (of your 100, pick #1 uses 50), buy 70 up to " .. Coins(100),
        "its tooltip: your bags' 50")
    -- Bankalt holds more than its pick uses: your pick uses your 50 first, then the rest of Bankalt's
    picks = TwoPicks(80)
    H.eq(picks["133"].steps[1], "use 50 Heavy Leather from your bags", "Bankalt's pick: its own 50 of 80")
    H.eq(picks["130"].steps[1], "use 50 Heavy Leather from your bags", "yours: your 50")
    H.eq(picks["130"].steps[2], "mail 30 Heavy Leather from Bankalt to " .. me, "then Bankalt's 30 left")
end)

-- Rule (FRV-67): a pick carries On AH (yours), C/8h and C/24h of the market row it was made from
H.test("picks: a pick has the market numbers of its row for On AH, C/8h and C/24h", function()
    local FM, env = Setup({ ["100"] = 27 })
    local row = Craft("100", 43)
    row.qty, row.own, row.soldWide = 64, 3, true
    local pick = Compute(FM, env, { crafts = { row } })["100"]
    H.eq(pick.qty, 64, "units listed")
    H.eq(pick.own, 3, "yours of them")
    H.eq(pick.sold12, 43 / 2, "the measured rate")
    H.eq(pick.soldWide, true, "from the 3 day window")
end)

-- FRV-110: a recipe of a specialization you have not chosen is never a pick (nor Level for), and the
-- reason names the specialization; its twin without one is a pick that learns it
H.test("picks: a recipe of a specialization you have not chosen is no pick, the reason names it", function()
    local FM, env = Setup({ ["730"] = 27, ["731"] = 27 })
    FM.SpecFullName = function(name) return name .. " Leatherworking" end -- trade/sources/'s (specs_test.lua)
    local function Recipe(key, spec)
        local row = Craft(key, 60)
        row.learned = false
        row.craft.learn = { { kind = "ah", key = "739", req = 0 } } -- its pattern on the AH for 1g
        row.craft.spec, row.craft.specNeed = spec, spec
        return row
    end
    local out = { crafts = { Recipe("730", "Tribal"), Recipe("731", nil) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["730"], nil, "the Tribal recipe is no pick")
    H.eq(out.pickWhy["730"], "needs the Tribal Leatherworking specialization", "the reason")
    for _, p in ipairs(out.pickLevels or {}) do H.eq(p.key ~= "730", true, "and no Level for row") end
    H.eq(picks["731"] and picks["731"].kind, "learn", "the recipe without a specialization: a pick that learns it")
end)

---------------------------------------------------------------- Profit and both boxes of a pair (FRV-126)
-- Rule: "Profit [P] % [x] [g] [s] [c] [ ]" is a pick's minimum profit after the cut: the % of what one unit costs you,
-- the amount of the whole pick, all its units together (FRV-635), or with both checked "either" (the default: one of them is met, the lower
-- minimum) or "both" (both are met, the higher). Invest with both checked: "both" (the default) stays within both
-- budgets (the smaller), "either" within one of them (the larger). The settings panel's minimum profit per item of the
-- table no longer applies to picks.

-- A craft that earns 9% but 30c per item: its material costs 3s 33c a unit on the AH, it sells at 3s 82c (3s 62.9c
-- after the cut: 29.9c a unit); 400 buyers a day plan a first batch of 66
local function NinePercent(settings)
    local FM, env = Setup({ ["150"] = 100 }, settings, 100000)
    local craft = Craft("150", 400, 1, 382)
    craft.cost, craft.parts[1].unit = 333, 333
    craft.profit = 382 * 0.95 - 333
    local view = View({ ["150"] = { ladder = { { 382, 50 } }, qty = 50, own = 0 },
        ["900"] = { ladder = { { 333, 100000 } }, qty = 100000, own = 0 } })
    local out = { crafts = { craft } }
    return Compute(FM, env, out, view)["150"], out, FM
end

H.test("profit: 10% and 25c both checked, a pick earning 9% but 30c passes with Either, not with Both", function()
    local both = { tableProfitPctOn = true, tableProfitPct = 10, tableProfitManual = true, tableProfitAmount = 25 }
    local pick, out = NinePercent(both)
    H.eq(pick ~= nil, true, "One is enough (the default): 25c is the minimum, a pick")
    H.same(out.pickProfit, { pct = 10, amount = 25, logic = "either" }, "the plan knows its Profit")
    both.tableProfitLogic = "both"
    local FM
    pick, out, FM = NinePercent(both)
    H.eq(pick, nil, "Both are needed: 10% = 33c is the minimum, no pick")
    H.eq(out.pickWhy["150"], "it earns " .. Mo(FM, 30) .. " per item, under 10% = " .. Mo(FM, 33) .. " per item",
        "the reason names the one that failed")
    -- the % alone (the default 10%) and the amount alone (25c)
    pick, out, FM = NinePercent(nil)
    H.eq(pick, nil, "10% alone: no pick")
    H.eq(out.pickWhy["150"], "under your minimum profit per item, 10% = " .. Mo(FM, 33), "the reason")
    pick = NinePercent({ tableProfitPctOn = false, tableProfitManual = true, tableProfitAmount = 25 })
    H.eq(pick ~= nil, true, "25c alone: a pick")
    -- the table's minimum profit per item (settings panel) no longer filters picks
    pick = NinePercent({ tableProfitPct = 5, tableMinProfit = 5000 })
    H.eq(pick ~= nil, true, "5% and a table minimum of 50s: still a pick")
end)

H.test("profit: the rule's minimum and its words", function()
    local FM = Setup({})
    local rule = FM.PicksProfit({ tableProfitPctOn = true, tableProfitPct = 10, tableProfitManual = true, tableProfitAmount = 25 })
    H.eq(FM.PicksMinUnit(rule, 333), 25, "either: the lower of 33.3c and 25c")
    H.eq(FM.PicksProfitText(rule, nil, "short"), "10% or " .. Mo(FM, 25) .. ", the lower", "the summary line")
    H.eq(FM.PicksProfitText(rule, nil, "line"), "at least 10% per item or " .. Mo(FM, 25) .. " per pick, the lower one",
        "a tooltip: the amount is of the pick")
    H.eq(FM.PicksProfitText(rule, nil, "pick"), "10% per item or " .. Mo(FM, 25) .. " per pick, the lower", "Picks' summary line")
    H.eq(FM.PicksProfitText({ pct = 10 }, nil, "pick"), "10%", "... with the % alone")
    H.eq(FM.PicksProfitText({ amount = 10000 }, nil, "pick"), Mo(FM, 10000) .. " per pick", "... with the amount alone")
    rule.logic = "both"
    H.eq(math.floor(FM.PicksMinUnit(rule, 333) * 10 + 0.5), 333, "both: the higher, 33.3c")
    rule = FM.PicksProfit({ tableProfitPctOn = false, tableProfitPct = 10, tableProfitManual = false })
    H.same(rule, { pct = 10 }, "no box checked: the % counts")
    H.eq(FM.PicksMinUnit(FM.PicksProfit({ tableProfitPct = 0 }), 500), 0, "0%: no minimum")
end)

-- FRV-635: the amount is of the whole pick, so at 1g a pick of 20 units that earns 8g passes and one that earns 80c in
-- total does not
H.test("profit amount: a pick passes exactly when all its units together earn it", function()
    local function Alone(amount) return { tableProfitPctOn = false, tableProfitManual = true, tableProfitAmount = amount } end
    local pick = NinePercent(Alone(25))
    local total = pick.unitProfit * pick.listUnits
    H.eq(pick.listUnits > 1 and total > 1000 and pick.unitProfit < 30, true, "many units of 30c each")
    H.eq(math.abs(pick.profitAll - total) < 1e-6, true, "the pick carries its total")
    local again, out, FM = NinePercent(Alone(math.floor(total)))
    H.eq(again ~= nil, true, "its total: a pick")
    H.eq(again and again.listUnits, pick.listUnits, "of the same size")
    again, out, FM = NinePercent(Alone(math.floor(total) + 1))
    H.eq(again, nil, "1c more than its total: none")
    H.eq(out.pickWhy["150"], "it earns " .. Mo(FM, total) .. " on its " .. pick.listUnits .. " units, under "
        .. Mo(FM, math.floor(total) + 1) .. " per pick", "the reason names the total and the units")
end)

H.test("profit amount and %: either and both are compared on the same pick, of one unit or many", function()
    local FM = Setup({})
    local function Passes(logic, unit, cost, units)
        return (FM.PickEarns({ pct = 10, amount = 10000, logic = logic }, unit, cost, units))
    end
    H.eq(Passes("either", 4000, 50000, 20), true, "8% but 40s x 20 = 8g: the amount is enough")
    H.eq(Passes("both", 4000, 50000, 20), false, "... not with both")
    H.eq(Passes("either", 4, 20, 20), true, "20% but 80c in total: the % is enough")
    H.eq(Passes("both", 4, 20, 20), false, "... not with both")
    H.eq(Passes("both", 12000, 100000, 1), true, "one unit: 12% and 1g 20s")
    H.eq(Passes("either", 9000, 100000, 1), false, "one unit: 9% and 90s")
    H.eq(Passes("both", 600, 5000, 20), true, "12% and 1g 20s in total")
    local alone = { amount = 10000 }
    H.eq((FM.PickEarns(alone, 4000, 1, 20)), true, "1g alone: 20 units that earn 8g")
    H.eq((FM.PickEarns(alone, 4, 1, 20)), false, "1g alone: 20 units that earn 80c")
    H.eq((FM.PickEarns(alone, 500, 1, 20, 9999)), false, "a total given (held units cost more) decides")
    H.eq((FM.PickEarns(alone, 4, 1)), true, "a candidate without a size yet: a profit is enough")
    H.eq((FM.PickEarns(alone, 0, 1)), false, "... one that earns nothing is none")
    H.eq(FM.PickUnderText({ pct = 10, amount = 10000, logic = "either" }, 4, 100, 1), "it earns " .. Mo(FM, 4)
        .. " on its 1 unit, under " .. Mo(FM, 10000) .. " per pick and under 10% = " .. Mo(FM, 10) .. " per item",
        "either: the reason names both")
end)

H.test("profit amount: a pick the gold trims under it is none, its reason names the share; with more gold it is one", function()
    local function With(budget)
        return { tableProfitPctOn = false, tableProfitManual = true, tableProfitAmount = 600, tableInvestPicks = 1,
            tableInvestPctOn = false, tableInvestManual = true, tableInvestAmount = budget }
    end
    local pick, out, FM = NinePercent(With(3400)) -- ten crafts of 3s 33c: 2s 99c
    H.eq(pick, nil, "ten units earn less than 6s: none")
    H.eq(out.pickWhy["150"], "it earns " .. Mo(FM, 299) .. " on its 10 units, under " .. Mo(FM, 600)
        .. " per pick (the plan's gold, " .. Mo(FM, 3400) .. ", buys no more)", "the reason")
    pick = NinePercent(With(8000)) -- 24 crafts: 7s 18c
    H.eq(pick and pick.listUnits, 24, "24 units earn it")
    -- the % checked too, one of them enough: the crafts earn 9%, so judged by the % alone there are none, and the reason
    -- stays the gold's, with which the empty places' gold is tried (ShareRefused)
    local both = With(3400)
    both.tableProfitPctOn, both.tableProfitPct, both.tableProfitLogic = true, 10, "either"
    pick, out, FM = NinePercent(both)
    H.eq(pick, nil, "neither 10% nor 6s")
    H.eq(out.pickWhy["150"]:find("it earns " .. Mo(FM, 299) .. " on its 10 units", 1, true), 1, "what it earns: " .. out.pickWhy["150"])
    H.eq(out.pickWhy["150"]:find(", buys no more)", 1, true) ~= nil, true, "and that the gold stops it")
end)

-- With one of both enough a craft plan goes on past the % for the amount; when the amount is not reached it is the plan
-- of the % alone. The material: 20 at 1s, then 1000 at 3s 30c; the craft sells at 3s 82c: 2s 62.9c, then 32.9c (10% = 33c)
H.test("profit amount or %: crafts under the % join only for the amount", function()
    local function Plan(amount)
        local FM, env = Setup({ ["150"] = 100 }, { tableProfitManual = true, tableProfitAmount = amount }, 100000)
        local craft = Craft("150", 400, 1, 382)
        craft.cost, craft.parts[1].unit = 100, 100
        craft.profit = 382 * 0.95 - 100
        local view = View({ ["150"] = { ladder = { { 382, 50 } }, qty = 50, own = 0 },
            ["900"] = { ladder = { { 100, 20 }, { 330, 1000 } }, qty = 1020, own = 0 } })
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)["150"], out
    end
    H.eq(Plan(100000).runs, 20, "10g is out of reach: the 20 crafts that earn 10%")
    H.eq(Plan(6000).runs > 20, true, "60s can be reached: the crafts under 10% join")
end)

H.test("profit amount: the status warns by the whole pick, at the price now too", function()
    local FM = Setup({})
    local pick = { key = "150", kind = "craft", unitProfit = 50, unitCost = 1000, listUnits = 20, profitUnits = 20,
        profitAll = 1000, listAt = 2000, expected = 500, conf = 1, sellShare = 0.5 }
    H.eq(FM.PickStatus(pick, nil, { amount = 1000 }), nil, "20 units earn 10s: fine")
    H.eq(FM.PickStatus(pick, nil, { amount = 1001 }), "warn", "under 10s 1c")
    H.eq(FM.PickStatus(pick, 1990, { amount = 1000 }), "warn", "10c less for each now: 8s 10c in total")
    pick.profitAll, pick.profitUnits = nil, nil
    H.eq(FM.PickStatus(pick, nil, { amount = 1000 }), nil, "a pick frozen by an older version: its listing's units")
end)

H.test("budget: Invest 90% and 10g both checked: the smaller budget by default, the larger with Either", function()
    local FM = Setup({})
    local s = { tableInvestPctOn = true, tableInvestPct = 90, tableInvestManual = true, tableInvestAmount = 100000 }
    local b = FM.PicksBudget(1000000, s)
    H.same({ b.mode, b.logic, b.budget, b.used }, { "both", "both", 100000, "manual" }, "The smaller budget: 10g")
    H.same({ b.pctBudget, b.manualBudget }, { 900000, 100000 }, "both budgets known")
    s.tableInvestLogic = "either"
    b = FM.PicksBudget(1000000, s)
    H.same({ b.mode, b.logic, b.budget, b.used }, { "both", "either", 900000, "pct" }, "The larger budget: 90g")
    -- the amount over your gold is capped (at 90% of it until 1.75, FRV-250); the cap says so only while the amount is
    -- the budget
    s.tableInvestAmount, s.tableInvestPct, s.tableInvestLogic = 2000000, 50, "either"
    b = FM.PicksBudget(1000000, s)
    H.same({ b.budget, b.capped }, { 1000000, true }, "Either: the capped amount, 100g")
    s.tableInvestLogic = "both"
    b = FM.PicksBudget(1000000, s)
    H.same({ b.budget, b.capped }, { 500000, nil }, "Both: the 50%, no cap in use")
    -- and the plan follows it
    local env
    FM, env = Setup(FOUR_BUYERS, { tableInvestPicks = 1, tableInvestPctOn = true, tableInvestManual = true,
        tableInvestAmount = 5000 }, 10000)
    local out = { crafts = FourCrafts() }
    Compute(FM, env, out)
    H.eq(out.pickNeed, 5000, "90s and 50s, the smaller budget: 5 crafts of 10s")
    FM.GetSettings().tableInvestLogic = "either"
    out = { crafts = FourCrafts() }
    Compute(FM, env, out)
    H.eq(out.pickNeed, 9000, "the larger budget: 9 crafts")
end)

-- Rule: a locked plan (Lock plan after refresh) keeps every field the plan writes through an automatic pass
-- (FM.PICK_FIELDS in trade/calc/Pass.lua), the summary's Profit and why it has fewer picks too
H.test("picks: a locked plan keeps every field FM.ComputePicks writes", function()
    local FM, env = Setup(FOUR_BUYERS, { tableInvestPicks = 5 }, 10000)
    local out = { crafts = FourCrafts() }
    Compute(FM, env, out)
    local kept = {}
    for _, field in ipairs(FM.PICK_FIELDS) do kept[field] = true end
    local missing = {}
    for field in pairs(out) do
        if field:find("^pick") and not kept[field] then missing[#missing + 1] = field end
    end
    table.sort(missing)
    H.eq(table.concat(missing, ", "), "", "fields a locked plan would lose")
    H.eq(out.pickProfit ~= nil and kept.pickProfit, true, "the Profit it planned with")
    H.eq(out.pickShort ~= nil and kept.pickShort, true, "why it has fewer picks than 5")
end)

---------------------------------------------------------------- why a pick is out of scope (FRV-133)
-- Rule: the plan is greedy; each next pick is judged after the picks before it took their materials. A candidate that
-- is no pick after an earlier pick took its material is "Also good, but out of scope" (judged on its own); its tooltip
-- names the plan pick, what that pick takes and what it would then pay, its use step marks your units the plan uses,
-- and the summary says why the plan has fewer picks than "Picks [Y]".

-- Two crafts of one material (900): you hold 10 in your bags, the AH has 8 at 1s, then 20s. 301 sells at 10s and is
-- picked first: it uses your 10 and the 8 at 1s. 302 sells at 6s: on its own it would use the same, after 301 it buys
-- at 20s and earns nothing. 10g of gold: one pick of 9g (Picks [1]) still needs only 9s of expected profit
local function SharedMaterial(settings)
    local FM, env = Setup({ ["301"] = 27, ["302"] = 27 }, settings, 100000)
    FM.Owned = function(k) if k == "900" then return 10, 10, 10, 10 end return 0, 0, 0, 0 end
    local crafts = {}
    for _, c in ipairs({ { "301", 1000 }, { "302", 600 } }) do
        local craft = Craft(c[1], 400, 1, c[2])
        craft.cost, craft.parts[1].unit = 100, 100
        craft.profit = c[2] * 0.95 - 100
        crafts[#crafts + 1] = craft
    end
    local view = View({ ["900"] = { ladder = { { 100, 8 }, { 2000, 1000 } }, qty = 1008, own = 0 },
        ["301"] = { ladder = { { 1000, 50 } }, qty = 50, own = 0 }, ["302"] = { ladder = { { 600, 50 } }, qty = 50, own = 0 } })
    local out = { crafts = crafts }
    return Compute(FM, env, out, view), out, FM
end

H.test("out of scope: a candidate that drops out after an earlier pick took its material says why", function()
    local picks, out, FM = SharedMaterial(nil)
    H.eq(out.pickPlan, 1, "one plan pick of 3")
    H.eq(picks["301"].extra, nil, "301 is pick #1")
    H.eq(picks["302"].extra, true, "302 is out of scope")
    H.eq(out.pickShort, "earn", "the plan ends: nothing else earns enough after it")
    local n = FM.GetName("900")
    -- (FRV-547: one sentence, the cause and the pick it came after; the materials pick #1 took are its steps' and
    -- Materials' "used by pick #1")
    H.eq(picks["302"].reasons[1][2], "Not in the plan: after pick #1 no craft earns your minimum profit per item (10%) with "
        .. "the materials on the AH now.", "the first line of its tooltip")
    H.eq(picks["302"].reasons[1][3], ORANGE, "in orange")
    H.eq(HasStep(picks["302"], "use 10 " .. n .. " from your bags (used by pick #1)"), true, Steps(picks["302"]))
    H.eq(HasStep(picks["301"], "use 10 " .. n .. " from your bags"), true, "the plan pick's own step is unmarked")
end)

H.test("out of scope: a plan that fills its slots has no short reason, its other picks earn less per gold", function()
    local picks, out = SharedMaterial({ tableInvestPicks = 1 })
    H.eq(out.pickPlan, 1, "one pick, one slot")
    H.eq(out.pickShort, nil, "no note in the summary")
    H.eq(picks["302"].reasons[1][2], "Not in the plan: its 1 pick earns more per gold put in.", "why 302 is not in it")
end)

-- Rule (FRV-417): a plan with no pick names the budget when its candidates were refused for their share of the gold
-- (a few copper leave no candidate good, so only the first reading's reasons tell); one whose candidates earn nothing
-- has no such reason. 5c of gold, 90% invested: a budget of 4.5c, every craft needs a material of 10s

H.test("why short: 5 copper leave the plan with no pick and name the budget, the count dynamic or set by hand", function()
    for _, dynamic in ipairs({ true, false }) do
        local FM, env = Setup({ ["401"] = 600, ["402"] = 600 }, { tablePicksDynamic = dynamic }, 5)
        local out = { crafts = { Craft("401", 160, 1, 50000), Craft("402", 160, 1, 40000) } }
        Compute(FM, env, out)
        local label = dynamic and "dynamic: " or "by hand: "
        H.same({ out.pickPlan, out.pickBudget, out.pickShort }, { 0, 4.5, "budget" }, label .. "no pick, a budget of 4.5c")
    end
end)

H.test("why short: 5 copper and candidates that earn nothing: no pick, and the budget is not the reason", function()
    local FM, env = Setup({ ["401"] = 600 }, { tablePicksDynamic = true }, 5)
    local loss = Craft("401", 160, 1, 900) -- sells at 9c, its material costs 10s
    loss.profit = 900 * 0.95 - 1000
    local out = { crafts = { loss } }
    Compute(FM, env, out)
    H.same({ out.pickPlan, out.pickShort }, { 0, "none" }, "no pick, no budget reason")
end)

H.test("why short: with 100g the same crafts are picks, and the budget is no reason", function()
    local FM, env = Setup({ ["401"] = 600, ["402"] = 600 }, { tablePicksDynamic = true })
    local out = { crafts = { Craft("401", 160, 1, 50000), Craft("402", 160, 1, 40000) } }
    Compute(FM, env, out)
    H.eq(out.pickPlan > 0, true, "picks")
    H.eq(out.pickShort ~= "budget", true, "no budget note in the summary")
end)

---------------------------------------------------------------- your units at what they cost you (FRV-134)
-- Rule: units of a pick's item you hold that cost gold count at what they cost (FM.PaidBasis: your pool of the item),
-- the rest (looted ones too, FRV-395) at what one more costs the pick now; Expected counts their margin. A pick whose
-- list price is under the Sell at least of the units you hold (the item tooltip's floor: what the units that cost gold
-- cost, or what a vendor pays, after the cut; no deposit since FRV-396) says why.

H.test("held: units you hold count at what you paid, the tooltip says so", function()
    local function Run(paid)
        local FM, env = Setup({ ["160"] = 27 })
        Hold(FM, "160", 5)
        FM.PaidBasis = paid
        local pick = Compute(FM, env, { crafts = { Craft("160", 400) } })["160"]
        return pick, FM
    end
    local now, FM = Run(nil)
    H.eq(HasStep(now, "make 13"), true, "make 13, list 18 with your 5")
    -- paid 5s each: the 5 earn 5s more each than new ones; 75% of them sell in Expected
    local paid = Run(function(_, n) return n, n * 500 end)
    H.eq(Raw(paid) - Raw(now), 0.75 * 5 * 500, "Expected: +18s 75c")
    local line
    for _, l in ipairs(paid.reasons) do if l[1] == "l" and l[2] == "Your 5 held" then line = l[3] end end
    H.eq(line, "+" .. Mo(FM, 9000) .. "|cFF9D9D9D  per item against " .. Mo(FM, 500) .. ": you paid|r", "the tooltip line")
    -- what you paid for 2 of them: the other 3 at what a new one costs
    local part = Run(function() return 2, 1000 end)
    for _, l in ipairs(part.reasons) do if l[1] == "l" and l[2] == "Your 5 held" then line = l[3] end end
    H.eq(line, "+" .. Mo(FM, 8700) .. "|cFF9D9D9D  per item against " .. Mo(FM, 800) .. ": you paid for 2, one more now for 3|r",
        "a partial basis")
end)

-- The acceptance case of FRV-395: 9 bought for 3g 1s 95c and 2 looted; the looted ones count at what one more costs now
-- (10s), never at an AH price of the moment they came: (30195 + 2 x 10s) / 11
H.test("held: a pool of bought and looted units counts the looted ones at what one more costs now", function()
    local FM, env = Setup({ ["160"] = 27 })
    Hold(FM, "160", 11)
    FM.PaidBasis = function(_, n) return 9 * n / 11, 30195 * n / 11, 2 * n / 11 end
    local pick = Compute(FM, env, { crafts = { Craft("160", 400) } })["160"]
    local line
    for _, l in ipairs(pick.reasons) do if l[1] == "l" and l[2] == "Your 11 held" then line = l[3] end end
    local heldUnit = (30195 + 2 * 1000) / 11
    H.eq(line, "+" .. Mo(FM, 9500 - heldUnit) .. "|cFF9D9D9D  per item against " .. Mo(FM, heldUnit)
        .. ": you paid for 9, one more now for 2|r", "the held units' line")
end)

-- Rule: a pick whose Expected falls to 0 or below only through the units you hold at what you paid says so, not that
-- the deposits eat it. 10 held made when the materials cost 1g each; a new one costs 50s and sells at 60s (7s a unit
-- after the cut, over 5% of 50s): 18 listed, 75% sell, Expected 90s for new ones, -3g 75s for the 10 held
H.test("held: units you paid more for than new ones cost make the pick none, the reason says so", function()
    local FM, env = Setup({ ["164"] = 27 }, { tableProfitPct = 5 })
    Hold(FM, "164", 10)
    FM.Deposit = function(_, n) return 100 * (n or 1) end
    local craft = Craft("164", 400, 1, 6000)
    craft.cost, craft.parts[1].unit, craft.profit = 5000, 5000, 6000 * 0.95 - 5000
    local view = View({ ["164"] = { ladder = { { 6000, 50 } }, qty = 50, own = 0 },
        ["900"] = { ladder = { { 5000, 100000 } }, qty = 100000, own = 0 } })
    local out = { crafts = { craft } }
    H.eq(Compute(FM, env, out, view)["164"] ~= nil, true, "without a record of what you paid: a pick")
    FM.PaidBasis = function(_, n) return n, n * 10000 end
    out = { crafts = { craft } }
    H.eq(Compute(FM, env, out, view)["164"], nil, "at 1g each: no pick")
    H.eq(out.pickWhy["164"], "your 10 held cost " .. Mo(FM, 10000) .. " each (you paid): listed with the new ones they "
        .. "lose more than the new ones earn", "the reason names them")
end)

H.test("held: a Stock pick earns at least your Profit against what you paid, a list price under Sell at least says why", function()
    -- you hold 20 (the batch is 18): a Stock pick at 10s; you paid 9s 40c each, 10% of that is more than 1s left
    local FM, env, r = Setup({ ["161"] = 27 })
    Hold(FM, "161", 20)
    FM.PaidBasis = function(_, n) return n, n * 9400 end
    local out = { crafts = { Craft("161", 400) } }
    H.eq(Compute(FM, env, out)["161"], nil, "no Stock pick")
    H.eq(out.pickWhy["161"], "under your minimum profit per item, 10% = " .. Mo(FM, 940) .. " (your 18 cost " .. Mo(FM, 9400)
        .. " each: you paid)", "the reason names what you paid")
    -- 5 held at 98s each next to new crafts at 10s: they sell at a loss, the new ones carry the pick
    FM, env = Setup({ ["162"] = 27 })
    Hold(FM, "162", 5)
    FM.PaidBasis = function(_, n) return n, n * 9800 end
    FM.Deposit = function(_, n) return 10 * (n or 1) end
    local pick = Compute(FM, env, { crafts = { Craft("162", 400) } })["162"]
    H.eq(Reason(pick, string.format("List at %s is under %s, the Sell at least of your 5 on the item tooltip (what they "
        .. "cost you, after the cut): each one sells at a loss of %s; the pick is chosen for its new units, Expected counts "
        .. "that loss.", Mo(FM, 10000), Mo(FM, math.ceil(9800 / 0.95)), Mo(FM, 300)))
        ~= nil, true, "the note: 98s / 0.95, no deposit in it")
    -- 2 of the 5 cost gold (the others looted, at 10s, one more now): the item tooltip's own floor is the line, what the
    -- 2 cost after the cut, 1g 3s 16c, over the 1g list price
    FM, env = Setup({ ["163"] = 27 })
    Hold(FM, "163", 5)
    FM.PaidBasis = function() return 2, 2 * 9800, 3 end
    FM.CostInfo = function() return { owned = true, n = 5, goldN = 2, floor = 9800 / 0.95, floorKind = "cost" } end
    pick = Compute(FM, env, { crafts = { Craft("163", 400) } })["163"]
    local heldUnit = (2 * 9800 + 3 * 1000) / 5
    H.eq(Reason(pick, string.format("List at %s is under %s, the Sell at least of your 5 on the item tooltip (what the 2 "
        .. "of them that cost gold cost you, after the cut): each one that sells still earns %s, Expected counts the "
        .. "deposits of those that do not.", Mo(FM, 10000), Mo(FM, math.ceil(9800 / 0.95)), Mo(FM, 10000 * 0.95 - heldUnit)))
        ~= nil, true, "a partial basis: the tooltip's number")
    -- a vendor pays more than the units cost: its floor is the line
    FM.PaidBasis = function() return 2, 2 * 5000, 3 end
    FM.CostInfo = function() return { owned = true, n = 5, goldN = 2, floor = 10500, floorKind = "vendor" } end
    pick = Compute(FM, env, { crafts = { Craft("163", 400) } })["163"]
    heldUnit = (2 * 5000 + 3 * 1000) / 5
    H.eq(Reason(pick, string.format("List at %s is under %s, the Sell at least of your 5 on the item tooltip (what a "
        .. "vendor pays, after the cut): each one that sells still earns %s, Expected counts the deposits of those that do "
        .. "not.", Mo(FM, 10000), Mo(FM, 10500), Mo(FM, 10000 * 0.95 - heldUnit)))
        ~= nil, true, "the vendor's floor")
    -- the tooltip's line is under the list price: no note
    FM.CostInfo = function() return { owned = true, n = 5, goldN = 2, floor = 9990, floorKind = "cost" } end
    pick = Compute(FM, env, { crafts = { Craft("163", 400) } })["163"]
    for _, r in ipairs(pick.reasons) do
        H.eq(r[1] == "n" and r[2]:find("^List at ") ~= nil, false, "no note: " .. tostring(r[2]))
    end
end)

---------------------------------------------------------------- price falling today (FRV-239)
-- Rule: an Underpriced flip pick's "price falling today" is judged on what stays after its buy, never on the cheap
-- listings it buys (while they are listed they are the minimum of every scan of the day): the cheapest listing of others
-- above the dearest unit the flip buys (the Flip tab's rule, FM.FlipRule, on the listings left) under 80% of the usual
-- price, or today's scans whose minimum was above that unit with a median minimum under it. The Flip tab's rule is not
-- touched. Since FRV-135 the rule buys every level under a real wall that earns the margin up to its cap (110% of
-- usual), so what stays starts that low only where a vendor's price stops the buy (row.under)

-- A flip of item 500 on `ladder` (the flip row as FM.FlipRule makes it) with today's scans at `mins` = { { minutes ago,
-- the lowest price } }: the pick, the plan and the flip. under: a vendor's limited price (FRV-233)
local function FlipToday(ladder, usual, mins, settings, gold, under)
    local FM, env, r = Setup({}, settings, gold)
    r.items["500"] = { d = PricedRecords(27, mins) }
    local qty = 0
    for _, level in ipairs(ladder) do qty = qty + level[2] end
    local st = { u72 = usual, buyers = 108, listed72 = qty, swing = 0.2, fresh = true, conf = 0.8, floor = 1, under = under }
    local f = FM.FlipRule(ladder, st)
    local row = { key = "500", kind = f.kind, sell = f.sell, usual = usual, top = f.top, units = f.units, support = f.support,
        wall = f.wall, next = f.next, nextQty = f.nextQty, qty = qty, sold12 = 10, st = st, under = under }
    local out = { flips = { row } }
    local picks = Compute(FM, env, out, View({ ["500"] = { ladder = ladder, qty = qty, own = 0 } }))
    return picks["500"], out, f, FM
end

-- Truesilver Champion as reported on 2026-11-28: the usual price 10g 89s, 2 at 5g 0s 90c, 1 at 8g 99s 98c, 5 at 14g
-- 0s 90c; the two cheap ones were the minimum of every scan of the day
local TRUESILVER = { { 50090, 2 }, { 89998, 1 }, { 140090, 5 } }
local TRUESILVER_DAY = { { 240, 50090 }, { 180, 50090 }, { 120, 50090 }, { 60, 50090 }, { 0, 50090 } }

H.test("price falling today: Truesilver Champion's cheap listings do not refuse its flip, with Picks 1 or Picks 5", function()
    -- gold 30g 34s, budget 27g 31s (90%), Profit 10%
    local pick, out, f, FM = FlipToday(TRUESILVER, 108900, TRUESILVER_DAY, { tableInvestPicks = 1 }, 303400)
    -- FRV-135: the 8g 99s 98c unit earns the 20% margin at the cap too (until 1.72 the 25% share stopped at two units)
    H.same({ f.kind, f.units, f.top, f.sell, f.promised }, { "under", 3, 89998, 119790, 151224 },
        "the Flip tab's rule: buy 3 up to 8g 99s 98c, list at 110% of usual under the 14g 0s 90c that stays")
    H.eq(pick ~= nil, true, "Picks 1: a pick, not " .. tostring(out.pickWhy and out.pickWhy["500"]))
    H.same({ pick.invest, pick.listAt }, { 190178, 119790 }, "the flip's buy and list price")
    H.eq(LineOf(pick, "Today"), Uncolored(FM.FormatMoney(50090)), "today's scans' minimum is still shown: the cheap listings")
    -- Picks 5: one share is 5g 46s, the flip needs 19g 1s 78c: refused for its share, not because the price falls; since
    -- FRV-243 judged again with the gold of the empty places, it is a pick
    pick, out = FlipToday(TRUESILVER, 108900, TRUESILVER_DAY, { tableInvestPicks = 5 }, 303400)
    H.eq(pick ~= nil, true, "Picks 5: a pick with the empty places' gold")
    H.eq(pick.invest, 190178, "its three units")
    H.eq(out.pickWide.got["500"], 273060 / 5, "it took the empty places' gold: one share of 5g 46s did not pay for it")
end)

---------------------------------------------------------------- the empty places' gold (FRV-243)
-- Rule: with the count set by hand, when places stay empty and gold is left while no candidate is a pick with one share,
-- a candidate refused for its share (one craft, or a flip that must buy whole price levels, costs more) is judged again
-- with the gold of all the empty places, and the best score per gold takes the next place. A plan whose places all fill
-- is the plan of before. The summary names what took its place this way (out.pickWide)

H.test("empty places' gold: Picks 5, two cheap crafts and the Truesilver flip: the crafts first, the flip the third place", function()
    local FM, env, r = Setup({ ["601"] = 600, ["602"] = 600 }, { tableInvestPicks = 5 }, 303400)
    r.items["500"] = { d = PricedRecords(27, TRUESILVER_DAY) }
    local st = { u72 = 108900, buyers = 108, listed72 = 8, swing = 0.2, fresh = true, conf = 0.8, floor = 1 }
    local f = FM.FlipRule(TRUESILVER, st)
    local row = { key = "500", kind = f.kind, sell = f.sell, usual = 108900, top = f.top, units = f.units, support = f.support,
        wall = f.wall, next = f.next, nextQty = f.nextQty, qty = 8, sold12 = 10, st = st }
    -- the crafts: room for 10 (40 a day x 25%), 1g each
    local out = { flips = { row }, crafts = { Craft("601", 40, 1, 30000), Craft("602", 40, 1, 25000) } }
    local picks = Compute(FM, env, out, View({ ["500"] = { ladder = TRUESILVER, qty = 8, own = 0 } }))
    H.same({ picks["601"].rank, picks["602"].rank }, { 1, 2 }, "the crafts keep their order")
    H.eq(picks["500"] ~= nil and not picks["500"].extra, true, "the flip is in the plan, not " .. tostring(out.pickWhy["500"]))
    H.same({ picks["500"].rank, picks["500"].invest }, { 3, 190178 }, "the third place, its three units")
    H.eq(out.pickWide.got["500"] ~= nil, true, "it took the empty places' gold")
    H.eq(Mentions(picks["500"], "empty places"), nil, "its tooltip has no note of it (FRV-547): the summary names it")
    H.same({ out.pickPlan, out.pickSlots }, { 3, 5 }, "3 of 5 picks")
    local line = FM.TablePickSummary and FM.TablePickSummary() or nil
    H.eq(line, nil, "the summary is ui/table/PicksRow.lua's (picksrow_test.lua)")
end)

-- Review round 1 of PR 109: a candidate refused for its share in the first look is found in a later step too, where the
-- share is larger than the one its reason names
H.test("empty places' gold: Picks 5, two crafts held at 1g and a craft of 7g a craft: the dear one the third place", function()
    local FM, env = Setup({ ["701"] = 600, ["702"] = 600, ["703"] = 600 },
        { tableInvestPicks = 5, tableInvestManual = true, tableInvestPctOn = false, tableInvestAmount = 200000 }, 1000000)
    local dear = Craft("703", 40, 1, 100000)
    dear.cost, dear.parts[1].key, dear.parts[1].unit = 70000, "903", 70000
    local out = { crafts = { Craft("701", 40, 1, 30000), Craft("702", 40, 1, 25000), dear } }
    local picks = Compute(FM, env, out, View({ ["903"] = { ladder = { { 70000, 1000 } }, qty = 1000, own = 0 } }))
    H.same({ picks["701"].rank, picks["702"].rank }, { 1, 2 }, "the crafts held at 1g first")
    H.eq(picks["703"] ~= nil and not picks["703"].extra, true, "the dear craft is in the plan, not " .. tostring(out.pickWhy["703"]))
    H.same({ picks["703"].rank, picks["703"].invest }, { 3, 140000 }, "the third place: 2 crafts of the 18g left")
    H.eq(out.pickWide.got["703"], 60000, "the share of its own step that did not pay for it: 6g (its first look named 4g)")
end)

H.test("empty places' gold: a flip the empty places' gold does not pay for either is named, the plan is as before", function()
    -- gold 5g: budget 4g 50s, the flip's cheapest unit costs 5g 0s 90c
    local pick, out = FlipToday(TRUESILVER, 108900, TRUESILVER_DAY, { tableInvestPicks = 5 }, 50000)
    H.eq(pick, nil, "no pick")
    H.eq(out.pickWide ~= nil and out.pickWide.no["500"], 45000, "no pick even with the 4g 50s of the empty places")
    H.eq(out.pickPlan, 0, "an empty plan")
end)


---------------------------------------------------------------- what really stops one refused for its share (FRV-747)
-- Rule: a candidate one share does not pay for is judged again after the plan's picks with all the gold left, also when
-- every place is filled. Kept out by Crafting diversity: that is its reason, also while even that gold does not pay for
-- it; refused for another reason: that one with the gold; a pick, or too dear even then: the share stays its reason

-- Picks 2 of 20g (a share of 10g) filled by two crafts held at about 1g each, 18g left; dear: what the third candidate changes
local function DearThird(dear, crafted)
    local material = dear.material or 120000
    local FM, env, r = Setup({ ["501"] = 600, ["502"] = 600, ["703"] = 600 },
        { tableInvestPicks = 2, tableInvestManual = true, tableInvestPctOn = false, tableInvestAmount = 200000, tableProfitPct = 5 }, 1000000)
    if crafted then ListCrafted(FM, r, crafted) end
    local third = Craft("703", 40, 1, dear.sell)
    third.cost, third.parts[1].key, third.parts[1].unit = material, "903", material
    if dear.recipe then
        third.learned = false
        third.craft.learn = { { kind = "trainer", req = 0, price = dear.recipe, level = 0, where = "Bob, Town" } }
    end
    local out = { crafts = { Craft("501", 40, 1, 50000), Craft("502", 40, 1, 45000), third } }
    local picks = Compute(FM, env, out, View({ ["903"] = { ladder = { { material, 1000 } }, qty = 1000, own = 0 } }))
    H.same({ picks["501"].extra, picks["502"].extra, out.pickPlan, picks["703"] }, { nil, nil, 2 }, "the two crafts fill the plan")
    H.eq(out.pickWide, nil, "no place left for the empty places' gold")
    return Uncolored(out.pickWhy["703"]), FM, out
end

H.test("dearer than one share: kept out by Crafting diversity it says so, not that the budget is too small", function()
    local why = DearThird({ sell = 160000 }, Keys(501, 508))
    H.eq(why, "you list 8 crafted items already (Crafting diversity 8)", "the limit is full")
    why = DearThird({ sell = 400000, material = 250000 }, Keys(501, 508))
    H.eq(why, "you list 8 crafted items already (Crafting diversity 8)", "also while not even the gold left pays for it")
    why = DearThird({ sell = 160000, recipe = 10000 }, Keys(501, 508))
    H.eq(why, "you list 8 crafted items already (Crafting diversity 8)", "a recipe to learn the same")
end)

H.test("dearer than one share: refused with all the gold left for another reason, that reason and the gold", function()
    -- the recipe costs 5g, the one piece the gold pays for earns 1g 30s: 3 days of it do not bring the 5g back
    local why, FM = DearThird({ sell = 140000, recipe = 50000 })
    H.eq(why, "with all " .. Uncolored(FM.FormatMoney(180000)) .. " left: the recipe would not pay back within 3 days of sales",
        "its payback, judged with the 18g the plan leaves")
end)

-- Review rounds 1 to 3 of PR 296: places stay empty, then a later pick (or the plan made again) takes their gold, so the
-- gold left at the end pays for nothing more. A dear one is judged with the gold the empty places had, in the finished
-- plan. crafts = { [key] = { cost of one, its price, recipe = to learn for, stock = units of its material, of = the item
-- whose material it uses } }; with = { picks = Picks (5), crafted = the crafted items you list, gold = yours (100g) }
local function DearPlan(budget, crafts, with)
    with = with or {}
    local buyers, ladders, list = {}, {}, {}
    for key, e in pairs(crafts) do
        buyers[key] = 600
        local craft, material = Craft(key, 40, 1, e[2]), "9" .. (e.of or key)
        craft.cost, craft.parts[1].key, craft.parts[1].unit = e[1], material, e[1]
        if not e.of then ladders[material] = { ladder = { { e[1], e.stock or 1000 } }, qty = e.stock or 1000, own = 0 } end
        if e.recipe then
            craft.learned = false
            craft.craft.learn = { { kind = "trainer", req = 0, price = e.recipe, level = 0, where = "Bob, Town" } }
        end
        list[#list + 1] = craft
    end
    table.sort(list, function(a, b) return a.key < b.key end)
    local FM, env, r = Setup(buyers,
        { tableInvestPicks = with.picks or 5, tableInvestManual = true, tableInvestPctOn = false, tableInvestAmount = budget, tableProfitPct = 5 },
        with.gold or 1000000)
    if with.crafted then ListCrafted(FM, r, with.crafted) end
    local out = { crafts = list }
    local picks = Compute(FM, env, out, View(ladders))
    local function Left(copper) return "with all " .. Uncolored(FM.FormatMoney(copper)) .. " left: " end
    return picks, out, Uncolored(out.pickWhy["704"]), Left
end
local PAYBACK = "the recipe would not pay back within 3 days of sales"

H.test("dearer than one share: judged with the empty places' gold a later pick then takes", function()
    -- 18g left after two small picks: 703 takes 14g of it, the 4g left are no more than a share
    local picks, out, why, Left = DearPlan(200000, { ["701"] = { 1000, 30000 }, ["702"] = { 1000, 25000 },
        ["703"] = { 70000, 100000 }, ["704"] = { 120000, 140000, recipe = 50000 } })
    H.same({ picks["703"] and picks["703"].invest, picks["704"] }, { 140000 }, "703 takes 14g, 704 is no pick")
    H.eq(out.pickWide.no["704"], 180000, "the summary: no pick even with the empty places' 18g")
    H.eq(why, Left(180000) .. PAYBACK, "its row: why, with the same gold")
end)

H.test("dearer than one share: judged with the empty places' gold the plan made again then gives to its picks", function()
    -- a share of 6g: one craft each of 701 and 702, 20g left. Planned again over those two places (FRV-240) they take
    -- that gold, and no place is empty
    local picks, out, why, Left = DearPlan(300000, { ["701"] = { 50000, 60000 }, ["702"] = { 50000, 58000 },
        ["704"] = { 120000, 140000, recipe = 50000 } })
    H.same({ out.pickPlaces, out.pickPlan, picks["704"] }, { 2, 2 }, "planned again with the 2 places it filled")
    H.eq(why, Left(200000) .. PAYBACK, "what the first pass found")
end)

H.test("dearer than one share: the same with one empty place, whose share is all the gold left", function()
    -- 701 and 702 take 12g of the 30g, the third place has the 18g left. Planned again over two places the share is 17g
    -- at most, and 704 needs 17g 50s; one unit of its material is all there is, so no budget pays its recipe back
    local picks, out, why, Left = DearPlan(300000, { ["701"] = { 55000, 66000 }, ["702"] = { 65000, 75400 },
        ["704"] = { 120000, 140000, recipe = 55000, stock = 1 } }, { picks = 3 })
    H.same({ out.pickPlaces, out.pickPlan, picks["704"] }, { 2, 2 }, "planned again with the 2 places it filled")
    H.eq(why, Left(180000) .. PAYBACK, "judged with the gold of the one empty place")
end)

H.test("dearer than one share: a pick with the empty places' gold, refused with what a later pick leaves", function()
    -- with 40g 704 makes two pieces, which pay its recipe back; 703 earns more and takes 14g (one unit of its material),
    -- and with the 26g left 704 makes one, which does not
    local function Plan(with)
        local picks, _, why = DearPlan(420000, { ["701"] = { 1000, 30000 }, ["702"] = { 1000, 25000 },
            ["703"] = { 140000, 200000, stock = 1 }, ["704"] = { 150000, 175000, recipe = 50000 } }, with)
        H.same({ picks["703"] and picks["703"].invest, picks["704"] }, { 140000 }, "703 takes 14g, 704 is no pick")
        return why
    end
    local why = Plan()
    H.eq(why:find("^one pick's share %(") ~= nil, true, "a bigger budget helps it, not " .. why)
    H.eq(Plan({ gold = 420000 }), why, "the same with the budget all your gold (the deposits)")
    H.eq(Plan({ crafted = Keys(501, 505) }), "you list 5 crafted items and the plan crafts 3 new ones (Crafting diversity 8)",
        "703 took the last place of Crafting diversity: no budget helps it")
end)

H.test("dearer than one share: every place filled, refused for another reason with the last place's larger share", function()
    -- a share of 15g: 701 takes 11g, the last place looks with 19g, enough for 704 (17g 50s): one unit of its material is
    -- all there is, so no budget pays its recipe back. 702 takes that place, no place was ever empty (FRV-786)
    local picks, out, why, Left = DearPlan(300000, { ["701"] = { 55000, 66000 }, ["702"] = { 65000, 75400 },
        ["704"] = { 120000, 140000, recipe = 55000, stock = 1 } }, { picks = 2 })
    H.same({ out.pickPlaces, out.pickPlan, picks["704"] }, { 2, 2 }, "both places filled")
    H.eq(why, Left(190000) .. PAYBACK, "judged with the last place's share")
end)

H.test("dearer than one share: a later pick took the material it needs: that, not the budget", function()
    -- one unit of the material of 703 and 704: 703 earns more on it
    local picks, _, why, Left = DearPlan(420000, { ["701"] = { 1000, 30000 }, ["702"] = { 1000, 25000 },
        ["703"] = { 140000, 200000, stock = 1 }, ["704"] = { 140000, 190000, of = "703" } })
    H.same({ picks["703"] and picks["703"].invest, picks["704"] }, { 140000 }, "703 takes the one unit, 704 is no pick")
    H.eq(why, Left(400000) .. "no craft earns its margin with the materials on the AH now", "in the finished plan")
end)

H.test("dearer than one share: units you hold whose deposit you cannot pay never blame Crafting diversity", function()
    local FM, env, r = Setup({ ["132"] = 27 }, { tableInvestPicks = 2 }, 2)
    ListCrafted(FM, r, Keys(501, 508))
    Own(FM, { ["132"] = { 3, 3, 3, 3 } })
    local out = { crafts = { Craft("132", 400) } }
    local picks = Compute(FM, env, out)
    H.eq(picks["132"], nil, "2c do not pay the 3c of its deposit")
    H.eq(Uncolored(out.pickWhy["132"]):find("^your gold left %(2c%) does not pay for it with the deposit") ~= nil, true,
        "the deposit stays the reason, not " .. tostring(out.pickWhy["132"]))
end)

H.test("dearer than one share: the share stays the reason of one that only needs more gold", function()
    local SHARE = "one pick's share (10g 0s 0c) does not pay for it: fewer picks or a bigger budget in the Picks row"
    H.eq((DearThird({ sell = 160000 })), SHARE, "a pick with the gold left")
    H.eq((DearThird({ sell = 160000 }, Keys(501, 505))), SHARE, "Crafting diversity with places free")
    H.eq((DearThird({ sell = 400000, material = 250000 })), SHARE, "more than all the gold left")
end)

---------------------------------------------------------------- the gold left once a dynamic count's places are filled (FRV-751)
-- Rule: the plan has the picks its count chose and gold is left. A candidate refused for its share (one piece dearer than
-- the budget over the places) is judged with that gold, at most half of the budget; the best by the Picks formula takes
-- one more place after the others, again while gold is left and one passes, up to 12 picks. The count is not chosen
-- again: the picks before keep their places and their gold. One whose single piece costs more than half of the budget
-- stays out and says so. A count set by hand stays your number

-- Six crafts held at 1g by their room (601 to 606, the better the lower) and the dear crafts: dear = { [key] = { cost of one,
-- its price, recipe = to learn for, stock = units of its material } }. The count is the small ones' six: chosen before the
-- dear ones are known (FM.PicksCount's own rule is pickscount_test.lua's), as a budget with many small picks has it
local function LeftPlan(budget, dear, with)
    with = with or {}
    local buyers, ladders, list = {}, {}, {}
    for i = 1, 6 do
        local key = tostring(600 + i)
        buyers[key] = 600
        list[i] = Craft(key, 40, 1, 32000 - i * 1000)
    end
    local keys = {}
    for key in pairs(dear) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local e = dear[key]
        buyers[key] = e.buyers or 600
        local craft, material = Craft(key, e.circ or 40, 1, e[2]), "9" .. key
        craft.cost, craft.parts[1].key, craft.parts[1].unit = e[1], material, e[1]
        ladders[material] = { ladder = { { e[1], e.stock or 1000 } }, qty = e.stock or 1000, own = 0 }
        if e.recipe then
            craft.learned = false
            craft.craft.learn = { { kind = "trainer", req = 0, price = e.recipe, level = 0, where = "Bob, Town" } }
        end
        list[#list + 1] = craft
    end
    local settings = Budget(budget, with.settings)
    settings.tableProfitPct = settings.tableProfitPct or 5
    local FM, env, r = Setup(buyers, settings, with.gold or 10000000)
    if with.crafted then ListCrafted(FM, r, with.crafted) end
    FM.PicksCount = function() return with.count or 6, "small" end
    if with.before then with.before(FM, env) end
    local out = { crafts = list }
    local picks = Compute(FM, env, out, View(ladders))
    return picks, out, FM, env, list, View(ladders)
end

-- The plan's picks in their order, each with its gold: "601 1g, ..."
local function Order(out)
    local list = {}
    for _, p in ipairs(out.picks) do
        if not p.extra then list[#list + 1] = p.key .. " " .. p.invest / 10000 end
    end
    return table.concat(list, ", ")
end
local SMALL = "601 1, 602 1, 603 1, 604 1, 605 1, 606 1"

H.test("gold left: a craft one share does not pay for takes one more place after the count's picks", function()
    -- 60g over 6 places: a share of 10g. The small ones take 6g, 54g are left; 701 costs 25g a piece, at most 30g of it
    local picks, out = LeftPlan(60, { ["701"] = { 250000, 300000 } })
    H.eq(Order(out), SMALL .. ", 701 25", "the small picks as they were, the dear one last, one piece of it")
    H.same({ out.pickPlan, out.pickSlots, out.pickCountWhy }, { 7, 6, "small" }, "the count chosen stays 6, and why")
    H.same({ out.pickWide.got["701"], out.pickWide.more["701"] }, { 100000, 250000 }, "the summary: the share that did not pay, the gold it got")
    H.eq(out.pickWhy["701"], nil, "no reason for no pick")
    -- more gold left: more than one piece of it, never more than half of the budget
    picks = LeftPlan(120, { ["701"] = { 250000, 300000 } })
    H.eq(picks["701"].invest, 500000, "120g: two pieces of 25g, a third is over half of the budget")
end)

H.test("gold left: one whose single piece costs more than half of the budget stays out and says so", function()
    local picks, out, FM = LeftPlan(60, { ["701"] = { 310000, 400000 } })
    H.eq(Order(out), SMALL, "54g are left, one piece costs 31g: no place")
    H.eq(picks["701"], nil, "nor out of scope")
    H.eq(Uncolored(out.pickWhy["701"]), "one piece costs " .. Uncolored(FM.FormatMoney(310000)) .. ": more than half your budget", "why")
    -- with its recipe: 20g a piece and 15g to learn it
    _, out, FM = LeftPlan(60, { ["701"] = { 200000, 400000, recipe = 150000 } })
    H.eq(Order(out), SMALL, "with its recipe it is dearer too")
    H.eq(Uncolored(out.pickWhy["701"]), "one piece costs " .. Uncolored(FM.FormatMoney(350000)) .. ": more than half your budget",
        "the recipe is part of it")
    _, out = LeftPlan(60, { ["701"] = { 120000, 400000, recipe = 150000 } })
    H.eq(Order(out), SMALL .. ", 701 27", "27g with its recipe: a pick")
end)

H.test("gold left: one more place while gold is left, the next judged with what the one before leaves", function()
    local more = { ["701"] = { 250000, 300000, stock = 1 }, ["702"] = { 200000, 235000, stock = 1 }, ["703"] = { 150000, 175000, stock = 1 } }
    local _, out = LeftPlan(60, more)
    H.eq(Order(out), SMALL .. ", 701 25, 702 20", "45g of the 54g; 9g do not pay for the third")
    H.eq(Uncolored(out.pickWhy["703"]):find("^one pick's share %(") ~= nil, true,
        "a bigger budget helps the third one, not " .. tostring(out.pickWhy["703"]))
    -- eight of 70g a piece and a budget of 600g over 11 places (a share of 54g): the six small ones and one more place
    -- each while the gold lasts, at most 12 picks
    local many = {}
    for i = 1, 8 do many[tostring(700 + i)] = { 700000, 900000, stock = 1 } end
    _, out = LeftPlan(400, many)
    H.eq(out.pickPlan, 11, "400g: 70g each of the 394g left pay for five")
    _, out = LeftPlan(600, many, { count = 9 })
    H.eq(out.pickPlan, 12, "600g would pay for all eight: 12 picks are the most")
end)

H.test("gold left: no gold left, or no pick even with it: the plan is as before", function()
    local _, out = LeftPlan(7, { ["701"] = { 30000, 40000 } })
    H.eq(Order(out), SMALL, "1g left is less than one share")
    H.eq(out.pickWide, nil, "nothing for the summary")
    _, out = LeftPlan(60, { ["701"] = { 250000, 260000 } })
    H.eq(Order(out), SMALL, "a craft at a loss after the cut stays out")
    _, out = LeftPlan(60, { ["701"] = { 120000, 150000, recipe = 150000, stock = 1 } })
    H.eq(Order(out), SMALL, "a recipe that does not pay back stays out")
    H.eq(Uncolored(out.pickWhy["701"]):find("the recipe would not pay back within 3 days of sales", 1, true) ~= nil, true,
        "its reason, not " .. tostring(out.pickWhy["701"]))
end)

H.test("gold left: Crafting diversity keeps a new craft out of it as of any place", function()
    local _, out = LeftPlan(60, { ["701"] = { 250000, 300000 } }, { crafted = Keys(501, 502) })
    H.eq(Order(out), SMALL, "2 listed and the 6 small ones: the limit of 8 is full")
    H.eq(out.pickWhy["701"], "you list 2 crafted items and the plan crafts 6 new ones (Crafting diversity 8)", "its reason")
    _, out = LeftPlan(60, { ["701"] = { 250000, 300000, stock = 1 }, ["702"] = { 200000, 235000 } }, { crafted = Keys(501, 501) })
    H.eq(Order(out), SMALL .. ", 701 25", "one place free: the best one takes it, the next is kept out")
end)

H.test("gold left: a count set by hand stays your number", function()
    local _, out = LeftPlan(60, { ["701"] = { 250000, 300000 } }, { settings = { tablePicksDynamic = false, tableInvestPicks = 6 } })
    H.eq(Order(out), SMALL, "6 picks")
end)

H.test("gold left: a plan planned again (FRV-240) keeps the pick, after its picks", function()
    -- 607 ranks first and can use 20g (2g a piece, room for 10) where its share is 12g: the plan is planned again for it
    local passes = 0
    local _, out = LeftPlan(84, { ["607"] = { 20000, 700000 }, ["701"] = { 300000, 360000 } }, { count = 7, before = function(FM)
        local pass = FM.PlanPass
        FM.PlanPass = function(...) passes = passes + 1 return pass(...) end
    end })
    H.eq(passes > 1, true, "planned again")
    H.eq(Order(out):find("607 20", 1, true) ~= nil, true, "607 got the gold it can use: " .. Order(out))
    H.eq(Order(out):sub(-6), "701 30", "then the dear one")
    H.eq(out.pickWide.more["701"], 300000, "named in the summary")
end)

H.test("gold left: an automatic plan carries the pick with its target", function()
    local _, out, FM, env, list, view = LeftPlan(60, { ["701"] = { 250000, 300000 } })
    local carry = FM.PickCarry(out.picks)
    H.eq(carry["701"].target, 1, "one to make")
    local again, done = { crafts = list }, false
    FM.ComputePicks(again, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, carry = carry },
        function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "made")
    H.eq(Order(again), Order(out), "the same plan")
end)

H.test("gold left: each Picks formula orders the dear ones by its own rate", function()
    -- 701 earns more for its gold, 702 (dearer) more in all and so more per hour (the same two steps); one place is free
    local function First(formula)
        local _, out = LeftPlan(100, { ["701"] = { 180000, 230000, stock = 1 }, ["702"] = { 480000, 580000, stock = 1 } },
            { crafted = Keys(501, 501), settings = { tablePicksFormula = formula } })
        return out.picks[7] and not out.picks[7].extra and out.picks[7].key or nil, out
    end
    local first, rate = {}, {}
    for _, formula in ipairs({ "ppg", "optimized", "pph" }) do
        local key, out = First(formula)
        H.eq(out.pickPlan, 7, formula .. ": one of the two")
        first[formula], rate[formula] = key, out.pickFormula
    end
    H.same(rate, { ppg = "ppg", optimized = "optimized", pph = "pph" }, "each plan by its formula")
    H.same({ first.ppg, first.pph }, { "701", "702" }, "per gold the cheaper one, per hour the dearer one")
    H.eq(first.optimized, "702", "for the gold and the time")
end)

H.test("dynamic count: dynamic count, FRV-243's case, Truesilver Champion's flip alone with a budget of 27g 31s, is a pick", function()
    local pick, out = FlipToday(TRUESILVER, 108900, TRUESILVER_DAY, { tablePicksDynamic = true }, 303400)
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["500"]))
    H.eq(pick.invest, 190178, "it buys its three units")
    H.same({ out.pickSlots, out.pickCountWhy }, { 1, "all" }, "one place: no other candidate")
end)

H.test("price falling today: two cheap units under a ladder that holds at 85% all day are a pick", function()
    -- 2 at 50s under 1 at 85s and 5 at 1g 40s; the usual price 1g. Three of today's scans had the two cheap units as
    -- their minimum, the two before them 85s. The rule buys the 85s unit too: listed at 1g 10s under the 1g 40s
    local mins = { { 240, 8500 }, { 180, 8500 }, { 120, 5000 }, { 60, 5000 }, { 0, 5000 } }
    local pick, out = FlipToday({ { 5000, 2 }, { 8500, 1 }, { 14000, 5 } }, 10000, mins)
    H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy and out.pickWhy["500"]))
    H.same({ pick.invest, pick.listAt }, { 18500, 11000 }, "buy the three, list at 110% of usual under the 1g 40s that stays")
end)

H.test("price falling today: what stays under 80%, now or in today's scans above the buy, still refuses it", function()
    -- a vendor with limited stock at 70s stops the buy at the 50s (FRV-233): what stays after it starts at 75s
    local mins = { { 240, 7500 }, { 180, 7500 }, { 120, 5000 }, { 60, 5000 }, { 0, 5000 } }
    local pick, out = FlipToday({ { 5000, 2 }, { 7500, 1 }, { 14000, 5 } }, 10000, mins, nil, nil, 7000)
    H.eq(pick, nil, "no pick")
    H.eq(Uncolored(out.pickWhy["500"]), "price falling today: what stays after its buy starts at 75s 0c, 75% of the usual price",
        "the reason")
    -- the ladder holds at 1g 40s now, but most of today's scans above the flip's 50s had 70s as their minimum
    mins = { { 240, 7000 }, { 180, 7000 }, { 120, 7000 }, { 60, 5000 }, { 0, 5000 } }
    pick, out = FlipToday({ { 5000, 2 }, { 14000, 5 } }, 10000, mins)
    H.eq(pick, nil, "no pick")
    H.eq(Uncolored(out.pickWhy["500"]), "price falling today: today's scans above its buy were at 70s 0c, 70% of the usual price",
        "the reason")
end)

-- FRV-291: Skill up of Picks' filters. Rule: a crafting pick (Craft and sell, Craft and wait, Learn, Level for) only of a
-- recipe of at least the color chosen at your skill now; Gray (the default) is every recipe; vendor and AH flips stay;
-- units you hold of a recipe under the color stay a Stock pick, as with Exclude crafting. The colors come from
-- trade/SkillUp.lua (loaded here into the same AddOn) with bands made up for the test: every recipe turns yellow at 100,
-- green at 110 and gray at 120
local function SetupSkillUp(skills)
    local FM, env = Setup(KINDS_BUYERS)
    for _, file in ipairs({ "trade/SkillUp.lua" }) do
        local chunk = assert(loadfile("addons/ForeverFreeMarket/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    FM.SKILL_UP_BANDS = { [7] = 100120 }
    local function SkillCraft(key, skill)
        local row = Craft(key, 43)
        row.craft.spell, row.craft.skillNow = 7, skill
        return row
    end
    local rows = {}
    for key, skill in pairs(skills) do rows[#rows + 1] = SkillCraft(key, skill) end
    table.sort(rows, function(a, b) return a.key < b.key end)
    return FM, env, rows
end

H.test("picks: Skill up Yellow keeps the yellow and orange crafts, the green and gray ones go with their reason, flips stay", function()
    local skills = { ["100"] = 90, ["101"] = 105, ["102"] = 112, ["103"] = 125 } -- orange, yellow, green, gray
    local FM, env, rows = SetupSkillUp(skills)
    for key in pairs(skills) do FM.R().items[key] = { d = Records(27) } end
    local out, view = AllKinds()
    out.crafts = rows
    local picks = Compute(FM, env, out, view)
    for _, key in ipairs({ "100", "101", "102", "103" }) do
        H.eq(picks[key] and picks[key].kind, "craft", key .. ": Gray (the default) takes every recipe")
    end
    FM.FilterSet("picks").skillUp = FM.SKILL_UP_YELLOW
    out, view = AllKinds()
    out.crafts = rows
    picks = Compute(FM, env, out, view)
    H.eq(picks["100"] and picks["100"].kind, "craft", "the orange craft stays")
    H.eq(picks["101"] and picks["101"].kind, "craft", "the yellow craft stays")
    H.eq(picks["102"], nil, "no green craft")
    H.eq(picks["103"], nil, "no gray craft")
    H.eq(out.pickWhy["102"], "green at your skill 112 (Skill up: Yellow and up)", "the green one's reason")
    H.eq(out.pickWhy["103"], "gray at your skill 125 (Skill up: Yellow and up)", "the gray one's reason")
    H.eq(picks["104"] and picks["104"].kind, "vendor", "the vendor flip stays")
    H.eq(picks["105"] and picks["105"].kind, "flip", "the AH flip stays")
    -- Orange: the orange one alone
    FM.FilterSet("picks").skillUp = FM.SKILL_UP_ORANGE
    out, view = AllKinds()
    out.crafts = rows
    picks = Compute(FM, env, out, view)
    H.same({ picks["100"] and picks["100"].kind, picks["101"] }, { "craft", nil }, "Orange: only the orange craft")
    H.eq(out.pickWhy["101"], "yellow at your skill 105 (Skill up: Orange)", "the yellow one's reason")
end)

H.test("picks: at skill 300 Skill up above Gray leaves a recipe out as maxed, whatever its points say (FRV-380)", function()
    local FM, env, rows = SetupSkillUp({ ["100"] = 300, ["101"] = 290 })
    -- points past 300 (as Forever recipes have): orange by them at 300 and at 290
    FM.SKILL_UP_BANDS = { [7] = 320340 }
    for key in pairs({ ["100"] = true, ["101"] = true }) do FM.R().items[key] = { d = Records(27) } end
    FM.FilterSet("picks").skillUp = FM.SKILL_UP_YELLOW
    local out, view = AllKinds()
    out.crafts = rows
    local picks = Compute(FM, env, out, view)
    H.eq(picks["100"], nil, "no pick at 300")
    H.eq(out.pickWhy["100"], "no more skill-ups at your skill 300, the max (Skill up: Yellow and up)", "its reason")
    H.eq(picks["101"] and picks["101"].kind, "craft", "orange at 290: a pick")
end)

H.test("picks: Skill up leaves out a recipe to learn above your skill, a color not known and keeps a Stock pick of a gray one", function()
    local FM, env, rows = SetupSkillUp({ ["100"] = 125 }) -- gray
    FM.FilterSet("picks").skillUp = FM.SKILL_UP_GREEN
    -- a recipe still to learn at skill 130 while you have 105: gray by then, no Learn or Level for
    local recipe = LevelRecipe("134", 0, 130)
    recipe.craft.spell, recipe.craft.skillNow, recipe.craft.learned = 7, 105, false -- as trade/sources/ makes it
    -- a recipe the data does not hold, its color never read: not known
    local unknown = Craft("135", 43)
    unknown.craft.spell, unknown.craft.skillNow = 99, 105
    FM.R().items["135"] = { d = Records(27) }
    FM.Owned = function(key) if key == "100" then return 30, 30, 30, 30 end return 0, 0, 0 end
    local out = { crafts = { rows[1], recipe, unknown } }
    local picks = Compute(FM, env, out)
    H.eq(picks["134"], nil, "no pick of a recipe you cannot learn yet")
    H.eq(HasLevel(out, "134"), false, "no Level for either")
    H.eq(out.pickWhy["134"], "gray as soon as it can be learned, not learnable at your skill 105 yet (Skill up: Green and up)", "its reason")
    H.eq(out.pickWhy["135"], "its skill-up color is not known (Skill up: Green and up)", "a color not known: no pick")
    H.eq(picks["100"] and picks["100"].kind, "stock", "the gray craft you hold is still a Stock pick")
    H.eq(picks["100"].makeStep, nil, "it makes nothing")
end)

-- FRV-1335: a recipe above your skill counts by its color once you can learn it, also one over your rank's cap; the plan
-- itself stays what it is without them
H.test("picks: Skill up Orange lists the recipes to level for that will be orange, the rest of the plan does not change", function()
    local function Run(skillUp, later)
        local FM, env, rows = SetupSkillUp({ ["100"] = 90 })
        for _, key in ipairs({ "100", "136" }) do FM.R().items[key] = { d = Records(27) } end
        env.UnitLevel = function() return 60 end
        FM.FilterSet("picks").skillUp = skillUp
        local recipe = LevelRecipe("136", 0, 95)
        recipe.craft.spell, recipe.craft.skillNow, recipe.craft.learned = 7, 90, false
        recipe.craft.profName, recipe.craft.later, recipe.craft.skillCap = "Tailoring", later, later and 90 or 150
        local out = later and { crafts = rows, learn = { recipe } } or { crafts = { rows[1], recipe } }
        local picks = Compute(FM, env, out)
        local craft = picks["100"]
        return HasLevel(out, "136"), { craft.kind, craft.runs, craft.invest, craft.expected }, picks["136"], out.pickWhy["136"]
    end
    local level, plan, own = Run(0)
    H.same({ level, own }, { true, nil }, "Gray: Level for, no pick, as before")
    for _, skillUp in ipairs({ 2, 3 }) do
        for _, later in ipairs({ false, true }) do
            local has, same, pick = Run(skillUp, later)
            H.same({ has, same, pick }, { true, plan, nil }, "Skill up " .. skillUp .. (later and ", over the rank's cap" or ""))
        end
    end
end)

---------------------------------------------------------------- a pick only as a wait, the weighted week (FRV-748, FRV-750)
-- Rules: a craft or a recipe to learn that earns too little now waits from 95% of its usual price down when the price is at
-- least 70% of its weighted week's, the week is in profit on 80% and its price earns the minimum at the cost now, the
-- materials are cheap enough, and chance x target + (1 - chance) x the price now earns the minimum. The chance: an item of
-- 10g and more 69% (90 to 95% of usual), 63% (85 to 90%), 62% (85% or less), a cheaper one 89%, 83% and the wait table's.
-- A learned craft in profit on under 80% of its week counts x 0.85; a recipe to learn under it is no pick

-- Black Dragonscale Helm on 17 December: 85.99g, usual 107.88g, the materials 86.74g, the pattern 7.01g, 16 buyers a day, the
-- week 106.45g. o: price, sell (of the week), share, usual, cost, learned, settings, noWeek, costUsual, gold, change
local function Helm(o)
    local settings = { tableProfitManual = true, tableProfitAmount = 10000 } -- 10% or 1g a pick, the lower
    for k, v in pairs(o.settings or {}) do settings[k] = v end
    local FM, env, r = Setup({ ["850"] = 4 }, settings, o.gold or 20000000) -- 2000g: a share pays for several
    local price, usual, cost = o.price or 859900, o.usual or 1078800, o.cost or 867400
    r.items["850"] = { d = PricedRecords(4, { { 1080, usual }, { 720, usual }, { 360, usual }, { 0, price } }) }
    FM.UsualPrice = function(k) if k == "900" then return o.costUsual or cost end return nil end
    if not o.noWeek then
        FM.RecipeWeek = function() return { sell = o.sell or 1064500, share = o.share or 1, days = 7 } end
    end
    local row = Craft("850", 60, 1, price - 1)
    row.usual, row.cost, row.parts[1].unit, row.profit = usual, cost, cost, (price - 1) * 0.95 - cost
    row.avgN, row.rawMin, row.rawMax, row.usualDays = 5, usual, usual, 7 -- a price history, of all 7 days
    if not o.learned then
        row.learned = false
        row.craft.learn = { { kind = "trainer", req = 0, price = 70100, where = "Bob, Town" } }
    end
    if o.change then o.change(FM, r, row) end
    local out = { crafts = { row } }
    local view = View({ ["850"] = { ladder = { { price, 6 }, { math.floor(usual * 1.05), 14 } }, qty = 20, own = 0 },
        ["900"] = { ladder = { { cost, 1000 } }, qty = 1000, own = 0 } })
    FM.ItemStacks = function(key) return key == "900" end -- gear sells one by one
    local pick = Compute(FM, env, out, view)["850"]
    return pick, out.pickWhy and out.pickWhy["850"], FM, out
end

local function HasNote(pick, text)
    for _, l in ipairs(pick.reasons) do if l[1] == "n" and l[2] == text then return true end end
    return false
end

H.test("wait alone: the helm of 17 December is a recipe to learn that waits, at 62% (FRV-748)", function()
    local pick, why, FM = Helm({})
    H.eq(pick ~= nil and pick.kind, "learn", "a recipe to learn, not " .. tostring(why))
    H.eq(pick.wait ~= nil, true, "it waits")
    H.same({ pick.listAt, pick.wait.P48, pick.wait.hours }, { 1024860, 0.62, 12 }, "at 95% of usual, 62% within 2 days, 12h")
    H.eq(math.floor(pick.unitProfit + 0.5), 1024860 * 0.95 - 867400, "10.62g a piece")
    H.eq(Steps(pick):gsub("^learn at Bob.- > buy .- > make ", "make ", 1), "make " .. pick.made .. " > "
        .. WaitText(FM, pick.wait, "estimated 12h, 62% within 2 days") .. " > list at " .. Mo(FM, 1024860) .. " for 8h",
        "learn, buy, make, wait, list")
    -- a miss sells at the price now, and the score counts the hours it waits and the recipe's price over 3 days
    local evu = 0.62 * (1024860 * 0.95 - 867400) + 0.38 * (859900 * 0.95 - 867400)
    local n, q = pick.listUnits, pick.listConf
    H.eq(math.abs(pick.conf - 0.62 * q) < 1e-9, true, "its Confidence: 62% that the price comes back, then its listing's")
    H.eq(math.abs(pick.expected - (n * (q * evu - (1 - q)) - 70100 / 3)) < 1, true, "Expected")
    H.eq(math.abs(pick.score - pick.expected * 8 / 20 * pick.conf) < 1, true, "the score")
    local header
    for _, l in ipairs(pick.reasons) do if l[1] == "h" and l[2] == "Why wait" then header = true end end
    H.eq(header, true, "the tooltip says why it waits")
    H.eq(LineOf(pick, "Back at " .. Mo(FM, 1024860)), "estimated 12h, about 62% within 2 days", "with the chance used")
end)

H.test("wait alone: the week read from the saved days, not a given one (FRV-748)", function()
    local pick, why = Helm({ noWeek = true, change = function(FM, r, row)
        local function Week(price)
            local lines = {}
            for ago = 7, 1, -1 do
                lines[#lines + 1] = table.concat({ "D" .. B(math.floor(NOW_MINUTES / 1440) - ago), B(4), B(4), B(price), B(price * 4),
                    B(40), "", "", "", "" }, ",")
            end
            return table.concat(lines, ";")
        end
        r.items["850"].r, r.items["900"] = Week(1064500), { r = Week(867400) }
        row.craft.reagents = { { key = "900", n = 1 } }
        FM.Sources = function() return { byKey = {} } end
    end })
    H.eq(pick ~= nil and pick.wait ~= nil and pick.wait.alone, true, "it waits, not " .. tostring(why))
    H.same({ pick.wait.week.sell, pick.wait.week.share }, { 1064500, 1 }, "106.45g, in profit on all of it")
end)

H.test("wait alone: under 70% of the week it is a new level, a week that does not earn is no wait (FRV-748)", function()
    -- 65% of the week
    local pick, why = Helm({ price = 691925 })
    H.same({ pick, why }, { nil, "the price fell to 65% of its week: no dip, a new level" }, "the floor")
    pick, why = Helm({ price = 691925, learned = true })
    H.same({ pick, why }, { nil, "the price fell to 65% of its week: no dip, a new level" }, "a learned craft too")
    pick, why = Helm({ share = 0.6 })
    H.same({ pick, why }, { nil, "in profit on only 60% of the last week: no recipe to buy" }, "60% of the week")
    pick, why = Helm({ share = 0.6, learned = true })
    H.eq(pick, nil, "a learned craft does not wait on it")
    H.eq(why:find("; no wait: in profit on only 60% of the last week", 1, true) ~= nil, true, why)
    -- the week's price at 91g brings less than the materials cost
    pick, why = Helm({ sell = 910000 })
    H.eq(pick, nil, "the week earns nothing at the cost now")
    H.eq(why:find("; no wait: its price of the last week earns too little too", 1, true) ~= nil, true, why)
    H.eq((Helm({ noWeek = true })), nil, "no week: a recipe to learn never waits")
    H.eq((Helm({ costUsual = 700000 })), nil, "materials 24% over their usual cost")
end)

H.test("wait alone: both outcomes together must earn your minimum profit (FRV-748)", function()
    -- 4.67g a piece on 86.74g: over 1g a pick, under 10% per item
    local pick, why = Helm({ settings = { tableProfitManual = false } })
    H.eq(pick, nil, "10% per item alone")
    H.eq(why:find("under your minimum profit per item, 10% = ", 1, true), 1, why)
    H.eq((Helm({ settings = { tableProfitPct = 3, tableProfitManual = false } })) ~= nil, true, "3% per item")
end)

H.test("wait alone: a shallow fall, the chance by price class (FRV-748)", function()
    local function Wait(price, usual, cost, learned)
        local pick, why = Helm({ price = price, usual = usual, cost = cost, sell = usual, learned = learned,
            gold = usual < 200000 and 2000000 or nil })
        H.eq(pick ~= nil and pick.wait ~= nil, true, "it waits, not " .. tostring(why))
        return { pick.kind, pick.wait.P48, pick.wait.hours }
    end
    H.same(Wait(900000, 1000000, 855000, true), { "wait", 0.69, 3 }, "100g at 90%")
    H.same(Wait(880000, 1000000, 836000, true), { "wait", 0.63, 9 }, "100g at 88%")
    H.same(Wait(900000, 1000000, 855000), { "learn", 0.69, 3 }, "a recipe to learn")
    H.same(Wait(81000, 90000, 76950, true), { "wait", 0.89, 3 }, "9g at 90%")
    H.same(Wait(79200, 90000, 75240, true), { "wait", 0.83, 4 }, "9g at 88%")
    H.same(Wait(76500, 90000, 72675, true), { "wait", 0.8, 16 }, "9g at 85%: the wait table")
    H.same(Wait(90000, 100000, 85500, true), { "wait", 0.69, 3 }, "10g counts as dear")
    H.eq((Helm({ price = 960000, usual = 1000000, cost = 912000, sell = 1000000, learned = true })), nil, "96% of usual: no fall")
    H.eq((Helm({ price = 900000, usual = 1000000, cost = 855000, learned = true, noWeek = true })), nil,
        "without a week only a dip of 15% counts")
end)

H.test("wait alone: a craft that earns its minimum now at 90% of usual stays an ordinary pick (FRV-748)", function()
    local pick = Helm({ price = 900000, usual = 1000000, cost = 600000, sell = 1000000, learned = true })
    H.same({ pick.kind, pick.wait, pick.listAt }, { "craft", nil, 899999 }, "Craft and sell")
    pick = Helm({ price = 900000, usual = 1000000, cost = 600000, sell = 1000000 })
    H.same({ pick.kind, pick.wait, pick.listAt }, { "learn", nil, 899999 }, "Learn")
end)

H.test("wait alone: the piece you crafted for it waits on, judged as the pick was (FRV-748)", function()
    local pick, why, FM = Helm({ learned = true, change = function(FM) Hold(FM, "850", 20) end })
    H.eq(pick ~= nil and FM.PickKind(pick), "swait", "Stock, wait, not " .. tostring(why))
    local n, q = pick.listUnits, pick.listConf
    H.eq(Raw(pick), math.floor(n * (q * (0.62 * 1024860 + 0.38 * 859900) * 0.95 - q * 867400 - (1 - q)) + 0.5),
        "a miss sells at the price now")
end)

H.test("wait alone: the wait asks the week of the listings, buying the recipe the one buyers paid (FRV-1291)", function()
    local function Weeks(paid, listed)
        return function(FM)
            FM.RecipeWeek = function() return paid end
            FM.ListedWeek = function() return listed end
        end
    end
    local good, low = { sell = 1064500, share = 1, days = 7 }, { sell = 700000, share = 1, days = 7 }
    local pick, why = Helm({ learned = true, change = Weeks(low, good) })
    H.eq(pick ~= nil and pick.wait ~= nil and pick.wait.week, good, "a learned craft waits by its listings, not " .. tostring(why))
    pick, why = Helm({ learned = true, change = Weeks(good, low) })
    H.eq(pick, nil, "and is refused by them")
    pick, why = Helm({ change = Weeks({ sell = 1064500, share = 0.6, days = 7 }, good) })
    H.same({ pick, why }, { nil, "in profit on only 60% of the last week: no recipe to buy" }, "a recipe to learn: what buyers paid")
end)

H.test("wait alone: units you hold keep their wait when the week refuses to make more (FRV-748)", function()
    local function Pants(held, week)
        local FM, env = Setup({ ["820"] = 30 }, nil, 100000)
        local craft, view = DipMarket(FM, "820", 1357, 1328)
        FM.RecipeWeek = function() return week end
        if held then Hold(FM, "820", held) end
        local out = { crafts = { craft } }
        return Compute(FM, env, out, view)["820"], out.pickWhy["820"], FM
    end
    for what, week in pairs({ ["60% of the week"] = { sell = 1800, share = 0.6, days = 7 },
        ["a week that earns too little"] = { sell = 1400, share = 1, days = 7 }, ["65% of the week"] = { sell = 2150, share = 1, days = 7 } }) do
        local pick, why, FM = Pants(20, week)
        H.eq(pick ~= nil and FM.PickKind(pick), "swait", what .. ": Stock, wait, not " .. tostring(why))
        H.same({ pick.listUnits, pick.listAt, pick.wait.P48, pick.made or 0 }, { 20, 1752, 0.84, 0 }, what .. ": your 20, none made")
        pick, why = Pants(nil, week)
        H.eq(pick, nil, what .. ": none held, no pick")
        H.eq(why:find(week.sell > 2000 and "no dip, a new level" or "; no wait: ", 1, true) ~= nil, true, why)
    end
end)

H.test("wait alone: of two characters the one who earns now makes it, and is named first (FRV-748)", function()
    local function Crafters(mineCost)
        local FM, env, r = Setup({ ["850"] = 4 }, { tableProfitManual = true, tableProfitAmount = 10000 }, 20000000)
        r.items["850"] = { d = PricedRecords(4, { { 1080, 1000000 }, { 720, 1000000 }, { 360, 1000000 }, { 0, 900000 } }) }
        FM.ItemStacks = function(key) return key == "900" end
        FM.UsualPrice = function(k) if k == "900" then return 600000 end return nil end
        FM.RecipeWeek = function() return { sell = 1000000, share = 1, days = 7 } end
        local function Row(cost)
            local row = Craft("850", 60, 1, 899999)
            row.usual, row.usualDays, row.avgN, row.rawMin, row.rawMax = 1000000, 7, 5, 1000000, 1000000
            row.cost, row.parts[1].n, row.parts[1].unit, row.profit = cost, cost / 1000, 1000, 899999 * 0.95 - cost
            return row
        end
        local mine, theirs = Row(mineCost), Row(600000)
        theirs.craft.other, theirs.craft.char, theirs.craft.charName = true, "Bankalt", "Bankalt"
        mine.variants = { mine, theirs }
        theirs.variants = mine.variants
        FM.GetSettings().tableChar = "all"
        local out = { crafts = { mine } }
        local pick = Compute(FM, env, out, View({ ["850"] = { ladder = { { 900000, 6 }, { 1050000, 14 } }, qty = 20, own = 0 },
            ["900"] = { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } }))["850"]
        H.eq(pick ~= nil, true, "a pick, not " .. tostring(out.pickWhy["850"]))
        return pick, pick.crafters[1].name, #pick.crafters, FM.PlayerName()
    end
    local pick, first, count = Crafters(855000) -- yours earns nothing now
    H.same({ pick.char, pick.wait, first, count }, { "Bankalt", nil, "Bankalt", 2 }, "Bankalt, who earns now")
    local me
    pick, first, count, me = Crafters(600000)
    H.same({ pick.char, first, count }, { nil, me, 2 }, "both earn now: yours first, as before")
end)

H.test("wait alone: a recipe to level for, and one whose learning is off, are none (FRV-748)", function()
    local pick, why, _, out = Helm({ change = function(FM, _, row)
        local set = FM.FilterSet("picks")
        set.overSkill, set.overSkillCap = true, 300
        row.craft.learn[1].req = 100
    end })
    H.eq(pick, nil, "no pick")
    H.eq(HasLevel(out, "850"), false, "no Level for row of a recipe that earns too little now")
    H.eq(why:find("under ", 1, true) ~= nil, true, why)
    pick, why = Helm({ change = function(FM) FM.FilterSet("picks").learn = false end })
    H.same({ pick, why }, { nil, "recipes to learn are off (Include not learned recipes)" }, "off")
end)

H.test("recipe week in Picks: a learned craft's Confidence does not go by its week (FRV-1022)", function()
    local function Pick(share)
        return (Helm({ price = 1000000, usual = 1000000, cost = 600000, sell = 1000000, share = share, learned = true,
            noWeek = share == nil }))
    end
    local full, short = Pick(0.8), Pick(0.6)
    H.same({ short.conf, short.expected }, { full.conf, full.expected }, "60% of its week counts as 80%")
    H.eq(HasNote(short, "in profit on only 60% of the last week"), false, "no note")
end)

H.test("recipe week in Picks: a recipe to learn under 80% of its week is no pick, one you set stays (FRV-750)", function()
    local o = { price = 1000000, usual = 1000000, cost = 600000, sell = 1000000, share = 0.6 }
    local pick, why = Helm(o)
    H.same({ pick, why }, { nil, "in profit on only 60% of the last week: no recipe to buy" }, "60%")
    o.share = 0.8
    H.eq((Helm(o)) ~= nil, true, "80%")
    o.noWeek = true
    H.eq((Helm(o)) ~= nil, true, "without a week as before")
    -- your number
    local FM, env = Setup({ ["850"] = 4 }, nil, 6000000)
    FM.RecipeWeek = function() return { sell = 1000000, share = 0.6, days = 7 } end
    local row = Craft("850", 60, 1, 1000000)
    row.cost, row.parts[1].unit, row.profit, row.learned = 600000, 600000, 350000, false
    row.craft.learn = { { kind = "trainer", req = 0, price = 70100, where = "Bob, Town" } }
    FM.SaveSetPick("850", { n = 1, from = "learn", pos = 1, since = env.clock, at = env.clock })
    local out = { crafts = { row } }
    FM.ComputePicks(out, { view = View({ ["900"] = { ladder = { { 600000, 1000 } }, qty = 1000, own = 0 } }), sources = { profs = {} },
        now = env.clock, nowMinutes = NOW_MINUTES, set = FM.SetPickList() }, function() end)
    env.FlushTimers()
    pick = out.picks[1]
    H.same({ pick and pick.kind, pick and pick.amountSet }, { "learn", true }, "your pick stays, not " .. tostring(out.pickWhy["850"]))
    local status, _, _, words = FM.PickStatus(pick, nil, out.pickProfit)
    H.same({ status, words }, { "warn", "in profit on only 60% of the last week" }, "its status says so")
    H.eq(HasNote(pick, "in profit on only 60% of the last week"), true, "and its tooltip")
end)
