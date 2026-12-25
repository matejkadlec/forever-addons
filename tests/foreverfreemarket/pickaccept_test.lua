-- ForeverFreeMarket trade/PickState.lua, trade/Picks.lua, ui/table/*.lua: a pick you act on is accepted, its Amount shows the
-- progress to its goal, a completed one leaves (FRV-626). Rules (the maintainer's ticket, 2026-12-14):
--   * accepted by: Add plan to sniper (menu, Shift+click with or without the AH open), a click that opens it on the
--     Buy tab, Show on Buying tab, a purchase of one of its materials, a craft of its product, its recipe learned, a purchase of
--     its item at the AH (an AH flip) or from a vendor (a vendor flip), a post of its item (a Stock pick)
--   * accepted = frozen (FRV-404): its target stays while the rest of the plan updates, also over a reload; Unfreeze
--     gives it back to the plan and keeps its progress
--   * the Amount: "10" of a pick you did nothing for, "3/10" of an accepted one: crafts of its product, units bought at
--     the AH (flip) or from the vendor, units listed (Stock), the recipe learned (0/1, 1/1)
--   * Change total amount sets a new target and keeps the progress, never under what is done; Reset total amount gives
--     the plan's own total back, what is done stays, and is off while the total is the plan's (FRV-652)
--   * at its target it is completed: it takes no gold and no place; it leaves at the next plan while "Hide completed plans
--     automatically" is on (the default), else only by Mark as completed or Shift+click
-- What the row looks like is the in-game test's job.
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000 -- copper in 1g
local MAT = "900"

local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A craft of one material at 10s (item 900 from the AH), sold at 1g
local function Craft(key, recipe)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking", skillNow = 150, learn = recipe },
        learned = recipe == nil, sell = 10000, usual = 10000, cost = 1000, profit = 10000 * 0.95 - 1000, qty = 50, own = 0,
        sold12 = 43 / 2, parts = { { key = MAT, n = 1, unit = 1000, src = "ah" } } }
end

local LADDERS = { ["105"] = { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }, [MAT] = { { 1000, 100000 } } }
local VIEW = { t = nil, Get = function(key)
    local ladder, qty = LADDERS[key] or { { 10000, 50 } }, 0
    for _, level in ipairs(ladder) do qty = qty + level[2] end
    return { ladder = ladder, qty = qty, own = 0 }
end }

-- One pick of each kind shown on Picks: a craft (201), a recipe to learn (205), an AH flip (105: 2 at 40s, 3 at 60s) and
-- a vendor flip (301, 10s). w.crafted, w.vendor, w.posted: what each log holds, { key, t, n }
local function World()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 100 * G, 5
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 200 * G end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.StockKnown = function() return false end -- this world does not put what is bought into the bags: not known what is gone (FRV-739)
    FM.VendorUnit = function(key) if key == "301" then return 1000 end return nil end
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    FM.SuffixUnknown = function() return false end
    for _, key in ipairs({ "105", "201", "202", "205", "301" }) do FM.R().items[key] = { d = Records(27) } end
    local w = { FM = FM, env = env, crafted = {}, vendor = {}, posted = {}, sent = {} }
    local function Since(log)
        return function(key, since)
            local n = 0
            for _, e in ipairs(log) do
                if e.key == key and e.t >= since then n = n + e.n end
            end
            return n
        end
    end
    FM.CraftedSince, FM.VendorBoughtSince, FM.PostedSince = Since(w.crafted), Since(w.vendor), Since(w.posted)
    FM.SnipeFromPlan = function(title) w.sent[#w.sent + 1] = title return true end
    FM.ShowPriceGraph, FM.WatchOpen, FM.Watched = function() end, function() end, function() return false end
    FM.TrackTarget = function() return nil end
    local recipe = Craft("205", { { kind = "trainer", price = 1000, req = 100, where = "Trainer X, Orgrimmar" } })
    w.rows = { crafts = { Craft("201"), recipe },
        flips = { { key = "105", kind = "under", sell = 9999, usual = 10000, top = 6000, units = 5, support = 55, wall = 10000, qty = 60,
            sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true } } },
        vendor = { { key = "301", sell = 9999, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 50, own = 0, sold12 = 43 / 2 } } }
    FM.sources = { profs = {}, byKey = { ["205"] = recipe.craft } }
    FM.Sources = function() return FM.sources end
    -- a new plan (Refresh or Auto-refresh) with what a new plan keeps; Meanwhile: what you do while its pass runs, before
    -- it comes to the plan
    local busy, moment = FM.TradeBusy, FM.PlanMoment
    function w.Plan(Meanwhile)
        local out, start = {}, env.clock
        for k, v in pairs(w.rows) do out[k] = v end
        FM.TradeBusy, FM.PlanMoment = function() return true end, function() return start end
        if Meanwhile then Meanwhile() end
        local frozen, _
        frozen, _, out.pickSpent = FM.KeptFrozenPicks()
        FM.ComputePicks(out, { view = VIEW, sources = FM.sources, now = start, nowMinutes = math.floor((start - FM.EPOCH) / 60),
            frozen = frozen, set = FM.KeptSetPicks() }, function() out.done = true end)
        env.FlushTimers()
        FM.TradeBusy, FM.PlanMoment = busy, moment
        H.eq(out.done, true, "the pass finished")
        FM.trade = out
        out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
        FM.R().last = { t = env.clock, fp = {} }
        return out
    end
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, v, extra, place) return replan(edited, v or VIEW, extra, place) end
    FM.PicksNow = function(trade, v) return picksNow(trade, v or VIEW) end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do
            if p.key == key then return p end
        end
        return nil
    end
    function w.Cell(key)
        return (FM.AmountCell(w.Pick(key)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    -- What the AH answers of a purchase, by the purchase log
    function w.Buy(key, n) FM.LogPurchase(key, n, n * 1000) env.FlushTimers() end
    function w.Craft(key, n)
        local r = FM.R()
        r.crafts = r.crafts or {}
        r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d", env.clock, key, n, n)
        w.crafted[#w.crafted + 1] = { key = key, t = env.clock, n = n }
        FM.PickCrafted(key)
        env.FlushTimers()
    end
    function w.Vendor(key, n) w.vendor[#w.vendor + 1] = { key = key, t = env.clock, n = n } FM.PickVendorBought(key) env.FlushTimers() end
    function w.Click(key, shift)
        env.IsShiftKeyDown = function() return shift and true or false end
        FM.TableRowClick({ row = w.Pick(key) }, "LeftButton")
        env.IsShiftKeyDown = function() return false end
        env.FlushTimers()
    end
    function w.Menu(key)
        local entries = {}
        env.MenuUtil = { CreateContextMenu = function(owner, generate)
            local root = { CreateTitle = function() end, QueueDivider = function() end }
            function root:CreateButton(label, fn)
                local e = { label = label, fn = function() fn() env.FlushTimers() end, enabled = true }
                function e:SetEnabled(on) self.enabled = on end
                function e:SetTooltip() end
                entries[(label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))] = e
                return e
            end
            generate(owner, root)
        end }
        FM.TableRowClick({ row = w.Pick(key) }, "RightButton")
        return entries
    end
    function w.Keys()
        local keys = {}
        for _, p in ipairs(FM.trade.picks) do keys[#keys + 1] = (p.extra and "x" or "") .. p.key end
        table.sort(keys)
        return table.concat(keys, " ")
    end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.IsShiftKeyDown = function() return false end
    FM.TableSelectTab("picks")
    w.Plan()
    H.eq(w.Keys(), "105 201 205 301", "a pick of each kind")
    env.clock = env.clock + 60
    return w
end

local function Accepted(w, key, what)
    local p, entry = w.Pick(key), w.FM.FrozenPickEntry(key)
    H.same({ p and p.frozen, p and p.accepted ~= nil, entry ~= nil and entry.pick.accepted ~= nil }, { true, true, true }, what .. ": accepted, saved")
    for _, other in ipairs(w.FM.trade.picks) do
        if other.key ~= key then H.eq(other.accepted, nil, what .. ": " .. other.key .. " is not") end
    end
end

H.test("accept: a plan does not accept its picks; what it looks like before", function()
    local w = World()
    for _, p in ipairs(w.FM.trade.picks) do H.same({ p.accepted, p.frozen }, {}, p.key) end
    H.same({ w.Cell("201"), w.Cell("105"), w.Cell("301"), w.Cell("205") },
        { tostring(w.Pick("201").amount), "5", tostring(w.Pick("301").amount), "1" }, "the target alone")
end)

H.test("accept: Shift+click and Add plan to sniper, with or without the AH open (FRV-626)", function()
    for _, ah in ipairs({ true, false }) do
        local where = ah and "at the AH" or "away from the AH"
        local w = World()
        w.FM.ahOpen = ah
        w.Click("201", true)
        H.same(w.sent, { w.FM.GetName("201") }, where .. ": sent to the sniper")
        Accepted(w, "201", "Shift+click " .. where)
        w = World()
        w.FM.ahOpen = ah
        w.Menu("105")["Add plan to sniper"].fn()
        H.eq(#w.sent, 1, where .. ": the menu's entry sends it")
        Accepted(w, "105", "the menu " .. where)
        -- a vendor flip buys nothing at the AH: the chat says so, it is accepted all the same
        w = World()
        w.FM.ahOpen = ah
        w.Click("301", true)
        H.eq(#w.sent, 0, "nothing to snipe")
        Accepted(w, "301", "a vendor flip " .. where)
    end
    -- the sniper off: the click does nothing
    local w = World()
    w.FM.SniperEnabled = function() return false end
    w.FM.PrintPartOff = function() end
    w.Click("201", true)
    H.same({ #w.sent, w.Pick("201").accepted }, { 0, nil }, "the sniper off: nothing")
end)

H.test("accept: a click that opens it on the Buy tab, Show on Buying tab (FRV-626)", function()
    local w = World()
    local opened
    w.FM.BuyShowPlan = function(key) opened = key return true end
    w.FM.ahOpen = false
    w.Click("201")
    H.eq(w.Pick("201").accepted, nil, "away from the AH a click opens nothing")
    w.FM.ahOpen = true
    w.Click("201")
    H.eq(opened, "201", "the Buy tab on the pick")
    Accepted(w, "201", "the click")
    w = World()
    w.FM.BuyShowPlan = function() return false, "hidden" end
    w.FM.TableHiddenLine = function() end
    w.FM.ahOpen = true
    w.Click("201")
    H.eq(w.Pick("201").accepted, nil, "the Buy tab hidden: not accepted")
    local shown
    w.FM.BuyShowSelection = function(title) shown = title return true end
    w.Menu("201")["Show on Buying tab"].fn()
    H.eq(shown, w.FM.GetName("201"), "shown on the Buy tab")
    Accepted(w, "201", "Show on Buying tab")
end)

H.test("accept: a purchase of a material, of a flip's item, from a vendor, a craft, a post, a recipe learned (FRV-626)", function()
    local w = World()
    w.Buy(MAT, 3) -- the craft and the recipe to learn both buy it: the plan gives the purchase to the first of them
    local first = w.Pick("201").rank < w.Pick("205").rank and "201" or "205"
    Accepted(w, first, "a material bought")
    H.eq(w.Pick(first).buys[1].ah - w.FM.PickBuysLeft(w.Pick(first))[1].ah, 3, "its purchase counts for it")
    w.Buy("777", 1)
    Accepted(w, first, "an item no pick buys changes nothing")
    w = World()
    w.Buy("105", 2)
    Accepted(w, "105", "the flip's item bought")
    H.eq(w.Cell("105"), "2/5", "2 of 5")
    w = World()
    w.FM.PickBought("105", nil, 1) -- a buyout of one auction (no log has it)
    Accepted(w, "105", "an auction bought out")
    w = World()
    w.Vendor("301", 2)
    Accepted(w, "301", "bought from the vendor")
    w = World()
    w.Craft("201", 1)
    Accepted(w, "201", "a craft")
    w = World()
    w.rows.crafts[2].learned, w.FM.sources.byKey["205"].learned = true, true
    w.FM.PicksLearned()
    w.env.FlushTimers()
    Accepted(w, "205", "the recipe learned")
    H.eq(w.Cell("205"), "1/1", "done")
    -- a Stock pick: what you hold, listed
    w = World()
    local stock = { key = "400", kind = "stock", amount = 4, listUnits = 4, planAt = w.env.clock - 60, goalFrom = w.env.clock - 60, rank = 5, buys = {}, steps = { "list 4" } }
    table.insert(w.FM.trade.picks, stock)
    w.posted[1] = { key = "400", t = w.env.clock, n = 1 }
    w.FM.PickPosted("400")
    Accepted(w, "400", "a post")
    H.eq(w.Cell("400"), "1/4", "1 of 4 listed")
end)

H.test("accept: what you craft accepts no pick of another character's recipe, it is no progress of it (FRV-892)", function()
    local w = World()
    w.Pick("201").char = "Bankalt"
    w.Craft("201", 1)
    H.same({ w.Pick("201").accepted, w.Pick("201").frozen, w.FM.FrozenPickEntry("201") }, {}, "Bankalt's pick stays as it was")
end)

H.test("progress: each kind counts its goal's step (FRV-626)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local t = w.Pick("201").amount
    w.Craft("201", 1)
    H.eq(w.Cell("201"), "1/" .. t, "a craft: crafts of its product")
    env.clock = env.clock + 60
    w.Craft("201", 2)
    w.Buy(MAT, 1)
    H.eq(w.Cell("201"), "3/" .. t, "3 crafted, the material bought counts for no progress")
    w.Vendor("301", 2)
    H.eq(w.Cell("301"), "2/" .. w.Pick("301").amount, "a vendor flip: units bought from the vendor")
    w.Buy("105", 1)
    w.FM.PickBought("105", nil, 1)
    H.eq(w.Cell("105"), "2/5", "an AH flip: units bought, a logged purchase and a buyout")
    w.Click("205", true)
    H.eq(w.Cell("205"), "0/1", "a recipe to learn: not learned yet")
    -- over a reload: the saved picks of a new plan show the same (a buyout too, which no log keeps)
    FM.trade = nil
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Cell("201"), w.Cell("301"), w.Cell("105"), w.Cell("205") },
        { "3/" .. t, "2/" .. w.Pick("301").amount, "2/5", "0/1" }, "the same after a new plan")
    H.eq(w.Pick("201").accepted ~= nil, true, "accepted still")
    -- "Level for": its recipe, or for one you know that waits for its station a craft of it
    H.same({ FM.PickGoal({ key = "205", kind = "level" }) }, { 0, 1 }, "a recipe to level for, not known")
    H.same({ FM.PickGoal({ key = "201", kind = "level", learned = true, goalFrom = env.clock - 6000 }) }, { 1, 1 }, "known: its craft")
end)

H.test("accept: it stays as it is while the rest of the plan updates; Unfreeze gives it back with its progress (FRV-626)", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Craft("201", 2)
    local before = w.Pick("201")
    local amount, invest = before.amount, before.invest
    FM.GetSettings().tableInvestAmount = 4 * G
    env.clock = env.clock + 600
    w.Plan()
    local p = w.Pick("201")
    H.same({ p.amount, p.invest, p.frozen, p.accepted ~= nil }, { amount, invest, true, true }, "a smaller budget: its plan stays")
    H.eq(w.Pick("105") == nil or w.Pick("105").invest < 26000 or w.Pick("105").extra, true, "the flip had to give: " .. w.Keys())
    FM.GetSettings().tableInvestAmount = 100 * G
    w.Plan()
    w.Menu("201")["Unfreeze this plan"].fn()
    H.same({ FM.FrozenPickEntry("201"), w.Pick("201") and w.Pick("201").accepted }, { nil, nil }, "back in the plan's hands")
    H.eq((FM.PickGoal(w.Pick("201"))), 2, "its 2 crafts still count")
    H.eq(w.Cell("201"), "2/" .. w.Pick("201").amount, "and show")
end)

-- The menu's two amount entries of a pick, "label on" or "label off"
local function AmountEntries(w, key)
    local change, reset
    for label, e in pairs(w.Menu(key)) do
        local text = label .. (e.enabled and " on" or " off")
        if label:find("^Change") then change = text elseif label:find("^Reset") then reset = text end
    end
    return change, reset
end

H.test("amount: Reset total amount gives the plan's total back and is off while it is the plan's (FRV-652)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local total = w.Pick("201").amount
    H.same({ w.Cell("201"), AmountEntries(w, "201") }, { tostring(total), "Change amount on", "Reset amount off" }, "one number")
    w.Craft("201", 3)
    env.clock = env.clock + 60
    H.same({ w.Cell("201"), AmountEntries(w, "201") }, { "3/" .. total, "Change total amount on", "Reset total amount off" },
        "two numbers, the total never changed")
    H.same({ FM.SetPickAmount("201", nil) }, { false, "it has the plan's number" }, "nothing to reset")
    -- changed twice, crafted meanwhile and over a new plan: it is the plan's own total that comes back
    H.same({ FM.SetPickAmount("201", 20) }, { true }, "20")
    env.FlushTimers()
    H.same({ w.Cell("201"), AmountEntries(w, "201") }, { "3/20", "Change total amount on", "Reset total amount on" }, "changed")
    H.same({ FM.SetPickAmount("201", 25) }, { true }, "25")
    env.FlushTimers()
    w.Craft("201", 1)
    env.clock = env.clock + 60
    w.Plan()
    H.eq(w.Cell("201"), "4/25", "a craft and a plan later")
    w.Menu("201")["Reset total amount"].fn()
    H.same({ w.Cell("201"), AmountEntries(w, "201") }, { "4/" .. total, "Change total amount on", "Reset total amount off" },
        "the plan's total, the 4 crafts stay")
    H.same({ FM.SetPickEntry("201"), w.Pick("201").accepted ~= nil }, { nil, true }, "no number of yours left, still accepted")
    -- unfrozen it shows its progress too: the same
    H.same({ FM.SetPickAmount("201", 20) }, { true }, "20 again")
    env.FlushTimers()
    FM.UnfreezePick("201")
    H.same({ w.Cell("201"), AmountEntries(w, "201") }, { "4/20", "Change total amount on", "Reset total amount on" }, "unfrozen")
    w.Menu("201")["Reset total amount"].fn()
    H.same({ w.Cell("201"), AmountEntries(w, "201") }, { "4/" .. total, "Change total amount on", "Reset total amount off" }, "reset")
    H.same({ FM.SetPickAmount("201", 25) }, { true }, "25")
    env.FlushTimers()
    H.eq(w.Cell("201"), "4/25", "a new total there keeps them too")
    -- new plans before the first craft (round 1 of PR 260): your number keeps the plan's own total, also unfrozen, also
    -- set again
    for _, unfrozen in ipairs({ false, true }) do
        w = World()
        FM, env = w.FM, w.env
        total = w.Pick("201").amount
        H.same({ FM.SetPickAmount("201", 20) }, { true }, "20 before any craft")
        env.FlushTimers()
        for _ = 1, 2 do
            env.clock = env.clock + 60
            w.Plan()
        end
        H.same({ FM.SetPickAmount("201", 25) }, { true }, "25")
        env.FlushTimers()
        env.clock = env.clock + 60
        w.Plan()
        H.same({ w.Pick("201").planAmount, FM.SetPickEntry("201").planAmount }, { total, total }, "kept over the plans")
        env.clock = env.clock + 60
        w.Craft("201", 2)
        env.clock = env.clock + 60
        if unfrozen then
            FM.UnfreezePick("201")
            w.Plan()
        end
        H.eq(w.Cell("201"), "2/25", "2 of your 25")
        w.Menu("201")["Reset total amount"].fn()
        H.same({ w.Cell("201"), AmountEntries(w, "201") }, { "2/" .. total, "Change total amount on", "Reset total amount off" },
            "2 of the plan's" .. (unfrozen and ", unfrozen" or ""))
    end
    -- Keep edits off (round 2 of PR 260): a new plan drops your number's entry, the accepted pick keeps it; unfrozen and
    -- set again it still knows the plan's own total
    w = World()
    FM, env = w.FM, w.env
    total = w.Pick("201").amount
    FM.db.settings.tablePicksLockManual = false
    w.Craft("201", 3)
    H.same({ FM.SetPickAmount("201", 20) }, { true }, "20, accepted")
    env.FlushTimers()
    env.clock = env.clock + 60
    w.Plan()
    H.same({ w.Cell("201"), FM.SetPickEntry("201") }, { "3/20", nil }, "the entry dropped, the pick stays")
    FM.UnfreezePick("201")
    H.same({ FM.SetPickAmount("201", 25) }, { true }, "25")
    env.FlushTimers()
    H.same({ w.Cell("201"), w.Pick("201").planAmount }, { "3/25", total }, "set again")
    w.Menu("201")["Reset total amount"].fn()
    H.eq(w.Cell("201"), "3/" .. total, "the plan's total, the 3 crafts stay")
    -- a craft's total is not its flip's: the same item added as a flip has the number the plan gave the flip
    w = World()
    FM = w.FM
    total = w.Pick("105").amount
    FM.SaveSetPick("105", { n = 4, from = "craft", pos = 1, since = 0, at = 0, planAmount = total + 7 })
    H.same({ FM.AddSetPick("105", "flip", 2) }, { true }, "the flip added")
    H.eq(FM.SetPickEntry("105").planAmount, total, "the flip's own total")
    -- a number set before the first craft, an AH flip and a vendor flip
    for key, act in pairs({ ["201"] = "Craft", ["105"] = "Buy", ["301"] = "Vendor" }) do
        w = World()
        FM, env = w.FM, w.env
        total = w.Pick(key).amount
        H.same({ FM.SetPickAmount(key, 4) }, { true }, key .. ": 4")
        env.FlushTimers()
        H.same({ AmountEntries(w, key) }, { "Change amount on", "Reset amount on" }, key .. ": one number, yours")
        env.clock = env.clock + 60
        w[act](key, 2)
        -- (the flip's two cheapest listings are gone with the purchase)
        local ladder = LADDERS[key]
        if act == "Buy" then LADDERS[key] = { { 6000, 3 }, { 10000, 55 } } end
        H.same({ w.Cell(key), AmountEntries(w, key) }, { "2/4", "Change total amount on", "Reset total amount on" }, key .. ": 2 of 4")
        env.clock = env.clock + 60
        w.Menu(key)["Reset total amount"].fn()
        H.same({ w.Cell(key), AmountEntries(w, key) }, { "2/" .. total, "Change total amount on", "Reset total amount off" },
            key .. ": 2 of the plan's")
        LADDERS[key] = ladder
    end
end)

H.test("amount: Change amount on an accepted pick is a new target, its progress stays (FRV-626)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local total = w.Pick("201").amount
    w.Craft("201", 3)
    env.clock = env.clock + 60
    H.same({ FM.SetPickAmount("201", 8) }, { true }, "8 crafts")
    env.FlushTimers()
    local p = w.Pick("201")
    H.same({ w.Cell("201"), p.frozen, p.accepted ~= nil, p.amountSet }, { "3/8", true, true, true }, "3 of your 8")
    H.eq(FM.PickBuysLeft(p)[1].ah, 5, "materials for the 5 left")
    w.Craft("201", 1)
    H.eq(w.Cell("201"), "4/8", "and on")
    -- Reset: the plan's own total back, what is done stays (FRV-652)
    env.clock = env.clock + 60
    H.same({ FM.SetPickAmount("201", nil) }, { true }, "reset")
    env.FlushTimers()
    p = w.Pick("201")
    H.same({ w.Cell("201"), p.amountSet, p.accepted ~= nil }, { "4/" .. total, nil, true }, "4 of the plan's")
    -- a total under what is done is what is done, which completes it
    H.same({ FM.SetPickAmount("201", 2) }, { true }, "2")
    env.FlushTimers()
    H.same({ w.Cell("201"), FM.PickDone(w.Pick("201")) }, { "4/4", true }, "never under the 4 done")
    -- an AH flip and a vendor flip keep theirs too
    w = World()
    FM, env = w.FM, w.env
    w.Buy("105", 2)
    w.Vendor("301", 2)
    env.clock = env.clock + 60
    FM.SetPickAmount("301", 4)
    env.FlushTimers()
    H.eq(w.Cell("301"), "2/4", "a vendor flip: 2 of 4")
    w.Vendor("301", 1)
    H.eq(w.Cell("301"), "3/4", "3 of 4")
    H.eq(w.Cell("105"), "2/5", "the flip meanwhile")
    -- a number on a pick you did nothing for is a set pick as before, not accepted
    FM.SetPickAmount("201", 3)
    env.FlushTimers()
    H.same({ w.Cell("201"), w.Pick("201").accepted, w.Pick("201").amountSet }, { "3", nil, true }, "a set pick")
end)

-- The flip bought in full: completed
local function Done()
    local w = World()
    w.Buy("105", 5)
    H.same({ w.Cell("105"), w.FM.PickDone(w.Pick("105")) }, { "5/5", true }, "completed")
    w.env.clock = w.env.clock + 60
    return w
end

H.test("completed: it takes no gold and no place, and leaves at the next plan by itself (FRV-626)", function()
    local w = Done()
    local FM = w.FM
    H.eq(w.Pick("105") ~= nil, true, "still in the list until the next plan")
    H.eq(FM.PickStepsText(w.Pick("105")):find("Completed", 1, true) ~= nil, true, "its steps line says so")
    H.eq(FM.GetSettings().tablePicksHideDone, true, "Hide completed plans automatically: on by default")
    w.rows.flips = {} -- its listings are bought
    w.Plan()
    H.same({ w.Pick("105"), FM.FrozenPickEntry("105") }, { nil, nil }, "the next plan leaves it out")
    -- off: it stays, the plan's places and gold are for the others
    w = Done()
    FM = w.FM
    FM.GetSettings().tablePicksHideDone = false
    FM.GetSettings().tableInvestPicks = 3
    w.rows.flips = {}
    local out = w.Plan()
    H.eq(w.Keys(), "105 201 205 301", "it stays, and 3 picks of the 3 places besides it")
    local need = 0
    for _, p in ipairs(out.picks) do
        H.eq(p.extra, nil, p.key .. " in the plan")
        if p.key ~= "105" then need = need + p.invest end
    end
    H.same({ out.pickNeed, out.pickPlan }, { need, 3 }, "its gold is not the plan's")
    w.Plan()
    H.eq(w.Pick("105") ~= nil, true, "and over every later plan")
end)

H.test("completed: Shift+click and Mark as completed hide it at once; a Shift+click sends it nowhere (FRV-626)", function()
    for _, how in ipairs({ "Shift+click", "menu" }) do
        local w = Done()
        local FM = w.FM
        FM.GetSettings().tablePicksHideDone = false
        FM.ahOpen = true
        local at = FM.trade.pickAt
        local replans = 0
        local replan = FM.ReplanPicks
        FM.ReplanPicks = function(...) replans = replans + 1 return replan(...) end
        if how == "menu" then
            local entry = w.Menu("105")["Mark as completed"]
            H.eq(entry.label:find(FM.COLOR.GREEN, 1, true) == 1, true, "green on a completed pick")
            entry.fn()
        else
            w.Click("105", true)
        end
        H.same({ w.Pick("105"), FM.FrozenPickEntry("105"), #w.sent }, { nil, nil, 0 }, how .. ": hidden, nothing sent to the sniper")
        H.same({ w.Keys(), FM.trade.pickAt, replans }, { "201 205 301", at, 0 }, how .. ": the others stay as they are")
    end
    -- Mark as completed on a pick that is not: white, it leaves and its gold goes to the others
    local w = World()
    local entry = w.Menu("105")["Mark as completed"]
    H.eq(entry.label, "Mark as completed", "white")
    entry.fn()
    H.same({ w.Pick("105"), w.FM.FrozenPickEntry("105") }, { nil, nil }, "out of the plan")
    H.eq(w.Keys(), "201 205 301", "the others planned again")
end)

H.test("completed: later purchases of what it bought are other picks' (FRV-626)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local first = w.Pick("201").rank < w.Pick("205").rank and "201" or "205"
    local other = first == "201" and "205" or "201"
    FM.GetSettings().tablePicksHideDone = false
    FM.SetPickAmount("201", 2)
    env.FlushTimers()
    w.Click("201", true)
    env.clock = env.clock + 60
    w.Craft("201", 2) -- its 2 crafted with material from elsewhere
    H.eq(FM.PickDone(w.Pick("201")), true, "done without buying: " .. first)
    env.clock = env.clock + 60
    local before = FM.PickBuysLeft(w.Pick("205"))[1].ah
    w.Buy(MAT, 2)
    H.eq(FM.PickBuysLeft(w.Pick("205"))[1].ah, before - 2, "the other pick's: " .. other)
end)

-- Two crafts of one material, accepted one after the other, and the first one's 4 units bought for it. The first pick
-- that goes by its purchases is 201; 202 still buys all of its own; 205 (a recipe to learn) buys the same material and is
-- no accepted pick
local function TwoOfOneMaterial()
    local w = World()
    local FM, env = w.FM, w.env
    w.rows.crafts[#w.rows.crafts + 1] = Craft("202")
    w.Plan()
    H.eq(w.Keys(), "105 201 202 205 301", "a second craft of the material")
    for _, key in ipairs({ "201", "202" }) do
        H.same({ FM.SetPickAmount(key, 4) }, { true }, key .. ": 4")
        env.FlushTimers()
    end
    env.clock = env.clock + 60
    w.Click("201", true)
    env.clock = env.clock + 60
    w.Click("202", true)
    env.clock = env.clock + 300
    w.Buy(MAT, 4)
    function w.Left(key) return FM.PickBuysLeft(w.Pick(key))[1].ah end
    w.other = w.Left("205")
    H.same({ w.Left("201"), w.Left("202") }, { 0, 4 }, "the first one's, the second still buys its 4")
    env.clock = env.clock + 60
    return w
end

H.test("shared material: an accepted pick that leaves keeps its purchases, the next one still buys its own (FRV-626, review round 1 of PR 233)", function()
    for _, how in ipairs({ "next plan", "Shift+click", "Mark as completed", "not completed", "hidden", "Unfreeze", "kept" }) do
        local w = TwoOfOneMaterial()
        local FM, env = w.FM, w.env
        if how ~= "not completed" and how ~= "hidden" and how ~= "Unfreeze" then w.Craft("201", 4) end
        if how == "kept" then FM.GetSettings().tablePicksHideDone = false end
        env.clock = env.clock + 60
        if how == "next plan" or how == "kept" then
            w.Plan()
        elseif how == "Shift+click" then
            w.Click("201", true)
        elseif how == "hidden" then
            H.same({ FM.HidePick("201") }, { true }, "hidden")
            env.FlushTimers()
        elseif how == "Unfreeze" then
            w.Menu("201")["Unfreeze this plan"].fn()
        else
            w.Menu("201")["Mark as completed"].fn()
        end
        H.eq(w.Pick("201") == nil, how ~= "kept" and how ~= "Unfreeze" and how ~= "next plan", how .. ": gone or not")
        H.eq(w.Left("202"), 4, how .. ": the second one still buys its 4")
        if how ~= "Unfreeze" and how ~= "next plan" and how ~= "kept" then
            H.eq(w.Left("205") > 0, true, how .. ": and so does the pick that is not accepted")
        end
        -- over a new plan and a reload (the saved copy alone) too
        env.clock = env.clock + 60
        w.Plan()
        H.same({ w.Left("202"), w.Pick("202").frozenNeed }, { 4, 4 * 1000 }, how .. ": in the next plan, with its gold")
        env.clock = env.clock + 60
        w.Buy(MAT, 3)
        H.eq(w.Left("202"), 1, how .. ": what is bought from now on is its own")
        env.clock = env.clock + 60
        w.Plan()
        H.eq(w.Left("202"), 1, how .. ": and stays its own")
    end
end)

H.test("shared material: the plan shown does not give a gone pick's purchases to its other picks (FRV-626, review round 1 of PR 233)", function()
    local w = TwoOfOneMaterial()
    H.eq(w.other > 0, true, "205 buys the material")
    w.Craft("201", 4)
    w.Click("201", true) -- completed: it leaves, the plan is not made again
    H.same({ w.Pick("201"), w.Left("205") }, { nil, w.other }, "205 still buys all of its own")
    w.Buy(MAT, 4) -- the second accepted pick's first
    H.same({ w.Left("202"), w.Left("205") }, { 0, w.other }, "then the accepted one's")
    w.Buy(MAT, 1)
    H.eq(w.Left("205"), w.other - 1, "then the others'")
end)

H.test("shared material: Change and Reset amount keep the purchases with the pick (FRV-626, review round 1 of PR 233)", function()
    for _, n in ipairs({ 6, 0, 3 }) do
        local w = TwoOfOneMaterial()
        local FM, env = w.FM, w.env
        w.Craft("201", 3) -- one unit left of its 4
        env.clock = env.clock + 60
        H.same({ FM.SetPickAmount("201", n > 0 and n or nil) }, { true }, "amount " .. n)
        env.FlushTimers()
        local p = w.Pick("201")
        H.eq((FM.PickGoal(p)), 3, "its 3 crafts stay")
        H.eq(w.Left("202"), 4, "amount " .. n .. ": the second one still buys its 4")
        H.eq(w.Left("201"), n == 3 and 0 or p.amount - 3 - 1, "amount " .. n .. ": it has one unit of what it still makes")
        env.clock = env.clock + 60
        w.Plan()
        H.eq(w.Left("202"), 4, "amount " .. n .. ": over a new plan")
    end
end)

H.test("amount: a pick added with your max prices keeps them when its accepted amount changes (FRV-381, review round 1 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    LADDERS[MAT] = { { 1000, 6 }, { 1500, 100000 } }
    H.same({ FM.AddSetPick("201", "craft", 5, { [MAT] = 1200 }, 0) }, { true }, "added: at most 12s each")
    env.FlushTimers()
    env.clock = env.clock + 60
    w.Click("201", true)
    H.same({ w.Pick("201").frozen, type(w.Pick("201").ownPrices) }, { true, "table" }, "accepted")
    env.clock = env.clock + 60
    H.same({ FM.SetPickAmount("201", 20) }, { true }, "20")
    env.FlushTimers()
    LADDERS[MAT] = { { 1000, 100000 } }
    local p = w.Pick("201")
    H.eq(type(p.ownPrices), "table", "the prices are yours: no threshold on top")
    for _, b in ipairs(p.buys) do
        if b.key == MAT then H.eq(b.top <= 1200, true, "at most your price: " .. b.top) end
    end
    H.same(FM.SetPickEntry("201").prices, { [MAT] = 1200 }, "still saved")
end)

H.test("completed: unfrozen it counts in the plan's number of picks again at once, its gold with the next plan (FRV-1018)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local function Rows()
        local n = 0
        for _, p in ipairs(FM.trade.picks) do if not p.extra and not FM.PickDone(p) then n = n + 1 end end
        return n
    end
    local picks = FM.trade.pickPlan
    w.Craft("201", 2)
    env.clock = env.clock + 60
    H.same({ FM.SetPickAmount("201", 2) }, { true }, "its total: the 2 that are made")
    env.FlushTimers()
    H.same({ FM.PickDone(w.Pick("201")), FM.trade.pickPlan, Rows() }, { true, picks - 1, picks - 1 }, "completed: none of the plan's picks")
    local need, expected = FM.trade.pickNeed, FM.trade.pickExpected
    FM.trade.pickSlots = picks - 1
    H.same({ FM.UnfreezePick("201") }, { true }, "unfrozen")
    H.same({ FM.trade.pickPlan, Rows(), FM.trade.pickSlots }, { picks, picks, picks }, "a pick again, with a place")
    H.same({ FM.trade.pickNeed, FM.trade.pickExpected }, { need, expected }, "the gold and Expected wait")
    -- one that is not completed counted before
    w = World()
    FM = w.FM
    w.Craft("201", 1)
    H.same({ FM.UnfreezePick("201"), FM.trade.pickPlan }, { true, picks }, "half made: the same number")
end)

H.test("completed: a recipe learned out of scope, a target lowered to what is done take nothing more (FRV-626, review round 1 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    FM.GetSettings().tablePicksHideDone = false
    FM.GetSettings().tableInvestPicks = 3
    w.Plan()
    local learn, plan = w.Pick("205"), {}
    if not learn.extra then
        -- the recipe out of scope: two places fewer until it is
        FM.GetSettings().tableInvestPicks = 2
        w.Plan()
        learn = w.Pick("205")
    end
    H.eq(learn.extra, true, "the recipe is out of scope: " .. w.Keys())
    for _, p in ipairs(FM.trade.picks) do if not p.extra then plan[#plan + 1] = p.key end end
    env.clock = env.clock + 60
    FM.sources.byKey["205"].learned = true
    FM.PicksLearned()
    env.FlushTimers()
    H.same({ w.Cell("205"), FM.PickDone(w.Pick("205")), w.Pick("205").doneAt ~= nil, FM.FrozenPickEntry("205").pick.doneAt ~= nil },
        { "1/1", true, true, true }, "completed at once")
    local now = {}
    for _, p in ipairs(FM.trade.picks) do
        if not p.extra and p.key ~= "205" then now[#now + 1] = p.key end
    end
    H.same(now, plan, "the plan keeps its picks and their number")
    w = World()
    FM, env = w.FM, w.env
    FM.GetSettings().tablePicksHideDone = false
    FM.SetPickAmount("201", 6)
    env.FlushTimers()
    w.Click("201", true)
    env.clock = env.clock + 60
    w.Craft("201", 2)
    env.clock = env.clock + 60
    H.same({ FM.SetPickAmount("201", 2) }, { true }, "lowered to what is done")
    env.FlushTimers()
    H.same({ w.Cell("201"), w.Pick("201").doneAt ~= nil }, { "2/2", true }, "completed")
    env.clock = env.clock + 60
    local before = FM.PickBuysLeft(w.Pick("205"))[1].ah
    w.Buy(MAT, 2)
    H.eq(FM.PickBuysLeft(w.Pick("205"))[1].ah, before - 2, "what you buy now is the other pick's")
end)

H.test("shared material: a pick you unfreeze in a plan held gets nothing of one that left before (FRV-626, review round 2 of PR 233)", function()
    local w = TwoOfOneMaterial()
    local FM, env = w.FM, w.env
    w.Buy(MAT, 1)
    H.eq(w.Left("202"), 3, "one of its 4")
    env.clock = env.clock + 60
    w.Craft("201", 4)
    env.clock = env.clock + 60
    w.Plan()
    H.same({ w.Pick("201").frozen, w.Left("202") }, { nil, 3 }, "the first one was done and left")
    FM.AutoRefresh = function() return false end
    env.clock = env.clock + 60
    w.Menu("202")["Unfreeze this plan"].fn()
    H.same({ w.Pick("202").frozen, w.Left("202") }, { nil, 3 }, "unfrozen: still one of its 4, not the 4 the first one used up")
    env.clock = env.clock + 60
    w.Craft("202", 1)
    H.same({ w.Pick("202").frozen, w.Left("202") }, { true, 3 }, "accepted again")
    env.clock = env.clock + 60
    w.Buy(MAT, 2)
    H.eq(w.Left("202"), 1, "what is bought since is its own")
    env.clock = env.clock + 60
    w.Plan()
    H.eq(w.Left("202"), 1, "also in the next plan")
end)

H.test("shared material: one purchase for a craft and the flip of the item: the flip listed first is not done early (FRV-626, review round 2 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local flip = { key = MAT, kind = "flip", amount = 2, buys = { { key = MAT, ah = 2, top = 1000 } }, buysAt = env.clock, steps = {}, reasons = {} }
    local craft = { key = "201", kind = "craft", amount = 5, buys = { { key = MAT, ah = 5, top = 1000 } },
        purchases = { { key = MAT, ah = 5, top = 1000 } }, planAt = env.clock, steps = {}, reasons = {} }
    FM.trade = { picks = { flip, craft }, pickAt = env.clock, pickNow = env.clock, t = env.clock }
    env.clock = env.clock + 60
    w.Buy(MAT, 6)
    H.same({ craft.frozen, flip.frozen, flip.doneAt }, { true, true }, "both accepted, the flip is not completed")
    H.same({ FM.PickBuysLeft(craft)[1].ah, FM.PickBuysLeft(flip)[1].ah }, { 0, 1 }, "5 for the craft, 1 for the flip")
    env.clock = env.clock + 60
    w.Buy(MAT, 1)
    H.same({ FM.PickDone(flip), FM.PickBuysLeft(flip)[1].ah }, { true, 0 }, "the flip's last one")
end)

H.test("shared material: what you buy for a pick you unfroze is none of a craft out of scope (FRV-626, review round 3 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    FM.AutoRefresh = function() return false end
    local function Craft(key, n, extra)
        return { key = key, kind = "craft", from = "craft", amount = n, buys = { { key = MAT, ah = n, top = 1000 } }, extra = extra,
            purchases = { { key = MAT, ah = n, top = 1000 } }, planAt = env.clock, steps = {}, reasons = {} }
    end
    for _, kind in ipairs({ "flip", "craft" }) do
        local own = kind == "craft" and Craft("201", 8) or { key = MAT, kind = "flip", from = "flip", amount = 8,
            buys = { { key = MAT, ah = 8, top = 1000 } }, buysAt = env.clock, seenAt = env.clock, steps = {}, reasons = {} }
        local outside = Craft("202", 8, true)
        FM.trade = { picks = { own, outside }, pickAt = env.clock, pickNow = env.clock, t = env.clock }
        env.clock = env.clock + 60
        H.eq(FM.AcceptPick(own.key), true, kind .. ": accepted")
        if kind == "craft" then own.planAt, FM.FrozenPickEntry("201").pick.planAt = env.clock, env.clock end -- (as a new target does)
        env.clock = env.clock + 60
        FM.UnfreezePick(own.key)
        env.clock = env.clock + 60
        w.Buy(MAT, 5)
        H.same({ own.frozen, FM.PickBuysLeft(own)[1].ah }, { true, 3 }, kind .. ": accepted again, 3 of 8 left to buy")
        H.same({ outside.frozen, FM.PickBuysLeft(outside)[1].ah }, { nil, 8 }, kind .. ": nothing for the one out of scope")
        env.clock = env.clock + 60
        w.Buy(MAT, 5)
        H.same({ FM.PickBuysLeft(own)[1].ah, FM.PickBuysLeft(outside)[1].ah }, { 0, 6 }, kind .. ": it gets what the plan's pick needs no more")
        FM.SaveFrozenPick(own.key, nil)
        env.clock = env.clock + 60
    end
end)

-- The hidden picks are the realm's, the accepted ones a character's
H.test("hidden: another character shows an accepted pick again, or hides it: its purchases follow (FRV-627, review round 2 of PR 233)", function()
    local w = TwoOfOneMaterial()
    local FM, env = w.FM, w.env
    local r = FM.R()
    H.same({ FM.HidePick("202") }, { true }, "202 hidden here")
    env.FlushTimers()
    r.hiddenPicks = nil -- shown again on the other one
    env.clock = env.clock + 60
    w.Plan()
    H.eq(w.Left("202"), 4, "it is back")
    env.clock = env.clock + 60
    w.Buy(MAT, 3)
    H.eq(w.Left("202"), 1, "and what is bought for it counts")
    env.clock = env.clock + 60
    r.hiddenPicks = { ["202"] = { t = env.clock, till = env.clock + 7200 } } -- hidden on the other one
    env.clock = env.clock + 60
    w.Plan()
    local other = w.Left("205")
    H.same({ w.Pick("202"), other > 0 }, { nil, true }, "not shown, another pick buys the material")
    env.clock = env.clock + 60
    w.Buy(MAT, 1)
    H.eq(w.Left("205"), other - 1, "what is bought now is that one's")
    env.clock = env.clock + 60
    FM.ShowHiddenPicks()
    w.Plan()
    H.eq(w.Left("202"), 1, "the hidden one still buys its last")
end)

H.test("hidden: a purchase on its way is not the hidden pick's (FRV-608, review round 2 of PR 233)", function()
    local w = TwoOfOneMaterial()
    local FM, env = w.FM, w.env
    H.same({ FM.HidePick("202") }, { true }, "hidden")
    env.FlushTimers()
    local other, flight = w.Left("205"), 0
    FM.SnipeInFlight = function(key) return key == MAT and flight or 0 end
    flight = 1
    H.eq(w.Left("205"), other - 1, "it counts as bought for the pick shown")
end)

H.test("amount: your max prices hold for a new amount also when a new plan dropped your number (FRV-381, review round 2 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    LADDERS[MAT] = { { 1000, 6 }, { 1500, 100000 } }
    H.same({ FM.AddSetPick("201", "craft", 5, { [MAT] = 1200 }, 0) }, { true }, "added: at most 12s each")
    env.FlushTimers()
    env.clock = env.clock + 60
    w.Click("201", true)
    FM.SaveSetPick("201", nil) -- Keep edits off: the next plan drops it
    env.clock = env.clock + 60
    w.Plan()
    H.same({ w.Pick("201").frozen, FM.SetPickEntry("201") }, { true, nil }, "accepted, without your number")
    H.same({ FM.SetPickAmount("201", 20) }, { true }, "20")
    env.FlushTimers()
    LADDERS[MAT] = { { 1000, 100000 } }
    local p = w.Pick("201")
    H.eq(type(p.ownPrices), "table", "no threshold on top")
    for _, b in ipairs(p.buys) do
        if b.key == MAT then H.eq(b.top <= 1200, true, "at most your price: " .. b.top) end
    end
    H.same(FM.SetPickEntry("201").prices, { [MAT] = 1200 }, "saved with the new number")
end)

H.test("accept: a flip sold per auction keeps the gold of what you bought out free when another pick changes (FRV-626, review round 2 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Plan()
    env.clock = env.clock + 60
    w.Click("105", true)
    FM.PickBought("105", nil, 3) -- no log has it
    env.clock = env.clock + 60
    w.Plan()
    local need = w.Pick("105").frozenNeed
    H.eq(w.Cell("105"), "3/5", "3 of 5")
    env.clock = env.clock + 60
    w.Click("201", true)
    env.clock = env.clock + 60
    H.same({ FM.SetPickAmount("201", 6) }, { true }, "another accepted pick gets a new amount")
    env.FlushTimers()
    H.same({ w.Cell("105"), w.Pick("105").frozenNeed }, { "3/5", need }, "the flip still needs the gold of 2")
end)

H.test("accept: what you bought out since the plan is gold that is gone, not free for the other picks (FRV-626, review round 3 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Plan()
    env.clock = env.clock + 60
    w.Click("105", true)
    w.Click("201", true)
    env.clock = env.clock + 60
    w.Plan()
    local need = w.Pick("105").frozenNeed
    env.clock = env.clock + 60
    local at = env.clock
    FM.ItemBoughtSince = function(key, since) return key == "105" and since <= at and 3 or 0 end -- (the session's count)
    FM.PickBought("105", nil, 3)
    env.clock = env.clock + 60
    H.same({ FM.SetPickAmount("201", 6) }, { true }, "another accepted pick gets a new amount")
    env.FlushTimers()
    H.same({ w.Cell("105"), w.Pick("105").frozenNeed }, { "3/5", need }, "as of the plan's own moment it needed the gold of all 5")
    env.clock = env.clock + 60
    w.Plan()
    H.eq(w.Pick("105").frozenNeed < need, true, "the next plan counts your gold of now, and the flip needs that of 2")
end)

-- A pass takes seconds and you buy meanwhile: the new plan's picks count the purchases from its start
H.test("a plan being made: what you buy for a pick that is completed meanwhile is none of the new plan's (FRV-626)", function()
    local w = TwoOfOneMaterial()
    local FM, env = w.FM, w.env
    local planned = w.Pick("205").buys[1].ah
    env.clock = env.clock + 60
    w.Plan(function()
        env.clock = env.clock + 2
        w.Buy(MAT, 4) -- the last 4 of 202
        H.eq(w.Left("202"), 0, "bought for 202")
        env.clock = env.clock + 2
        w.Craft("202", 4)
        H.eq(FM.PickDone(w.Pick("202")), true, "completed")
        env.clock = env.clock + 2
    end)
    H.eq(w.Pick("205").buys[1].ah, planned, "205 is planned as before")
    H.eq(w.Left("205"), planned, "and still buys all of its own")
    local again = w.Pick("202") -- (a new plan may choose its item again)
    H.eq(again == nil or not again.frozen and w.Left("202") == again.buys[1].ah, true, "so does a new pick of 202's item")
end)

H.test("a plan being made: a flip you bought out meanwhile leaves its units to itself, not to the new flip (FRV-626)", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Plan()
    env.clock = env.clock + 60
    w.Click("105", true)
    local n = w.Pick("105").buys[1].ah
    env.clock = env.clock + 60
    w.Plan(function()
        env.clock = env.clock + 2
        w.Buy("105", n)
        H.eq(FM.PickDone(w.Pick("105")), true, "all bought: completed")
        env.clock = env.clock + 2
    end)
    local flip = w.Pick("105")
    H.eq(flip.frozen, nil, "a new flip of the item")
    H.eq(FM.PickBuysLeft(flip)[1].ah, flip.buys[1].ah, "nothing of it is bought yet")
end)

-- The session's count of units bought out per auction (scan/Search.lua), and one more buyout
local function Buyouts(w)
    local log = {}
    w.FM.ItemBoughtSince = function(key, since)
        local n = 0
        for _, b in ipairs(log) do if b.key == key and b.t >= (since or 0) then n = n + b.n end end
        return n
    end
    w.FM.ItemBuyouts = function(key, since)
        local out = {}
        for _, b in ipairs(log) do if b.key == key and b.t >= since then out[#out + 1] = { key = key, t = b.t, n = b.n } end end
        return out
    end
    return function(key, n)
        log[#log + 1] = { key = key, t = w.env.clock, n = n }
        w.FM.PickBought(key, nil, n)
        w.env.FlushTimers()
    end
end

H.test("accept: a new flip of an item sold per auction counts its first buyout after the old one left (FRV-626, review round 4 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local BuyOut = Buyouts(w)
    FM.AutoRefresh = function() return false end
    w.Plan()
    env.clock = env.clock + 60
    BuyOut("105", 5)
    H.eq(w.Cell("105"), "5/5", "all bought")
    env.clock = env.clock + 60
    w.Click("105", true)
    H.eq(w.Pick("105"), nil, "hidden by Shift+click")
    env.clock = env.clock + 60
    H.same({ FM.AddSetPick("105", "flip", 3, { ["105"] = 10000 }, 0) }, { true }, "added again: 3")
    env.FlushTimers()
    env.clock = env.clock + 60
    BuyOut("105", 1)
    H.eq(w.Cell("105"), "1/3", "the first one is its own")
    env.clock = env.clock + 60
    BuyOut("105", 1)
    H.eq(w.Cell("105"), "2/3", "and the second")
end)

H.test("a plan being made: the last auction of a flip bought out meanwhile is not the new flip's, the next one is (FRV-626, review round 4 of PR 233)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local BuyOut = Buyouts(w)
    w.Plan()
    env.clock = env.clock + 60
    BuyOut("105", 4)
    env.clock = env.clock + 60
    w.Plan(function()
        env.clock = env.clock + 2
        BuyOut("105", 1)
        H.eq(w.Cell("105"), "5/5", "completed")
        env.clock = env.clock + 2
    end)
    local flip = w.Pick("105")
    H.same({ flip.frozen, FM.PickBuysLeft(flip)[1].ah }, { nil, flip.buys[1].ah }, "a new flip with nothing bought")
    env.clock = env.clock + 60
    BuyOut("105", 1)
    H.eq(FM.PickBuysLeft(flip)[1].ah, flip.buys[1].ah - 1, "its first one")
end)

H.test("a plan being made: an out of scope flip you accept and buy out meanwhile is completed (FRV-626, FRV-627)", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Plan()
    local flip = w.Pick("105")
    flip.extra = true
    env.clock = env.clock + 60
    w.Plan(function()
        env.clock = env.clock + 2
        H.eq(FM.AcceptPick("105"), true, "accepted")
        H.same({ flip.frozen, flip.extra }, { true, true }, "its purchases count at once, it joins the plan when the pass is done")
        env.clock = env.clock + 2
        w.Buy("105", flip.buys[1].ah)
        H.same({ flip.doneAt, FM.FrozenPickEntry("105").pick.doneAt }, { env.clock, env.clock }, "completed")
        env.clock = env.clock + 2
    end)
end)

H.test("a plan being made: a purchase for an out of scope craft you accepted does not accept the flip of the item (FRV-626, FRV-627)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local craft = { key = "201", kind = "craft", from = "craft", amount = 8, buys = { { key = MAT, ah = 8, top = 1000 } }, extra = true,
        purchases = { { key = MAT, ah = 8, top = 1000 } }, planAt = env.clock, steps = {}, reasons = {} }
    local flip = { key = MAT, kind = "flip", from = "flip", amount = 5, buys = { { key = MAT, ah = 5, top = 1000 } }, extra = true,
        buysAt = env.clock, seenAt = env.clock, steps = {}, reasons = {} }
    FM.trade = { picks = { craft, flip }, pickAt = env.clock, pickNow = env.clock, t = env.clock }
    local busy = FM.TradeBusy
    FM.TradeBusy = function() return true end
    env.clock = env.clock + 60
    H.eq(FM.AcceptPick("201"), true, "the craft is accepted")
    env.clock = env.clock + 2
    w.Buy(MAT, 3)
    FM.TradeBusy = busy
    H.same({ FM.PickBuysLeft(craft)[1].ah, flip.frozen, FM.FrozenPickEntry(MAT) }, { 5 }, "bought for the craft, the flip is not accepted")
end)

H.test("shared material: the pick accepted first goes first, also within one second (FRV-626)", function()
    local w = TwoOfOneMaterial()
    local FM, env = w.FM, w.env
    H.same({ FM.SetPickAmount("202", 6) }, { true }, "202 starts its count again")
    env.FlushTimers()
    w.Click("205", true) -- the same second, an older plan
    local first, second = w.Left("202"), w.Left("205")
    H.eq(first > 1 and second > 0, true, "both buy the material")
    w.Buy(MAT, 1)
    H.same({ w.Left("202"), w.Left("205") }, { first - 1, second }, "202 was first")
    w.Buy(MAT, first)
    H.same({ w.Left("202"), w.Left("205") }, { 0, second - 1 }, "then 205, all in one second")
end)

H.test("accept: a vendor flip keeps its units when another pick is accepted, hidden or unfrozen later (FRV-634)", function()
    local w = World()
    w.Plan()
    local FM, env = w.FM, w.env
    local n = w.Pick("301").amount
    env.clock = env.clock + 60
    w.Vendor("301", 2)
    H.eq(w.Cell("301"), "2/" .. n, "2 bought")
    for _, step in ipairs({ { "another pick accepted", FM.AcceptPick, "105" }, { "a pick frozen", FM.FreezePick, "201" },
        { "unfrozen", FM.UnfreezePick, "201" }, { "marked as completed", FM.CompletePick, "105" } }) do
        env.clock = env.clock + 60
        step[2](step[3])
        env.FlushTimers()
        H.eq(w.Cell("301"), "2/" .. n, step[1])
    end
    w.Vendor("301", n - 2)
    H.eq(FM.PickDone(w.Pick("301")), true, "all bought")
    env.clock = env.clock + 60
    FM.FreezePick("201")
    env.FlushTimers()
    H.eq(FM.PickDone(w.Pick("301")), true, "still completed")
    env.clock = env.clock + 60
    w.Plan()
    H.eq(FM.FrozenPickEntry("301"), nil, "it leaves at the next new plan")
end)

H.test("accept: a vendor flip of 1.170, its boughtAt moved without its units, counts from its plan (FRV-634)", function()
    local w = World()
    w.Plan()
    local FM, env = w.FM, w.env
    env.clock = env.clock + 60
    w.Vendor("301", 2)
    local n = w.Pick("301").amount
    env.clock = env.clock + 60
    for _, p in ipairs({ w.Pick("301"), FM.FrozenPickEntry("301").pick }) do
        p.frozenBought, p.boughtAt, p.boughtIn = {}, env.clock, { { at = env.clock - 60, to = env.clock, n = {}, skip = {} } }
    end
    H.eq(w.Cell("301"), "2/" .. n, "as it was")
    env.clock = env.clock + 60
    FM.FreezePick("201")
    H.eq(w.Cell("301"), "2/" .. n, "and after another pick is frozen")
end)
