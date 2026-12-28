-- ForeverFreeMarket trade/PickCut.lua: the amount of a craft pick follows what can be made (FRV-1211), on the maintainer's case of
-- tests/lib/pickworld.lua, 10 Barbaric Bracers. Rules:
--   * a material that costs more than its "up to" price while the pick as a whole still meets the Profit setting: the amount
--     stays, the price rises. The setting is checked to the copper
--   * else the largest number that pays: "0/10" becomes "0/7", and Invest, Expected, Buying, the sniper, the steps and the craft
--     queue are those of a pick of 7. The row says "Heavy Hide for 7 only", the tooltip why and "Changed from 10 to 7."
--   * never under what is made and what can be made of what it holds; nothing more to get: the amount stays, "no Heavy Hide"
--   * up again, to the number of its plan and no further, once enough is listed; not on a pick that is done
--   * a number you typed stays, with the warning alone
--   * nothing changes while a purchase waits for the server
--   * accepted and frozen or not, over a new plan and a /reload; what it holds beyond its crafts is free for the other picks

local H = require("harness")
local W = require("pickworld")

local G = 10000
local HIDE, SALT, CURED, LEATHER, BRACERS, OTHER = W.HIDE, W.SALT, W.CURED, W.LEATHER, W.BRACERS, W.OTHER

-- 10 bracers whose Cured Heavy Hide is all to be made: 10 of the 20 are there, 10 Heavy Hide to buy at 10s; none are cured on
-- the AH. opt: more for W.World; accepted unless opt.plan
local function Ten(opt)
    opt = opt or {}
    local bags = W.Bags()
    bags[CURED], bags[HIDE], bags[SALT] = 10, 0, 30
    for key, n in pairs(opt.bags or {}) do bags[key] = n end
    opt.bags, opt.amount = bags, opt.amount or 10
    opt.list = opt.list or {}
    opt.list[CURED] = opt.list[CURED] or {}
    local w = W.World(opt)
    if not opt.plan then w.FM.AcceptPick(BRACERS) end
    return w
end

local function Cell(w, key) return w.Plain(w.FM.AmountCell(w.Pick(key))) end
local function Note(w, key)
    local text = w.FM.PickLimitText(w.Pick(key))
    return text and w.Plain(text) or nil
end

-- The tooltip's first lines of a pick; full: with Shift held
local function Head(w, full, key)
    local lines = {}
    w.FM.TipPickHead({ AddLine = function(_, text) lines[#lines + 1] = w.Plain(text) end, fmView = { on = {}, full = full } }, w.Pick(key))
    return lines
end

local function Has(lines, text)
    for _, line in ipairs(lines) do
        if line:find(text, 1, true) then return true end
    end
    return table.concat(lines, " / ")
end

H.test("cut: a material dearer than its price while the pick still pays: the amount stays, the price rises", function()
    local w = Ten()
    H.eq(Cell(w), "0/10", "the plan's 10")
    w.Search(HIDE, { { 1059, 50 } }) -- the case of the ticket: 10s before, 10s 59c now
    H.same({ Cell(w), Note(w) }, { "0/10" }, "10s 59c more or less is no reason to make fewer")
    H.eq(w.Left(HIDE), 10, "all 10 hides to buy")
    H.eq(w.FM.PickBuysLeft(w.Pick())[1].top, 1059, "at the price they cost now")
    H.eq(w.Pick().cut, nil, "nothing was cut")
end)

H.test("cut: the Profit setting for the pick as a whole decides, to the copper", function()
    -- what the 10 bracers earn together once the hides cost 20s
    local w = Ten({ profit = 0 })
    w.Search(HIDE, { { 2000, 50 } })
    local earns = w.Pick().profitAll
    H.same({ Cell(w), Note(w), w.Left(HIDE) }, { "0/10", nil, 10 }, "it still pays: " .. earns)
    -- the same with a Profit setting of just that much a pick, and one of a copper more
    for more = 0, 1 do
        local v = Ten({ profit = math.floor(earns) + more })
        v.Search(HIDE, { { 2000, 50 } })
        local what = string.format("they earn %.1f, %d asked for", earns, earns + more)
        -- (not enough: only what its 10 cured hides are enough for)
        H.same({ Cell(v), Note(v), v.Left(HIDE) }, more == 0 and { "0/10", nil, 10 } or { "0/5", "no Heavy Hide", 0 }, what)
    end
end)

H.test("cut: the AH has a material for 7 only: 0/7, and all that goes by the amount is that of a pick of 7", function()
    local w = Ten()
    w.Search(HIDE, { { 1100, 4 } })
    H.same({ Cell(w), Note(w) }, { "0/7", "Heavy Hide for 7 only" }, "10 cured ones and 4 more: 7 bracers")
    local head = Head(w)
    H.eq(Has(head, "The AH has Heavy Hide for only 7 crafts at a price that still pays. Changed from 10 to 7."), true, "the tooltip")
    H.eq(Has(Head(w, true), "Changed from 10 to 7. (needs 10 more, 4 listed up to 11s 00c)"), true, "with Shift: the numbers")
    -- the same pick as if 7 had been its plan
    local seven = Ten({ amount = 7, list = { [HIDE] = { { 1100, 4 } } } })
    local FM, p, q = w.FM, w.Pick(), seven.Pick()
    H.eq(Cell(seven), "0/7", "(a plan of 7)")
    H.eq(FM.PickInvest(p), seven.FM.PickInvest(q), "Invest")
    H.eq(FM.PickExpected(p), seven.FM.PickExpected(q), "Expected")
    H.eq(H.Steps(FM, p), H.Steps(seven.FM, q), "the steps")
    H.eq(H.Steps(FM, p, "make"), "Craft 7 Barbaric Bracers", "it makes 7")
    H.same({ w.Left(HIDE), seven.Left(HIDE) }, { 4, 4 }, "the Buying tab and the sniper: 4 hides")
    H.eq(FM.PickRunsLeft(p), 7, "the craft queue: 7")
    H.eq(FM.PickRunsLeft(p) == seven.FM.PickRunsLeft(q), true, "as the plan of 7")
end)

H.test("cut: the sniper buys the 4 it can get, and all 10 once they are listed", function()
    local w = Ten()
    local FM = w.FM
    FM.TableUI.view.tab = "picks"
    w.env.IsShiftKeyDown = function() return true end
    FM.TableRowClick({ row = w.Pick() }, "LeftButton")
    w.env.IsShiftKeyDown = function() return false end
    local function Wanted()
        local e = FM.SnipeItemState(HIDE)
        return e and e.left or 0
    end
    H.eq(Wanted(), 10, "sent for 10")
    w.Search(HIDE, { { 1100, 4 } })
    H.same({ Cell(w), Wanted() }, { "0/7", 4 }, "4 for the 7")
    w.Search(HIDE, { { 1100, 40 } })
    H.same({ Cell(w), Wanted() }, { "0/10", 10 }, "10 again")
end)

H.test("cut: the buy step says what the sniper does: it buys only at the price the plan pays now", function()
    local w = Ten()
    local FM = w.FM
    local function Hint() return FM.PickSteps(w.Pick())[1].hint end
    local function Click()
        FM.TableUI.view.tab = "picks"
        w.env.IsShiftKeyDown = function() return true end
        FM.TableRowClick({ row = w.Pick() }, "LeftButton")
        w.env.IsShiftKeyDown = function() return false end
    end
    H.eq(Hint(), "(Shift+LMB sends them to the sniper)", "not sent yet")
    Click()
    H.eq(Hint(), "(the sniper buys them)", "sent at 10s")
    local price = FM.SnipeTrace(HIDE)[1].price
    local dear = price + 60
    w.Search(HIDE, { { dear, 50 } })
    H.same({ Cell(w), FM.PickBuysLeft(w.Pick())[1].top, FM.SnipeTrace(HIDE)[1].price }, { "0/10", dear, price }, "the plan pays more, the sniper does not")
    H.eq(Hint(), "(Shift+LMB sets the new price in the sniper)", "it would buy none at its price")
    Click()
    H.eq(FM.SnipeTrace(HIDE)[1].price >= dear, true, "the click sets it")
    H.eq(Hint(), "(the sniper buys them)", "now it does")
    FM.SnipeSaved(HIDE).paused = true
    H.eq(Hint(), "(paused in the sniper)", "paused there it buys nothing")
end)

H.test("cut: an AH search lets no pick make room, also with a number you typed", function()
    for _, plan in ipairs({ true, false }) do
        local how = plan and "not accepted: " or "accepted: "
        local belts = W.Row(OTHER)
        belts.sell, belts.usual, belts.profit = 3000, 3000, 3000 * 0.95 - belts.cost -- (the bracers earn more: they come first)
        local w = Ten({ rows = { W.Row(BRACERS, true), belts }, yours = true, plan = plan })
        local FM = w.FM
        -- a budget the plan fits with 1s to spare: the 10 hides rise by 60c each, so it needs 6s more
        FM.trade.pickBudget = FM.trade.pickNeed + 100
        H.same({ w.Pick(OTHER) ~= nil and not w.Pick(OTHER).extra, FM.PlanOverBudget(FM.trade) }, { true, false }, how .. "the plan fits")
        w.Search(HIDE, { { 1060, 50 } })
        H.same({ FM.PickBuysLeft(w.Pick())[1].top, FM.PlanOverBudget(FM.trade) }, { 1060, true }, how .. "dearer hides: over the budget")
        H.same({ w.Pick(OTHER).extra, w.Pick(OTHER).madeRoom }, {}, how .. "the belts stay in the plan")
        H.eq((FM.SetPickAmount(BRACERS, 11)), true, how .. "a number typed now")
        H.eq(w.Pick(OTHER).extra, true, how .. "is an edit of yours: the belts make room")
    end
end)

H.test("cut: after a Cancel a newer scan waits for Refresh, an AH search counts", function()
    local w = Ten()
    local FM = w.FM
    local cancelled, scan, plan = true, {}, { t = w.view.t }
    for key, ladder in pairs(w.shot) do scan[key] = ladder end
    FM.trade.rowsOf = { last = plan }
    FM.Cancelled = function() return cancelled end
    FM.FpView = function(last)
        H.eq(last, plan, "the plan's own snapshot")
        return { source = "fm", t = last.t, Get = function(key) return scan[key] and { ladder = scan[key], qty = 1000, own = 0 } or nil end }
    end
    w.shot[HIDE] = { { 1100, 4 } } -- the newer scan has 4 hides
    FM.CutSoon()
    w.Wait(3)
    H.eq(Cell(w), "0/10", "it waits")
    FM.trade.rowsOf, FM.trade.t = nil, FM.R().last.t - 60 -- (a saved plan of an older scan, whose first computing you cancelled)
    FM.CutSoon()
    w.Wait(3)
    H.eq(Cell(w), "0/10", "it waits also without the plan's rows")
    cancelled = false
    FM.CutSoon()
    w.Wait(3)
    H.eq(Cell(w), "0/7", "without the Cancel it counts")
    w = Ten()
    w.FM.trade.rowsOf, w.FM.Cancelled = { last = plan }, function() return true end
    w.FM.FpView = function() return w.view end
    w.Search(HIDE, { { 1100, 4 } })
    H.eq(Cell(w), "0/7", "an AH search counts also after a Cancel")
end)

H.test("cut: it never falls under what is made and what can be made of what is there", function()
    -- the leather for 6 only, 4 made of it: 2 more can be made, and the AH has no leather
    local w = Ten({ bags = { [LEATHER] = 48, [CURED] = 20 } })
    H.eq(w.Left(LEATHER), 32, "32 leather to buy")
    w.Make(BRACERS, 4)
    H.eq(Cell(w), "4/10", "4 made")
    w.Search(LEATHER, {})
    H.eq(Cell(w), "4/6", "2 more can be made")
    H.eq(w.Plain(w.FM.PickStepsText(w.Pick())), "Frozen: Next: craft 2 more Barbaric Bracers  >  list 6 at 1g 50s for 8h (4 you hold)", "the row: nothing to buy, no warning")
    H.eq(Has(Head(w), "The AH has no Heavy Leather at a price that still pays. Changed from 10 to 6."), true, "why")
    H.eq(H.Steps(w.FM, w.Pick(), "make"), "Craft 2 more Barbaric Bracers", "what is left to do")
    w.Make(BRACERS, 1)
    H.eq(Cell(w), "5/6", "one more made")
    w.Make(BRACERS, 1)
    H.eq(w.FM.PickDone(w.Pick()), true, "6 of 6: done")
    w.Search(LEATHER, { { 359, 500 } })
    H.eq(Cell(w), "6/6", "a pick that is done does not grow again")
end)

H.test("cut: nothing more to get and none there: the amount stays, in red", function()
    local w = Ten({ bags = { [CURED] = 0 } })
    w.Search(HIDE, {})
    H.same({ Cell(w), Note(w) }, { "0/10", "no Heavy Hide" }, "not one can be made")
    H.eq(select(2, w.FM.PickLimitText(w.Pick())), "|cFFFF5555", "red")
    H.eq(Has(Head(w), "The AH has no Heavy Hide at a price that still pays."), true, "the tooltip")
    H.eq(w.Plain(w.FM.PickStepsText(w.Pick())), "Frozen: Next: buy 20 Heavy Hide on the AH (no Heavy Hide)  >  buy 30 Salt at Edna Mullby (Trade District)  >  +3 steps", "the row")
end)

H.test("cut: up again to the plan's number and no further, by a search, a scan or a new plan", function()
    local w = Ten()
    w.Search(HIDE, { { 1100, 4 } })
    H.eq(Cell(w), "0/7", "7")
    w.Search(HIDE, { { 1100, 6 } })
    H.same({ Cell(w), Note(w) }, { "0/8", "Heavy Hide for 8 only" }, "2 more hides: 8")
    w.Search(HIDE, { { 1100, 900 } })
    H.same({ Cell(w), Note(w) }, { "0/10" }, "the plan's 10, whatever there is")
    w.Search(HIDE, { { 1100, 4 } })
    H.eq(Cell(w), "0/7", "7 again")
    -- a new plan on a scan that lists many: the accepted pick is back at 10
    w.Wait(700)
    w.list[HIDE] = { { 1000, 900 } }
    w.ah.Offers(tonumber(HIDE), w.list[HIDE])
    w.Plan()
    H.same({ Cell(w), Note(w) }, { "0/10" }, "after a new plan")
end)

H.test("cut: bought meanwhile, the rest of the plan's number is still what it was", function()
    local w = Ten()
    w.Search(HIDE, { { 1100, 4 } })
    w.Buy(HIDE, 4, 1100)
    w.Search(HIDE, {})
    H.same({ Cell(w), w.Left(HIDE) }, { "0/7", 0 }, "its 4 are bought: nothing more to buy")
    H.eq(w.Plain(w.FM.PickStepsText(w.Pick())):find("Heavy Hide)", 1, true), nil, "and no warning in the row")
    H.eq(H.Steps(w.FM, w.Pick(), "buy"), "[Buy the materials]", "the step is done")
    w.Search(HIDE, { { 1100, 50 } })
    H.same({ Cell(w), w.Left(HIDE) }, { "0/10", 6 }, "enough for the other 3: 6 hides more, not 10")
end)

H.test("cut: a number you typed stays, with the warning alone", function()
    for _, plan in ipairs({ false, true }) do
        local w = Ten({ yours = true, plan = plan })
        w.Search(HIDE, { { 1100, 4 } })
        local how = plan and "not accepted: " or "accepted: "
        H.same({ Cell(w), Note(w) }, { plan and "10" or "0/10", "Heavy Hide for 7 only" }, how .. "your 10 stays")
        H.eq(select(2, w.FM.PickLimitText(w.Pick())), "|cFFFF5555", how .. "red")
        H.eq(Has(Head(w), "The AH has Heavy Hide for only 7 of your 10 crafts at a price that still pays."), true, how .. "the tooltip")
        H.eq(Has(Head(w), "Changed from") ~= true, true, how .. "nothing changed")
        H.same({ w.Left(HIDE), w.FM.PickBuysLeft(w.Pick())[1].top }, { 4, 1100 }, how .. "it buys the 4 there are at their price")
        w.Search(HIDE, { { 1100, 40 } })
        H.same({ Cell(w), Note(w), w.Left(HIDE), select(2, w.FM.AmountShown(w.Pick())) }, { plan and "10" or "0/10", nil, 10, "set" }, how .. "all 10 again")
    end
end)

H.test("cut: a number you type that is too high from the start names the material too", function()
    local w = Ten({ list = { [HIDE] = { { 1000, 4 } } }, plan = true, yours = true })
    w.Wait(3)
    local p = w.Pick()
    H.same({ p.amount, p.amountWant, Note(w) }, { 7, 10, "Heavy Hide for 7 only" }, "10 typed, 7 can be made")
    H.eq(Has(Head(w), "The AH has Heavy Hide for only 7 of your 10 crafts at a price that still pays."), true, "the tooltip")
    H.eq(p.amountWhy, "Only 7 can be made now: the AH has no more Heavy Hide at a price that still pays", "the box's tooltip")
    H.eq(Has(Head(w, true), "(needs 10 more, 4 listed up to 10s 00c)"), true, "with Shift: the numbers")
    w.Search(HIDE, { { 1100, 40 } })
    H.same({ w.Pick().amount, Note(w) }, { 10 }, "all 10 once they are listed")
end)

H.test("cut: nothing changes while a purchase waits for the server, and right after it is counted", function()
    local w = Ten()
    local pending = { stage = "confirm" }
    local purchase = w.FM.PurchasePending
    w.FM.PurchasePending = function() return pending end
    w.Search(HIDE, { { 1100, 4 } })
    w.Wait(3)
    H.eq(Cell(w), "0/10", "it waits")
    w.FM.PurchasePending = purchase
    w.Wait(2)
    H.eq(Cell(w), "0/7", "then it follows")
end)

H.test("cut: over a new plan and a /reload an accepted pick keeps its number and what it was planned with", function()
    local w = Ten()
    w.Search(HIDE, { { 1100, 4 } })
    w.list[HIDE] = { { 1100, 4 } }
    w.Wait(700)
    w.Plan()
    H.same({ Cell(w), Note(w), w.Pick().cut.of }, { "0/7", "Heavy Hide for 7 only", 10 }, "a new plan")
    -- the saved copy, as the login puts it back
    local entry = w.FM.FrozenPickEntry(BRACERS).pick
    H.same({ entry.amount, entry.cut.of, entry.cut.key, entry.limit }, { 7, 10, HIDE }, "what is saved: the number, the plan's, no warning")
    w.FM.trade.picks = { w.FM.FrozenCopy(entry) }
    w.FM.LinksStale()
    H.eq(Cell(w), "0/7", "the pick of the last session")
    w.Search(HIDE, { { 1100, 40 } })
    H.eq(Cell(w), "0/10", "and it still knows its 10")
end)

H.test("cut: a pick of the plan that is not accepted follows too, and a new plan makes its own number", function()
    local w = Ten({ plan = true })
    w.Search(HIDE, { { 1100, 4 } })
    H.same({ Cell(w), Note(w) }, { "7", "Heavy Hide for 7 only" }, "7")
    H.eq(w.FM.FrozenPickEntry(BRACERS), nil, "it is not frozen by it")
    H.eq(w.FM.SetPickEntry(BRACERS), nil, "nor a number of yours")
end)

H.test("cut: what it holds beyond its crafts is free for your other picks", function()
    -- the bracers' leather for 10 is there; the belts of the next pick are made of the same leather
    local belts = W.Row(OTHER)
    belts.sell, belts.usual, belts.profit = 3000, 3000, 3000 * 0.95 - belts.cost -- (the bracers earn more: they come first)
    local w = Ten({ rows = { W.Row(BRACERS, true), belts }, bags = { [LEATHER] = 80 } })
    local FM = w.FM
    local before = FM.PickMaterials(w.Pick(OTHER))
    H.eq(before.lines[1].have, 0, "all 80 leather are the bracers'")
    w.Search(HIDE, { { 1100, 4 } })
    H.eq(Cell(w), "0/7", "7 bracers")
    H.eq(Has(Head(w), "Left over: 24 Heavy Leather"), true, "3 crafts' leather is left over")
    w.Wait(700)
    w.Plan()
    H.eq(Cell(w), "0/7", "7 bracers in the new plan")
    local mine, other = FM.PickMaterials(w.Pick()), w.Pick(OTHER) and FM.PickMaterials(w.Pick(OTHER))
    H.eq(mine.lines[1].have, 56, "the bracers' leather for 7")
    H.eq(other and other.lines[1].have, 24, "the belts have the other 24")
    H.eq(mine.lines[1].have + other.lines[1].have <= 80, true, "never more than there is")
end)

H.test("cut: two materials the AH has too few of: the one for fewer crafts is named", function()
    local w = Ten({ bags = { [W.PEARL] = 0 } })
    w.Search(HIDE, { { 1100, 4 } }) -- 7
    H.eq(Cell(w), "0/7", "7")
    w.Search(W.PEARL, { { 202, 22 } }) -- 5
    H.same({ Cell(w), Note(w) }, { "0/5", "Small Lustrous Pearl for 5 only" }, "5")
    w.Search(W.PEARL, { { 202, 500 } })
    H.same({ Cell(w), Note(w) }, { "0/7", "Heavy Hide for 7 only" }, "the hides again")
end)

H.test("cut: a material the pick can buy or craft counts both ways", function()
    -- 6 Cured Heavy Hide are sold ready made, 2 raw ones: 8 of the 10 it lacks
    local w = Ten()
    w.Search(CURED, { { 1900, 6 } })
    w.Search(HIDE, { { 1100, 2 } })
    H.same({ Cell(w), Note(w) }, { "0/9", "Heavy Hide for 9 only" }, "10 + 6 + 2 = 18 cured hides: 9 bracers")
    H.same({ w.Left(CURED), w.Left(HIDE) }, { 6, 2 }, "6 bought ready made, 2 to cure")
end)

H.test("cut: a recipe that makes 3 a craft: whole crafts", function()
    local row = W.Row(BRACERS, true, 3)
    row.sell, row.usual, row.profit = 6000, 6000, 6000 * 0.95 - row.cost
    local w = Ten({ rows = { row }, amount = 30 })
    H.eq(Cell(w), "0/30", "30 of 10 crafts")
    w.Search(HIDE, { { 1100, 5 } })
    H.same({ Cell(w), Note(w) }, { "0/21", "Heavy Hide for 7 only" }, "7 crafts: 21")
    H.eq(w.FM.PickRunsLeft(w.Pick()), 7, "7 crafts for the queue")
end)
