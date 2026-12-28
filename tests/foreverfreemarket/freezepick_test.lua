-- ForeverFreeMarket trade/picks/, trade/PickState.lua, ui/table/*.lua: "Freeze this plan" on a Picks row (FRV-404, FRV-627).
-- Rules (the maintainer's tickets, 2026-12-07 and 2026-12-14):
--   * the row menu's entry freezes that one pick exactly as shown (amount, Invest, Expected, steps); all other picks keep
--     updating with Auto-refresh and Refresh; on a frozen pick the entry reads "Unfreeze this plan" and gives it back to
--     the plan
--   * a pick out of scope can be frozen too: it joins the plan; when the budget is short the weakest pick that is not
--     frozen leaves, then the next, until it fits; when the frozen picks alone are over the budget it still joins and a
--     line at the end of the plan says so: orange while your gold is enough ("Over the budget's scope: ..."), red once it
--     is not ("You don't have enough gold for this plan!", FRV-1245; its cases: picksrow_test.lua)
--   * independent of "Keep edits"; it stays across new plans and a reload (saved per character)
--   * a frozen plan still counts against the budget: the gold it still needs (its Invest less what was bought for it
--     since its plan), the AH units it still buys and your units it uses are its own, the other picks are chosen for
--     what is left; its item is no choice of the plan's
--   * its row says so (the steps line starts with "Frozen:"), its tooltip has "Frozen: this plan no longer updates"
--   * Edit pick... and Remove from Picks wait until you unfreeze it; its Amount is its target (pickaccept_test.lua)
--   * a frozen plan the AH can no longer serve (fewer units listed at its "up to" price than it still buys) stays frozen
--     with a red note, as an edited pick the market cannot give its number keeps a red note; Unfreeze plans it anew
--   * the note is as of now (FRV-1210): what the pick still buys against what is listed at its price, the units you bought since
--     the snapshot or the newest search off both; nothing left to buy: no note, in the row and the tooltip, without a new plan
--   * your units it uses or lists are its own also when it was frozen or accepted out of scope, where the plan had given the
--     same ones to its picks (FRV-888)
--   * the purchases since its plan count for it first (its plan is older), the new plan's picks get the rest
-- What the window looks like is the in-game test's job.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000 -- copper in 1g

-- A field of a plan log line (R.plans): its marks are the 10th
local function PlanField(line, i)
    local fields = {}
    for field in (line .. ","):gmatch("([^,]*),") do fields[#fields + 1] = field end
    return fields[i]
end

-- Four records, 6 hours apart, each with so many units bought in its interval (as setpicks_test.lua)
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

-- A learned craft of one material at 10g (item 900 from the AH), sold at `sell`
local function Craft(key, sell)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" },
        learned = true, sell = sell, usual = sell, cost = 10 * G, profit = sell * 0.95 - 10 * G, qty = 50, own = 0,
        sold12 = 200, parts = { { key = "900", n = 1, unit = 10 * G, src = "ah" } } }
end

-- X, Y and Z: crafts at 10g a unit, X the best, then Y, then Z
local function Rows()
    return { crafts = { Craft("201", 16 * G), Craft("202", 155000), Craft("203", 15 * G) } }
end

-- Budget 70g (set by hand, your gold 100g), Picks 3, the plan held (Auto-refresh off, the default)
local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    H.AutoRefresh(FM, true) -- Auto-refresh on: the same as off for what you change (FRV-673)
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 100 * G end
    FM.Owned = function() return 0, 0, 0 end
    FM.StockKnown = function() return false end -- this world does not put what is bought into the bags: not known what is gone (FRV-739)
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    local r = FM.R()
    for _, key in ipairs({ "201", "202", "203" }) do r.items[key] = { d = Records(27) } end
    local s = FM.GetSettings()
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 70 * G, 3
    return FM, env, r
end

-- The view of the latest scan: so many units of the material (100,000 by default) at 10g, the products at their price
local function View(units)
    return { Get = function(key)
        if key == "900" then return { ladder = { { 10 * G, units or 100000 } }, qty = units or 100000, own = 0 } end
        return { ladder = { { 16 * G, 50 } }, qty = 50, own = 0 }
    end }
end

-- A new plan (Refresh, or an automatic one with what it carries over) with the set and frozen picks a new plan keeps,
-- shown in the table. units: of the material on the AH, or a view of its own
local function NewPlan(FM, env, out, units, carry)
    local own = type(units) == "table" and units
    local ctx = { view = own or View(units), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES,
        set = FM.KeptSetPicks(), frozen = FM.KeptFrozenPicks(), carry = carry }
    local done = false
    FM.ComputePicks(out, ctx, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    FM.DropFailedSetPicks(out)
    FM.trade = out
    out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
    FM.R().last = { t = env.clock, fp = {} }
    FM.sources = ctx.sources
    if not FM.replanWrapped then
        local replan = FM.ReplanPicks
        FM.ReplanPicks = function(edited, view, extra, place) return replan(edited, view or own or View(), extra, place) end
        local picksNow = FM.PicksNow
        FM.PicksNow = function(trade, view) return picksNow(trade, view or own or View()) end
        FM.replanWrapped = true
    end
    return out
end

local function PickOf(out, key)
    for _, p in ipairs(out.picks) do
        if p.key == key then return p end
    end
    return nil
end

-- The plan as "key amount" in its order, the picks out of scope with an x, a frozen one with an f
local function Shape(out)
    local parts = {}
    for _, p in ipairs(out.picks) do
        parts[#parts + 1] = (p.extra and "x" or "") .. (p.frozen and "f" or "") .. p.key .. " " .. tostring(p.amount)
    end
    return table.concat(parts, ", ")
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Has(text, part)
    return type(text) == "string" and text:find(part, 1, true) ~= nil
end

-- What the table shows of a pick: amount, Invest, Expected and its steps without the frozen mark (after it the steps
-- start in lower case, as after "On Bankalt: ")
local function Shown(FM, p)
    return { p.amount, p.invest, p.expected, (Plain(FM.PickStepsText(p)):gsub("^Frozen: ", ""):lower()) }
end

H.test("freeze: the pick stays exactly as shown while a new plan changes the others, in its place", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    H.eq(Shape(out), "201 2, 202 2, 203 3", "the plan: X 2, Y 2, Z 3")
    local before = Shown(FM, PickOf(out, "202"))
    H.same({ FM.FreezePick("202") }, { true }, "Y frozen")
    H.same({ FM.FrozenPickEntry("202").pos, PickOf(out, "202").frozen }, { 2, true }, "saved in its place, marked")
    H.eq(Shape(out), "201 2, f202 2, 203 3", "nothing planned again: the plan shown stays")
    H.eq(Has(env.printed[#env.printed], "plan frozen"), true, tostring(env.printed[#env.printed]))
    -- a smaller budget and a new plan: Y keeps its 2 (20g), X and Z share the 30g left
    FM.GetSettings().tableInvestAmount = 50 * G
    env.clock = env.clock + 600
    out = NewPlan(FM, env, Rows())
    H.eq(Shape(out), "201 1, f202 2, 203 2", "Y frozen in its place, the others planned for what is left")
    local y = PickOf(out, "202")
    H.same(Shown(FM, y), before, "its amount, Invest, Expected and steps as shown when frozen")
    H.eq(Has(FM.PickStepsText(y), FM.COLOR.BLUE .. "Frozen:|r "), true, "its steps line starts with Frozen: in light blue")
    H.eq(out.pickNeed, 50 * G, "within the 50g: it counts against the budget")
    -- one pick per item: the plan's own picks never choose it
    local n = 0
    for _, p in ipairs(out.picks) do
        if p.key == "202" then n = n + 1 end
    end
    H.eq(n, 1, "one pick of Y")
end)

H.test("freeze: it stays across a reload and with Keep edits off; its saved copy holds no row", function()
    local FM, env, r = Setup()
    local out = NewPlan(FM, env, Rows())
    FM.FreezePick("203")
    local saved = r.frozenPicks[FM.PlayerName()]["203"]
    H.same({ type(saved.pick), saved.pick.row, saved.pick.key, saved.pos }, { "table", nil, "203", 3 }, "a plain copy, no row")
    FM.GetSettings().tablePicksLockManual = false
    FM.trade = nil -- a reload: the table starts again from the saved data
    out = NewPlan(FM, env, Rows())
    H.eq(Shape(out), "201 2, 202 2, f203 3", "Z frozen at place 3")
    H.eq(PickOf(out, "203").row ~= nil, true, "its row from the new pass (the tooltip's market sections)")
end)

H.test("freeze: Unfreeze gives it back to the next plan; it makes none by itself, Auto-refresh on or off", function()
    local FM, env = Setup()
    FM.GetSettings().tablePicksLock = true -- Auto-refresh off
    local out = NewPlan(FM, env, Rows())
    FM.FreezePick("202")
    H.same({ FM.FreezePick("202") }, { false, "its plan is frozen already" }, "twice: refused")
    H.same({ FM.UnfreezePick("202") }, { true }, "unfrozen")
    H.same({ FM.FrozenPickEntry("202"), PickOf(out, "202").frozen }, { nil, nil }, "the entry and the mark gone")
    H.eq(Has(env.printed[#env.printed], "plan unfrozen"), true, tostring(env.printed[#env.printed]))
    out = NewPlan(FM, env, Rows())
    H.eq(Shape(out), "201 2, 202 2, 203 3", "the plan's own pick again")
    H.same({ FM.UnfreezePick("202") }, { false, "its plan is not frozen" }, "not frozen: refused")
    -- Auto-refresh on: what you change starts no plan either (FRV-673)
    FM.FreezePick("202")
    H.AutoRefresh(FM, true)
    local computed = 0
    FM.RequestPass = function() computed = computed + 1 end
    H.same({ FM.UnfreezePick("202"), PickOf(FM.trade, "202").frozen, computed }, { true, nil, 0 }, "unfrozen, no new plan")
end)

-- X set to 4 and the plan at 2 places: X 40g, Y with the 30g left, Z out of scope
local function Outside(FM, env, budget)
    FM.GetSettings().tableInvestPicks = 2
    if budget then FM.GetSettings().tableInvestAmount = budget end
    local out = NewPlan(FM, env, Rows())
    H.eq(Has(Shape(out), ", x203 "), true, "Z out of scope: " .. Shape(out))
    return out
end

H.test("freeze: a pick out of scope joins the plan while the budget pays for it (FRV-627)", function()
    local FM, env = Setup()
    local out = Outside(FM, env)
    FM.SaveSetPick("201", { n = 2, from = "craft", pos = 1, since = env.clock, at = env.clock })
    FM.SaveSetPick("202", { n = 2, from = "craft", pos = 2, since = env.clock, at = env.clock })
    out = NewPlan(FM, env, Rows())
    local z = PickOf(out, "203")
    H.same({ z.extra, z.invest <= 30 * G }, { true, true }, "X and Y take 40g of the 70g, Z would fit: " .. Shape(out))
    local shown = Shown(FM, z)
    H.same({ FM.FreezePick("203") }, { true }, "frozen")
    env.FlushTimers()
    out = FM.trade
    H.eq(Shape(out), "201 2, 202 2, f203 " .. z.amount, "in the plan, the other two stay")
    H.same(Shown(FM, PickOf(out, "203")), shown, "as it was shown out of scope")
    H.eq(FM.PlanOverGold(out), false, "enough gold: no red line")
    H.eq(Has(env.printed[#env.printed], "in the plan now, its plan frozen"), true, tostring(env.printed[#env.printed]))
    H.same({ FM.FreezePick("999") }, { false, "it is not in the plan shown" }, "no such pick")
end)

H.test("freeze: a pick out of scope that does not fit takes the place of the weakest pick not frozen in the next plan (FRV-627, FRV-673)", function()
    local FM, env = Setup()
    local out = Outside(FM, env)
    local x, y, z = PickOf(out, "201"), PickOf(out, "202"), PickOf(out, "203")
    H.same({ x.extra, y.extra }, {}, "X and Y are the plan: " .. Shape(out))
    H.eq(x.invest + y.invest + z.invest > 70 * G, true, "no gold for Z beside both")
    H.eq((x.rate or 0) > (y.rate or 0), true, "Y is the weaker one")
    FM.FreezePick("203")
    env.FlushTimers()
    out = FM.trade
    H.same({ PickOf(out, "203").frozen, PickOf(out, "203").extra }, { true, nil }, "Z is in: " .. Shape(out))
    H.same({ PickOf(out, "201").extra, PickOf(out, "202").extra }, { nil, true }, "X stays, Y makes room at once (FRV-1146)")
    H.eq(out.pickNeed <= 70 * G, true, "within the budget")
    H.eq(FM.PlanWaits(), "the gold of a pick that made room is free", "Refresh glows for it")
    out = NewPlan(FM, env, Rows())
    H.same({ PickOf(out, "203").frozen, PickOf(out, "203").extra }, { true, nil }, "the next plan: Z in " .. Shape(out))
    H.same({ PickOf(out, "201").extra, PickOf(out, "202") == nil or PickOf(out, "202").extra }, { nil, true }, "X stays, Y left the plan")
    H.eq(out.pickNeed <= 70 * G, true, "within the budget")
    -- Y frozen first: X leaves, though it is the better one
    FM, env = Setup()
    Outside(FM, env)
    FM.FreezePick("202")
    FM.FreezePick("203")
    env.FlushTimers()
    out = NewPlan(FM, env, Rows())
    H.same({ PickOf(out, "202").frozen, PickOf(out, "203").frozen }, { true, true }, "both frozen in the plan: " .. Shape(out))
    H.eq(PickOf(out, "201") == nil or PickOf(out, "201").extra or PickOf(out, "201").invest < x.invest, true, "X gave its gold: " .. Shape(out))
    H.eq(out.pickNeed <= 70 * G, true, "within the budget")
end)

H.test("freeze: frozen picks alone over the budget: it still joins, a line at the plan's end says so (FRV-627, FRV-1245)", function()
    local FM, env = Setup()
    local out = Outside(FM, env, 40 * G)
    FM.FreezePick("201")
    FM.FreezePick("202")
    FM.FreezePick("203")
    env.FlushTimers()
    out = FM.trade
    local frozen, need = 0, 0
    for _, p in ipairs(out.picks) do
        if p.frozen then frozen, need = frozen + 1, need + p.invest end
        H.eq(p.frozen or p.extra, true, "only the frozen ones in the plan: " .. Shape(out))
    end
    H.same({ frozen, need > 40 * G }, { 3, true }, "all three frozen, together over the 40g: " .. Shape(out))
    H.same({ out.pickNeed, out.pickGold, FM.PlanOverGold(out) }, { need, 100 * G, false }, "the 100g are enough")
    -- the table: the line after the plan's picks, before "Also good, but out of scope"
    FM.TableSelectTab("picks")
    local function Kinds()
        local kinds, last = {}, nil
        for _, row in ipairs(FM.TableUI.BuildRows(FM.TableUI.TAB_BY_ID.picks)) do
            kinds[#kinds + 1] = row.section or (row.stepsOf and "steps") or row.key
            last = row
        end
        return table.concat(kinds, " "), last.sectionText
    end
    H.same({ Kinds() }, { "plan 201 steps 202 steps 203 steps scope",
        string.format("Over the budget's scope: Using %d%% of your gold (40g planned)", need / G) }, "after the last pick's steps")
    -- your gold is less than they need
    out.pickGold = need - G
    H.same({ FM.PlanOverGold(out), (Kinds()) }, { true, "plan 201 steps 202 steps 203 steps short" }, "not enough gold")
    H.eq(FM.TableUI.SECTION_TEXT.short, "You don't have enough gold for this plan!", "its text")
    -- the heading never calls such a plan fitting (FRV-739): the numbers of the summary's "over budget"
    local function Heading() return FM.TableUI.BuildRows(FM.TableUI.TAB_BY_ID.picks)[1].sectionText end
    H.same({ FM.PlanOverBudget(out), Heading() }, { true, "Plan, over your budget" }, "the heading")
    out.pickBudget = out.pickNeed
    H.same({ FM.PlanOverBudget(out), FM.PlanOverGold(out), Heading() }, { false, false, nil }, "within it: fitting")
end)

H.test("freeze: buying the materials of a plan over its budget never turns its line red (FRV-1245)", function()
    local FM, env = Setup()
    Outside(FM, env, 40 * G)
    for _, key in ipairs({ "201", "202", "203" }) do FM.FreezePick(key) end
    env.FlushTimers()
    local need = FM.trade.pickNeed
    env.GetMoney = function() return need + G end -- just enough
    env.clock = env.clock + 60
    local out = NewPlan(FM, env, Rows())
    H.same({ out.pickNeed, out.pickGold, (FM.PlanEndLine(out)) }, { need, need + G, "scope" }, "over the budget, the gold is enough")
    -- two units at 10g are bought for the first one: the purse holds less than the plan shown needs
    local boughtAt = env.clock + 60
    FM.BoughtSince = function(key, since) return (key == "900" and since <= boughtAt) and 2 or 0 end
    env.GetMoney = function() return need + G - 20 * G end
    H.eq(env.GetMoney() < out.pickNeed, true, "(the purse alone is not enough)")
    H.eq((FM.PlanEndLine(out)), "scope", "the plan shown")
    -- and a new plan: what it needs and the gold are both 20g less
    env.clock = boughtAt + 60
    out = NewPlan(FM, env, Rows())
    H.same({ out.pickNeed, out.pickGold, FM.PlanOverGold(out) }, { need - 20 * G, need + G - 20 * G, false }, "the next plan")
end)

H.test("freeze: its gold is what it still needs, the purchases since its plan count for it first", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    local planY = env.clock
    FM.FreezePick("202") -- Y: 2 of the material, 20g
    -- one unit of the material bought for it after its plan, then a new plan
    local boughtAt, bought = planY + 60, 1
    FM.BoughtSince = function(key, since) return (key == "900" and since <= boughtAt) and bought or 0 end
    env.clock = planY + 600
    out = NewPlan(FM, env, Rows())
    local y, x = PickOf(out, "202"), PickOf(out, "201")
    H.same({ y.frozenNeed, y.invest }, { 10 * G, 20 * G }, "10g still to spend of its 20g")
    H.eq(Has(Plain(FM.PickStepsText(y)), "buy 1 more"), true, "its buy step counts the purchase: " .. Plain(FM.PickStepsText(y)))
    H.eq(FM.PickBuysLeft(x)[1].ah, x.buys[1].ah, "the purchase was before the new plan: none of it is X's")
    H.eq(out.pickNeed, 10 * G + x.invest + PickOf(out, "203").invest, "the plan needs what Y still needs and the others")
    -- 3 bought after the new plan: Y takes the 1 it still buys (its plan is older), X the 2 left
    boughtAt, bought = env.clock + 60, 4
    H.same({ FM.PickBuysLeft(y)[1].ah, FM.PickBuysLeft(x)[1].ah }, { 0, x.buys[1].ah - 2 }, "Y bought out, X 2 more")
end)

H.test("freeze: one the AH can no longer serve keeps its plan, with a red note in its steps and tooltip", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    FM.FreezePick("202")
    -- only 1 unit of the material is listed now: Y buys 2
    out = NewPlan(FM, env, Rows(), 1)
    local y = PickOf(out, "202")
    H.same({ y.frozen, y.amount }, { true, 2 }, "still frozen at its 2")
    H.same(y.frozenShort, { { key = "900", left = 2, listed = 1, top = 10 * G } }, "1 of the 2 listed")
    local steps = FM.PickStepsText(y)
    H.eq(Has(steps, "|cFFFF5555 (only 1 of 2 listed at its price)|r"), true, "the red note behind its buy step: " .. steps)
    H.eq(Has(FM.FrozenShortText(y, true)[1], "The AH lists only 1 of the 2"), true, FM.FrozenShortText(y, true)[1])
end)

-- A plan of two crafts of 40 units of the material each at 25s (201 and 202 buy 80 each), at a snapshot with so many listed.
-- w.Buy(n, search): a purchase, w.Search(ladder, part): an AH search of the item now
local function Short(units, frozen)
    local FM, env = Setup()
    local w = { bought = {} }
    local function View80(n)
        return { t = env.clock - 60, Get = function(key)
            if key == "900" then return { ladder = { { 2500, n }, { 9000, 500 } }, qty = n + 500, own = 0 } end
            return { ladder = { { 16 * G, 50 } }, qty = 50, own = 0 }
        end }
    end
    local function Rows80()
        local rows = Rows()
        for _, row in ipairs(rows.crafts) do row.parts = { { key = "900", n = 40, unit = 2500, src = "ah" } } end
        return rows
    end
    FM.BoughtSince = function(key, since)
        local n = 0
        for _, b in ipairs(key == "900" and w.bought or {}) do if b.t >= since then n = n + b.n end end
        return n
    end
    FM.ItemBoughtSince = function() return 0 end
    FM.SnipeInFlight = function() return w.flight or 0 end
    FM.ListingsOld = function() return w.old end
    FM.live, FM.livePartial, FM.liveMin = {}, {}, {}
    NewPlan(FM, env, Rows80(), View80(100000))
    for _, key in ipairs(frozen) do
        env.clock = env.clock + 1
        H.eq(FM.FreezePick(key), true, "frozen")
    end
    env.clock = env.clock + 600
    NewPlan(FM, env, Rows80(), View80(units))
    env.clock = env.clock + 60
    function w.Buy(n) w.bought[#w.bought + 1] = { t = env.clock, n = n } end
    function w.Search(ladder, upTo)
        FM[upTo and "livePartial" or "live"]["900"] = { t = env.clock, sent = 1, kind = "c", ladder = ladder, upTo = upTo }
    end
    -- the note as "listed of left", in the row and in the tooltip; nil: none
    function w.Note(key)
        local p = PickOf(FM.trade, key)
        local row = Plain(FM.PickStepsText(p)):match("%(only (%d+ of %d+) listed at its price%)")
        local tip = FM.FrozenShortText(p, true)
        tip = tip and tip[1]:match("^The AH lists only (%d+ of) the ") .. " " .. tip[1]:match(" of the (%d+) ")
        H.eq(tip, row, "the row and the tooltip say the same")
        H.eq(row and tonumber(row:match("%d+$")), row and FM.PickBuysOf(p, "900"), "what is left is Buying's number")
        return row
    end
    return w, FM, env
end

H.test("freeze: the red note counts what is left to buy now, your purchases off the listings too (FRV-1210)", function()
    local w, FM, env = Short(68, { "202" })
    H.eq(w.Note("202"), "68 of 80", "as of the plan")
    w.Buy(40)
    H.eq(w.Note("202"), "28 of 40", "40 bought: 40 left, 28 of the 68 listed, 12 missing")
    -- the plan as a /reload takes it over
    for i, p in ipairs(FM.trade.picks) do FM.trade.picks[i] = FM.FrozenCopy(p) end
    H.eq(w.Note("202"), "28 of 40", "after a /reload")
    -- a purchase the sniper confirmed and the server has not answered yet
    w.flight = 8
    H.eq(w.Note("202"), "20 of 32", "8 more on their way")
    w.flight = nil
    env.clock = env.clock + 60
    w.Buy(40)
    H.eq(w.Note("202"), nil, "all bought: no note, without a new plan")
    H.eq(Has(Plain(FM.PickStepsText(PickOf(FM.trade, "202"))), "bought the materials"), true, "its step says so")
end)

H.test("freeze: a newer AH search tells the red note what is listed now (FRV-1210)", function()
    local w, _, env = Short(68, { "202" })
    w.Buy(10)
    env.clock = env.clock + 60
    w.Search({ { 2500, 30 }, { 9000, 500 } })
    H.eq(w.Note("202"), "30 of 70", "the search knows the purchase before it")
    w.Buy(5) -- in the same second, after the search went out
    w.old = "purchase"
    H.eq(w.Note("202"), "25 of 65", "one after it is off its listings")
    w.Search({ { 2500, 25 } }) -- the list asked for right after the purchase, in that second too
    w.old = nil
    H.eq(w.Note("202"), "25 of 65", "and counts once")
    env.clock = env.clock + 60
    w.Search({ { 2400, 20 }, { 2500, 45 } })
    H.eq(w.Note("202"), nil, "enough listed again")
    env.clock = env.clock + 60
    w.Search({})
    H.eq(w.Note("202"), "0 of 65", "none at all")
    -- the first part of a longer answer: all under its dearest price, at least so many above
    env.clock = env.clock + 60
    w.Search({ { 2000, 7 }, { 2500, 3 } }, 2500)
    H.eq(w.Note("202"), "10 of 65", "at least 10")
    w.Search({ { 2000, 7 }, { 2600, 3 } }, 2600)
    H.eq(w.Note("202"), "7 of 65", "all at its price are known")
end)

H.test("freeze: of two frozen picks short of one material the first has the listings first, also as they are bought (FRV-1210)", function()
    local w = Short(100, { "201", "202" })
    H.same({ w.Note("201"), w.Note("202") }, { nil, "20 of 80" }, "80 are the first one's")
    w.Buy(50) -- the first one's
    H.same({ w.Note("201"), w.Note("202") }, { nil, "20 of 80" }, "its purchase changes nothing for the second")
    w.Buy(40)
    H.same({ w.Note("201"), w.Note("202") }, { nil, "10 of 70" }, "30 for the first, 10 for the second")
end)

H.test("freeze: Remove from Picks and Edit pick... wait until you unfreeze it, Ignore ends it", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    FM.FreezePick("202")
    local y = PickOf(out, "202")
    local why = "its plan is frozen, unfreeze it first"
    H.same({ FM.RemoveSetPick("202") }, { false, why }, "Remove from Picks")
    H.same({ FM.AddSetPick("202", "craft", 3) }, { false, why }, "Add item to Picks... / Edit pick...")
    H.same({ FM.AmountAsked(y, "5") }, { "set", 5 }, "its Amount takes a number: its new target (FRV-626)")
    -- a number you set before it was frozen applies again once you unfreeze it, not while it is frozen
    FM.SaveSetPick("202", { n = 5, from = "craft", pos = 2, since = env.clock, at = env.clock })
    out = NewPlan(FM, env, Rows())
    H.same({ PickOf(out, "202").frozen, PickOf(out, "202").amount }, { true, 2 }, "frozen: its 2, not your 5")
    -- Ignore ends it
    FM.IsExcluded = function(key) return key == "202" end
    out = NewPlan(FM, env, Rows())
    H.same({ FM.FrozenPickEntry("202"), PickOf(out, "202") }, { nil, nil }, "ignored: gone")
end)

H.test("freeze: the plan log marks it e and the picks planned around it r", function()
    local FM, env, r = Setup()
    NewPlan(FM, env, Rows())
    FM.FreezePick("202")
    FM.GetSettings().tableInvestAmount = 50 * G
    NewPlan(FM, env, Rows())
    local marks = {}
    for i = #r.plans - 2, #r.plans do marks[#marks + 1] = PlanField(r.plans[i], 10) end
    H.same(marks, { "r", "e", "r" }, "Y yours, X and Z planned around it")
end)

H.test("freeze: its status reads the price of a scan newer than the one it was frozen with", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    FM.FreezePick("201")
    local x = PickOf(out, "201")
    local seen
    local status = FM.PickStatus
    FM.PickStatus = function(p, sellNow, rule)
        seen = sellNow
        return status(p, sellNow, rule)
    end
    FM.TablePickStatus(x)
    H.eq(seen, nil, "the scan it was frozen with: its own numbers")
    -- a newer scan with a new plan (its pickT the new scan's): X lists at 9g now
    FM.trade = { t = out.t + 600, pickT = out.t + 600, picks = out.picks, pickProfit = out.pickProfit,
        crafts = { Craft("201", 9 * G), Craft("202", 155000), Craft("203", 15 * G) } }
    H.eq(FM.TablePickStatus(x), "loss", "9g: not profitable as of now")
    H.eq(seen, 9 * G, "read at the newer scan's price")
end)

H.test("freeze: a frozen flip counts what you bought of it since its scan, so it is not short once bought", function()
    local FM, env = Setup()
    -- a flip pick as a plan shows it: 5 units of item 300 up to 60s, from a scan a minute ago
    local flip = { key = "300", kind = "flip", frozen = true, seenAt = env.clock - 60, invest = 5 * 6000,
        buys = { { key = "300", ah = 5, top = 6000 } }, purchases = { { key = "300", ah = 5, top = 6000, vendor = 0 } } }
    local bought = 0
    FM.BoughtSince = function(key, since) return (key == "300" and since <= env.clock) and bought or 0 end
    H.eq(FM.PickBuysLeft(flip)[1].ah, 5, "nothing bought yet: 5")
    bought = 5
    H.eq(FM.PickBuysLeft(flip)[1].ah, 0, "bought: none left")
    FM.FrozenNeeds({ flip })
    H.same({ flip.frozenNeed, flip.frozenLeft[1].ah }, { 0, 0 }, "its gold spent, nothing left to buy")
    -- not frozen: a flip of the plan shown has no progress, as before
    flip.frozen = nil
    H.eq(FM.PickBuysLeft(flip)[1].ah, 5, "the plan's flip keeps its units")
end)

-- Purchases of the material (item 900) at times: FM.BoughtSince over them
local function Buys(FM, list)
    FM.BoughtSince = function(key, since)
        local n = 0
        for _, b in ipairs(list) do
            if key == "900" and b[1] >= since then n = n + b[2] end
        end
        return n
    end
end

H.test("freeze: the purchases its plan gave the picks stay theirs when you freeze one (review round 1 of PR 164)", function()
    local FM, env = Setup()
    local t0 = env.clock
    local out = NewPlan(FM, env, Rows())
    local x, y = PickOf(out, "201"), PickOf(out, "202")
    -- 2 bought after the plan: X's, pick #1 (both buy 2)
    local buys = { { t0 + 60, 2 } }
    Buys(FM, buys)
    local xSteps, ySteps = Plain(FM.PickStepsText(x)), Plain(FM.PickStepsText(y))
    H.same({ FM.PickBuysLeft(x)[1].ah, FM.PickBuysLeft(y)[1].ah }, { 0, 2 }, "X bought out, Y buys its 2")
    env.clock = t0 + 120
    FM.FreezePick("202")
    H.same({ FM.PickBuysLeft(x)[1].ah, FM.PickBuysLeft(y)[1].ah }, { 0, 2 }, "frozen: still X's, Y buys its 2")
    H.same({ Plain(FM.PickStepsText(x)), (Plain(FM.PickStepsText(y)):gsub("^Frozen: ", ""):lower()) }, { xSteps, ySteps:lower() },
        "both steps lines as before")
    H.same(FM.FrozenPickEntry("202").pick.frozenBought, { ["900"] = 0 }, "saved: none of them was Y's")
    -- a new plan: Y still buys its 2 (20g); 1 bought since the freeze is Y's first
    env.clock = t0 + 600
    out = NewPlan(FM, env, Rows())
    y = PickOf(out, "202")
    H.same({ y.frozenNeed, FM.PickBuysLeft(y)[1].ah }, { 20 * G, 2 }, "its 20g and 2 units still")
    buys[2] = { t0 + 700, 1 }
    H.eq(FM.PickBuysLeft(y)[1].ah, 1, "a purchase since: Y's first")
end)

H.test("freeze: a frozen craft holds back none of your units once its crafts are made (review round 1 of PR 164)", function()
    local FM, env = Setup()
    FM.GetSettings().tablePicksHideDone = false -- a completed pick stays in the list (FRV-626)
    local held = 4
    FM.Owned = function(key) if key == "900" then return held, held, held, held end return 0, 0, 0, 0 end
    local out = NewPlan(FM, env, Rows())
    local x = PickOf(out, "201")
    local xUses = x.took.stock["900"] or 0
    H.eq(xUses > 0, true, "X uses your units: " .. Shape(out))
    FM.FreezePick("201")
    -- X's crafts made: its units used up, the rest of yours there for the others
    local crafted
    FM.CraftedSince = function(key) return key == "201" and crafted or 0 end
    local function Crafted(n) crafted, FM.R().crafts = n, { string.format("%d,201,%d,%d", env.clock, n, n) } end -- (and its line in the craft log)
    Crafted(x.target)
    held = held - xUses
    env.clock = env.clock + 600
    out = NewPlan(FM, env, Rows())
    x = PickOf(out, "201")
    local others = 0
    for _, p in ipairs(out.picks) do
        if p.key ~= "201" and p.took then others = others + (p.took.stock["900"] or 0) end
    end
    H.same({ x.frozen, x.done, others }, { true, true, held }, "X completed, takes nothing, the others use your " .. held)
    -- half made (X makes 6 of 4 of your units and 2 it buys): the 3 crafts left need 3, the 2 it buys and 1 of yours
    H.same({ x.target, xUses, x.buys[1].ah }, { 6, 4, 2 }, "X as planned")
    held = 2
    Crafted(3)
    env.clock = env.clock + 60
    out = NewPlan(FM, env, Rows())
    x = PickOf(out, "201")
    others = 0
    for _, p in ipairs(out.picks) do
        if p.key ~= "201" and p.took then others = others + (p.took.stock["900"] or 0) end
    end
    H.same({ x.frozenNeed, others }, { 20 * G, 1 }, "it still buys its 2 (20g), the others use 1 of your 2")
end)

H.test("freeze: an edit of another pick leaves a frozen one's units and purchases to it", function()
    local FM, env = Setup()
    local held = 2
    FM.Owned = function(key) if key == "900" then return held, held, held, held end return 0, 0, 0, 0 end
    local t0 = env.clock
    local out = NewPlan(FM, env, Rows())
    local function Stock()
        local n = 0
        for _, p in ipairs(out.picks) do
            if not p.frozen and p.took then n = n + (p.took.stock["900"] or 0) end
        end
        return n
    end
    FM.FreezePick("203")
    local before = Stock()
    -- 1 bought for Z after its plan (and its freeze): you hold 3 now, the plan's read had 2
    Buys(FM, { { t0 + 60, 1 } })
    held = 3
    env.clock = t0 + 120
    FM.SetPickAmount("202", 1)
    env.FlushTimers()
    out = FM.trade
    local z = PickOf(out, "203")
    H.same({ z.frozen, Stock() }, { true, before }, "the others keep your 2 units: " .. Shape(out))
    H.eq(FM.PickBuysLeft(z)[1].ah, z.buys[1].ah - 1, "its steps count the purchase")
end)

H.test("freeze: after Unfreeze in a plan held, a purchase counts once (review round 1 of PR 164)", function()
    local FM, env = Setup()
    FM.GetSettings().tablePicksLock = true -- Auto-refresh off
    local t0 = env.clock
    NewPlan(FM, env, Rows())
    FM.FreezePick("202")
    env.clock = t0 + 600
    local out = NewPlan(FM, env, Rows())
    FM.UnfreezePick("202") -- the plan held: no new plan
    local y, x = PickOf(out, "202"), PickOf(out, "201")
    H.same({ y.frozen, y.planAt ~= x.planAt }, { nil, true }, "Y back with its older plan time")
    Buys(FM, { { t0 + 660, 2 } })
    H.same({ FM.PickBuysLeft(y)[1].ah, FM.PickBuysLeft(x)[1].ah }, { 0, x.buys[1].ah }, "Y's (its plan is older), not X's too")
end)

H.test("freeze: a carried craft holds back all this plan's crafts need, its crafts before the plan aside (review round 2 of PR 164)", function()
    for _, own in ipairs({ 6, 0 }) do
        local FM, env = Setup()
        FM.Owned = function(key) if key == "900" then return own, own, own, own end return 0, 0, 0, 0 end
        -- X carried from an older plan: target 12, 6 of them crafted before this plan
        FM.CraftedSince = function(key) return key == "201" and 6 or 0 end
        local out = NewPlan(FM, env, Rows(), nil, { ["201"] = { target = 12, since = env.clock - 3600, held = 0 } })
        local x = PickOf(out, "201")
        -- (its target: the 6 crafted and what it makes of the rest now, FRV-890)
        H.same({ x.target, x.base, x.made >= 1 }, { 6 + x.made, 6, true }, own .. " held: X makes of the 6 left what this plan gives it")
        H.eq(x.made, own == 6 and 6 or 2, own .. " held: of the 6 left")
        local uses, buys = x.took.stock["900"] or 0, (x.buys or {})[1] and x.buys[1].ah or 0
        H.eq(uses + buys, x.made, "its crafts' material")
        FM.FreezePick("201")
        env.clock = env.clock + 600
        out = NewPlan(FM, env, Rows())
        x = PickOf(out, "201")
        local others = 0
        for _, p in ipairs(out.picks) do
            if p.key ~= "201" and p.took then others = others + (p.took.stock["900"] or 0) end
        end
        H.same({ x.frozen, x.frozenNeed, others }, { true, buys * 10 * G, own - uses },
            own .. " held: it keeps all of yours it uses and needs its whole " .. buys .. " units' gold")
    end
end)

-- FRV-890: picks frozen or accepted before 1.226 from a plan that made fewer than their old target ("make 54" with the
-- materials of 19) kept that number. The one-time repair gives them what their plan makes
H.test("freeze: a pick frozen with more to make than its plan's materials is mended once (FRV-890)", function()
    local FM = Setup()
    local r = FM.R()
    H.eq(r.targetsRepair, FM.TARGETS_REPAIR, "a new bucket is marked")
    local function Entry(pick)
        return { pos = 1, at = 1, pick = pick }
    end
    local function Old()
        return {
            Ada = {
                short = Entry({ key = "short", kind = "craft", target = 54, made = 19, base = 0, amount = 19, since = 5 }),
                carried = Entry({ key = "carried", kind = "craft", target = 51, made = 6, base = 20, amount = 6, since = 5 }),
                whole = Entry({ key = "whole", kind = "craft", target = 51, made = 31, base = 20, amount = 31, since = 5 }),
                pairs = Entry({ key = "pairs", kind = "craft", target = 5, made = 6, base = 0, amount = 6, since = 5 }), -- whole crafts of 2
                yours = Entry({ key = "yours", kind = "craft", target = 40, made = 10, base = 0, amount = 40, amountSet = true, since = 5 }),
                flip = Entry({ key = "flip", kind = "flip", amount = 5 }),
            },
            Bob = {
                none = Entry({ key = "none", kind = "stock", target = 7, made = 0, base = 0, amount = 4, since = 5, makeStep = 1,
                    steps = { "make", "list your 4 at 1g for 8h" }, reasons = { { "h", "One listing", "listing" }, { "p", "Make" }, { "l", "Deposit", "1s" } } }),
                broken = "x",
            },
        }
    end
    r.frozenPicks, r.targetsRepair = Old(), nil
    H.eq(FM.RepairFrozenTargets(r), 3, "three of them changed")
    local ada, bob = r.frozenPicks.Ada, r.frozenPicks.Bob
    H.same({ ada.short.pick.target, ada.carried.pick.target }, { 19, 26 }, "what the plan makes, after what was crafted before it")
    H.same({ ada.whole.pick.target, ada.pairs.pick.target, ada.yours.pick.target, ada.flip.pick.target }, { 51, 5, 40, nil },
        "a whole one, one of whole crafts, your number and a flip stay")
    H.same(bob.none.pick, { key = "none", kind = "stock", made = 0, amount = 4, steps = { "list your 4 at 1g for 8h" },
        reasons = { { "h", "One listing", "listing" }, { "l", "Deposit", "1s" } } }, "one that makes none: a plain Stock pick")
    H.eq(r.targetsRepair, FM.TARGETS_REPAIR, "marked")
    r.frozenPicks = Old()
    H.eq(FM.RepairFrozenTargets(r), 0, "once per bucket")
    H.same(r.frozenPicks, Old(), "nothing changes")
end)

---------------------------------------------------------------- your units of a pick frozen out of scope (FRV-888)

local HIDE, THREAD, BUCKLE = "900", "901", "301" -- a material you hold some of, one the AH has at 1g, one of a vendor at 1g

-- A learned craft of one hide and one thread, X and Y: X takes your hides, so Y, judged on its own with the same ones, is out
-- of scope
local function HideCraft(key, sell)
    local row = Craft(key, sell)
    row.cost, row.profit = 11 * G, sell * 0.95 - 11 * G
    row.parts = { { key = HIDE, n = 1, unit = 10 * G, src = "ah" }, { key = THREAD, n = 1, unit = 1 * G, src = "ah" } }
    return row
end
local function HideRows() return { crafts = { HideCraft("201", 30 * G), HideCraft("202", 29 * G) } } end

-- picks: the plan's picks, held: what you hold (4 hides), hides: those on the AH at 10g. Returns also a new plan of rows
local function HideSetup(picks, held, hides)
    local FM, env = Setup()
    held = held or { [HIDE] = 4 }
    FM.Owned = function(key) local n = held[key] or 0 return n, n, n, n end
    FM.VendorUnit = function(key) return key == BUCKLE and 1 * G or nil end
    FM.R().items[BUCKLE] = { d = Records(27) }
    FM.GetSettings().tableInvestPicks = picks
    local view = { Get = function(key)
        if key == HIDE then return hides and { ladder = { { 10 * G, hides } }, qty = hides, own = 0 } or nil end
        if key == THREAD then return { ladder = { { 1 * G, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 30 * G, 50 } }, qty = 50, own = 0 }
    end }
    return FM, env, function(rows, later)
        env.clock = env.clock + (later or 0)
        return NewPlan(FM, env, rows, view)
    end
end

-- Your units of an item each pick of the plan counts on as material: "201 1, 202 4"
local function Uses(out, key)
    local parts = {}
    for _, p in ipairs(out.picks) do
        local n = not p.extra and p.took and p.took.stock[key] or 0
        if n > 0 then parts[#parts + 1] = p.key .. " " .. n end
    end
    return table.concat(parts, ", ")
end

H.test("freeze: your units a pick frozen or accepted out of scope uses are its own in the next plans (FRV-888)", function()
    for _, act in ipairs({ "FreezePick", "AcceptPick" }) do
        local FM, env, Plan = HideSetup(2)
        local out = Plan(HideRows())
        H.eq(Shape(out), "201 4, x202 4", act .. ": X makes 4 of your 4 hides, Y is judged with the same ones")
        H.same({ FM[act]("202") }, { true }, act .. ": Y")
        env.FlushTimers()
        H.eq(Shape(FM.trade), "201 4, f202 4", act .. ": Y joined the plan shown, X stays until the next one")
        out = Plan(HideRows(), 600)
        H.same({ PickOf(out, "202").frozen, PickOf(out, "202").amount, Uses(out, HIDE) }, { true, 4, "202 4" },
            act .. ": the hides are Y's alone, " .. Shape(out))
        -- unfrozen it is shown with them until the next plan, which hands them out anew
        FM.UnfreezePick("202")
        H.eq(Uses(FM.trade, HIDE), "202 4", act .. ": unfrozen, as shown")
        out = Plan(HideRows(), 600)
        H.eq(Uses(out, HIDE), "201 4", act .. ": X's again, " .. Shape(out))
    end
end)

-- X is made of one buckle, a vendor sells buckles; you hold 3, which a vendor flip of buckles would list with its new ones
H.test("freeze: so are the units of its own item it lists, also once a purchase accepts it (FRV-888)", function()
    for _, act in ipairs({ "FreezePick", "PickVendorBought" }) do
        local FM, env, Plan = HideSetup(1, { [BUCKLE] = 3 })
        local function BuckleRows()
            local x = Craft("201", 80 * G)
            x.cost, x.profit = 1 * G, 80 * G * 0.95 - 1 * G
            x.parts = { { key = BUCKLE, n = 1, unit = 1 * G, src = "vendor" } }
            return { crafts = { x }, vendor = { { key = BUCKLE, sell = 2 * G, vendorUnit = 1 * G, offer = { where = "Vendor, Zone" },
                qty = 50, own = 0, sold12 = 200 } } }
        end
        local out = Plan(BuckleRows())
        H.same({ PickOf(out, BUCKLE).extra, PickOf(out, BUCKLE).held, Uses(out, BUCKLE) }, { true, 3, "201 3" },
            act .. ": X takes your 3, the vendor flip out of scope lists the same ones, " .. Shape(out))
        FM[act](BUCKLE)
        env.FlushTimers()
        H.same({ PickOf(FM.trade, BUCKLE).frozen, PickOf(FM.trade, BUCKLE).extra }, { true, nil }, act .. ": in the plan")
        FM.GetSettings().tableInvestPicks = 2
        out = Plan(BuckleRows(), 600)
        H.same({ PickOf(out, BUCKLE).frozen, (PickOf(out, "201") or {}).extra, Uses(out, BUCKLE) }, { true, nil, "" },
            act .. ": X counts on none of them, " .. Shape(out))
    end
end)

H.test("freeze: an edit of another pick leaves your units to one frozen out of scope (FRV-888)", function()
    local FM, env, Plan = HideSetup(1, nil, 100000)
    local out = Plan(HideRows())
    H.same({ PickOf(out, "202").extra, Uses(out, HIDE) }, { true, "201 4" }, "X uses your 4 hides, Y is out of scope: " .. Shape(out))
    FM.SetPickAmount("201", PickOf(out, "201").amount) -- (yours, so it does not make room for Y, FRV-1146)
    env.FlushTimers()
    FM.FreezePick("202")
    env.FlushTimers()
    H.eq(Uses(FM.trade, HIDE), "201 4, 202 4", "both as they were shown")
    local more = PickOf(FM.trade, "201").amount + 1
    H.same({ FM.SetPickAmount("201", more) }, { true }, "X with one more")
    env.FlushTimers()
    H.same({ PickOf(FM.trade, "201").amount, Uses(FM.trade, HIDE) }, { more, "202 4" }, "X, made again, buys all its hides: " .. Shape(FM.trade))
end)
