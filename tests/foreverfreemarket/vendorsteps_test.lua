-- ForeverFreeMarket trade/picks/, trade/PickState.lua: a material bought from a vendor counts for the picks that buy it
-- there (FRV-634: 32 Silken Thread bought, the frozen pick's step still said "buy 32"). Rules:
--   * the buy step of a craft pick is its vendor units less what a vendor sold you since its plan, from the saved log
--     (R.vendor, scan/Vendor.lua): "buy 12 more ...", nothing left: "bought the materials"
--   * several picks share them by the rule of AH purchases: the one frozen first, then the next, the plan's others last
--   * units you had before the pick's plan are stock, no progress; what its plan counted until you froze it stays its own
--   * what you bought for a frozen pick is off the gold it still needs and held back for it; an AH purchase of the item is
--     not mixed with them, whatever the vendor's price (Honored) was
--   * a plan made again as of its moment reads your bags without them: no unit counts as stock and as progress
--   * a frozen vendor flip of the same item and a craft share them too
--   * any vendor's sale counts, the one the step names or another (FRV-648), and the Materials section of the pick's tooltip
--     says the same: "bought 15, buy 3 more at 5s"
--   * a pick names who else buys the item there and who got what was bought (FRV-1212: 9 Salt bought, the pick still read "buy 9
--     Salt", they were another pick's): in the step "(40 with pick #2)", "(20 went to pick #2)", in the tooltip both picks
--   * units there that no pick has a claim on, whatever the log says, are not bought again, each for one pick (FRV-1212)
--   * no place of a vendor known: the step says "at vendor", never whose price it counts (FRV-649); which vendor it names
--     else is tests/foreverfreemarket/nearvendor_test.lua's
-- tests/foreverfreemarket/pickshares_test.lua runs the sharing at random.
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Vendor.lua", "trade/Cost.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000
local MAT, THREAD = "900", "4291"

local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1], f[2], f[3] = "r" .. B(NOW_MINUTES - i * 360), B(10000), B(50)
        f[9], f[10], f[11], f[22] = B(360), B(perInterval), B(3), B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A step without what it says of the other picks that buy the item there: " (40 with pick #2)"
local function Own(text) return (text:gsub(" %(%d+ w[^()]*%)", "")) end

-- A craft of one leather (the AH, 10s) and two threads (a vendor, 5s each), sold at 1g
local function Craft(key)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking", skillNow = 150 },
        learned = true, sell = 10000, usual = 10000, cost = 2000, profit = 9500 - 2000, qty = 50, own = 0, sold12 = 43 / 2,
        parts = { { key = MAT, n = 1, unit = 1000, src = "ah" }, { key = THREAD, n = 2, unit = 500, src = "vendor" } } }
end

local VIEW = { Get = function(key)
    local ladder = key == MAT and { { 1000, 100000 } } or { { 10000, 50 } }
    return { ladder = ladder, qty = ladder[1][2], own = 0 }
end }

local function World()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 100 * G, 5
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 200 * G end
    local w = { FM = FM, env = env, bags = {} }
    FM.Owned = function(key) local n = w.bags[key] or 0 return n, n, n, n end
    FM.StockKnown = function() return false end -- what a vendor sells here never reaches the bags: not known what is gone (FRV-739)
    FM.VendorUnit = function(key) if key == THREAD then return 500, { where = "Saenorion, Ashenvale" } end return nil end
    FM.IsExcluded, FM.IsFavorite = function() return false end, function() return false end
    FM.SuffixUnknown = function() return false end
    for _, key in ipairs({ "201", "202" }) do FM.R().items[key] = { d = Records(27) } end
    w.rows = { crafts = { Craft("201"), Craft("202") }, flips = {}, vendor = {} }
    FM.sources = { profs = {}, byKey = {} }
    FM.Sources = function() return FM.sources end
    function w.Plan()
        local out = {}
        for k, v in pairs(w.rows) do out[k] = v end
        local frozen, _
        frozen, _, out.pickSpent = FM.KeptFrozenPicks()
        FM.ComputePicks(out, { view = VIEW, sources = FM.sources, now = env.clock, nowMinutes = math.floor((env.clock - FM.EPOCH) / 60),
            frozen = frozen, set = FM.KeptSetPicks() }, function() out.done = true end)
        env.FlushTimers()
        H.eq(out.done, true, "the pass finished")
        out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
        FM.trade = out
        FM.R().last = { t = env.clock, fp = {} }
        return out
    end
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, v, extra, place) return replan(edited, v or VIEW, extra, place) end
    FM.PicksNow = function(trade, v) return picksNow(trade, v or VIEW) end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do if p.key == key then return p end end
        return nil
    end
    -- a vendor sold you n, for copper each: in your bags at once, a line of the log
    function w.Vendor(key, n, each)
        w.bags[key] = (w.bags[key] or 0) + n
        FM.R().vendor = FM.R().vendor or {}
        table.insert(FM.R().vendor, string.format("%d,b,%s,%d,%d,%s", env.clock, key, n, n * (each or 500), FM.PlayerName()))
        FM.PickVendorBought(key)
        env.FlushTimers()
    end
    -- what a pick still buys of the thread, by its buy step ("Buy N ..."; the leather is bought already), and whether it is done
    function w.Step(key)
        local text, done
        for _, s in ipairs(FM.PickSteps(w.Pick(key))) do
            if s.id == "buy" and (text == nil or done) then text, done = s.text, s.done end
        end
        return text and Own(text), done, text
    end
    function w.Done(key)
        local text, done = w.Step(key)
        return text, done
    end
    function w.Steps() return { (w.Step("202")), (w.Step("201")) } end
    -- what it says of the other picks that buy the item there (nil: nothing)
    function w.Shared(key) return (select(3, w.Step(key)):match(" (%(%d+ .-%)) at a vendor")) end
    -- the leather of every pick, bought at the AH; this purchase accepts none of them
    function w.Leather()
        local accept = FM.PickBought
        FM.PickBought = nil
        FM.LogPurchase(MAT, 1000, 1000000)
        FM.PickBought = accept
    end
    function w.Threads(pick)
        for _, e in ipairs(pick.purchases) do if e.key == THREAD then return e.vendor end end
        return 0
    end
    function w.Later(n) env.clock = env.clock + n end
    return w, FM, env
end

H.test("vendor steps: what a vendor sold you since its plan comes off a frozen pick's step, all of it ends it", function()
    local w, FM = World()
    w.Plan()
    local n = w.Threads(w.Pick("201"))
    H.eq(n > 2, true, "it buys threads at the vendor")
    w.Later(60)
    H.eq(FM.FreezePick("201"), true, "frozen")
    w.Later(60)
    w.Leather()
    H.eq(w.Step("201"), "Buy " .. n .. " item:4291 at a vendor", "the leather is there, the threads are to buy")
    -- a part of them, the rest; the price is the vendor's then (Honored: 10% less)
    w.Vendor(THREAD, n - 2, 450)
    H.eq(w.Step("201"), "Buy 2 item:4291 at a vendor", "2 left")
    w.Vendor(THREAD, 2, 450)
    H.same({ w.Done("201") }, { "Buy the materials", true }, "nothing left to buy")
    H.eq(FM.PickStepsText(w.Pick("201")):find("buy " .. n, 1, true), nil, "the row too")
    -- it is saved: the copy a /reload puts back says the same, and so does the next plan
    H.eq(H.Steps(FM, FM.FrozenPickEntry("201").pick, "buy"), "[Buy the materials]", "its saved copy")
    w.Later(600)
    w.Plan()
    H.same({ w.Done("201") }, { "Buy the materials", true }, "a new plan keeps it")
    H.eq(w.Pick("201").frozenNeed, 0, "it needs no more gold")
    H.eq(w.Threads(w.Pick("202")) > 0, true, "its threads are held back for it: the other pick buys its own")
end)

H.test("vendor steps: two frozen picks share the threads, the one frozen first has them first", function()
    local w, FM = World()
    w.Plan()
    local a, b = w.Threads(w.Pick("201")), w.Threads(w.Pick("202"))
    w.Leather()
    w.Later(60)
    FM.FreezePick("202")
    w.Later(1)
    FM.FreezePick("201")
    w.Later(60)
    w.Vendor(THREAD, b + 1)
    H.same({ w.Done("202") }, { "Buy the materials", true }, "frozen first: all of its threads")
    H.eq(w.Step("201"), "Buy " .. (a - 1) .. " item:4291 at a vendor", "the one unit left is the other's")
    w.Vendor(THREAD, a - 1)
    H.same({ w.Done("201") }, { "Buy the materials", true }, "then its own")
end)

H.test("vendor steps: a purchase before the plan is stock, one the plan counted before the freeze stays as it was", function()
    local w, FM = World()
    w.Vendor(THREAD, 3)
    w.Later(60)
    w.Plan()
    local pick = w.Pick("201")
    local n = w.Threads(pick)
    H.eq(pick.mats[THREAD].stock, 3, "the 3 are used from your bags")
    w.Leather()
    w.Later(60)
    FM.FreezePick("201")
    H.eq(w.Step("201"), "Buy " .. n .. " item:4291 at a vendor", "none of them counts for the step")
    -- one bought while the plan was shown: off the step before you froze it, and after
    w, FM = World()
    w.Plan()
    w.Leather()
    w.Later(60)
    n = w.Threads(w.Pick("202"))
    w.Vendor(THREAD, w.Threads(w.Pick("201")) + 2)
    local before = w.Step("202")
    H.eq(before, "Buy " .. (n - 2) .. " item:4291 at a vendor", "a plan not frozen: in the plan's order")
    w.Later(60)
    FM.FreezePick("202")
    H.same({ w.Done("202"), FM.FrozenPickEntry("202").pick.frozenBought[FM.VendorKey(THREAD)] }, { before, 2 }, "frozen: the same, saved")
    -- not frozen, the next plan has them in your bags
    w.Later(600)
    FM.UnfreezePick("202")
    w.Plan()
    H.eq(w.Pick("201").mats[THREAD].stock, n, "stock of the new plan")
end)

H.test("vendor steps: a pick made again as of the plan's moment reads your bags without them", function()
    local w, FM = World()
    H.AutoRefresh(FM, true) -- Auto-refresh on
    local out = w.Plan()
    local n = w.Threads(w.Pick("201"))
    w.Leather()
    w.Later(60)
    w.Vendor(THREAD, 4)
    out.pickOwned[THREAD] = nil -- as if its pass had never asked about the thread
    FM.ReplanPicks("201")
    H.same({ w.Threads(w.Pick("201")), out.pickOwned[THREAD][1] }, { n, 0 }, "as of the plan: none in your bags")
    H.eq(w.Step("201"), "Buy " .. (n - 4) .. " item:4291 at a vendor", "the 4 are its progress, once")
end)

H.test("vendor steps: a frozen vendor flip of the thread and a craft never count the same units", function()
    local w, FM, env = World()
    w.Plan()
    local craft = w.Pick("201")
    local n = w.Threads(craft)
    w.Leather()
    w.Later(10)
    FM.FreezePick("201")
    w.Later(10)
    -- a vendor flip of 10 threads, frozen after it
    local flip = { key = THREAD, kind = "vendor", from = "vendor", frozen = true, frozenAt = env.clock, frozenNo = FM.NextFrozenNo(),
        goalBase = 0, amount = 10, buys = {}, steps = {}, reasons = {} }
    FM.trade.picks[#FM.trade.picks + 1] = flip
    w.Later(10)
    w.Vendor(THREAD, n)
    H.same({ FM.PickGoal(flip) }, { 0, 10 }, "the craft's, frozen first")
    w.Vendor(THREAD, 4)
    H.same({ FM.PickGoal(flip) }, { 4, 10 }, "then the flip's")
    H.same({ w.Done("201") }, { "Buy the materials", true }, "the craft has its own")
end)

-- Two vendors of the thread: the plan counts Saenorion's price (Darnassus), Tamar stands in Stormwind
local MAPS = { [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 }, [1457] = { name = "Darnassus", mapType = 3, parentMapID = 1414 },
    [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 }, [1453] = { name = "Stormwind City", mapType = 3, parentMapID = 1415 } }
local function TwoVendors()
    local w, FM, env = World()
    local saenorion = { id = 1, npc = "Saenorion", where = "Saenorion, Darnassus (60.0, 20.0)", mapID = 1457, x = 60, y = 20, unit = 500, by = "Tester" }
    local tamar = { id = 2, npc = "Tamar", where = "Tamar, Trade District, Stormwind City (60.0, 60.0)", sub = "Trade District",
        mapID = 1453, x = 60, y = 60, unit = 500, by = "Tester" }
    FM.sources.vendors = { [THREAD] = { offers = { saenorion, tamar }, best = saenorion, unlimited = saenorion } }
    env.maps, env.playerMap = MAPS, 1453
    FM.PlacesReset()
    function w.Text(key) return Own((FM.PickStepsText(w.Pick(key)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) end
    return w, FM, env, saenorion
end

-- The thread's line ("17/20, buy 3 at Tamar") and the note under it in the Materials section of a pick's tooltip (short: Extended Materials
-- tooltip off)
local function ThreadLine(FM, pick, short)
    FM.MoneyShort = FM.FormatMoney
    FM.TipTextWidth = function() return 0 end
    local lines = {}
    FM.TipMaterials({ AddLine = function(_, text) lines[#lines + 1] = text end,
        fmView = short and { on = { materials = true } } or nil }, pick.row, pick)
    for i, text in ipairs(lines) do
        if text:find("item:4291", 1, true) then
            local out = text:gsub("|T.-|t", "\t"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            local k = lines[i + 1] and lines[i + 1]:find(" per craft, ", 1, true) and i + 2 or i + 1 -- (how many a craft takes, extended)
            local note = lines[k] and lines[k]:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            local cells = {}
            for cell in out:gmatch("[^\t]+") do cells[#cells + 1] = cell end
            return cells[2] .. (cells[4] and ", " .. cells[4] or ""), note -- (what it has and needs, what is to do)
        end
    end
end

H.test("vendor steps: a purchase at another vendor than the one named counts, in the step and in the tooltip (FRV-648)", function()
    local w, FM, env = TwoVendors()
    w.Plan()
    local n = w.Threads(w.Pick("201"))
    w.Leather()
    w.Later(60)
    FM.FreezePick("201")
    H.eq(w.Text("201"):find("buy " .. n .. " item:4291 at Tamar (Trade District)", 1, true) ~= nil, true, w.Text("201"))
    H.same({ ThreadLine(FM, w.Pick("201")) }, { "0/" .. n .. ", buy " .. n .. " at Tamar", "nearest to you: Tamar (Trade District), also Saenorion (Darnassus)" },
        "the tooltip")
    H.same({ ThreadLine(FM, w.Pick("201"), true) }, { "0/" .. n .. ", buy " .. n .. " at Tamar", "buy " .. 2 * n .. " in all with pick #2 (item:202)" }, "without its extended notes")
    -- bought in Darnassus, no pass between
    env.playerMap = 1457
    FM.PlaceMoved()
    w.Later(60)
    w.Vendor(THREAD, n - 3)
    H.eq(w.Text("201"):find("buy 3 item:4291 at Saenorion", 1, true) ~= nil, true, "3 left, the vendor here (FRV-1321): " .. w.Text("201"))
    H.same({ ThreadLine(FM, w.Pick("201"), true) }, { n - 3 .. "/" .. n .. ", buy 3 at Saenorion, enough for " .. math.floor((n - 3) / 2), "buy " .. n + 3 .. " in all with pick #2 (item:202)" },
        "the tooltip")
    w.Vendor(THREAD, 3)
    H.eq(w.Text("201"):find("buy", 1, true), nil, "all of them: " .. w.Text("201"))
    H.same({ ThreadLine(FM, w.Pick("201")) }, { n .. "/" .. n, n .. " item:4291 went to this pick, buy " .. n .. " for pick #2 (item:202)" },
        "the tooltip: no vendor to go to")
end)

-- The notes about other picks under the thread in a pick's tooltip
local function SharedNotes(FM, pick) return FM.VendorSharedNotes(pick, THREAD) end

H.test("vendor steps: two accepted picks need the same thread: each names the total and who got what was bought (FRV-1212)", function()
    local w, FM = World()
    w.Plan()
    w.Leather()
    local a, b = w.Threads(w.Pick("201")), w.Threads(w.Pick("202"))
    w.Later(60)
    FM.FreezePick("202")
    w.Later(1)
    FM.FreezePick("201")
    w.Later(60)
    H.same({ w.Shared("201"), w.Shared("202") }, { "(" .. a + b .. " with pick #2)", "(" .. a + b .. " with pick #1)" }, "the total of both")
    H.same(SharedNotes(FM, w.Pick("201")), { "buy " .. a + b .. " in all with pick #2 (item:202)" }, "the tooltip names the pick")
    -- the case of the ticket: as many as one of them needs, one by one; they go to the one accepted first
    for _ = 1, b do w.Vendor(THREAD, 1) end
    local function Check(what)
        H.same({ w.Done("202") }, { "Buy the materials", true }, what .. ": the first one has its own")
        H.same({ (w.Step("201")), w.Shared("201") }, { "Buy " .. a .. " item:4291 at a vendor", "(" .. b .. " went to pick #2)" }, what .. ": the other says where they went")
        H.same(SharedNotes(FM, w.Pick("201")), { b .. " item:4291 went to pick #2 (item:202), buy " .. a .. " more" }, what .. ": its tooltip")
        H.same(SharedNotes(FM, w.Pick("202")), { b .. " item:4291 went to this pick, buy " .. a .. " for pick #1 (item:201)" }, what .. ": the other's tooltip")
    end
    Check("bought")
    -- a /reload: the plan as it was saved
    local picks = {}
    for i, p in ipairs(FM.trade.picks) do picks[i] = FM.FrozenCopy(p) end
    FM.trade.picks = picks
    FM.LinksStale()
    Check("after a /reload")
    w.Later(600)
    w.Plan()
    Check("a new plan")
    -- the rest: nothing more to say
    w.Later(60)
    w.Vendor(THREAD, a)
    H.same({ w.Done("201") }, { "Buy the materials", true }, "all bought")
    H.same({ SharedNotes(FM, w.Pick("201")), SharedNotes(FM, w.Pick("202")) }, { {}, {} }, "no note left")
end)

H.test("vendor steps: a pick that got the units and left the plan is named by its item (FRV-1212)", function()
    local w, FM = World()
    w.Plan()
    w.Leather()
    local a, b = w.Threads(w.Pick("201")), w.Threads(w.Pick("202"))
    w.Later(60)
    FM.FreezePick("202")
    w.Later(1)
    FM.FreezePick("201")
    w.Later(60)
    w.Vendor(THREAD, b)
    w.Later(60)
    -- completed and hidden: only what it bought is kept (FM.KeptFrozenPicks, trade.pickSpent)
    local spent = FM.FrozenCopy(FM.FrozenPickEntry("202").pick)
    spent.spent, spent.doneAt = true, w.env.clock
    FM.SaveFrozenPick("202", nil)
    for i, p in ipairs(FM.trade.picks) do if p.key == "202" then table.remove(FM.trade.picks, i) break end end
    FM.trade.pickSpent = { spent }
    H.same({ (w.Step("201")), w.Shared("201") }, { "Buy " .. a .. " item:4291 at a vendor", "(" .. b .. " went to item:202)" }, "no number any more")
    H.same(SharedNotes(FM, w.Pick("201")), { b .. " item:4291 went to item:202, buy " .. a .. " more" }, "the tooltip")
end)

-- A world whose bags are known: the leather is there, the threads are what a test puts there
local function Known()
    local w, FM, env = World()
    FM.StockKnown = function() return true end
    w.Plan()
    w.Leather()
    w.bags[MAT] = 1000
    w.Later(60)
    FM.FreezePick("202")
    w.Later(1)
    FM.FreezePick("201")
    w.Later(60)
    return w, FM, env, w.Threads(w.Pick("201")), w.Threads(w.Pick("202"))
end

H.test("vendor steps: threads one of two picks has to buy again count in the total of both (FRV-1212, FRV-739)", function()
    local w, FM, _, a, b = Known()
    w.Vendor(THREAD, b)
    H.same({ w.Done("202") }, { "Buy the materials", true }, "the first one has its own")
    w.bags[THREAD] = 0 -- sold
    FM.LinksStale()
    H.same({ (w.Step("202")), w.Shared("202") }, { "Buy " .. b .. " item:4291 at a vendor", "(" .. a + b .. " with pick #1)" }, "again, and the other's")
    H.same(SharedNotes(FM, w.Pick("202")), { "buy " .. a + b .. " in all with pick #1 (item:201)" }, "its tooltip")
    H.same({ (w.Step("201")), w.Shared("201") }, { "Buy " .. a .. " item:4291 at a vendor", "(" .. b .. " went to pick #2, " .. a + b .. " with pick #2)" }, "the other")
    H.same(SharedNotes(FM, w.Pick("201")), { b .. " item:4291 went to pick #2 (item:202), buy " .. a .. " more",
        "buy " .. a + b .. " in all with pick #2 (item:202)" }, "the other's tooltip")
end)

H.test("vendor steps: threads bought for another character's pick are not yours to use, and both picks say who got them (FRV-1212)", function()
    for _, how in ipairs({ "planned", "frozen" }) do
        local w, FM = World()
        FM.StockKnown = function() return true end
        w.Plan()
        w.Leather()
        w.bags[MAT] = 1000
        w.Later(60)
        w.Pick("201").char = "Bankalt"
        if how == "frozen" then
            FM.FreezePick("201")
            w.Later(1)
            FM.FreezePick("202")
            w.Later(1)
        else
            FM.PickVendorBought = function() end -- the purchase accepts none
        end
        FM.LinksStale()
        local a, b = w.Threads(w.Pick("201")), w.Threads(w.Pick("202"))
        H.same({ w.Shared("201"), w.Shared("202") }, {}, how .. ": no total over two characters")
        w.Vendor(THREAD, a)
        FM.LinksStale()
        H.same({ w.Done("201") }, { "Buy the materials", true }, how .. ": the first one has them")
        H.same({ (w.Step("202")), w.Shared("202") }, { "Buy " .. b .. " item:4291 at a vendor", "(" .. a .. " went to pick #1)" }, how .. ": not counted twice")
        H.same(SharedNotes(FM, w.Pick("202")), { a .. " item:4291 went to pick #1 (item:201), buy " .. b .. " more" }, how .. ": its tooltip")
        H.same(SharedNotes(FM, w.Pick("201")), { a .. " item:4291 went to this pick, buy " .. b .. " for pick #2 (item:202)" }, how .. ": the other's tooltip")
        -- some more there that nobody has
        w.bags[THREAD] = w.bags[THREAD] + 3
        FM.LinksStale()
        H.eq(w.Step("202"), "Buy " .. b - 3 .. " item:4291 at a vendor", how .. ": 3 are free")
    end
end)

H.test("vendor steps: threads in your bags that no pick has count, whatever the log says, each for one pick (FRV-1212)", function()
    local w, FM, _, a, b = Known()
    H.same(w.Steps(), { "Buy " .. b .. " item:4291 at a vendor", "Buy " .. a .. " item:4291 at a vendor" }, "none there")
    -- nobody logged these: a mail, a trade, a purchase the log missed
    w.bags[THREAD] = b - 2
    FM.LinksStale()
    H.same(w.Steps(), { "Buy 2 item:4291 at a vendor", "Buy " .. a .. " item:4291 at a vendor" }, "the first served has them")
    H.eq((ThreadLine(FM, w.Pick("202"))):match("^(.-) at"), (b - 2) .. "/" .. b .. ", buy 2", "its tooltip")
    w.bags[THREAD] = b + 3
    FM.LinksStale()
    H.same({ w.Done("202") }, { "Buy the materials", true }, "all it needs is there, the leather bought")
    local purchases = w.Pick("202").purchases
    w.Pick("202").purchases = { purchases[1].key == THREAD and purchases[1] or purchases[2] }
    H.same({ w.Done("202") }, {}, "one that buys only threads: nothing to buy")
    w.Pick("202").purchases = purchases
    H.eq(w.Step("201"), "Buy " .. a - 3 .. " item:4291 at a vendor", "the rest is the next one's")
    H.eq(w.Shared("201"), nil, "nobody else buys any")
    -- bought ones and those are counted once each: the bags first, the log's line a moment later
    w.bags[THREAD] = b
    FM.LinksStale()
    w.Vendor(THREAD, 4)
    H.same({ w.Done("202") }, { "Buy the materials", true }, "4 bought, the others there")
    H.eq(w.Step("201"), "Buy " .. a - 4 .. " item:4291 at a vendor", b .. " and 4 are there, " .. a + b .. " needed")
end)

H.test("vendor steps: crafts that used threads no pick had leave fewer to buy, a sold thread is bought again (FRV-1212)", function()
    local w, FM, env, a, b = Known()
    local function Craft(key, n)
        env.clock = env.clock + 10
        FM.R().crafts = FM.R().crafts or {}
        table.insert(FM.R().crafts, string.format("%d,%s,%d,%d,%s,0,%s:%d:0:0/%s:%d:0:0", env.clock, key, n, n, FM.PlayerName(), MAT, n, THREAD, 2 * n))
        w.bags[MAT], w.bags[THREAD] = w.bags[MAT] - n, w.bags[THREAD] - 2 * n
        FM.LinksStale()
    end
    w.bags[THREAD] = 6
    Craft("201", 3)
    H.same(w.Steps(), { "Buy " .. b .. " item:4291 at a vendor", "Buy " .. a - 6 .. " item:4291 at a vendor" }, "its crafts took 6 of nobody's")
    w.Vendor(THREAD, b)
    w.bags[THREAD] = w.bags[THREAD] - 5
    FM.LinksStale()
    -- 5 bought for the first are gone: the other one, whose crafts took 6 it had not, buys them back (FRV-739)
    H.same({ w.Done("202") }, { "Buy the materials", true }, "not bought twice")
    H.eq(w.Step("201"), "Buy " .. a - 6 + 5 .. " item:4291 at a vendor", "what both still need, less what is there")
end)

H.test("vendor steps: a hidden accepted pick keeps its threads, and 'Exclude stock for crafting' leaves yours out (FRV-1212)", function()
    local w, FM, _, a, b = Known()
    w.Vendor(THREAD, b)
    H.eq((FM.HidePick("202")), true, "hidden")
    w.env.FlushTimers()
    H.eq(w.Step("201"), "Buy " .. a .. " item:4291 at a vendor", "the hidden pick's threads are its own")
    w, FM, _, a = Known()
    w.bags[THREAD] = 5
    FM.TableFilters("picks").noStock = true
    FM.LinksStale()
    H.eq(w.Step("201"), "Buy " .. a .. " item:4291 at a vendor", "yours are left out")
end)

H.test("vendor steps: a frozen pick names the vendor nearest to where you are, without a Refresh (FRV-650, FRV-1321)", function()
    local w, FM, env = TwoVendors()
    w.Plan()
    w.Leather()
    w.Later(60)
    FM.FreezePick("201")
    H.eq(w.Text("201"):find("at Tamar (Trade District", 1, true) ~= nil, true, "in Stormwind: " .. w.Text("201"))
    env.playerMap = 1457
    FM.PlaceMoved()
    H.eq(w.Text("201"):find("at Saenorion (Darnassus", 1, true) ~= nil, true, "in Darnassus, no Refresh yet: " .. w.Text("201"))
    w.Later(600)
    w.Plan()
    H.eq(w.Text("201"):find("at Saenorion (Darnassus", 1, true) ~= nil, true, "after a Refresh: " .. w.Text("201"))
end)

H.test("vendor steps: a vendor flip's step names the nearest vendor, one frozen before 1.177 too", function()
    local w, FM, env, saenorion = TwoVendors()
    w.Plan()
    local flip = { key = THREAD, kind = "vendor", from = "vendor", frozen = true, frozenAt = env.clock, frozenNo = 1, goalBase = 0, amount = 10,
        listUnits = 12, held = 2, unitCost = 500, buys = {}, steps = { "buy 10 at Saenorion (5s 0c each)", "list at 1g for 8h" }, reasons = {},
        offer = { where = saenorion.where, npc = "Saenorion", unit = 500 } }
    FM.trade.picks[#FM.trade.picks + 1] = flip
    H.eq(w.Text(THREAD), "Frozen: Next: buy 10 at Tamar (Trade District, 5s 0c each)  >  list 12 at 1g for 8h", "in Stormwind")
    flip.offer.limited = 10
    H.eq(w.Text(THREAD):find("buy 10 at Saenorion (5s 0c each)", 1, true) ~= nil, true, "limited stock: its own vendor: " .. w.Text(THREAD))
end)
