local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's "what to do" line and its alerts (FRV-682, Advice.lua): each template from a step's numbers, the
-- rounding of games and time, the battleground that pays best, the weeks to a rank; which alerts are due and that none
-- comes twice; then Alerts.lua and Vendor.lua on a faked client: the chat, the text and sound that wait for the end of
-- a fight or battleground, the way to the vendor, the aim's offer in the merchant window.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895
local FEET, FEET_EPIC, FEET_SEAL = 272713, 272771, 275243
local SHOULDER, HANDS, TRINKET, BOW = 272736, 272715, 274445, 272841
local NAMES = { [FEET] = "Premier Chainmail Boots", [FEET_EPIC] = "Premier Knight-Champion's Chainmail Boots",
    [FEET_SEAL] = "Premier Emboldened Feet Seal", [SHOULDER] = "Premier Chainmail Pauldrons",
    [HANDS] = "Premier Chainmail Gauntlets", [TRINKET] = "Insignia of the Alliance", [BOW] = "Premier Marshal's Bullseye" }

local function Name(id)
    return NAMES[id] or "Item " .. id
end

-- What battlegrounds pay before the first game (ns.PlayRates)
local NO_GAME = { best = "any", own = 0, any = { hours = 1 / 3, honor = 400, estimate = true } }
for _, battleground in ipairs({ 1, 2, 3, 1157 }) do
    NO_GAME[battleground] = { hours = 1 / 3, honor = 400, marks = 2, estimate = true }
end

-- The line's context, over: what differs; play = false: no game recorded. Warsong Gulch pays 1,530 Honor an hour, a game of Arathi Basin takes 17.5
-- minutes
local function Context(over)
    local context = { name = Name, faction = "Alliance", weekHours = 10, weekLeft = 0.5,
        rank = { level = 7, total = 5000, weekLevel = 8 }, rankTotals = { [8] = 5600, [9] = 6240 },
        play = { best = 2, own = 2, [1] = { hours = 0.5, honor = 400, marks = 2, estimate = true },
            [2] = { hours = 0.25, honor = 382.5, marks = 1.8 }, [3] = { hours = 17.5 / 60, honor = 300, marks = 1.5 },
            [1157] = { hours = 0.25, honor = 300, marks = 2, estimate = true } } }
    for key, value in pairs(over or {}) do context[key] = value end
    if over and over.play == false then context.play = NO_GAME end
    if over and over.rank == false then context.rank = nil end
    return context
end

-- A step for one item or more: honor and marks missing, over: what differs
local function Step(items, honor, marks, over)
    local step = { items = items, gain = 10, price = { honor = 6350, gold = 0, marks = { [ARATHI] = 10 } },
        missing = { honor = honor, marks = marks or {} }, rank = 0, wait = 0, now = false, bonuses = {} }
    for key, value in pairs(over or {}) do step[key] = value end
    return step
end

H.test("Honor and marks missing: the games of those battlegrounds and their time", function()
    local ns = Load()
    local step = Step({ SHOULDER }, 3350, { [ARATHI] = 6 }, { earn = 4 * 17.5 / 60, games = { [3] = 4 } })
    H.eq(ns.StepLine(step, Context()), "Premier Chainmail Pauldrons: 3,350 Honor and 6 Arathi Basin marks to go, "
        .. "about 4 Arathi Basin games (about 1 h 10 min at your rates)", "word for word")
    step = Step({ SHOULDER }, 0, { [ARATHI] = 1 }, { earn = 0.3, games = { [3] = 1 } })
    H.eq(ns.StepLine(step, Context()), "Premier Chainmail Pauldrons: 1 Arathi Basin mark to go, "
        .. "about 1 Arathi Basin game (about 20 min at your rates)", "one of each")
    -- the rest of the Honor comes from another battleground: half a game is one to play
    step = Step({ SHOULDER, HANDS }, 5000.2, { [WARSONG] = 2, [ARATHI] = 6 }, { earn = 12.4, games = { [2] = 8.2, [3] = 4 } })
    H.eq(ns.StepLine(step, Context()), "Premier Chainmail Pauldrons + Premier Chainmail Gauntlets: 5,001 Honor, "
        .. "2 Warsong Gulch marks and 6 Arathi Basin marks to go, about 9 Warsong Gulch and 4 Arathi Basin games "
        .. "(about 12 h at your rates)", "several")
    step = Step({ SHOULDER }, 0, { [ALTERAC] = 4 }, { earn = 1, games = { [1] = 2.00001 } })
    H.eq(ns.StepLine(step, Context()), "Premier Chainmail Pauldrons: 4 Alterac Valley marks to go, "
        .. "about 2 Alterac Valley games (about 1 h, partly an estimate)", "an estimated rate")
end)

H.test("only Honor missing: the battleground that pays best", function()
    local ns = Load()
    H.eq(ns.StepLine(Step({ TRINKET }, 2100, nil, { earn = 2100 / 1530, games = { [2] = 5.5 } }), Context()),
        "Insignia of the Alliance: 2,100 Honor to go: Warsong Gulch pays you best (about 1,530 an hour), about 1 h 20 min")
end)

H.test("only Honor missing: one battleground known, fewer than three games of it, none", function()
    local ns = Load()
    local step = Step({ TRINKET }, 2100, nil, { earn = 2100 / 1530, games = { [2] = 5.5 } })
    local context = Context()
    context.play[2].estimate = true
    H.eq(ns.StepLine(step, context), "Insignia of the Alliance: 2,100 Honor to go: Warsong Gulch pays you best (about "
        .. "1,530 an hour), about 1 h 20 min (an estimate)", "the best by fewer than three games")
    context.play.own = 1
    local only = "Insignia of the Alliance: 2,100 Honor to go: about 1,530 Honor an hour in Warsong Gulch, the only one I "
        .. "know yet: about 1 h 20 min"
    H.eq(ns.StepLine(step, context), only .. " (an estimate)", "the only one, one game")
    context.play[2].estimate = nil
    H.eq(ns.StepLine(step, context), only, "the only one, three games")
    step.earn, step.games = 1.75, { any = 5.25 }
    H.eq(ns.StepLine(step, Context({ play = false })), "Insignia of the Alliance: 2,100 Honor to go: about 1 h 45 min (an "
        .. "estimate, I know none of your battlegrounds yet)", "none")
end)

H.test("the time: five minutes at least, whole hours from ten on", function()
    local ns = Load()
    for hours, text in pairs({ [0.01] = "5 min", [0.7] = "40 min", [0.99] = "1 h", [1.99] = "2 h", [9.5] = "9 h 30 min",
        [9.98] = "10 h", [10.4] = "10 h", [26.6] = "27 h" }) do
        H.eq(ns.TimeText(hours), text, hours .. " hours")
    end
end)

H.test("before the first game: the games of the marks, the others of any battleground", function()
    local ns = Load()
    local step = Step({ SHOULDER }, 3350, { [ARATHI] = 6 }, { earn = 8.375 / 3, games = { [3] = 3, any = 5.375 } })
    H.eq(ns.StepLine(step, Context({ play = false })), "Premier Chainmail Pauldrons: 3,350 Honor and 6 Arathi Basin marks to "
        .. "go, about 3 Arathi Basin and 6 other games (about 2 h 50 min, partly an estimate)")
end)

H.test("Honor nearly full with a pinned aim that waits: the alert names what leaves its price (FRV-1099)", function()
    local ns = Load()
    local legs = 272735
    local function Alert(honor)
        local state = { class = "HUNTER", faction = "Alliance", values = { [BOW] = 100, [legs] = 50 }, worn = {}, owned = {},
            seals = {}, bonus = {}, honor = honor, honorCap = 25000, marks = { [WARSONG] = 30, [DARKSPEAR] = 30 },
            rank = { level = 3, total = 2800, weekLevel = 14 }, pace = 300, weekLeft = 1, weekHours = 10, prices = {},
            play = ns.PlayRates(ns.AllRates({})), pin = BOW }
        local plan = ns.MakePlan(state)
        H.same(plan.aim.items, { BOW }, "the bow stays the aim")
        local due = ns.DueAlerts({ honor = honor, honorCap = 25000, honorFull = true, marks = {} }, plan,
            P.Settings(ns, { alertAim = false }), {}, {})
        H.eq(#due .. " " .. due[1].kind, "1 honor", "one alert")
        return due[1].step and due[1].step.items or "nothing"
    end
    H.same(Alert(24000), { legs }, "the legs leave 15,000 for the bow's 12,000")
    ns.PRICES.weapon.ranged.honor = 15001
    H.eq(Alert(24000), "nothing", "they would leave less")
end)

H.test("the fastest way to Honor: the same sentence for the plan and the Battlegrounds tab (FRV-1254)", function()
    local ns = Load()
    local own = { hours = 0.25, honor = 300, marks = 2, games = 5 }
    local function Way(more)
        local way = { hours = 0.25, honor = 300, marks = 2, gain = 380, pays = 1522, own = own }
        for key, value in pairs(more or {}) do way[key] = value end
        return way
    end
    local play = { best = 2, own = 2, [2] = Way(), [3] = Way({ pays = 1311 }), [1] = Way({ estimate = true, pays = 903 }) }
    local step = Step({ TRINKET }, 2100, nil, { earn = 1.4, games = { [2] = 5.6 } })
    local best = "Fastest Honor for you: Warsong Gulch, and hand in every 3 marks (about 1,520 an hour)"
    H.eq(ns.FastestText(play, step), best)
    H.eq(ns.FastestLine(play, step, {}), best, "below the aim")
    H.eq(ns.QueueAdvice(step, ns.AllRates({}), nil, nil, nil, play), best, "on the Battlegrounds tab")
    H.eq(ns.StepLine(step, Context({ play = play })), "Insignia of the Alliance: 2,100 Honor to go: Warsong Gulch pays you "
        .. "best (about 1,520 an hour with its marks handed in), about 1 h 25 min", "the aim's sentence")
    -- the marks it lacks come first, what lacks no Honor needs no way to it
    H.eq(ns.FastestLine(play, Step({ BOOTS }, 2100, { [ARATHI] = 3 }), {}), nil, "marks missing")
    H.eq(ns.FastestLine(play, Step({ BOOTS }, 0, nil), { {} }), nil, "no Honor missing")
    H.eq(ns.FastestLine(play, nil, { {} }), nil, "no aim")
    -- a rank: turn-ins bring none of its points
    local waits = Step({ BOW }, 2100, nil, { rank = 14, wait = 5, earn = 2, games = { [2] = 5 } })
    local note = "Handing in marks brings no Rank Points"
    H.eq(ns.FastestLine(play, waits, {}), best .. ". " .. note)
    -- the Battlegrounds tab says it after what it adds of the week and the Call to Arms
    local week, call = { number = 4, battleground = 2, state = "on" }, { battleground = 2, ends = 0 }
    H.eq(ns.QueueAdvice(waits, ns.AllRates({}), nil, nil, call, play), best .. ", and it is this week's Call to Arms. " .. note)
    H.eq(ns.QueueAdvice(waits, ns.AllRates({}), nil, week, nil, play), best .. ", and it counts for Field of Honor week 4. "
        .. note)
    -- marks to hand in without a way that names them: no battleground known yet, or the plan keeps its games' marks
    local unknown = { best = "any", own = 0, any = Way() }
    H.eq(ns.FastestLine(unknown, waits, { {} }), note, "no battleground known")
    H.eq(ns.FastestLine(unknown, waits, {}), nil, "and none to hand in")
    Has(ns.QueueAdvice(waits, ns.AllRates({}), nil, nil, nil, unknown, { {} }), "below the Honor cap. " .. note)
    local kept = { best = 2, own = 2, [2] = { hours = 0.25, honor = 300, marks = 2, own = own } }
    local plain = "Fastest Honor for you: Warsong Gulch (about 1,200 an hour)"
    H.eq(ns.FastestLine(kept, waits, { {} }), plain .. ". " .. note, "the marks kept")
    H.eq(ns.FastestLine(kept, waits, {}), plain)
    H.eq(ns.FastestLine(kept, step, { {} }), plain, "no rank to wait for")
    waits.missing.honor = 0
    H.eq(ns.FastestLine(play, waits, { {} }), "Handing in marks brings no Rank Points", "beside marks to hand in")
    H.eq(ns.FastestLine(play, waits, {}), nil, "none to hand in")
    -- all four for the turn-in that takes each
    play.best, play.all = "all", { hours = 2, honor = 1500, gain = 2000, pays = 1071, estimate = true,
        games = { [1] = 1, [2] = 1, [3] = 3, [1157] = 2 } }
    H.eq(ns.FastestText(play, step), "Fastest Honor for you: play all four battlegrounds for 3 marks of each, and hand them "
        .. "in together (about 1,070 an hour), an estimate")
    H.eq(ns.StepLine(step, Context({ play = play })), "Insignia of the Alliance: 2,100 Honor to go: all four battlegrounds for "
        .. "3 marks of each pay you best (about 1,070 an hour), about 1 h 25 min (an estimate)")
    play.rankBest = 3
    waits.missing.honor = 2100
    H.eq(ns.FastestLine(play, waits, {}), "Fastest Honor with Rank Points for you: Arathi Basin, and hand in every 3 marks (about "
        .. "1,310 an hour). Handing in marks brings no Rank Points", "one of the four gives no Rank Points")
    H.eq(ns.FastestText({ best = "any", own = 0, any = Way() }, step), nil, "nothing known yet")
end)

H.test("a rank missing: the Rank Points to it, this week's cap, the weeks", function()
    local ns = Load()
    local function Line(wait, over, step)
        step = step or Step({ FEET_EPIC }, 0, nil, { price = { honor = 1500, gold = 0, marks = {} } })
        step.rank, step.wait = 9, wait
        return ns.StepLine(step, Context(over))
    end
    local start = "Premier Emboldened Feet Seal for your Premier Chainmail Boots needs Rank 9. You are Rank 7 with 1,240 "
        .. "Rank Points to go; this week's cap allows Rank 8: "
    H.eq(Line(21), start .. "about 2 weeks", "word for word")
    H.eq(Line(4), start .. "this week", "before the reset")
    H.eq(Line(5), start .. "about 1 week", "right after it")
    H.eq(Line(21, { paceEstimate = true }), start .. "about 2 weeks (an estimate)", "the pace is not measured")
    local step = Step({ BOW }, 3350, nil, { earn = 2, games = { [2] = 8 } })
    H.eq(Line(21, nil, step), "Premier Marshal's Bullseye: 3,350 Honor to go: Warsong Gulch pays you best (about 1,530 an "
        .. "hour), about 2 h. It also needs Rank 9. You are Rank 7 with 1,240 Rank Points to go; this week's cap allows "
        .. "Rank 8: about 2 weeks", "Honor too")
    step = Step({ BOW }, 0)
    step.rank, step.wait = 9, nil
    H.eq(ns.StepLine(step, Context()), "Premier Marshal's Bullseye needs Rank 9. You are Rank 7 with 1,240 Rank Points to "
        .. "go; this week's cap allows Rank 8: not in sight", "never at this pace")
    H.eq(ns.StepLine(step, Context({ rank = false })),
        "Premier Marshal's Bullseye needs Rank 9. The game does not tell your rank now", "no rank told")
end)

H.test("FRV-1106: gold missing is named in every line, and no battleground is played for it", function()
    local ns = Load()
    local function Gold(honor, games)
        local step = Step({ TRINKET }, honor, nil, { earn = honor / 1530, games = games or {} })
        step.missing.gold = 5000
        return step
    end
    local only, both = Gold(0), Gold(2100, { [2] = 5.5 })
    H.eq(ns.StepLine(only, Context()), "Insignia of the Alliance: 50s to go", "only gold")
    H.eq(ns.StepLine(both, Context()), "Insignia of the Alliance: 2,100 Honor and 50s to go: Warsong Gulch pays you best "
        .. "(about 1,530 an hour), about 1 h 20 min", "Honor too")
    H.eq(ns.ShortLine(only, Context()), "50s to go", "the short line")
    H.eq(ns.ShortLine(both, Context()), "about 6 Warsong Gulch games, 50s to go", "beside the games")
    H.eq(ns.ShortLine(both, {}), "2,100 Honor and 50s to go", "the Characters tab")
    H.eq(P.Marked(ns.ToGoText(only, Context())), "<blue>50s<white> to go for Insignia of the Alliance", "after a game")
    H.eq(ns.PlanTipLine(TRINKET, { aim = only, steps = { only } }, {}), "PvP Gearing: your aim, 50s to go", "the tooltip")
    H.eq(#ns.DueAlerts({ marks = {} }, { aim = only, steps = { only } }, ns.DEFAULTS, {}, {}), 0, "no alert")
end)

H.test("the short form in each state", function()
    local ns = Load()
    local function Short(step, over) return ns.ShortLine(step, Context(over)) end
    local marks = Step({ SHOULDER }, 3350, { [ARATHI] = 6 }, { earn = 1, games = { [3] = 4 } })
    H.eq(Short(marks), "about 4 Arathi Basin games", "marks to go")
    H.eq(Short(Step({ TRINKET }, 2100, nil, { earn = 1, games = { [2] = 5.5 } })), "about 6 Warsong Gulch games", "Honor")
    local none = Step({ SHOULDER }, 3350, { [ARATHI] = 6 }, { earn = 1, games = { [3] = 3, any = 5.4 } })
    H.eq(Short(none, { play = false }), "about 3 Arathi Basin and 6 other games", "no game recorded")
    H.eq(ns.ShortLine(none, {}), "3,350 Honor and 6 Arathi Basin marks to go", "for the Characters tab: what is missing")
    none.games = { any = 0.4 }
    H.eq(Short(none, { play = false }), "about 1 game", "one of any battleground")
    local rank = Step({ BOW }, 0, nil, { rank = 9, wait = 21 })
    H.eq(Short(rank), "needs Rank 9", "a rank")
    rank.wait = nil
    H.eq(Short(rank, { rank = false }), "needs Rank 9", "a rank not in sight or not told")
    marks.rank, marks.wait = 9, 21
    H.eq(Short(marks), "about 4 Arathi Basin games, needs Rank 9", "both")
    H.eq(Short(Step({ SHOULDER }, 0, nil, { now = true })), "you can buy it now", "affordable")
    H.eq(Short(Step({ SHOULDER, HANDS }, 0, nil, { now = true })), "you can buy them now", "several")
    H.eq(Short(Step({ FEET_EPIC }, 0, nil, { now = true, rank = 9 })), "you can buy it now", "a seal")
    H.eq(Short(Step({ FEET_EPIC }, 0, nil, { now = true, price = { honor = 0, gold = 0, marks = {} } })),
        "use the seal you have", "a seal held")
end)

H.test("the tracker's view: the aim with its bars, green when it can be bought, orange near the Honor cap", function()
    local ns = Load()
    local status = { honor = 3000, honorCap = 25000, honorFull = false, rank = { level = 7 },
        marks = { { item = WARSONG, battleground = 2, count = 9 }, { item = ARATHI, battleground = 3, count = 4 } } }
    local aim = Step({ SHOULDER, HANDS }, 3350, { [ARATHI] = 6 }, { earn = 1, games = { [3] = 4 }, rank = 5 })
    local view = ns.TrackerView({ aim = aim }, status, Context())
    H.same(view, { item = SHOULDER, name = "Premier Chainmail Pauldrons + Premier Chainmail Gauntlets",
        needs = { { kind = "honor", name = "Honor", have = 3000, need = 6350 },
            { kind = "mark", name = "Arathi Basin marks", have = 4, need = 10 } },
        line = "about 4 Arathi Basin games" }, "no bar for the rank")
    status.honorFull = true
    H.eq(ns.TrackerView({ aim = aim }, status, Context()).state, "full", "near the cap")
    aim.now = true
    H.eq(ns.TrackerView({ aim = aim }, status, Context()).state, "now", "it can be bought: that comes first")
    H.eq(ns.TrackerView({ steps = {} }, status, Context()), nil, "no aim")
    status.rank = nil
    H.eq(ns.TrackerView({ aim = aim }, status, Context()), nil, "no rank told")
end)

H.test("FRV-1101: the step to work for is the aim's own blue piece while that is bought first", function()
    local ns = Load()
    local seal = Step({ FEET_EPIC }, 0, nil, { rank = 9, wait = 21 })
    local blue, other = Step({ FEET }, 0, nil, { now = true }), Step({ SHOULDER }, 0, nil, { now = true })
    H.eq(ns.StepToDo({ aim = seal, steps = { blue, seal } }), blue, "the boots before their seal")
    local pair = Step({ FEET, FEET_EPIC }, 0, { [DARKSPEAR] = 10 }, { rank = 9, wait = 21 })
    H.eq(ns.StepToDo({ aim = pair, steps = { other, blue, seal } }), pair, "something else before both")
    H.eq(ns.StepToDo({ aim = seal, steps = { seal } }), seal, "the boots are owned")
    H.eq(ns.StepToDo({ aim = other, steps = { blue, other } }), other, "another aim")
    H.eq(ns.StepToDo({ steps = {} }), nil, "no aim")
    -- what is told goes by it: the tracker, and the alert once it can be bought
    local plan = { aim = seal, steps = { blue, seal } }
    local view = ns.TrackerView(plan, { honor = 7500, rank = { level = 7 }, marks = {} }, Context())
    H.eq(view.name .. ": " .. view.line .. ", " .. view.state, "Premier Chainmail Boots: you can buy it now, now", "tracker")
    local due = ns.DueAlerts({ marks = {} }, plan, ns.DEFAULTS, {}, {})
    H.eq(#due .. " " .. due[1].kind .. " " .. ns.StepKey(due[1].step), "1 aim " .. FEET, "alert")
end)

H.test("an item's place in the plan on its tooltip", function()
    local ns = Load()
    local char = { rank = { level = 7 }, bags = {}, worn = {} }
    local aim = Step({ SHOULDER }, 3350, { [ARATHI] = 6 }, { aim = true })
    local epic = Step({ FEET_EPIC }, 1500, nil, { rank = 9, price = { honor = 1500, gold = 0, marks = {} } })
    local plan = { aim = aim, steps = { Step({ TRINKET }, 0, nil, { now = true }), aim, epic, Step({ BOW }, 0, nil,
        { now = true, rank = 7 }) } }
    H.eq(ns.PlanTipLine(SHOULDER, plan, char), "PvP Gearing: your aim, 3,350 Honor and 6 Arathi Basin marks to go", "aim")
    H.eq(ns.PlanTipLine(TRINKET, plan, char), "PvP Gearing: step 1 of your plan, you can buy it now", "bought before it")
    H.eq(ns.PlanTipLine(FEET_EPIC, plan, char), "PvP Gearing: step 3 of your plan, 1,500 Honor to go, needs Rank 9", "a step")
    H.eq(ns.PlanTipLine(FEET_SEAL, plan, char), "PvP Gearing: step 3 of your plan, 1,500 Honor to go, needs Rank 9",
        "the seal it is bought with")
    H.eq(ns.PlanTipLine(BOW, plan, char), "PvP Gearing: step 4 of your plan", "paid from what is left: not yet to buy")
    -- FRV-1160: the numbers of several pieces are not the item's own
    aim.items = { SHOULDER, HANDS }
    H.eq(ns.PlanTipLine(HANDS, plan, char),
        "PvP Gearing: your aim, 3,350 Honor and 6 Arathi Basin marks to go for both pieces", "one of two")
    aim.items = { FEET, FEET_EPIC }
    H.eq(ns.PlanTipLine(FEET, plan, char),
        "PvP Gearing: your aim, 3,350 Honor and 6 Arathi Basin marks to go for the piece and its seal", "with its seal")
    aim.items = { SHOULDER }
    aim.now = true
    H.eq(ns.PlanTipLine(SHOULDER, plan, char), "PvP Gearing: your aim, you can buy it now", "the aim affordable")
    H.eq(ns.PlanTipLine(HANDS, plan, char), nil, "a reward outside the plan")
    H.eq(ns.PlanTipLine(2589, plan, char), nil, "any other item")
    char.bags = { [SHOULDER] = 1, [FEET_SEAL] = 1, [BOW] = 1 }
    H.eq(ns.PlanTipLine(SHOULDER, plan, char), nil, "owned")
    H.eq(ns.PlanTipLine(FEET_SEAL, plan, char), nil, "a seal held")
    char.bags = { [FEET_EPIC] = 1 }
    H.eq(ns.PlanTipLine(FEET, { steps = { Step({ FEET }, 1) } }, char), nil, "the blue piece of an epic one owned")
end)

H.test("the bank on an item's tooltip: a seal there is held only while the bank counts, a reward there always owned", function()
    local ns = Load()
    local char = { rank = { level = 7 }, bags = {}, worn = {}, bank = { [FEET_SEAL] = 1, [SHOULDER] = 1 } }
    local plan = { steps = { Step({ FEET_EPIC }, 1500, nil, { rank = 9 }), Step({ SHOULDER }, 3350) } }
    local counted, notCounted = P.Settings(ns), P.Settings(ns, { countBank = false })
    H.eq(ns.PlanTipLine(FEET_SEAL, plan, char, notCounted),
        "PvP Gearing: step 1 of your plan, 1,500 Honor to go, needs Rank 9", "the seal, the bank not counted")
    H.eq(ns.PlanTipLine(FEET_SEAL, plan, char, counted), nil, "the seal, the bank counted")
    H.eq(ns.PlanTipLine(FEET_SEAL, plan, char), nil, "counted by default")
    H.eq(ns.PlanTipLine(SHOULDER, plan, char, notCounted), nil, "the reward, the bank not counted")
    H.eq(ns.PlanTipLine(SHOULDER, plan, char, counted), nil, "the reward, the bank counted")
    char.bags, char.bank = char.bank, {}
    H.eq(ns.PlanTipLine(FEET_SEAL, plan, char, notCounted), nil, "a seal in the bags")
end)

H.test("it can be bought: the vendor and its place", function()
    local ns = Load()
    H.eq(ns.StepLine(Step({ SHOULDER }, 0, nil, { now = true }), Context()), "Premier Chainmail Pauldrons: you can buy it "
        .. "now: Captain Dirgehammer, Champion's Hall, Stormwind (75.9, 66.9)", "one")
    H.eq(ns.StepLine(Step({ FEET, HANDS }, 0, nil, { now = true }), Context()), "Premier Chainmail Boots + Premier Chainmail "
        .. "Gauntlets: you can buy them now: Captain Dirgehammer, Champion's Hall, Stormwind (75.9, 66.9)", "two")
    H.eq(ns.VendorPlace((ns.VendorOf("armor", "Horde"))), "Lady Palanseer, Hall of Legends, Orgrimmar (about 37.2, 64.6)",
        "not seen in game")
    for _, vendor in pairs(ns.VENDORS) do H.eq(type(ns.L.PLACES[vendor.place or vendor.map]), "string", vendor.name) end
end)

H.test("a seal: bought and used, or only used", function()
    local ns = Load()
    local step = Step({ FEET_EPIC }, 0, nil, { now = true, rank = 9, price = { honor = 1500, gold = 0, marks = {} } })
    H.eq(ns.StepLine(step, Context()), "Buy the Premier Emboldened Feet Seal (1,500 Honor) and use it on your Premier "
        .. "Chainmail Boots: Captain Dirgehammer, Champion's Hall, Stormwind (75.9, 66.9)", "to buy")
    step.price.honor = 0
    H.eq(ns.StepLine(step, Context()), "Use your Premier Emboldened Feet Seal on your Premier Chainmail Boots", "held")
    H.same(ns.OffersOf(step, {}), { FEET_SEAL }, "what the vendor sells for it")
    H.same(ns.OffersOf(step, { [FEET_SEAL] = 1 }), {}, "nothing")
    H.same(ns.OffersOf(Step({ FEET, FEET_EPIC, HANDS }, 0), {}), { FEET, FEET_SEAL, HANDS }, "with the blue piece")
end)

H.test("a step whose seals are all held has no vendor, one with a piece to buy keeps it", function()
    local ns = Load()
    local hands = ns.ITEMS[HANDS].epic
    local free = { now = true, price = { honor = 0, gold = 0, marks = {} } }
    local one, two = Step({ FEET_EPIC }, 0, nil, free), Step({ FEET_EPIC, hands }, 0, nil, free)
    H.eq(ns.StepVendor(one, "Alliance"), nil, "one seal")
    H.eq(ns.StepVendor(two, "Alliance"), nil, "two")
    H.eq(ns.StepLine(two, Context()), "Use your Premier Emboldened Feet Seal on your Premier Chainmail Boots. Use your "
        .. Name(ns.SEALS.hands.item) .. " on your Premier Chainmail Gauntlets", "the line for two")
    H.eq(ns.ShortLine(one, Context()), "use the seal you have", "the short line")
    H.eq(ns.ShortLine(two, Context()), "use the seals you have", "for two")
    H.eq(ns.ToGoText(one, Context()), "Use your Premier Emboldened Feet Seal on your Premier Chainmail Boots",
        "after a battleground")
    -- the epic boots' seal is held, the gauntlets have to be bought
    local bundle = Step({ FEET_EPIC, HANDS }, 0, nil, { now = true })
    H.eq(ns.StepVendor(bundle, "Alliance").name, "Captain Dirgehammer", "a piece to buy")
    Has(ns.StepLine(bundle, Context()), "you can buy them now: Captain Dirgehammer")
end)

H.test("in the chat what is missing is light blue, the words stay", function()
    local ns = Load()
    local function Line(step, over)
        over = over or {}
        over.todo = ns.ToDo
        return P.Marked(ns.StepLine(step, Context(over)))
    end
    H.eq(Line(Step({ SHOULDER }, 3350, { [ARATHI] = 6 }, { earn = 1, games = { [3] = 4 } })), "Premier Chainmail Pauldrons: "
        .. "<blue>3,350 Honor and 6 Arathi Basin marks<white> to go, about 4 Arathi Basin games (about 1 h at your rates)",
        "the price")
    local rank = Step({ BOW }, 0, nil, { rank = 9, wait = 21 })
    H.eq(Line(rank), "Premier Marshal's Bullseye needs <blue>Rank 9<white>. You are Rank 7 with <blue>1,240 Rank Points"
        .. "<white> to go; this week's cap allows Rank 8: about 2 weeks", "a rank")
    H.eq(Line(rank, { rank = false }), "Premier Marshal's Bullseye needs <blue>Rank 9<white>. The game does not tell your "
        .. "rank now", "no rank told")
end)

H.test("what is left after a battleground: the chat's words, what is missing in light blue", function()
    local ns = Load()
    local function ToGo(step, over) return P.Marked(ns.ToGoText(step, Context(over))) end
    H.eq(ToGo(Step({ SHOULDER }, 2911.2)), "<blue>2,912 Honor Points<white> to go for Premier Chainmail Pauldrons", "Honor")
    H.eq(ToGo(Step({ SHOULDER }, 0, { [ARATHI] = 1 })), "<blue>1 Arathi Basin Mark<white> to go for Premier Chainmail "
        .. "Pauldrons", "one mark")
    H.eq(ToGo(Step({ SHOULDER }, 843, { [ARATHI] = 10 })), "<blue>843 Honor Points<white> and <blue>10 Arathi Basin Marks"
        .. "<white> to go for Premier Chainmail Pauldrons", "both")
    H.eq(ToGo(Step({ FEET, HANDS }, 843, { [WARSONG] = 2, [DARKSPEAR] = 10 })), "<blue>843 Honor Points<white>, <blue>2 "
        .. "Warsong Gulch Marks<white> and <blue>10 Darkspear Islands Marks<white> to go for Premier Chainmail Boots + "
        .. "Premier Chainmail Gauntlets", "marks of two kinds, several items")
    H.eq(ToGo(Step({ SHOULDER }, 0, nil, { now = true })), "you can buy Premier Chainmail Pauldrons now", "nothing")
    H.eq(ToGo(Step({ FEET, HANDS }, 0, nil, { now = true })), "you can buy Premier Chainmail Boots + Premier Chainmail "
        .. "Gauntlets now", "nothing, several items")
    H.eq(ToGo(Step({ BOW }, 0, nil, { rank = 9, wait = 5 })), "<blue>1,240 Rank Points<white> to go for Premier Marshal's "
        .. "Bullseye", "a rank")
    H.eq(ToGo(Step({ BOW }, 0, nil, { rank = 9 }), { rank = false }), "<blue>Rank 9<white> to go for Premier Marshal's "
        .. "Bullseye", "no rank told")
end)

--------------------------------------------------------------------------------
-- Which alerts are due
--------------------------------------------------------------------------------

-- The kinds due, "honor 272736" with what to buy
local function Due(ns, status, plan, told, session, settings)
    local kinds = {}
    for i, due in ipairs(ns.DueAlerts(status, plan, settings or ns.DEFAULTS, told, session)) do
        kinds[i] = due.kind .. (due.step and " " .. ns.StepKey(due.step) or due.mark and " " .. due.mark.item or "")
    end
    return table.concat(kinds, ", ")
end

local function Status(ns, honor, marks, rank)
    return ns.StatusOf({ honor = { amount = honor, cap = 25000 }, bags = marks, rank = rank })
end

H.test("the aim's alert comes once per aim, also over a login", function()
    local ns = Load()
    local low, told, session = Status(ns, 5000), {}, {}
    local aim = Step({ SHOULDER }, 10)
    local plan = { aim = aim, steps = { aim } }
    H.eq(Due(ns, low, plan, told, session), "", "not yet")
    aim.now = true
    H.eq(Due(ns, low, plan, told, session, P.Settings(ns, { alertAim = false })), "", "switched off")
    H.eq(Due(ns, low, plan, told, session), "aim 272736", "on again: it was not told")
    H.eq(Due(ns, low, plan, told, session), "", "told")
    H.eq(Due(ns, low, plan, told, {}), "", "the next login")
    local other = Step({ FEET }, 0, nil, { now = true })
    H.eq(Due(ns, low, { aim = other, steps = { other } }, told, session), "aim 272713", "another aim")
    H.eq(Due(ns, low, plan, told, session), "", "the first one again")
end)

H.test("Honor nearly full: what to buy now, once per step and login", function()
    local ns = Load()
    local told, session = {}, {}
    local aim, first = Step({ BOW }, 10, nil, { rank = 14 }), Step({ SHOULDER }, 0, nil, { now = true })
    local plan = { aim = aim, steps = { first, aim } }
    H.eq(Due(ns, Status(ns, 22499), plan, told, session), "", "below 90%")
    H.eq(Due(ns, Status(ns, 22500), plan, told, session), "honor 272736", "at it")
    H.eq(Due(ns, Status(ns, 25000), plan, told, session), "", "told")
    H.eq(Due(ns, Status(ns, 25000), { aim = aim, steps = { aim } }, told, session), "honor", "nothing can be bought")
    H.eq(Due(ns, Status(ns, 25000), { steps = {} }, told, session), "", "said once")
    H.eq(Due(ns, Status(ns, 25000), plan, told, {}), "honor 272736", "the next login")
    -- the aim's own alert names the purchase already
    local now = { aim = first, steps = { first } }
    H.eq(Due(ns, Status(ns, 25000), now, {}, {}), "aim 272736", "one line for both")
    H.eq(Due(ns, Status(ns, 25000), now, {}, {}, P.Settings(ns, { alertAim = false, alertHonor = false })), "", "off")
end)

H.test("a mark at 28, and the week's cap of Rank Points", function()
    local ns = Load()
    local told, session, plan = {}, {}, { steps = {} }
    local rank = { level = 7, total = 5599, weekLevel = 8, weekCap = 5600 }
    local full = Status(ns, 0, { [WARSONG] = 28, [DARKSPEAR] = 30, [ARATHI] = 27 }, rank)
    H.eq(Due(ns, full, plan, told, session), "marks 20558, marks 274895", "two marks")
    rank.total = 5600
    H.eq(Due(ns, full, plan, told, session), "rank", "the cap")
    H.eq(Due(ns, full, plan, told, {}, P.Settings(ns, { alertMarks = false })), "", "once a week, not per login")
    rank.weekCap, rank.total = 6240, 6240
    H.eq(Due(ns, full, plan, told, session), "rank", "the next week's")
    H.eq(Due(ns, full, plan, {}, {}, P.Settings(ns, { alertMarks = false, alertRank = false })), "", "off")
    local unloaded = Status(ns, 0, {}, { level = 0, total = 0, weekLevel = 5, weekCap = 0 })
    H.eq(Due(ns, unloaded, plan, {}, {}), "", "ranks the client has not loaded")
end)

--------------------------------------------------------------------------------
-- On a faked client
--------------------------------------------------------------------------------

-- A hunter without gear whose aim is the PvP trinket; env.honor, env.bags = { { item, count }, ... }
local function Client(env)
    env.honor, env.bags, env.combat, env.instance = 5000, { { 6948, 1 } }, false, 0
    env.InCombatLockdown = function() return env.combat end
    env.GetInstanceInfo = function() return "", "", 0, "", 0, 0, false, env.instance end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
        GetContainerItemID = function(_, slot) return env.bags[slot] and env.bags[slot][1] end,
        GetContainerItemInfo = function(_, slot) return { stackCount = env.bags[slot][2] } end
    }
    env.GetInventoryItemID = function() return nil end
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
    end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return { renownLevel = 5, renownReputationEarned = 300, renownLevelThreshold = 1500,
                currentWeekProgressiveMaxLevel = 12 }
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_Item = {
        GetItemInfo = function(id)
            id = type(id) == "number" and id or tonumber(id:match("item:(%d+)"))
            return Name(id), "|Hitem:" .. id .. "::::|h[" .. Name(id) .. "]|h", 3
        end,
        GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 10 } end
    }
end

local function Started(settings, data, before)
    local ns, env = Load(settings, data, function(new)
        Client(new)
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(6)
    local function Chat()
        local text = P.Plain(env)
        env.printed = {}
        return text
    end
    local function Honor(amount)
        env.honor = amount
        env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
        env.Advance(8)
        return Chat()
    end
    return ns, env, Chat, Honor
end

local AIM = "[FPG] You can buy your PvP reward now: |Hitem:274445::::|h[Insignia of the Alliance]|h, Master Sergeant Biggins, "
    .. "Champion's Hall, Stormwind (75.2, 67.3)"

H.test("the aim can be bought: a chat line, a text that fades, a sound, once", function()
    local _, env, Chat, Honor = Started()
    H.eq(Chat(), "", "nothing yet")
    H.eq(Honor(5250), AIM, "chat")
    local box = env.ForeverPvPGearingAlert
    H.eq(box:IsShown(), true, "the text")
    H.eq(box.text:GetText(), "You can buy Insignia of the Alliance now", "what it says")
    H.same(env.sounds, { 878 }, "the sound")
    box.scripts.OnUpdate(box, 5)
    H.eq(box:IsShown(), true, "still there")
    box.scripts.OnUpdate(box, 5)
    H.eq(box:IsShown(), false, "gone")
    H.eq(Honor(5260), "", "once")
    local _, _, Later = Started(nil, env.ForeverPvPGearingDB, function(new) new.honor = 5300 end)
    H.eq(Later(), "", "not at the next login")
end)

H.test("in a fight or a battleground only the chat line; the text and the sound after it", function()
    local _, env, _, Honor = Started(nil, nil, function(new) new.combat = true end)
    H.eq(Honor(5250), AIM, "the chat line at once")
    H.eq(env.ForeverPvPGearingAlert, nil, "no text in the fight")
    H.eq(#env.sounds, 0, "no sound")
    env.combat, env.instance = false, 489
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(env.ForeverPvPGearingAlert, nil, "still in the battleground")
    env.instance = 0
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    H.eq(env.ForeverPvPGearingAlert:IsShown(), true, "outside")
    H.eq(#env.sounds, 1, "with its sound")
    -- what waited and is no longer true stays away
    _, env, _, Honor = Started({ alertSound = false }, nil, function(new) new.combat = true end)
    Honor(5250)
    env.honor, env.combat = 100, false
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    env.Advance(8)
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(env.ForeverPvPGearingAlert, nil, "spent meanwhile")
end)

H.test("the other alerts in the chat, and none while the AddOn is off", function()
    local _, _, Chat = Started({ alertAim = false }, nil, function(new)
        new.honor, new.bags[2] = 23000, { ARATHI, 29 }
        new.UnitLevel = function() return 60 end
    end)
    local text = Chat()
    Has(text, "[FPG] Your Honor is nearly full (23,000 of 25,000). Buy now: |Hitem:274445")
    Has(text, "[FPG] Your Arathi Basin marks are nearly full: 29 of 30. Now: hand in 3 Arathi Basin marks for 100 Honor at "
        .. "Alliance Brigadier General (Stormwind)")
    local _, _, Off = Started({ enabled = false }, nil, function(new) new.honor = 25000 end)
    H.eq(Off(), "", "off")
end)

-- A vendor at Captain Dirgehammer's with these offers, ten on a page
local function Merchant(env, offers)
    env.npcGUID = "Creature-0-6842-0-11-12781-00001234"
    env.GetMerchantNumItems = function() return #offers end
    env.GetMerchantItemID = function(i) return offers[i] end
    env.MERCHANT_ITEMS_PER_PAGE = 10
    env.MerchantFrame = env.CreateFrame()
    env.MerchantFrame.page, env.MerchantFrame.selectedTab = 1, 1
    for i = 1, 12 do env["MerchantItem" .. i] = env.CreateFrame() end
    env.MerchantFrame_Update = function() end
end

H.test("the aim's offer is marked in the merchant window, on its page only", function()
    local offers = {}
    for i = 1, 13 do offers[i] = 6000 + i end
    offers[12] = TRINKET
    local ns, env
    local made = {}
    ns, env = Started(nil, nil, function(new)
        Merchant(new, offers)
        local create = new.CreateFrame
        new.CreateFrame = function(kind, name, parent, template)
            local frame = create(kind, name, parent, template)
            if parent and parent == new.MerchantItem2 then made[#made + 1] = frame end
            return frame
        end
    end)
    env.MerchantFrame:Show()
    env.FireEvent("MERCHANT_SHOW")
    env.MerchantFrame_Update()
    H.eq(#made, 0, "not on the first page")
    env.MerchantFrame.page = 2
    env.MerchantFrame_Update()
    H.eq(#made, 1, "one mark")
    H.eq(made[1]:IsShown(), true, "shown")
    env.MerchantFrame.page = 1
    env.MerchantFrame_Update()
    H.eq(made[1]:IsShown(), false, "turned back")
    env.MerchantFrame.page = 2
    env.MerchantFrame_Update()
    env.MerchantFrame.selectedTab = 2
    env.MerchantFrame_Update()
    H.eq(made[1]:IsShown(), false, "the buyback tab")
    env.MerchantFrame.selectedTab = 1
    ns.SetOption("highlightAim", false)
    env.Advance(1)
    H.eq(made[1]:IsShown(), false, "switched off")
end)

H.test("Extended Vendor UI's slots are marked by the offer each one shows, on its own pages", function()
    local offers, plugin, env = {}, nil, nil
    for i = 1, 13 do offers[i] = 6000 + i end
    offers[12] = TRINKET
    local slots, made = {}, {}
    env = select(2, Started(nil, nil, function(new)
        Merchant(new, offers)
        for i = 1, 2 do slots[i] = new.CreateFrame() end
        local create = new.CreateFrame
        new.CreateFrame = function(kind, name, parent, template)
            local frame = create(kind, name, parent, template)
            for i, slot in ipairs(slots) do
                if parent == slot then made[i] = frame end
            end
            return frame
        end
        new.KrowiEVU = { PluginsApi = { RegisterPlugin = function(_, _, mine) plugin = mine end } }
    end))
    local function Draw(first, second)
        plugin:OnItemSlotUpdated(slots[1], first)
        plugin:OnItemSlotUpdated(slots[2], second)
        plugin:OnItemSlotsUpdated()
    end
    env.MerchantFrame:Show()
    Draw(1, 2)
    H.eq(next(made), nil, "not on its first page")
    Draw(11, 12)
    H.eq(made[2]:IsShown(), true, "the aim")
    Draw(12, nil)
    H.eq(made[1]:IsShown(), true, "another slot shows it")
    H.eq(made[2]:IsShown(), false, "an empty slot")
end)

-- TomTom as Vendor.lua uses it: its waypoints in env.ways
local function TomTom(env)
    env.ways = {}
    local function Key(map, x, y, title) return map .. " " .. x .. " " .. y .. " " .. title end
    env.TomTom = {
        WaypointExists = function(_, map, x, y, title) return env.ways[Key(map, x, y, title)] ~= nil end,
        AddWaypoint = function(_, map, x, y, options)
            local uid = { map, x, y, title = options.title }
            env.ways[Key(map, x, y, options.title)] = uid
            return uid
        end,
        IsValidWaypoint = function(_, uid) return env.ways[Key(uid[1], uid[2], uid[3], uid.title)] ~= nil end,
        RemoveWaypoint = function(_, uid) env.ways[Key(uid[1], uid[2], uid[3], uid.title)] = nil end
    }
end

-- The game's own map pin in env.pin
local function Pins(env)
    env.UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, position = { x = x, y = y } } end }
    env.C_Map.CanSetUserWaypointOnMap = function(map) return map == 1453 end
    env.C_Map.HasUserWaypoint = function() return env.pin ~= nil end
    env.C_Map.GetUserWaypoint = function() return env.pin end
    env.C_Map.ClearUserWaypoint = function() env.pin = nil end
    env.C_Map.SetUserWaypoint = function(point)
        env.pin = point
        return true
    end
end

local function Count(list)
    local count = 0
    for _ in pairs(list) do count = count + 1 end
    return count
end

H.test("the way to the vendor with TomTom: one waypoint of its own, gone at the vendor", function()
    local ns, env, Chat = Started(nil, nil, TomTom)
    env.ways.mine = { 1453, 0.1, 0.1, title = "mine" }
    env.SlashCmdList.FPG("way")
    H.eq(Chat(), "[FPG] TomTom shows the way to Master Sergeant Biggins, Champion's Hall, Stormwind (75.2, 67.3)", "chat")
    H.eq(Count(env.ways), 2, "set")
    ns.ShowWay(12777)
    H.eq(Count(env.ways), 2, "the earlier one is taken back")
    env.npcGUID = "Creature-0-6842-0-11-1234-00001234"
    env.FireEvent("MERCHANT_SHOW")
    env.npcGUID = nil
    env.FireEvent("MERCHANT_SHOW")
    H.eq(Count(env.ways), 2, "another merchant, or one the game does not name")
    env.npcGUID = "Creature-0-6842-0-11-12777-00001234"
    env.FireEvent("MERCHANT_SHOW")
    H.eq(Count(env.ways), 1, "there")
    H.eq(env.ways.mine ~= nil, true, "the player's own stays")
    -- the player has the same one already
    local same = env.TomTom:AddWaypoint(1453, 0.759, 0.669, { title = "Captain Dirgehammer" })
    ns.ShowWay(12777)
    env.FireEvent("MERCHANT_SHOW")
    H.eq(env.TomTom:IsValidWaypoint(same), true, "and stays theirs")
end)

H.test("the way without TomTom: the map's pin, never over the player's own, else the chat", function()
    local ns, env, Chat = Started(nil, nil, Pins)
    ns.ShowWay(12777)
    H.eq(Chat(), "[FPG] A map pin shows the way to Captain Dirgehammer, Champion's Hall, Stormwind (75.9, 66.9)", "a pin")
    ns.ShowWay(12781)
    H.eq(env.pin.position.x, 0.752, "its own one moves")
    local own = { uiMapID = 1453, position = { x = 0.2, y = 0.2 } }
    env.pin = own
    ns.ShowWay(12777)
    Has(Chat(), "You have a map pin of your own, so I set none. Your vendor: Captain Dirgehammer")
    H.eq(env.pin, own, "the player's pin stays")
    env.npcGUID = "Creature-0-6842-0-11-12781-00001234"
    env.FireEvent("MERCHANT_SHOW")
    H.eq(env.pin, own, "also at the vendor")
    env.pin = nil
    ns.ShowWay(12792)
    Has(Chat(), "[FPG] Your vendor: Lady Palanseer, Hall of Legends, Orgrimmar (about 37.2, 64.6)")
end)

-- A hunter of rank 9 who wears the blue boots and holds their seal: the epic ones are the aim, the only upgrade there is
local function HoldsSeal(env)
    env.honor, env.bags = 0, { { FEET_SEAL, 1 } }
    env.UnitFactionGroup = function() return "Alliance" end
    env.GetInventoryItemID = function(_, slot) return slot == 8 and FEET or nil end
    env.GetInventoryItemLink = function(_, slot) return slot == 8 and "|Hitem:" .. FEET .. "::::|h[Boots]|h" or nil end
    env.C_MajorFactions.GetMajorFactionProgressionInfo = function()
        return { renownLevel = 9, renownReputationEarned = 300, renownLevelThreshold = 1500, currentWeekProgressiveMaxLevel = 12 }
    end
    env.C_Item.GetItemStats = function(link)
        return { ITEM_MOD_AGILITY_SHORT = tonumber(link:match("item:(%d+)")) == FEET_EPIC and 500 or 1 }
    end
end

H.test("an aim whose seal is held: no way to a vendor, and the alert says to use it", function()
    local ns, env, Chat = Started({ trinketFirst = false }, nil, function(new)
        HoldsSeal(new)
        TomTom(new)
    end)
    H.eq(ns.GetPlan().aim.items[1], FEET_EPIC, "the aim")
    local use = "Use your |Hitem:" .. FEET_SEAL .. "::::|h[Premier Emboldened Feet Seal]|h on your |Hitem:" .. FEET
        .. "::::|h[Premier Chainmail Boots]|h"
    H.eq(Chat(), "[FPG] You have the seal for your PvP reward: " .. use, "the chat")
    H.eq(env.ForeverPvPGearingAlert.text:GetText(), "Use your Premier Emboldened Feet Seal on your Premier Chainmail Boots",
        "the screen")
    env.SlashCmdList.FPG("way")
    H.eq(Count(env.ways), 0, "no waypoint")
    H.eq(Chat(), "[FPG] No PvP reward to buy, so there is no vendor to go to", "/fpg way")
    ns.ShowWindow()
    H.eq(env.ForeverPvPGearingFrameWay:IsShown(), false, "no button in the window")
end)
