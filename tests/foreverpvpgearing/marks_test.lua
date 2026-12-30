local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's marks handed in for Honor (FRV-1167, FRV-1254, Marks.lua): which quest takes them for whom, what can
-- be handed in now and for how much Honor, that no step of the plan comes later by it, the ways to play for Honor with
-- the maintainer's numbers, the texts and the tooltip, and that every place says the same.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895
local GENERAL = "Alliance Brigadier General (Stormwind)"

-- What Marks.lua asks for: held and needed (by the aim) = { [mark] = how many }; over: { level, faction, honor, cap, done =
-- quests done, rewards = measured, bags, later = as needed, by a step that comes later without them }
local function Case(ns, held, needed, over)
    over = over or {}
    local marks = {}
    for i, mark in ipairs(ns.MARKS) do
        local count = held[mark.item] or 0
        marks[i] = { item = mark.item, battleground = mark.battleground, held = count, full = count >= 28 }
    end
    local aim = { items = { 272712 }, at = 1, price = { honor = 6000, marks = needed or {} } }
    local plan = { aim = aim, steps = { aim, { items = { 272698 }, at = 2, price = { marks = over.later or {} } } },
        Times = function(_, left)
            for mark, count in pairs(over.later or {}) do
                if left[mark] < count then return { 1, 3 } end
            end
            return { 1, 2 }
        end }
    local status = { honor = over.honor or 1000, honorCap = over.cap or 25000, marks = marks }
    local char = { level = over.level or 60, faction = over.faction or "Alliance", bags = over.bags or held }
    local offers = ns.MarkOffers(plan, status, char, over.rewards, over.done and function(quest)
        return over.done[quest] or false
    end)
    return offers, plan, status, char
end

-- The offers as texts
local function Texts(ns, ...)
    local offers, _, _, char = Case(ns, ...)
    local texts = {}
    for i, offer in ipairs(offers) do texts[i] = ns.OfferText(offer, char.faction) end
    return texts
end

H.test("marks to hand in: threes of what neither the aim nor a later step needs", function()
    local ns = Load()
    H.same(Texts(ns, { [ARATHI] = 7 }), { "Now: hand in 6 Arathi Basin marks for 200 Honor at " .. GENERAL }, "7: 6")
    H.same(Texts(ns, { [ARATHI] = 2 }), {}, "too few")
    H.same(Texts(ns, { [ARATHI] = 20 }, { [ARATHI] = 18 }), {}, "the aim needs them")
    H.same(Texts(ns, { [ARATHI] = 20 }, nil, { later = { [ARATHI] = 18 } }), {}, "a later step would come later")
    H.same(Texts(ns, { [ARATHI] = 20 }, nil, { later = { [ARATHI] = 12 } }), { "Now: hand in 6 Arathi Basin marks for 200 "
        .. "Honor at " .. GENERAL }, "as many as it does not miss")
    H.same(Texts(ns, { [ARATHI] = 20 }, { [ARATHI] = 30 }), {}, "more than there are")
    H.same(Texts(ns, { [ARATHI] = 20 }, { [ARATHI] = 16 }), { "Now: hand in 3 Arathi Basin marks for 100 Honor at "
        .. GENERAL }, "what is above it")
end)

H.test("an aim out of sight behind another purchase: its marks are kept once", function()
    local ns = Load()
    local function Bow() return { items = { 272841 }, price = { marks = { [DARKSPEAR] = 10 } }, missing = {} } end
    local plan = { aim = Bow(), steps = { { items = { 272698 }, at = 0, price = { marks = {} } }, Bow() },
        Times = function() return { 0, false } end }
    local status = { honor = 0, honorCap = 25000, marks = { { item = DARKSPEAR, battleground = 1157, held = 22 } } }
    local offers = ns.MarkOffers(plan, status, { faction = "Alliance", level = 60 })
    H.eq(offers[1] and offers[1].marks, 12, "22 held, 10 for the bow")
    -- another step out of sight keeps its own beside them
    plan.steps[3] = { items = { 272773 }, price = { marks = { [DARKSPEAR] = 10 } } }
    H.eq(#ns.MarkOffers(plan, status, { faction = "Alliance", level = 60 }), 0)
end)

H.test("several kinds: the most Honor first, and the quest that takes all four before them", function()
    local ns = Load()
    H.same(Texts(ns, { [WARSONG] = 3, [ALTERAC] = 12 }), {
        "Now: hand in 12 Alterac Valley marks for 300 Honor at " .. GENERAL,
        "Now: hand in 3 Warsong Gulch marks for 100 Honor at " .. GENERAL }, "two kinds")
    H.same(Texts(ns, { [WARSONG] = 3, [ARATHI] = 3 })[1], "Now: hand in 3 Warsong Gulch marks for 100 Honor at "
        .. GENERAL, "as much each: in the order of the marks")
    local all = { [WARSONG] = 3, [ARATHI] = 4, [ALTERAC] = 5, [DARKSPEAR] = 3 }
    H.same(Texts(ns, all), { "Now: hand in 3 marks of each battleground for 500 Honor at " .. GENERAL }, "all four")
    all[ARATHI] = 10
    H.same(Texts(ns, all), { "Now: hand in 3 marks of each battleground for 500 Honor at " .. GENERAL,
        "Now: hand in 6 Arathi Basin marks for 200 Honor at " .. GENERAL }, "and what is left of one")
    H.eq(#Texts(ns, all, { [DARKSPEAR] = 1 }), 3, "one of them needed: each by itself")
end)

H.test("not more than fits under the Honor cap, all lines together", function()
    local ns = Load()
    local held = { [WARSONG] = 9, [ARATHI] = 6 }
    H.eq(#Texts(ns, held, nil, { honor = 25000 }), 0, "full")
    H.eq(#Texts(ns, held, nil, { honor = 24901 }), 0, "a turn-in would lose some")
    H.same(Texts(ns, held, nil, { honor = 24750 }), { "Now: hand in 6 Warsong Gulch marks for 200 Honor at " .. GENERAL },
        "two of five")
    H.same(Texts(ns, held, nil, { honor = 24600 }), { "Now: hand in 9 Warsong Gulch marks for 300 Honor at " .. GENERAL,
        "Now: hand in 3 Arathi Basin marks for 100 Honor at " .. GENERAL }, "four of five")
    local each = { [WARSONG] = 3, [ARATHI] = 3, [ALTERAC] = 3, [DARKSPEAR] = 3 }
    H.eq(#Texts(ns, each, nil, { honor = 24750 }), 2, "no room for the 500: two by themselves")
end)

H.test("which quest it is: by the level, the faction, and whether the first one is done", function()
    local ns = Load()
    local function Quest(...)
        local turnIn = ns.MarkTurnIn(...)
        return turnIn.quest .. " " .. turnIn.reward.honor .. (turnIn.low and " from " .. turnIn.low or "")
    end
    local done = {}
    local function Done(quest) return done[quest] or false end
    H.eq(Quest(ARATHI, "Alliance", 60, nil, Done), "8396 100", "the first one")
    done[8393] = true
    H.eq(Quest(ARATHI, "Alliance", 60, nil, Done), "8398 100", "done once, in a lower bracket")
    H.eq(Quest(ARATHI, "Alliance", 60, nil, function() end), "8398 100", "not told")
    H.eq(Quest(ARATHI, "Horde", 60), "8443 100")
    H.eq(Quest(ARATHI, "Alliance", 39), "8391 30")
    H.eq(Quest(ARATHI, "Alliance", 15), "8384 20 from 20", "too low")
    H.eq(Quest(ALTERAC, "Alliance", 50), "8383 75 from 51")
    H.eq(Quest("all", "Horde", 60), "8388 500")
    H.eq(ns.MarkTurnIn(ARATHI, nil, 60), nil, "no faction")
    -- what the player's own turn-in paid counts before the shipped number
    H.eq(Quest(ARATHI, "Alliance", 60, { [8398] = { honor = 110 } }), "8398 110", "measured")
    H.same(Texts(ns, { [ARATHI] = 7 }, nil, { rewards = { [8398] = { honor = 110 } } }), {
        "Now: hand in 6 Arathi Basin marks for 220 Honor at " .. GENERAL })
    -- below level 60, and the Horde
    H.same(Texts(ns, { [ARATHI] = 7, [ALTERAC] = 9 }, nil, { level = 45, faction = "Horde" }), {
        "Now: hand in 6 Arathi Basin marks for 80 Honor at Horde Warbringer (Orgrimmar)" })
    H.same(Texts(ns, { [DARKSPEAR] = 30 }, nil, { level = 29 }), {}, "none it can take")
end)

H.test("without a known number it says so", function()
    local ns = Load()
    for _, bracket in ipairs(ns.MARK_QUESTS[ARATHI].brackets) do bracket.honor = nil end
    H.same(Texts(ns, { [ARATHI] = 7 }), { "Now: hand in 6 Arathi Basin marks for Honor at " .. GENERAL })
end)

H.test("the tooltip: the quest, how often, what it pays, the time it saves, the bank", function()
    local ns = Load()
    local offers, _, _, char = Case(ns, { [ARATHI] = 7 })
    local play = { best = 2, own = 1, [2] = { hours = 0.25, honor = 300, marks = 2 } }
    local tip = { "Claiming Arathi Basin", "2 turn-ins, 3 marks each",
        "Each pays: 100 Honor, 100 reputation with the League of Arathor",
        "Saves about 10 min of battlegrounds, by your own Honor an hour", "Click: show the way" }
    H.same(ns.OfferTip(offers[1], char, play, ns.ItemName), tip)
    play[2].estimate = true
    table.remove(tip, 4)
    H.same(ns.OfferTip(offers[1], char, play, ns.ItemName), tip, "no games of its own yet")
    H.eq(ns.OfferTip(offers[1], char, nil, ns.ItemName, "Arathibecken")[1], "Arathibecken", "the client's name")
    char.bags = { [ARATHI] = 5 }
    H.eq(ns.OfferTip(offers[1], char, nil, ns.ItemName)[4], "Some of these marks are in your bank")
    local more = Case(ns, { [ARATHI] = 7, [WARSONG] = 3, [ALTERAC] = 3 })
    H.eq(ns.OfferTip(more[2], char, nil, ns.ItemName, nil, { more[3] })[5],
        "Also: Now: hand in 3 Alterac Valley marks for 75 Honor at " .. GENERAL, "those without a line")
    H.eq(ns.OfferTip(more[2], char, nil, ns.ItemName)[2], "1 turn-in, 3 marks")
end)

H.test("the tooltip: only the first turn-in of a kind gives its reputation (FRV-1179)", function()
    local ns = Load()
    local function Tip(held, done, rewards)
        local offers, _, _, char = Case(ns, held, nil, { done = done, rewards = rewards })
        return ns.OfferTip(offers[1], char, nil, ns.ItemName), offers[1]
    end
    local tip, offer = Tip({ [ARATHI] = 7 }, {})
    H.same(tip, { "Claiming Arathi Basin", "2 turn-ins, 3 marks each",
        "The first pays: 100 Honor, 150 reputation with the League of Arathor",
        "Each after it pays: 100 Honor, 100 reputation with the League of Arathor", "Click: show the way" })
    H.eq(offer.honor, 200)
    H.eq(Tip({ [ARATHI] = 3 }, {})[3], "Reward: 100 Honor, 150 reputation with the League of Arathor", "only the first one")
    tip = Tip({ [ARATHI] = 7 }, { [8393] = true })
    H.eq(tip[3], "Each pays: 100 Honor, 100 reputation with the League of Arathor", "the first one is done")
    H.eq(tip[4], "Click: show the way")
    -- the lines add up to the offer's Honor, also when it was measured
    tip, offer = Tip({ [ARATHI] = 7 }, {}, { [8396] = { honor = 110 } })
    H.eq(tip[4], "Each after it pays: 110 Honor, 100 reputation with the League of Arathor")
    H.eq(offer.honor, 220)
    tip = Tip({ [WARSONG] = 6, [ARATHI] = 6, [ALTERAC] = 6, [DARKSPEAR] = 6 }, {})
    H.eq(tip[3], "The first pays: 500 Honor, 200 reputation with the Stormpike Guard, 150 with the Silverwing Sentinels, "
        .. "the League of Arathor and the Theramore Expeditionary Force")
    H.eq(tip[4], "Each after it pays: 500 Honor, 150 reputation with the Stormpike Guard, 100 with the Silverwing "
        .. "Sentinels, the League of Arathor and the Theramore Expeditionary Force")
end)

H.test("nearly full: the offer, or why there is none, the same in every place", function()
    local ns = Load()
    local function Full(...)
        local offers, _, status, char = Case(ns, ...)
        local texts = {}
        for i, task in ipairs(ns.MarkTasks(status, offers, char)) do texts[i] = task.text end
        return texts, ns.FullMarkText(status.marks[2], offers, char)
    end
    local lines, reason = Full({ [ARATHI] = 28 }, { [ARATHI] = 20 })
    H.eq(reason, "Now: hand in 6 Arathi Basin marks for 200 Honor at " .. GENERAL)
    H.same(lines, { reason .. ". Do it before more are lost" })
    lines, reason = Full({ [ARATHI] = 28 }, { [ARATHI] = 28 })
    H.eq(reason, "Your aim needs them, so keep them")
    H.same(lines, { "Your Arathi Basin marks are nearly full (28 of 30). " .. reason })
    -- a later step: from 27 on, when the next game's can be lost
    lines, reason = Full({ [ARATHI] = 27 }, nil, { later = { [ARATHI] = 27 } })
    H.eq(reason, "A later step of your plan needs them. Hand in 3 at " .. GENERAL .. " before your next game there, or its "
        .. "marks can be lost")
    H.same(lines, { "Your Arathi Basin marks are nearly full (27 of 30). " .. reason })
    H.same(Full({ [ARATHI] = 26 }, nil, { later = { [ARATHI] = 26 } }), {}, "26: the next game's fit")
    lines, reason = Full({ [ARATHI] = 28 }, nil, { honor = 24990 })
    H.eq(reason, "Your Honor has no room for what they pay: spend Honor first")
    H.same(lines, { "Your Arathi Basin marks are nearly full (28 of 30). " .. reason })
    _, reason = Full({ [ARATHI] = 28 }, nil, { level = 19 })
    H.eq(reason, "They can be handed in from level 20 on")
    H.same(Full({ [ARATHI] = 7 }), { "Now: hand in 6 Arathi Basin marks for 200 Honor at " .. GENERAL }, "not full")
end)

--------------------------------------------------------------------------------
-- The plan's marks and the ways to play for Honor (FRV-1254)
--------------------------------------------------------------------------------

-- The maintainer's 13 games of the week before 29 December 2026: battleground, minutes and Honor, marks, seconds waited
local HIS = { { 3, 1164, 384, 1 }, { 3, 1319, 419, 1 }, { 3, 1341, 407, 1 }, { 3, 902, 189, 1 }, { 3, 386, 89, 1 },
    { 3, 1090, 290, 1 }, { 3, 402, 94, 1 }, { 3, 770, 295, 1 }, { 3, 945, 308, 1 }, { 2, 469, 617, 3, 1100 },
    { 2, 1239, 669, 3, 62 }, { 2, 675, 35, 1, 36 }, { 1, 1976, 359, 3, 59 } }
-- What his turn-ins pay with his Legacy perk
local WORTH = { [WARSONG] = 110, [ARATHI] = 110, [ALTERAC] = 82, [DARKSPEAR] = 110, all = 550 }

local function HisGames(ns)
    local games, at = {}, 1000000
    for i, game in ipairs(HIS) do
        games[i] = { battleground = game[1], result = game[4] == 3 and "win" or "loss", entered = at, left = at + game[2],
            honor = game[3], marks = { [ns.BATTLEGROUND_MARK[game[1]]] = game[4] }, queue = game[5] }
        at = at + game[2] + 2000
    end
    return games
end

-- A hunter's state for ns.MakePlan whose rewards are worth the same each, but for the first of these, over: what differs
local function State(ns, values, over)
    local state = { class = "HUNTER", faction = "Alliance", values = values, worn = {}, owned = {}, seals = {}, bonus = {},
        honor = 0, honorCap = 25000, marks = {}, rank = { level = 6, total = 7750, weekLevel = 14 }, weekLeft = 1,
        weekHours = 10, pace = 1200, prices = {}, trinketFirst = false }
    for key, value in pairs(over) do state[key] = value end
    return state
end

-- What ns.MarkOffers says of a plan's state, as "9 of 20558", and what is left after it
local function Offered(ns, plan, state, worth)
    local status, left, honor = { honor = state.honor, honorCap = 25000, marks = {} }, {}, state.honor
    for i, mark in ipairs(ns.MARKS) do
        left[mark.item] = state.marks[mark.item] or 0
        status.marks[i] = { item = mark.item, battleground = mark.battleground, held = left[mark.item] }
    end
    local rewards = {}
    for mark, pays in pairs(worth) do
        rewards[ns.MarkTurnIn(mark, "Alliance", 60).quest] = { honor = pays }
    end
    local offers, texts = ns.MarkOffers(plan, status, { faction = "Alliance", level = 60 }, rewards), {}
    for i, offer in ipairs(offers) do
        texts[i], honor = offer.marks .. " of " .. (offer.item or "each"), honor + offer.honor
        for mark, count in pairs(left) do
            if offer.all or offer.item == mark then left[mark] = count - offer.marks end
        end
    end
    return texts, left, honor, offers
end

H.test("the ways to Honor with the maintainer's numbers, queues counted", function()
    local ns = Load()
    local play = ns.PlayRates(ns.AllRates(HisGames(ns)), nil, WORTH)
    H.eq(play.best, 2, "Warsong Gulch again and again")
    H.same(ns.WaysTip(play), { "Your ways to Honor, an hour with the queue:",
        "Warsong Gulch: 1,585 with its marks handed in, 1,330 without",
        "All four for 3 marks of each: about 1,070",
        "Arathi Basin: 905 with its marks handed in, 800 without",
        "Alterac Valley: about 780 with its marks handed in, about 635 without",
        "\"About\": fewer than 3 games. The plan counts your average of all battlegrounds with them" })
    local function Hour(one) return string.format("%.0f %.0f", one.own.honor / one.own.hours, one.pays) end
    H.eq(Hour(play[2]), "1328 1586")
    H.eq(Hour(play[3]), "799 906")
    H.eq(Hour(play[1]), "635 780")
    H.eq(string.format("%.0f", play.all.pays), "1071", "Darkspear Islands as his average")
    -- the plan's hours go by it: 5,889 Honor to go
    local state = State(ns, { [272698] = 100 }, { play = play, honor = 0, marks = { [ARATHI] = 10 },
        prices = {} })
    ns.PRICES.accessory.back.honor = 5889
    H.eq(ns.TimeText(ns.MakePlan(state).aim.earn), "3 h 45 min")
    state.play = play.keep
    H.eq(ns.TimeText(ns.MakePlan(state).aim.earn), "4 h 25 min", "with the marks kept")
end)

H.test("four battlegrounds that pay alike: all of them for the quest that takes each", function()
    local ns = Load()
    local games, at = {}, 1000000
    for i = 1, 12 do
        local battleground = ns.MARKS[i % 4 + 1].battleground
        games[i] = { battleground = battleground, result = "win", entered = at, left = at + 900, honor = 300, queue = 60,
            marks = { [ns.BATTLEGROUND_MARK[battleground]] = 2 } }
        at = at + 1500
    end
    local rates = ns.AllRates(games)
    local worth = ns.MarkWorth({ faction = "Alliance", level = 60 })
    H.same(worth, { [WARSONG] = 100, [ARATHI] = 100, [ALTERAC] = 75, [DARKSPEAR] = 100, all = 500 }, "what the quests pay")
    local play = ns.PlayRates(rates, nil, worth)
    H.eq(play.best, "all")
    H.same(play.all.games, { [1] = 1.5, [2] = 1.5, [3] = 1.5, [1157] = 1.5 }, "3 marks of each")
    H.eq(play.rankBest, 2, "Alterac Valley gives no Rank Points: one of the others for a rank")
    H.eq(ns.PlayRates(rates, { total = 5, weekCap = 5 }, worth).rankBest, nil, "none can come this week")
    -- its games go into the plan's, and none of their marks is left
    local plan = ns.MakePlan(State(ns, { [272698] = 100 }, { play = play, marks = { [ARATHI] = 10 } }))
    H.eq(plan.aim.games[1] == plan.aim.games[1157] and plan.aim.games[1] > 0, true, "as many of each")
    H.eq(ns.PlayRates(rates, nil, ns.MarkWorth({ faction = "Alliance", level = 50 })).all, nil, "from level 51 on")
    H.same(ns.MarkWorth({ level = 60 }), {}, "no faction")
end)

H.test("his marks of 29 December: those of far-off steps are handed in, the aim's never", function()
    local ns = Load()
    -- the girdle first (10 Arathi Basin marks), the leggings (15 Warsong Gulch), the bow at Rank 14 (10 Darkspear Islands)
    local state = State(ns, { [272712] = 100, [272735] = 60, [272841] = 90 }, { pin = 272712, honor = 111,
        marks = { [WARSONG] = 11, [ARATHI] = 10, [DARKSPEAR] = 4 }, play = ns.PlayRates(ns.AllRates(HisGames(ns)), nil, WORTH) })
    local plan = ns.MakePlan(state)
    H.same({ plan.steps[1].items[1], plan.steps[2].items[1], plan.steps[3].items[1] }, { 272712, 272735, 272841 })
    local texts, _, _, offers = Offered(ns, plan, state, WORTH)
    H.same(texts, { "9 of " .. WARSONG, "3 of " .. DARKSPEAR })
    H.eq(ns.OfferText(offers[1], "Alliance"), "Now: hand in 9 Warsong Gulch marks for 330 Honor at " .. GENERAL)
    H.eq(offers.kept[ARATHI], "aim", "why none of these")
    -- the bow without a wait: its marks would have to be won again in games that pay less
    state.rank = { level = 14, total = 24750, weekLevel = 14 }
    H.same((Offered(ns, ns.MakePlan(state), state, WORTH)), { "9 of " .. WARSONG }, "no wait for the bow")
    -- a step nobody knows the time of keeps its marks
    state.rank = nil
    H.same((Offered(ns, ns.MakePlan(state), state, WORTH)), { "9 of " .. WARSONG }, "no rank told")
end)

H.test("following the advice never makes a step later than keeping the marks: random states", function()
    local ns = Load()
    local seed = 4711
    local function Random(from, to)
        seed = (seed * 16807) % 2147483647
        return from + seed % (to - from + 1)
    end
    local rewards = { 272737, 272736, 272734, 272735, 272713, 272715, 272712, 272698, 274969, 272841, 272773, 272771 }
    local turnIns, together, kept = 0, 0, 0
    for case = 1, 150 do
        local games, at, values = {}, 1000000, {}
        for i = 1, Random(0, 14) do
            local mark, won = ns.MARKS[Random(1, 4)], Random(0, 1) == 1
            games[i] = { battleground = mark.battleground, result = won and "win" or "loss", entered = at,
                left = at + Random(480, 2100), honor = Random(50, 700), queue = Random(0, 600),
                marks = { [mark.item] = won and 3 or 1 } }
            at = games[i].left + 700
        end
        for _, id in ipairs(rewards) do values[id] = Random(0, 3) > 0 and Random(10, 100) or nil end
        local level, marks = Random(1, 14), {}
        for _, mark in ipairs(ns.MARKS) do marks[mark.item] = math.max(0, Random(-10, 30)) end
        local rank = { level = level, total = ns.RANK_TOTALS[level], weekLevel = Random(level, 14) }
        local worth = ns.MarkWorth({ faction = "Alliance", level = 60 })
        local state = State(ns, values, { honor = math.max(0, Random(-5000, 25000)), marks = marks, rank = rank,
            weekHours = Random(2, 20), pace = Random(300, 3000), weekLeft = Random(1, 100) / 100,
            play = ns.PlayRates(ns.AllRates(games), rank, worth) })
        local keep = state.play.keep
        local plan = ns.MakePlan(state)
        local texts, left, honor, offers = Offered(ns, plan, state, worth)
        H.eq(ns.NoneLater(plan.Times(honor, left), plan.Times(state.honor, marks, keep)), true, "case " .. case .. ": "
            .. table.concat(texts, ", "))
        H.eq(honor <= math.max(25000, state.honor), true, "under the Honor cap")
        for _, offer in ipairs(offers) do
            turnIns, together = turnIns + offer.turnIns, together + (offer.all and 1 or 0)
        end
        for mark, count in pairs(plan.aim and plan.aim.price.marks or {}) do
            H.eq(left[mark] >= math.min(count, marks[mark]), true, "the aim's marks stay")
        end
        kept = kept + (next(offers.kept) and 1 or 0)
    end
    H.eq(turnIns > 100 and together > 0 and kept > 0, true, "there was something to hand in, and something to keep")
end)

--------------------------------------------------------------------------------
-- The Battlegrounds tab
--------------------------------------------------------------------------------

-- A hunter with these marks whose plan holds the trinket alone (Honor, no marks), on its Battlegrounds tab
local function Opened(bags, before)
    local ns, env = Load(nil, nil, function(env)
        env.honor, env.bags = 1000, bags
        env.UnitFactionGroup = function() return "Alliance" end
        env.UnitLevel = function() return 60 end
        env.GetInstanceInfo = function() return "", "", 0, "", 0, 0, false, 0 end
        env.GetInventoryItemID = function() return nil end
        env.C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == 5261 end,
            GetAllCompletedQuestIDs = function() return { 5261 } end, IsOnQuest = function() return false end }
        env.C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 5 or 0 end,
            GetContainerItemID = function(_, slot) return env.bags[slot] and env.bags[slot][1] end,
            GetContainerItemInfo = function(_, slot) return { stackCount = env.bags[slot][2] } end }
        env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
            return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
        end }
        env.C_MajorFactions = { GetMajorFactionProgressionInfo = function()
            return { renownLevel = 5, renownReputationEarned = 300, renownLevelThreshold = 1500,
                currentWeekProgressiveMaxLevel = 13 }
        end, GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end }
        env.C_Item = { GetItemInfo = function(id) return "Item " .. id, "[Item " .. id .. "]", 3 end,
            GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 5 } end }
        if before then before(env) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(12)
    local trinket = ns.GetPlan().aim.items[1]
    ns.GetCharacter().skip = {}
    for id in pairs(ns.ITEMS) do ns.GetCharacter().skip[id] = id ~= trinket or nil end
    ns.PlanChanged()
    env.Advance(3)
    env.SlashCmdList.FPG("")
    env.ForeverPvPGearingFrameTab2.scripts.OnClick()
    env.printed = {}
    return ns, env, env.ForeverPvPGearingFrame.pages[2]
end

local function Lines(tab)
    local lines = {}
    for _, row in ipairs(tab.offers) do
        if row:IsShown() then lines[#lines + 1] = row.text:GetText() end
    end
    return lines
end

H.test("the Battlegrounds tab offers them while the aim lacks Honor, and follows a turn-in", function()
    local ns, env, tab = Opened({ { ARATHI, 7 }, { WARSONG, 3 }, { ALTERAC, 3 } })
    H.eq(ns.GetPlan().aim.price.honor > 1000, true, "the aim lacks Honor")
    H.same(Lines(tab), { "Now: hand in 6 Arathi Basin marks for 200 Honor at " .. GENERAL,
        "Now: hand in 3 Warsong Gulch marks for 100 Honor at " .. GENERAL }, "two lines at most")
    tab.offers[2].scripts.OnEnter(tab.offers[2])
    Has(table.concat(env.tip, "\n"), "Also: Now: hand in 3 Alterac Valley marks for 75 Honor")
    tab.offers[1].scripts.OnEnter(tab.offers[1])
    H.eq(table.concat(env.tip, "\n"):find("Also:", 1, true), nil, "in the last one's only")
    tab.offers[1].scripts.OnClick(tab.offers[1])
    H.eq(P.Plain(env), "[FPG] Your quest giver: Alliance Brigadier General, Stormwind (about 81.2, 38.3)", "the way")
    -- three of them handed in
    env.bags[1][2] = 4
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(2)
    H.eq(Lines(tab)[1], "Now: hand in 3 Warsong Gulch marks for 100 Honor at " .. GENERAL)
    H.eq(Lines(tab)[2], "Now: hand in 3 Arathi Basin marks for 100 Honor at " .. GENERAL)
    -- the Honor for the aim is there: nothing to gain
    env.honor = 20000
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    env.Advance(2)
    H.same(Lines(tab), {}, "the aim lacks no Honor")
end)

H.test("the lines move what is below them, however long they are", function()
    local _, env, tab = Opened({ { ARATHI, 7 }, { WARSONG, 3 } })
    local tops = {}
    function tab.body:SetPoint(point, _, _, _, y) if point == "TOPLEFT" then tops[#tops + 1] = y end end
    -- the longest advice on three lines, and lines about marks that wrap
    tab.advice.GetStringHeight = function() return 42 end
    tab.pace.GetStringHeight = function() return 24 end
    for _, row in ipairs(tab.offers) do row.text.GetStringHeight = function() return 24 end end
    env.ForeverPvPGearingFrameTab2.scripts.OnClick()
    env.bags = { { 6948, 1 } }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(2)
    H.eq(#Lines(tab), 0)
    H.eq(tops[1] - tops[#tops], -60, "two lines of 24 with their gaps less")
end)
