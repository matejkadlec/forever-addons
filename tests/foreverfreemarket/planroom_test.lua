-- ForeverFreeMarket trade/calc/Light.lua "the plan keeps to its budget", ui/table/PicksRow.lua: what you do to the plan shown
-- never leaves it over its budget while a pick of the plan's own can make room (FRV-1146).
-- Rules (the maintainer's, 2026-12-26):
--   * his example: budget 98g 41s, three frozen picks, the Turtle Scale Helm (#4) set to 10, five picks of the plan's own, the
--     last one the Cured Rugged Hide for 40g 26s. While the plan needs more than its budget, its last own pick goes to "Also
--     good, but out of scope", until the rest fits; frozen, accepted and completed picks and those with your number stay
--   * the same for a pick you add, pull into the plan or give a new target
--   * a pick that made room keeps its amount and steps, its note says for what; it takes none of the plan's gold any more, and
--     the sniper buys nothing for it. Lower or reset your amount, and those that fit are back in their places
--   * red for the budget is left for your own picks alone needing more than it. It is read from the plan shown, never kept on
--     the pick: it goes once they fit
-- The random sessions (random_plans_test.lua) check the first rule after every step.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/picks/", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G, S = 10000, 100
local GLOVES, BRACERS, CLOAK, HELM, HIDE = "201", "202", "203", "204", "209"
local NAMES = { [HELM] = "Turtle Scale Helm", [HIDE] = "Cured Rugged Hide" }
-- what 10 of each cost: the maintainer's Invest column, the four picks between the helm and the hide 21g 60s in all
local INVEST = { [GLOVES] = 66000, [BRACERS] = 83800, [CLOAK] = 70800, [HELM] = 144900, ["205"] = 54000, ["206"] = 54000, ["207"] = 54000,
    ["208"] = 54000, [HIDE] = 402600 }
local ORDER = { GLOVES, BRACERS, CLOAK, HELM, "205", "206", "207", "208", HIDE }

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

-- The plan of his example as it was before he set the helm to 10: every pick at 10 but the helm at 5, budget by hand.
-- Returns FM, env, the plan, and what the sniper was told last ({ [pick] = the units it still buys, all items })
local function World(budget)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 500 * G end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.GetName = function(key) return NAMES[key] or "item " .. key end
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula, s.tableInvestPicks = false, "ppg", 9
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount = true, false, budget
    local rows, ladders = {}, {}
    for i, key in ipairs(ORDER) do
        local cost = INVEST[key] / 10
        -- (the better the higher in the list)
        local sell = math.floor(cost * (2.4 - 0.1 * i) / 0.95)
        rows[i] = { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" }, learned = true,
            sell = sell, usual = sell, cost = cost, profit = sell * 0.95 - cost, qty = 50, own = 0, sold12 = 200,
            parts = { { key = "9" .. key, n = 1, unit = cost, src = "ah" } } }
        ladders["9" .. key], ladders[key] = { { cost, 100000 } }, { { sell + 1, 50 } }
        FM.R().items[key] = { d = Records(8) }
    end
    local view = { Get = function(key) return ladders[key] and { ladder = ladders[key], qty = 50, own = 0 } or nil end }
    local out, ready = { crafts = rows }, false
    local set = {} -- (planned by numbers, taken off below: as the plan's own, 10 hides for 40g would take a longer market)
    for i, key in ipairs(ORDER) do
        set[i] = { key = key, from = "craft", n = key == HELM and 5 or 10, pos = i, since = env.clock, at = env.clock, held = 0, held0 = 0, got = 0 }
    end
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, set = set }, function() ready = true end)
    env.FlushTimers()
    H.eq(ready, true, "the plan is there")
    out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
    FM.R().last, FM.trade, FM.sources = { t = env.clock, fp = {} }, out, { profs = {} }
    for _, p in ipairs(out.picks) do p.amountSet, p.amountWant, p.planInvest, p.planAmount = nil, nil, nil, nil end
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, _, extra, place, pin, still) return replan(edited, view, extra, place, pin, still) end
    FM.PicksNow = function(trade) return picksNow(trade, view) end
    local told = {}
    FM.SnipeFollowPlan = function(picks)
        for _, p in ipairs(picks) do
            local n = 0
            for _, b in ipairs(p.buys) do n = n + b.ah end
            told[p.key] = n
        end
    end
    return FM, env, out, told
end

local function PickOf(FM, key)
    for _, p in ipairs(FM.trade.picks) do if p.key == key then return p end end
end

-- "f201 10, s204 10, x209 10": frozen, your number, out of scope
local function Shape(FM)
    local parts = {}
    for _, p in ipairs(FM.trade.picks) do
        parts[#parts + 1] = (p.extra and "x" or "") .. (p.frozen and "f" or "") .. (p.amountSet and "s" or "") .. p.key .. " " .. tostring(p.amount)
    end
    return table.concat(parts, ", ")
end

local function Heading(FM)
    FM.TableSelectTab("picks")
    local row = FM.TableUI.BuildRows(FM.TableUI.TAB_BY_ID.picks)[1]
    return row.sectionText or FM.TableUI.SECTION_TEXT[row.section]
end

local function Set(FM, env, key, n)
    H.same({ FM.SetPickAmount(key, n) }, { true }, key .. " set to " .. tostring(n))
    env.FlushTimers()
end

local PLAN = "f201 10, f202 10, f203 10, 204 5, 205 10, 206 10, 207 10, 208 10, 209 10"
-- The plan with its first three picks frozen
local function His(budget)
    local FM, env, out, told = World(budget)
    H.eq(Shape(FM), PLAN:gsub("f", ""), "the plan")
    for _, key in ipairs({ GLOVES, BRACERS, CLOAK }) do H.eq((FM.FreezePick(key)), true, "frozen") end
    env.FlushTimers()
    H.eq(Shape(FM), PLAN, "three frozen")
    return FM, env, out, told
end

H.test("room: his example, the helm set to 10 with 98g 41s fits to the copper, nothing moves and nothing is red", function()
    local FM, env, out = His(98 * G + 41 * S)
    Set(FM, env, HELM, 10)
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 10, 205 10, 206 10, 207 10, 208 10, 209 10", "all in the plan")
    H.eq(out.pickNeed, 98 * G + 41 * S, "all of the budget")
    H.same({ FM.AmountShown(PickOf(FM, HELM)) }, { 10, "set" }, "light blue")
    H.same({ Heading(FM), FM.PlanWaits() }, { "Plan, fitting parameters", nil }, "it fits, nothing waits")
    -- a plan of an earlier version kept the red on the pick
    PickOf(FM, HELM).overBudget = true
    H.same({ FM.AmountShown(PickOf(FM, HELM)) }, { 10, "set" }, "the old mark says nothing")
    H.eq(FM.AmountCell(PickOf(FM, HELM)):find("FF5555", 1, true), nil, "no red number")
end)

H.test("room: over the budget the plan's last own picks go out of scope until the rest fits, lowered they are back", function()
    local FM, env, out, told = His(95 * G)
    H.eq(out.pickNeed, 98 * G + 41 * S - 5 * 14490, "as planned: 91g 16s 50c")
    local hide = PickOf(FM, HIDE)
    local steps, expected = table.concat(hide.steps, ">"), out.pickExpected
    Set(FM, env, HELM, 10)
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 10, 205 10, 206 10, 207 10, 208 10, x209 10", "the hide made room")
    H.same({ out.pickNeed, out.pickPlan }, { 98 * G + 41 * S - INVEST[HIDE], 8 }, "needs and the number of picks follow at once")
    H.same({ PickOf(FM, HIDE).amount, PickOf(FM, HIDE).invest, table.concat(PickOf(FM, HIDE).steps, ">") }, { 10, INVEST[HIDE], steps }, "as it was")
    H.eq(PickOf(FM, HIDE).reasons[1][2], "Not in the plan: made room for your 10 Turtle Scale Helm.", "why")
    H.same({ told[HIDE], told["205"], told[HELM] }, { 0, 10, 10 }, "the sniper buys nothing for it, the others' units as before")
    H.same({ FM.AmountShown(PickOf(FM, HELM)) }, { 10, "set" }, "the helm is light blue")
    H.same({ Heading(FM), FM.PlanOverBudget(out) }, { "Plan, fitting parameters", false }, "and the plan fits")
    H.eq(FM.PlanWaits(), "the gold of a pick that made room is free", "the gold left waits for the next plan")
    H.eq(FM.TablePickSummary():find("8 picks|cFFAAAAAA (1 made room for yours)|r", 1, true) ~= nil
        or FM.TablePickSummary():find("(1 made room for yours)", 1, true) ~= nil, true, "the summary: " .. FM.TablePickSummary())
    -- frozen it stays light blue (it was red before and after, FRV-1146)
    H.eq((FM.FreezePick(HELM)), true, "the helm frozen")
    H.same({ FM.AmountShown(PickOf(FM, HELM)) }, { 10, "set" }, "still light blue")
    H.eq((FM.UnfreezePick(HELM)), true, "and unfrozen")
    -- far more: two of the small ones go too, from the bottom up, in their order before the one that went first
    Set(FM, env, HELM, 40)
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 40, 205 10, 206 10, x207 10, x208 10, x209 10", "from the bottom up")
    H.eq(out.pickNeed <= 95 * G, true, "it fits: " .. out.pickNeed)
    for _, key in ipairs({ "207", "208", HIDE }) do
        H.eq(PickOf(FM, key).reasons[1][2], "Not in the plan: made room for your 40 Turtle Scale Helm.", key .. ": your number now")
        H.eq(PickOf(FM, key).outNotes, 1, "said once")
    end
    -- lowered a little the small ones fit again, the hide does not
    Set(FM, env, HELM, 20)
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 20, 205 10, 206 10, 207 10, 208 10, x209 10", "those that fit are back in their places")
    Set(FM, env, HELM, 5)
    H.eq(Shape(FM), PLAN:gsub("204", "s204"), "the old number: all back, the same amounts and order")
    H.same({ out.pickNeed, FM.PlanWaits() }, { 98 * G + 41 * S - 5 * 14490, nil }, "as planned, nothing waits")
    H.eq(math.abs(out.pickExpected - expected) < 1, true, "Expected as before")
    H.same({ PickOf(FM, HIDE).madeRoom, PickOf(FM, HIDE).outNotes, PickOf(FM, HIDE).extra }, {}, "no mark is left")
    H.eq(PickOf(FM, HIDE).reasons[1][2]:find("Not in the plan", 1, true), nil, "nor the note")
    H.eq(told[HIDE], 10, "the sniper follows it again")
    -- the same by Reset amount
    Set(FM, env, HELM, 10)
    H.eq(PickOf(FM, HIDE).extra, true, "out again")
    Set(FM, env, HELM, nil)
    H.eq(Shape(FM), PLAN:gsub("204 5", "204 7"), "Reset amount: the plan's own number (a share of the budget makes 7), the hide is back")
end)

H.test("room: your own picks alone over the budget are red and stay, light blue again once they fit", function()
    local FM, env, out = His(95 * G)
    Set(FM, env, HELM, 60) -- 86g 94s beside the 22g 6s of the frozen ones
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 60, x205 10, x206 10, x207 10, x208 10, x209 10", "none of the plan's own is left")
    H.same({ FM.AmountShown(PickOf(FM, HELM)) }, { 60, "over" }, "red")
    H.same({ Heading(FM), FM.PlanWaits() }, { "Plan, over your budget", "the picks need more than the budget" }, "and said")
    H.eq(FM.TablePickSummary():find(" over budget", 1, true) ~= nil, true, "in the summary too")
    H.same({ FM.PlanOverGold(out) }, { false }, "over the budget only, the 500g are enough (FRV-1245)")
    Set(FM, env, HELM, 50) -- 72g 45s
    H.same({ FM.AmountShown(PickOf(FM, HELM)) }, { 50, "set" }, "it fits, without Refresh")
    H.eq(Heading(FM), "Plan, fitting parameters", "the heading")
    H.eq(FM.PlanWaits(), "the gold of a pick that made room is free", "what waits now")
end)

H.test("room: a new target of a frozen pick, a pick pulled in and one added make the plan's own go too", function()
    local FM, env, out = His(95 * G)
    -- a new target: 10 more gloves for 6g 60s
    H.same({ FM.SetPickAmount(GLOVES, 20) }, { true }, "a new target")
    env.FlushTimers()
    H.eq(Shape(FM), "fs201 20, f202 10, f203 10, 204 5, 205 10, 206 10, 207 10, 208 10, x209 10", "the hide made room")
    H.eq(PickOf(FM, HIDE).reasons[1][2], "Not in the plan: made room for your 20 item 201.", "for the gloves")
    H.same({ FM.AmountShown(PickOf(FM, GLOVES)) }, { 20, "set" }, "light blue")
    -- pulled in: the hide itself, frozen: the others make room for it, its note is gone
    H.eq((FM.FreezePick(HIDE)), true, "pulled in")
    env.FlushTimers()
    H.eq(Shape(FM), "fs201 20, f202 10, f203 10, 204 5, 205 10, 206 10, 207 10, f209 10, x208 10", "the last own one made room")
    H.same({ PickOf(FM, HIDE).madeRoom, PickOf(FM, HIDE).outNotes }, {}, "the hide has no mark")
    H.eq(PickOf(FM, HIDE).reasons[1][2]:find("Not in the plan", 1, true), nil, "nor the note")
    H.eq(out.pickNeed <= 95 * G, true, "it fits: " .. out.pickNeed)
    -- added: 30 more of an item that is no pick now, as the plan's first, and removed again
    FM, env, out = His(95 * G)
    H.eq((FM.RemoveSetPick(HELM)), false, "(the plan's own is not removed)")
    H.eq((FM.AddSetPick(HELM, "craft", 10, nil, 0)), true, "added")
    env.FlushTimers()
    H.eq(Shape(FM), "s204 10, f201 10, f202 10, f203 10, 205 10, 206 10, 207 10, 208 10, x209 10", "first, the hide made room")
    H.eq((FM.RemoveSetPick(HELM)), true, "removed")
    env.FlushTimers()
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, 205 10, 206 10, 207 10, 208 10, 209 10", "the hide is back")
    H.eq(FM.PlanWaits(), "the gold of a pick that left is free", "what waits is what the removed one left")
end)

H.test("room: what you bought since the plan changes nothing about it, your number on one that made room keeps it out", function()
    local FM, env, out = His(95 * G)
    Set(FM, env, HELM, 10)
    H.eq(PickOf(FM, HIDE).extra, true, "the hide made room")
    -- the gloves' materials are bought: the budget and what the picks need stay as of the plan
    env.clock = env.clock + 60
    FM.LogPurchase("9" .. GLOVES, 10, INVEST[GLOVES])
    FM.Owned = function(key) local n = key == "9" .. GLOVES and 10 or 0 return n, n, n, n end
    env.FlushTimers()
    Set(FM, env, HELM, 8) -- 95g 51s with the hide
    H.eq(PickOf(FM, HIDE).extra, true, "3 more helms than planned: no room")
    Set(FM, env, HELM, 7) -- 94g 6s
    H.same({ PickOf(FM, HIDE).extra, out.pickNeed }, { nil, 98 * G + 41 * S - 3 * 14490 }, "2 more: it fits and is back")
    -- your number on one that made room: outside the plan's gold, also with room
    Set(FM, env, HELM, 10)
    Set(FM, env, HIDE, 3)
    H.same({ PickOf(FM, HIDE).extra, PickOf(FM, HIDE).reasons[1][2] }, { true, FM.PICK_AMOUNT_OUT }, "your number, out of scope")
    Set(FM, env, HELM, 5)
    H.same({ PickOf(FM, HIDE).extra, PickOf(FM, HIDE).amount }, { true, 3 }, "it stays there with your number")
    -- your number taken back: it is one that made room again, said once, and comes back with the next room
    Set(FM, env, HELM, 10)
    Set(FM, env, HIDE, nil)
    local hide = PickOf(FM, HIDE)
    H.same({ hide.extra, hide.amountSet, hide.reasons[1][2] }, { true, nil, "Not in the plan: made room for your 10 Turtle Scale Helm." }, "as before your number")
    H.eq(tostring(hide.reasons[2] and hide.reasons[2][2]):find("made room", 1, true), nil, "said once")
    Set(FM, env, HELM, 5)
    H.same({ PickOf(FM, HIDE).extra, PickOf(FM, HIDE).madeRoom }, {}, "back in the plan")
    H.eq(out.pickNeed <= 95 * G + 1, true, "within the budget")
end)

H.test("room: the sniper buys for one that made room only once you send it yourself, and no more once it is back out", function()
    local FM, env, _, told = His(95 * G)
    Set(FM, env, HELM, 10)
    H.eq(told[HIDE], 0, "nothing for it")
    FM.PickSniped(HIDE) -- (what Add plan to sniper calls, scan/sniper/List.lua)
    Set(FM, env, HELM, 11)
    H.same({ PickOf(FM, HIDE).extra, told[HIDE] }, { true, 10 }, "sent by you: its units, also after the next edit")
    Set(FM, env, HELM, 5)
    Set(FM, env, HELM, 10)
    H.same({ PickOf(FM, HIDE).extra, told[HIDE] }, { true, 0 }, "in the plan and out again: nothing until you send it again")
end)

H.test("room: one that made room and that you act on while a plan is made is yours, in the plan once that is done", function()
    local FM, env, out, told = His(95 * G)
    -- (the pass keeps the plan shown: the first opening after a login)
    local function While(fn)
        local busy = FM.TradeBusy
        FM.TradeBusy = function() return true end
        fn()
        FM.TradeBusy = busy
        FM.PicksSettle(true)
        env.FlushTimers()
    end
    Set(FM, env, HELM, 10)
    While(function()
        H.eq((FM.AcceptPick(HIDE)), true, "accepted")
        H.same({ PickOf(FM, HIDE).frozen, PickOf(FM, HIDE).extra }, { true, true }, "it stays where it is shown until the pass is done")
    end)
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 10, 205 10, 206 10, 207 10, f209 10, x208 10", "in the plan, the last own one made room for it")
    H.same({ PickOf(FM, HIDE).madeRoom, PickOf(FM, HIDE).outNotes }, {}, "no mark is left")
    H.eq(tostring(PickOf(FM, HIDE).reasons[1] and PickOf(FM, HIDE).reasons[1][2]):find("Not in the plan", 1, true), nil, "nor the note")
    H.eq(out.pickNeed, 98 * G + 41 * S - 54000, "its gold is the plan's")
    H.same({ told[HIDE], told["208"] }, { 10, 0 }, "the sniper buys for it, not for the one that made room")
    -- one of three that made room: the others keep their order and come back to their places
    FM, env, out = His(95 * G)
    Set(FM, env, HELM, 40)
    While(function() H.eq((FM.AcceptPick("207")), true, "accepted") end)
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 40, 205 10, f207 10, x206 10, x208 10, x209 10", "207 is in, 206 made room")
    Set(FM, env, HELM, 5)
    H.eq(Shape(FM), "f201 10, f202 10, f203 10, s204 5, 205 10, 206 10, f207 10, 208 10, 209 10", "each back in its place")
    H.eq(out.pickNeed, 98 * G + 41 * S - 5 * 14490, "as planned")
end)

H.test("room: one you unfreeze makes room when your picks alone need more than the budget; an AH search moves none", function()
    local FM, env, out = His(95 * G)
    Set(FM, env, HELM, 60)
    H.eq(FM.PlanOverBudget(out), true, "over it")
    H.eq((FM.UnfreezePick(CLOAK)), true, "the cloak is the plan's own again")
    H.eq(Shape(FM), "f201 10, f202 10, s204 60, x203 10, x205 10, x206 10, x207 10, x208 10, x209 10", "so it makes room")
    -- a change that is not yours (a flip that an AH search gives more units, FRV-1124) waits for the next plan
    FM, env, out = His(95 * G)
    FM.SaveSetPick(HELM, { n = 10, from = "craft", pos = 4, since = env.clock, at = env.clock, held = 0, held0 = 0, got = 0 })
    H.eq((FM.ReplanPicks(HELM, nil, nil, nil, nil, true)), true, "made again")
    H.eq(PickOf(FM, HIDE).extra, nil, "no pick makes room")
    H.eq(FM.PlanWaits(), "a pick needs more gold at the AH's prices now", "the next plan evens it out")
end)
