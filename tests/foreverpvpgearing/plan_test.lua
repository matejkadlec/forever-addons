local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's plan (FRV-680): the hunter of FRV-663 as the fixture (his gear's and the rewards' values by his
-- own weights, 1,200 Honor an hour, 40% wins, 16 minutes a game with its queue, the rank at the weekly cap), the
-- rules one by one, when a rank is reached, what the games pay from the first one on; and Planner.lua on a faked client: values from the
-- item's stats and from Pawn, /fpg plan, pin, skip, weights and trinket.

local Load, Has, SECRET = P.Load, P.Has, P.SECRET
local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895

-- The Alliance hunter's rewards; B = blue, E = the epic piece its seal makes of it
local B_HEAD, B_SHOULDER, B_CHEST, B_LEGS, B_FEET, B_HANDS = 272737, 272736, 272734, 272735, 272713, 272715
local E_HEAD, E_SHOULDER, E_CHEST, E_LEGS, E_FEET, E_HANDS = 272774, 272777, 272775, 272776, 272771, 272772
local B_WRIST, E_WRIST, B_WAIST, E_WAIST = 272830, 272770, 272712, 272773
local CLOAK, NECK, BOW, TRINKET = 272698, 274969, 272841, 274445

-- His weights, per 1% for critical strike, hit and dodge
local WEIGHTS = { Agi = 1, Ap = 0.31, Int = 0.45, Sta = 0.7, Spi = 0.15, Str = 0.05, Crit = 10.8, Hit = 12, Dps = 4.28,
    Dodge = 1.5, Other = 1 }
local function V(stats)
    local value = 0
    for stat, amount in pairs(stats) do value = value + WEIGHTS[stat] * amount end
    return value
end
local VALUES = {
    [B_HEAD] = V({ Sta = 19, Agi = 10, Int = 7, Ap = 12 }), [B_SHOULDER] = V({ Sta = 19, Agi = 13, Ap = 12 }),
    [B_CHEST] = V({ Sta = 19, Agi = 14, Ap = 14, Int = 8 }), [B_LEGS] = V({ Sta = 19, Agi = 13, Int = 9, Dodge = 0.5 }),
    [B_FEET] = V({ Sta = 19, Agi = 11, Ap = 12, Int = 5 }), [B_HANDS] = V({ Sta = 20, Agi = 8, Int = 6, Ap = 12, Other = 3 }),
    [E_HEAD] = V({ Sta = 34, Agi = 18, Int = 12, Ap = 24 }), [E_SHOULDER] = V({ Sta = 26, Agi = 17, Ap = 18 }),
    [E_CHEST] = V({ Sta = 34, Agi = 18, Int = 12, Ap = 24 }), [E_LEGS] = V({ Sta = 34, Agi = 17, Int = 12, Dodge = 1 }),
    [E_FEET] = V({ Sta = 26, Agi = 14, Int = 7, Ap = 18 }), [E_HANDS] = V({ Sta = 27, Agi = 10, Int = 10, Ap = 18, Other = 3 }),
    [B_WRIST] = V({ Sta = 15, Int = 7, Ap = 8 }), [B_WAIST] = V({ Sta = 19, Agi = 12, Int = 7 }),
    [E_WRIST] = V({ Ap = 12, Sta = 21, Int = 10 }), [E_WAIST] = V({ Int = 10, Agi = 17, Sta = 26 }),
    [CLOAK] = V({ Agi = 8, Sta = 8, Int = 8, Spi = 8, Str = 8 }), [NECK] = V({ Sta = 16, Spi = 7 }),
    [BOW] = V({ Dps = 40, Sta = 6, Ap = 32 })
}
-- What he wears
local WORN = { head = V({ Agi = 18, Int = 18 }), shoulder = V({ Ap = 24, Hit = 2 }), chest = 25,
    legs = V({ Agi = 5, Hit = 1, Crit = 1, Dodge = 2 }), feet = 16, wrist = V({ Agi = 7, Sta = 7, Spi = 6, Hit = 1 }),
    hands = 20, waist = V({ Agi = 14, Sta = 6, Int = 5 }), neck = 14.5, back = 15,
    ranged = V({ Dps = 26.6, Agi = 3, Hit = 1 }) }

local function Set(list)
    local set = {}
    for _, id in ipairs(list or {}) do set[id] = true end
    return set
end

local FULL = { [WARSONG] = 30, [ARATHI] = 30, [ALTERAC] = 30, [DARKSPEAR] = 30 }

-- Games from { battleground, result, minutes, honor, marks, more }, ten minutes apart, none with its queue read
local function Games(list)
    local games, at = {}, 1000000
    for i, entry in ipairs(list) do
        games[i] = { battleground = entry[1], result = entry[2], entered = at, left = at + entry[3] * 60,
            honor = entry[4], marks = entry[5] and { [WARSONG] = entry[5] } }
        for key, value in pairs(entry[6] or {}) do games[i][key] = value end
        at = games[i].left + 600
    end
    return games
end

local function Play(ns, list) return ns.PlayRates(ns.AllRates(Games(list))) end

-- The hunter in a season week, over: what differs. week, hours = of battlegrounds a week, play = false: no game recorded
local function Hunter(ns, over)
    local play = { best = 2, own = 4 }
    for _, mark in ipairs(ns.MARKS) do play[mark.battleground] = { hours = 16 / 60, honor = 320, marks = 1.8 } end
    local level = ns.RANK_WEEKS[over.week or 1]
    local state = { class = "HUNTER", faction = "Alliance", values = VALUES, worn = {}, owned = {}, seals = {},
        bonus = { [14384] = 20, [14467] = 14, [23158] = 15 }, honor = 0, honorCap = 25000, marks = {}, play = play,
        rank = { level = level, total = ns.RANK_TOTALS[level], weekLevel = level }, weekLeft = 1, weekHours = 10,
        prices = {}, trinketFirst = true }
    for slot, value in pairs(WORN) do state.worn[#state.worn + 1] = { slot = slot, item = 1, value = value } end
    for key, value in pairs(over) do state[key] = value end
    if over.play == false then state.play = Play(ns, {}) end
    return state
end

-- The plan's steps as a list of sets of items
local function Steps(plan)
    local steps = {}
    for i, step in ipairs(plan.steps) do steps[i] = Set(step.items) end
    return steps
end

-- The place of a step with an item in the plan, nil for none
local function Find(plan, item)
    for i, step in ipairs(plan.steps) do
        if Set(step.items)[item] then return i, step end
    end
    return nil
end

H.test("the hunter from nothing in season week 1, 10 hours a week", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, {}))
    local steps = Steps(plan)
    H.same(steps[1], Set({ TRINKET }), "the trinket first")
    H.same(steps[2], Set({ B_FEET, B_HANDS }), "then boots and gauntlets for the set's two pieces")
    H.same(steps[3], Set({ B_HEAD, B_CHEST }), "then helmet and chest for four")
    H.eq(plan.aim, plan.steps[1], "the aim is the first step")
    H.eq(plan.aim.why, "trinket", "why")
    H.eq(string.format("%.1f %.1f", plan.steps[2].gain, plan.steps[2].hours), "45.7 12.5", "as simulated in FRV-663")
    H.same(plan.steps[2].bonuses, { { set = 362, pieces = 2 } }, "the bonus it completes")
    H.same(plan.steps[3].bonuses, { { set = 362, pieces = 4 } }, "and the next")
    local last, bow = Find(plan, BOW)
    H.eq(last, #plan.steps, "the bow last")
    H.eq(bow.rank .. " " .. bow.at, "14 90", "when Rank 14 is reached, in week 10")
    H.eq(Find(plan, B_WRIST), nil, "the wrist piece is worse than what he wears")
    H.eq(Find(plan, E_WRIST), nil, "also as an epic")
    H.eq(Find(plan, NECK), nil, "the necklace too")
    H.eq(string.format("%.0f", plan.total.hours), "90", "hours in total")
    H.eq(plan.total.gold, 15000, "the trinket's gold")
end)

H.test("the hunter with the gauntlets in season week 7, 6 hours a week", function()
    local ns = Load()
    local steps = Steps(ns.MakePlan(Hunter(ns, { week = 7, weekHours = 6, owned = Set({ B_HANDS }) })))
    H.same(steps[1], Set({ TRINKET }), "the trinket")
    H.same(steps[2], Set({ E_HANDS }), "the gloves' seal")
    H.same(steps[3], Set({ B_FEET, E_FEET }), "the boots and their seal")
end)

H.test("without the epic pieces only the blue ones are aims, but for one that is pinned or owned", function()
    local ns = Load()
    local function Epics(over)
        over.noEpics, over.week, over.weekHours = true, 7, 6
        local plan, found = ns.MakePlan(Hunter(ns, over)), {}
        for _, id in ipairs({ E_HEAD, E_SHOULDER, E_CHEST, E_LEGS, E_FEET, E_HANDS, E_WRIST, E_WAIST }) do
            if Find(plan, id) then found[#found + 1] = id end
        end
        return found, plan
    end
    local found, plan = Epics({})
    H.same(found, {}, "none")
    H.eq(Find(plan, B_HANDS) ~= nil, true, "the blue pieces stay")
    H.same((Epics({ pin = E_HANDS, owned = Set({ B_HANDS }) })), { E_HANDS }, "the pinned one")
    -- an owned epic piece still counts as what its slot holds: its blue one is no aim
    found, plan = Epics({ owned = Set({ E_HANDS }) })
    H.same({ found, Find(plan, B_HANDS) }, { {} }, "owned")
end)

H.test("a piece that is no gain never enters", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, { trinketFirst = false }))
    H.eq(Find(plan, TRINKET), nil, "the trinket has no stats: only its setting buys it")
    H.eq(Find(plan, B_WRIST), nil, "wrist")
    -- everything worn is better: no plan
    local worn = {}
    for slot in pairs(WORN) do worn[#worn + 1] = { slot = slot, item = 1, value = 500 } end
    plan = ns.MakePlan(Hunter(ns, { trinketFirst = false, worn = worn }))
    H.eq(#plan.steps, 0, "no step")
    H.eq(plan.aim, nil, "no aim")
end)

H.test("a bundle beats its single pieces through a set bonus, never across sets", function()
    local ns = Load()
    -- two pieces worth as much as what is worn: only together, for the bonus
    local values = { [B_HEAD] = 30, [B_LEGS] = 30 }
    local worn = { { slot = "head", item = 1, value = 30 }, { slot = "legs", item = 1, value = 30 } }
    local plan = ns.MakePlan(Hunter(ns, { values = values, worn = worn, trinketFirst = false }))
    H.same(Steps(plan), { Set({ B_HEAD, B_LEGS }) }, "together")
    H.eq(plan.steps[1].gain, 20, "the bonus alone")
    -- one more of the blue set, one of the epic set: no bundle of both
    plan = ns.MakePlan(Hunter(ns, { week = 10, trinketFirst = false, owned = Set({ B_HANDS }) }))
    for _, step in ipairs(plan.steps) do
        local sets, pieces = {}, 0
        for _, id in ipairs(step.items) do sets[ns.ITEMS[id].set or 0] = true end
        for _ in pairs(sets) do pieces = pieces + 1 end
        local pair = #step.items == 2 and ns.BLUE_OF[step.items[2]] == step.items[1]
        H.eq(pieces == 1 or pair, true, "one set, or a blue piece with its seal")
    end
end)

H.test("an epic piece counts from the blue one, which leaves its set", function()
    local ns = Load()
    local owned = Set({ B_HANDS, B_FEET })
    local state = Hunter(ns, { week = 10, trinketFirst = false, owned = owned })
    state.values = { [B_HANDS] = 30, [B_FEET] = 30, [E_HANDS] = 55, [E_FEET] = 45 }
    local plan = ns.MakePlan(state)
    local first = plan.steps[1]
    -- both seals: 25 + 15 more, the blue set's 20 lost, the epic set's 14 won
    H.same(Set(first.items), Set({ E_HANDS, E_FEET }), "both seals at once")
    H.eq(first.gain, 34, "gain")
    H.same(first.price, { honor = 3750, gold = 0, marks = {} }, "the seals' price")
    H.eq(first.rank, 10, "the higher rank of the two")
    -- one seal alone: 25 more and the bonus gone
    state.values[E_FEET] = nil
    plan = ns.MakePlan(state)
    H.eq(plan.steps[1].gain, 5, "one seal")
    -- a seal in the bags costs nothing
    state.seals = { hands = true }
    plan = ns.MakePlan(state)
    H.eq(plan.steps[1].price.honor .. " " .. plan.steps[1].rank, "0 0", "held")
end)

H.test("FRV-1160: each piece's own price and rank add up to its step's, seals counted", function()
    local ns = Load()
    local several, seals, free = 0, 0, 0
    for _, over in ipairs({ {}, { week = 7, weekHours = 6 }, { week = 10, trinketFirst = false },
        { week = 10, owned = Set({ B_HANDS, B_FEET, B_HEAD, B_CHEST }) },
        { week = 10, owned = Set({ B_HANDS, B_FEET }), seals = { hands = true, feet = true, chest = true } },
        { week = 4, honor = 24000, marks = FULL } }) do
        for _, step in ipairs(ns.MakePlan(Hunter(ns, over)).steps) do
            local honor, gold, marks, rank = 0, 0, {}, 0
            for i, id in ipairs(step.items) do
                local part = step.each[i]
                honor, gold, rank = honor + (part.price.honor or 0), gold + (part.price.gold or 0), math.max(rank, part.rank)
                for mark, count in pairs(part.price.marks or {}) do marks[mark] = (marks[mark] or 0) + count end
                seals = seals + (ns.BLUE_OF[id] and 1 or 0)
                free = free + (ns.PriceText(part.price) == "" and 1 or 0)
            end
            H.same({ honor = honor, gold = gold, marks = marks, rank = rank, count = #step.each },
                { honor = step.price.honor, gold = step.price.gold, marks = step.price.marks, rank = step.rank,
                    count = #step.items }, "step " .. table.concat(step.items, "+"))
            several = several + (#step.items > 1 and 1 or 0)
        end
    end
    H.same({ several > 5, seals > 5, free >= 2 }, { true, true, true }, "steps of several pieces, seals to buy and held")
end)

H.test("FRV-1160: the aim's heading: why there are several pieces", function()
    local ns = Load()
    local function Header(over)
        over.trinketFirst = false
        local plan = ns.MakePlan(Hunter(ns, over))
        return ns.AimHeader(plan.aim) .. " " .. #plan.aim.items, plan.aim
    end
    -- no piece is better than what is worn: only the bonus for four is a gain
    local worn, values, bonus = {}, { [B_HANDS] = 30, [B_FEET] = 30, [B_SHOULDER] = 30, [B_LEGS] = 30 }, {}
    for _, slot in ipairs({ "feet", "shoulder", "legs" }) do worn[#worn + 1] = { slot = slot, item = 1, value = 30 } end
    for _, step in ipairs(ns.SETS[ns.ITEMS[B_HANDS].set].bonuses) do
        if step.pieces == 4 then bonus[step.spell] = 14 end
    end
    H.eq((Header({ values = values, worn = worn, bonus = bonus, owned = Set({ B_HANDS, B_FEET }) })),
        "Your aim (both for the set bonus) 2")
    local header, aim = Header({ values = values, worn = worn, bonus = bonus, owned = Set({ B_HANDS }) })
    H.eq(header, "Your aim (all 3 for the set bonus) 3")
    H.eq(ns.GroupTexts(aim), "For all 3 pieces", "over the bars")
    H.eq((Header({ values = { [B_FEET] = 90 } })), "Your aim 1", "one piece")
    H.eq((Header({ week = 10, values = { [B_FEET] = 1, [E_FEET] = 90 } })), "Your aim 2", "a piece with its seal")
    -- both can be bought now, and one of them alone completes the bonus: not both are for it
    H.eq((Header({ values = { [B_HANDS] = 30, [B_FEET] = 60, [B_SHOULDER] = 60 }, owned = Set({ B_HANDS }), honor = 25000,
        marks = FULL })), "Your aim (better together) 2", "no reason by the bonus")
end)

H.test("two of a kind: a ring counts against the weaker of the two worn", function()
    local ns = Load()
    ns.ITEMS[1001] = { slot = "finger", quality = 3, faction = "Alliance" }
    ns.PRICES.accessory.finger = { honor = 1000 }
    local plan = ns.MakePlan(Hunter(ns, { trinketFirst = false, values = { [1001] = 20 },
        worn = { { slot = "finger", item = 1, value = 30 }, { slot = "finger", item = 2, value = 12 } } }))
    H.eq(plan.steps[1].gain, 8, "20 for 12")
end)

H.test("the hands: a two-hander against a weapon and what the other hand holds", function()
    local ns = Load()
    local axe, sword = 900001, 900002
    ns.ITEMS[axe] = { slot = "twohand", quality = 4, faction = "Alliance" }
    ns.ITEMS[sword] = { slot = "onehand", quality = 4, faction = "Alliance" }
    local state = Hunter(ns, { week = 10, trinketFirst = false, values = { [axe] = 100, [sword] = 70 },
        worn = { { slot = "onehand", item = 1, value = 50 }, { slot = "shield", item = 2, value = 40 } } })
    local function Gains()
        local gains = {}
        for _, step in ipairs(ns.MakePlan(state).steps) do gains[step.items[1]] = step.gain end
        return gains
    end
    H.same(Gains(), { [sword] = 20, [axe] = nil }, "the axe is less than sword and shield")
    state.worn = { { slot = "twohand", item = 1, value = 60 } }
    H.same(Gains(), { [axe] = 40 }, "the sword alone is less than the axe")
    state.worn, state.dual = { { slot = "onehand", item = 1, value = 50 }, { slot = "onehand", item = 2, value = 45 } }, true
    H.same(Gains(), { [sword] = 25 }, "in place of the weaker of two")
end)

-- A character at Rank 14 with full Honor and marks, by what it holds in its hands and what the rewards are worth
local function Hands(ns, class, worn, values, dual)
    return Hunter(ns, { class = class, week = 10, trinketFirst = false, worn = worn, values = values, dual = dual,
        honor = 25000, marks = FULL, bonus = {} })
end

-- A class's Alliance rewards of a slot, by their ID
local function Rewards(ns, class, slot)
    local list = {}
    for id, item in pairs(ns.ITEMS) do
        if item.slot == slot and not item.essential and ns.IsForClass(id, class, "Alliance") then list[#list + 1] = id end
    end
    table.sort(list)
    return list
end

H.test("FRV-1098: a weapon and what the other hand holds are one purchase when only both beat the two-hander", function()
    local ns = Load()
    -- a priest's staff worth 100; the PvP staff is less, the weapon and the item held 120 together
    local main, held = Rewards(ns, "PRIEST", "mainhand")[1], Rewards(ns, "PRIEST", "held")[1]
    local staff = Rewards(ns, "PRIEST", "twohand")[1]
    local plan = ns.MakePlan(Hands(ns, "PRIEST", { { slot = "twohand", item = 1, value = 100 } },
        { [main] = 70, [held] = 50, [staff] = 95 }))
    H.same(Steps(plan), { Set({ main, held }) }, "a priest: both at once")
    H.eq(plan.steps[1].gain .. " " .. plan.steps[1].price.honor, "20 22500", "over the staff worn, for both prices")
    H.eq(ns.AimHeader(plan.aim), "Your aim (better together)", "FRV-1160: no set bonus")
    -- a hunter's polearm worth 50, the PvP one 60, two weapons 35 each
    local one, two = Rewards(ns, "HUNTER", "onehand"), Rewards(ns, "HUNTER", "twohand")[1]
    local worn, values = { { slot = "twohand", item = 1, value = 50 } }, { [one[1]] = 35, [one[2]] = 35, [two] = 60 }
    plan = ns.MakePlan(Hands(ns, "HUNTER", worn, values, true))
    H.same(Steps(plan), { Set({ one[1], one[2] }) }, "a hunter: the two weapons, not the two-hander")
    H.eq(plan.total.gain, 20, "their gain")
    H.same(Steps(ns.MakePlan(Hands(ns, "HUNTER", worn, values, false))), { Set({ two }) }, "one who can hold only one")
    -- a shaman's two-hander worth 80
    local mace, shield = Rewards(ns, "SHAMAN", "onehand")[1], Rewards(ns, "SHAMAN", "shield")[1]
    worn, values = { { slot = "twohand", item = 1, value = 80 } }, { [mace] = 55, [shield] = 45 }
    plan = ns.MakePlan(Hands(ns, "SHAMAN", worn, values))
    H.same(Steps(plan), { Set({ mace, shield }) }, "a shaman: weapon and shield")
    H.eq(plan.total.gain, 20, "their gain")
    -- the weapon is owned: the shield is a purchase of its own
    local state = Hands(ns, "SHAMAN", worn, values)
    state.owned = Set({ mace })
    H.same(Steps(ns.MakePlan(state)), { Set({ shield }) }, "the other half alone")
    -- a skipped half takes the pair along
    state.owned, state.skip = {}, Set({ shield })
    H.eq(#ns.MakePlan(state).steps, 0, "the shield skipped")
end)

H.test("FRV-1098: a weapon and what the other hand holds stay two purchases when each is a gain by itself", function()
    local ns = Load()
    local mace, shield = Rewards(ns, "SHAMAN", "onehand")[1], Rewards(ns, "SHAMAN", "shield")[1]
    local plan = ns.MakePlan(Hands(ns, "SHAMAN", { { slot = "onehand", item = 1, value = 40 },
        { slot = "shield", item = 2, value = 30 } }, { [mace] = 55, [shield] = 45 }))
    H.eq(#plan.steps, 2, "one after the other")
    H.eq(plan.total.gain, 30, "the same gain")
    -- the weapon alone beats the two-hander by a little, both by much
    plan = ns.MakePlan(Hands(ns, "SHAMAN", { { slot = "twohand", item = 1, value = 50 } }, { [mace] = 55, [shield] = 45 }))
    H.same(Steps(plan), { Set({ mace, shield }) }, "together, for what they add together")
    H.eq(plan.total.gain, 50, "55 and 45 for 50")
end)

H.test("the saving rule: what comes before an aim that waits for its rank", function()
    local ns = Load()
    -- the bow waits 20 hours for Rank 14 and needs 12,000 Honor of them
    local state = Hunter(ns, { week = 8, trinketFirst = false, values = { [BOW] = VALUES[BOW], [B_LEGS] = VALUES[B_LEGS] },
        marks = { [DARKSPEAR] = 10, [WARSONG] = 15 } })
    local plan = ns.MakePlan(state)
    H.same(Steps(plan), { Set({ B_LEGS }), Set({ BOW }) }, "the legs delay nothing")
    H.same(plan.aim.items, { BOW }, "the aim stays the bow")
    H.eq(plan.steps[1].why .. " " .. tostring(plan.steps[1].aim), "before nil", "why")
    H.eq(plan.steps[2].aim, true, "then the aim")
    H.eq(plan.steps[2].at, 20, "in time")
    -- six hours left: the legs would cost more of the bow than they add
    state = Hunter(ns, { week = 9, weekLeft = 0.6, trinketFirst = false, values = state.values, honor = 9000,
        marks = { [DARKSPEAR] = 10, [WARSONG] = 15 } })
    plan = ns.MakePlan(state)
    H.same(Steps(plan)[1], Set({ BOW }), "the bow first: the legs would delay it")
    H.eq(plan.steps[1].hours, 6, "at its rank")
    -- worth enough, a purchase goes first although it delays the aim
    state.values = { [BOW] = VALUES[BOW], [B_LEGS] = WORN.legs + 40 }
    H.same(Steps(ns.MakePlan(state))[1], Set({ B_LEGS }), "a big gain now is worth the delay")
end)

H.test("the cap rule: at 23,000 of 25,000 Honor the best purchase that can be made now", function()
    local ns = Load()
    -- a two-handed weapon for 22,500 Honor, three hours from Rank 14; the legs for 9,000 would delay it
    local axe = 272849
    local state = Hunter(ns, { week = 9, weekLeft = 0.3, trinketFirst = false, honor = 23000,
        values = { [axe] = 300, [B_LEGS] = VALUES[B_LEGS], [B_SHOULDER] = VALUES[B_SHOULDER] },
        marks = { [ALTERAC] = 20, [WARSONG] = 15 } })
    local plan = ns.MakePlan(state)
    H.same(plan.aim.items, { axe }, "the aim")
    H.same(plan.steps[1].items, { B_LEGS }, "the legs: the shoulders' marks are missing")
    H.eq(plan.steps[1].why .. " " .. tostring(plan.steps[1].now), "cap true", "why")
    -- one hour brings 1,200: nothing is lost
    state.weekLeft = 0.1
    H.same(ns.MakePlan(state).steps[1].items, { axe }, "the aim can be paid before the cap")
    -- below 90% the rule rests
    state.honor, state.weekLeft = 22000, 0.3
    H.same(ns.MakePlan(state).steps[1].items, { axe }, "far enough from the cap")
    -- it never spends the Honor of a pinned aim
    state.honor, state.pin = 23000, axe
    H.eq(ns.MakePlan(state).steps[1].why, "pinned", "pinned")
end)

H.test("FRV-1102: no purchase costs more Honor than the cap lets the player hold", function()
    local ns = Load()
    -- the gauntlets are owned; helmet, chest and legs add 10 each, and the fourth piece brings a bonus worth 40
    local bonus = {}
    for _, entry in ipairs(ns.SETS[ns.ITEMS[B_HEAD].set].bonuses) do
        bonus[entry.spell] = entry.pieces == 4 and 40 or 0
    end
    local state = Hunter(ns, { trinketFirst = false, bonus = bonus, owned = Set({ B_HANDS }), honor = 22000,
        values = { [B_HANDS] = 30, [B_HEAD] = 40, [B_CHEST] = 40, [B_LEGS] = 40 },
        worn = { { slot = "hands", item = B_HANDS, value = 30 }, { slot = "head", item = 1, value = 30 },
            { slot = "chest", item = 2, value = 30 }, { slot = "legs", item = 3, value = 30 } } })
    local plan = ns.MakePlan(state)
    H.eq(plan.aim.price.honor <= 25000, true, "all three cost 27,350: they are no aim")
    for i, step in ipairs(plan.steps) do H.eq(step.price.honor <= 25000, true, "step " .. i) end
    H.eq(plan.total.gain, 70, "all three are bought, and the bonus is reached")
    -- a cap the game did not tell is the usual one, not one that nothing fits under
    local steps = Steps(plan)
    state.honorCap = 0
    H.same(Steps(ns.MakePlan(state)), steps, "a cap of 0")
end)

H.test("FRV-1103: Honor earned above the cap is not counted on for the next purchase", function()
    local ns = Load()
    -- 24,000 Honor: the helmet's 9 games for its marks bring 2,880 more, of which the cap keeps 1,000. 9,000 are paid
    local axe = 272849
    local plan = ns.MakePlan(Hunter(ns, { week = 10, trinketFirst = false, honor = 24000, bonus = {},
        values = { [B_HEAD] = 120, [axe] = 100 } }))
    H.same(Steps(plan), { Set({ B_HEAD }), Set({ axe }) }, "the helmet, then the two-hander")
    H.eq(plan.steps[2].missing.honor, 6500, "22,500 less the 16,000 left")
    -- below the cap all of it counts
    plan = ns.MakePlan(Hunter(ns, { week = 10, trinketFirst = false, honor = 20000, bonus = {},
        values = { [B_HEAD] = 120, [axe] = 100 } }))
    H.eq(plan.steps[2].missing.honor, 8620, "22,500 less 20,000 + 2,880 - 9,000")
end)

H.test("a pinned item is the aim, a skipped one left out", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, { pin = CLOAK }))
    H.same(plan.aim.items, { CLOAK }, "before the trinket too")
    H.eq(plan.aim.why, "pinned", "why")
    H.same(Steps(plan)[2], Set({ TRINKET }), "then as ever")
    plan = ns.MakePlan(Hunter(ns, { pin = E_HANDS, week = 10 }))
    H.same(plan.aim.items, { B_HANDS, E_HANDS }, "an epic piece brings its blue one")
    plan = ns.MakePlan(Hunter(ns, { pin = B_WRIST }))
    H.same(plan.aim.items, { B_WRIST }, "even one that is no gain")
    plan = ns.MakePlan(Hunter(ns, { skip = Set({ TRINKET, B_HANDS }) }))
    H.eq(Find(plan, TRINKET), nil, "the trinket skipped")
    H.eq(Find(plan, B_HANDS), nil, "the gauntlets skipped")
    H.eq(Find(plan, E_HANDS), nil, "and what is made of them")
    plan = ns.MakePlan(Hunter(ns, { week = 10, skip = Set({ B_HANDS }), owned = Set({ B_HANDS }) }))
    H.eq(Find(plan, E_HANDS) ~= nil, true, "unless they are owned already")
end)

H.test("FRV-1100: the PvP trinket goes before a pinned reward that waits for its rank, never at its cost", function()
    local ns = Load()
    -- season week 1 (Rank 3 held, the trinket needs Rank 2), the bow needs Rank 14
    local function Pinned(over)
        local state = { pin = BOW, honor = 6000, marks = FULL }
        for key, value in pairs(over or {}) do state[key] = value end
        local plan = ns.MakePlan(Hunter(ns, state))
        H.same(plan.aim.items, { over and over.pin or BOW }, "the pinned one stays the aim")
        H.eq(plan.aim.why, "pinned", "why")
        return plan
    end
    local plan = Pinned()
    H.same(plan.steps[1].items, { TRINKET }, "the trinket first")
    H.eq(plan.steps[1].why .. " " .. tostring(plan.steps[1].now), "before true", "why")
    local _, bow = Find(plan, BOW)
    H.eq(bow.at, plan.aim.hours, "the bow comes no later")
    -- six hours before Rank 14 with the bow's Honor nearly earned: 5,250 more take over four of them
    local only = { values = { [BOW] = VALUES[BOW] }, week = 9 }
    local function First(honor, over)
        local state = { honor = honor, weekLeft = 0.6, values = only.values, week = only.week }
        for key, value in pairs(over or {}) do state[key] = value end
        return Pinned(state).steps[1].items
    end
    -- 12,000 + 5,250 less six hours at 1,200 an hour
    H.same(First(10050), { TRINKET }, "both can be paid by then")
    H.same(First(10000), { BOW }, "it would delay the bow")
    H.same(First(20000, { trinketFirst = false }), { BOW }, "trinket first off")
    H.same(First(20000, { skip = Set({ TRINKET }) }), { BOW }, "skipped")
    H.same(First(20000, { owned = Set({ TRINKET }) }), { BOW }, "owned")
    H.eq(Find(Pinned({ trinketFirst = false }), TRINKET), nil, "off: not in the plan")
    -- a rank out of sight: only when the bow's whole price is left
    local never = { rank = { level = 3, total = 2800, weekLevel = 14 }, pace = 300 }
    H.same(First(17250, never), { TRINKET }, "out of sight: the bow's Honor is left")
    H.same(First(17249, never), { BOW }, "one Honor too few would be left")
end)

H.test("FRV-1101: the blue piece of an epic aim that waits for its seal's rank is bought first", function()
    local ns = Load()
    -- exactly the blue helm's price at hand, its seal needs Rank 13: weeks away in season week 1
    local state = { pin = E_HEAD, honor = 9000, marks = { [ALTERAC] = 15 }, trinketFirst = false }
    local function Plan(over)
        local all = {}
        for key, value in pairs(state) do all[key] = value end
        for key, value in pairs(over or {}) do all[key] = value end
        return ns.MakePlan(Hunter(ns, all))
    end
    local plan = Plan()
    H.same(plan.steps[1].items, { B_HEAD }, "the blue helm alone")
    H.eq(plan.steps[1].at .. " " .. tostring(plan.steps[1].now) .. " " .. plan.steps[1].why, "0 true before", "now")
    H.same(plan.aim.items, { E_HEAD }, "the aim is the seal")
    H.eq(plan.aim.why .. " " .. plan.aim.rank, "pinned 13", "why, and its rank")
    H.same(plan.aim.price, { honor = 2650, gold = 0, marks = {} }, "the seal's price alone")
    H.eq(string.format("%.2f", plan.aim.gain), string.format("%.2f", VALUES[E_HEAD] - VALUES[B_HEAD]), "over the blue one")
    local _, seal = Find(plan, E_HEAD)
    H.eq(tostring(seal.aim) .. " " .. seal.at, "true " .. plan.aim.wait, "bought when its rank is reached")
    -- not at hand yet, but in time
    plan = Plan({ honor = 6000 })
    H.same(plan.steps[1].items, { B_HEAD }, "2.5 hours later")
    H.eq(plan.steps[1].at, 2.5, "its hours")
    -- with the trinket first on it follows the blue piece: that one is the pinned aim's own
    H.same({ Steps(Plan({ trinketFirst = true }))[1], Steps(Plan({ trinketFirst = true }))[2] },
        { Set({ B_HEAD }), Set({ TRINKET }) }, "then the trinket")
    -- three hours to Rank 13 (3,600 Honor)
    local near = { week = 8, weekLeft = 0.3, values = { [B_HEAD] = VALUES[B_HEAD], [E_HEAD] = VALUES[E_HEAD] } }
    near.honor = 5401
    plan = Plan(near)
    H.same(Steps(plan), { Set({ B_HEAD }), Set({ E_HEAD }) }, "just before the rank")
    near.honor = 5400
    plan = Plan(near)
    H.same(Steps(plan), { Set({ B_HEAD, E_HEAD }) }, "not before the rank: one purchase")
    H.same(plan.aim.items, { B_HEAD, E_HEAD }, "one aim")
    -- the rank held, a seal in the bags: nothing to wait for
    H.same(Steps(Plan({ week = 10, values = near.values })), { Set({ B_HEAD, E_HEAD }) }, "the rank is held")
    H.same(Steps(Plan({ seals = { head = true }, values = near.values })), { Set({ B_HEAD, E_HEAD }) }, "the seal is held")
    -- a blue piece that is worse than what is worn is no purchase of its own
    H.same(Steps(Plan({ values = { [B_HEAD] = 20, [E_HEAD] = 200 } })), { Set({ B_HEAD, E_HEAD }) }, "no gain by itself")
    -- the rank out of sight, or not told
    local values = near.values
    plan = Plan({ values = values, rank = { level = 3, total = 2800, weekLevel = 14 }, pace = 300 })
    H.same(Steps(plan), { Set({ B_HEAD }), Set({ E_HEAD }) }, "out of sight")
    H.eq(plan.aim.wait, nil, "the seal waits")
    H.same(Steps(Plan({ values = values, rank = false })), { Set({ B_HEAD }), Set({ E_HEAD }) }, "not told")
end)

H.test("FRV-1101: the blue piece goes first without a pin too, and the full Honor before it", function()
    local ns = Load()
    -- the pair is the best for its time: 100 points in 10 hours, the blue one alone adds 5
    local state = { week = 8, trinketFirst = false, bonus = {}, honor = 3000, marks = { [ALTERAC] = 15 },
        values = { [B_HEAD] = WORN.head + 5, [E_HEAD] = WORN.head + 100 } }
    local plan = ns.MakePlan(Hunter(ns, state))
    H.same(Steps(plan), { Set({ B_HEAD }), Set({ E_HEAD }) }, "the blue helm, then its seal")
    H.same(plan.aim.items, { E_HEAD }, "the aim")
    H.eq(tostring(plan.aim.why), "nil", "no pin")
    -- the Honor nearly full and the helm's marks missing: the legs first, as they cost the aim nothing
    state.values[B_LEGS], state.marks, state.honor = VALUES[B_LEGS], { [WARSONG] = 15 }, 24000
    for _, pin in ipairs({ false, E_HEAD }) do
        state.pin = pin
        plan = ns.MakePlan(Hunter(ns, state))
        H.same(Steps(plan), { Set({ B_LEGS }), Set({ B_HEAD }), Set({ E_HEAD }) }, "the legs before the Honor is lost")
        H.eq(plan.steps[1].now, true, "bought now")
        -- the helm is not the first step: the aim still says what it lacks
        H.same(plan.aim.items, { B_HEAD, E_HEAD }, "the aim stays the pair")
        H.same(plan.aim.missing.marks, { [ALTERAC] = 15 }, "with the blue one's marks")
        H.eq(ns.StepToDo(plan), plan.aim, "that is what to do next")
    end
    state.honor = 22000
    H.same(Steps(ns.MakePlan(Hunter(ns, state)))[1], Set({ B_HEAD }), "far enough from the cap")
    state.honor, state.marks[ALTERAC] = 24000, 15
    H.same(Steps(ns.MakePlan(Hunter(ns, state)))[1], Set({ B_HEAD }), "its marks held: it uses the Honor itself")
end)

H.test("what is missing: marks of one battleground only", function()
    local ns = Load()
    local state = Hunter(ns, { trinketFirst = false, values = { [B_LEGS] = 90, [B_HEAD] = 20 }, honor = 9000,
        marks = { [WARSONG] = 9, [ARATHI] = 30 } })
    local step = ns.MakePlan(state).steps[1]
    H.same(step.missing, { honor = 0, marks = { [WARSONG] = 6 } }, "missing")
    H.eq(step.now, false, "not yet")
    -- 6 marks at 1.8 a game are 4 games of 16 minutes
    H.eq(string.format("%.3f", step.hours), "1.067", "hours")
    state.marks[WARSONG] = 15
    step = ns.MakePlan(state).steps[1]
    H.eq(step.hours .. " " .. tostring(step.now), "0 true", "now")
end)

H.test("FRV-1106: gold that a price asks for is missing while the player does not have it", function()
    local ns = Load()
    local function Aim(over)
        over.honor = over.honor or 6000
        return ns.MakePlan(Hunter(ns, over)).aim
    end
    -- the trinket: 5,250 Honor and 1 gold 50 silver
    local aim = Aim({ money = 14000 })
    H.eq(aim.items[1], TRINKET, "still the aim")
    H.same(aim.missing, { honor = 0, marks = {}, gold = 1000 }, "10 silver to go")
    H.eq(tostring(aim.now) .. " " .. aim.hours, "false 0", "not to buy now, but no battleground brings it")
    H.same(Aim({ money = 0, honor = 5000 }).missing, { honor = 250, marks = {}, gold = 15000 }, "both")
    for name, money in pairs({ exact = 15000, more = 9999999 }) do
        aim = Aim({ money = money })
        H.same(aim.missing, { honor = 0, marks = {} }, name)
        H.eq(aim.now, true, name)
    end
    H.eq(Aim({}).now, true, "never read: enough")
    -- the Honor nearly full: it is not lost for a trinket that waits for its gold
    local full = ns.MakePlan(Hunter(ns, { honor = 24000, marks = FULL, money = 0 }))
    H.eq(full.steps[1].why .. " " .. tostring(full.steps[1].now), "cap true", "something else goes first")
    H.eq(full.aim.items[1], TRINKET, "the aim stays")
    -- the gold of a purchase is gone for the next one
    local prices = { [B_HANDS] = { honor = 100, gold = 8000 }, [CLOAK] = { honor = 100, gold = 8000 } }
    local plan = ns.MakePlan(Hunter(ns, { trinketFirst = false, bonus = {}, honor = 25000, marks = FULL, money = 10000,
        prices = prices, values = { [B_HANDS] = 60, [CLOAK] = 40 } }))
    H.eq(tostring(plan.steps[1].missing.gold) .. " " .. plan.steps[2].missing.gold, "nil 6000", "the second lacks it")
end)

H.test("FRV-1106: the blue piece before its epic one with the money known", function()
    local ns = Load()
    local state = Hunter(ns, { trinketFirst = false, pin = E_FEET, honor = 25000, marks = FULL, money = 0 })
    local with = ns.MakePlan(state)
    state.money = nil
    local without = ns.MakePlan(state)
    H.same(with.steps[1].items, { B_FEET }, "the blue boots first")
    H.same(with.aim.items, without.aim.items, "the same aim")
    H.eq(#with.steps, #without.steps, "no price here asks for gold")
end)

H.test("before the first game: hours by the built-in pace, the Honor from no battleground in particular", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, { play = false, trinketFirst = false, honor = 8000, marks = { [WARSONG] = 10 },
        values = { [B_HANDS] = 60, [B_FEET] = 50, [CLOAK] = 16 }, bonus = {} }))
    H.same(Steps(plan), { Set({ B_HANDS }), Set({ B_FEET }), Set({ CLOAK }) }, "order")
    H.eq(plan.steps[1].now, true, "the first can be bought now")
    local step = plan.steps[2]
    H.same(step.missing, { honor = 7000, marks = { [DARKSPEAR] = 10 } }, "what is missing for the next")
    -- 10 marks at 2 a game are 5 games of 400 Honor, the other 5,000 Honor 12.5 games of any battleground
    H.same(step.games, { [1157] = 5, any = 12.5 }, "its games")
    H.eq(string.format("%.3f", step.hours), "5.833", "17.5 games of 20 minutes")
    H.eq(plan.total.hours ~= nil, true, "a total")
end)

H.test("FRV-1117: what is still missing decides from the first game on, not the whole price", function()
    local ns = Load()
    -- 38.8 points for 9,350 Honor and 15 marks of which 12 are missing, 27 points for 7,500 Honor with every mark held
    local state = { trinketFirst = false, bonus = {}, values = { [B_CHEST] = WORN.chest + 38.8, [B_FEET] = WORN.feet + 27 },
        honor = 6061, marks = { [ARATHI] = 3, [DARKSPEAR] = 14 } }
    local list = { { 3, "loss", 19.4, 384, 1 }, { 3, "loss", 21.9, 419, 1 } }
    for count = 0, 2 do
        state.play = Play(ns, { unpack(list, 1, count) })
        H.same(ns.MakePlan(Hunter(ns, state)).aim.items, { B_FEET }, count .. " games: the boots")
    end
end)

H.test("FRV-1099: before the first game something goes before the trinket that waits for its rank, as with rates", function()
    local ns = Load()
    local state = { honor = 15000, marks = FULL, rank = { level = 1, total = 800, weekLevel = 6 }, pace = 900 }
    for _, play in ipairs({ "rates", false }) do
        state.play = play == false and Play(ns, {}) or nil
        local plan = ns.MakePlan(Hunter(ns, state))
        H.eq(plan.steps[1].now, true, "the first step can be bought now")
        H.same(Steps(plan)[1], Set({ B_FEET, B_HANDS }), "boots and gauntlets")
        H.eq(plan.steps[1].why, "before", "why")
        H.same(plan.aim.items, { TRINKET }, "the trinket stays the aim")
    end
end)

H.test("FRV-1099: a pinned aim that waits does not let the Honor run into its cap, and keeps its price", function()
    local ns = Load()
    -- Rank 14 is never reached at 300 Rank Points a week
    local function Pinned(over)
        local state = { pin = BOW, honor = 24000, marks = FULL, rank = { level = 3, total = 2800, weekLevel = 14 }, pace = 300 }
        for key, value in pairs(over or {}) do state[key] = value end
        local plan = ns.MakePlan(Hunter(ns, state))
        H.same(plan.aim.items, { BOW }, "the bow stays the aim")
        return plan, plan.steps[1]
    end
    local plan, first = Pinned()
    H.eq(plan.aim.wait, nil, "its rank is not in sight")
    H.eq(tostring(first.now) .. " " .. first.why, "true cap", "something can be bought now")
    H.eq(first.price.honor <= 12000, true, "and leaves the bow's Honor")
    plan, first = Pinned({ play = false })
    H.eq(plan.aim.wait, nil, "no game recorded, its rank not in sight")
    H.eq(tostring(first.now) .. " " .. first.why, "true cap", "no game recorded")
    plan, first = Pinned({ rank = { level = 13, total = ns.RANK_TOTALS[14] - 300, weekLevel = 14 } })
    H.eq(plan.aim.wait > 0, true, "a week's Rank Points to go: its rank is in sight")
    H.eq(tostring(first.now) .. " " .. first.why, "true cap", "in sight too, while the Honor is nearly full")
    H.eq(first.price.honor <= 12000, true, "and leaves the bow's Honor")
    -- the legs take 9,000 Honor and 15 Warsong Gulch marks
    local only = { values = { [BOW] = VALUES[BOW], [B_LEGS] = VALUES[B_LEGS] }, trinketFirst = false }
    local function First(over)
        for key, value in pairs(only) do over[key] = value end
        return select(2, Pinned(over)).items
    end
    H.same(First({ honor = 21000 }), { B_LEGS }, "below 90% too while its rank is not in sight")
    H.same(First({ honor = 20999 }), { BOW }, "one Honor too few would be left")
    local prices = { [BOW] = { honor = 12000, marks = { [WARSONG] = 15 } } }
    H.same(First({ prices = prices }), { B_LEGS }, "15 of 30 marks are left")
    prices[BOW].marks[WARSONG] = 16
    H.same(First({ prices = prices }), { BOW }, "a mark too few would be left")
end)

H.test("FRV-1140: a pinned aim that lacks marks holds back only what takes the Honor or marks it needs", function()
    local ns = Load()
    -- the boots take 7,500 Honor and 10 Darkspear Islands marks and need no rank, the legs 9,000 and 15 of Warsong Gulch
    local function First(over)
        local state = { pin = B_FEET, honor = 24000, marks = { [WARSONG] = 30 }, trinketFirst = false,
            values = { [B_FEET] = VALUES[B_FEET], [B_LEGS] = VALUES[B_LEGS] } }
        for key, value in pairs(over or {}) do state[key] = value end
        local plan = ns.MakePlan(Hunter(ns, state))
        H.same(plan.aim.items, { B_FEET }, "the boots stay the aim")
        return plan.steps[1]
    end
    local first = First()
    H.same(first.items, { B_LEGS }, "the legs take none of the marks the boots lack")
    H.eq(tostring(first.now) .. " " .. first.why, "true cap", "why")
    H.same(First({ marks = { [WARSONG] = 30, [DARKSPEAR] = 9 } }).items, { B_LEGS }, "some of them held")
    H.same(First({ honor = 22499 }).items, { B_FEET }, "below 90% of the cap the boots are played for")
    -- what the boots need is never spent
    local function Priced(legs, feet, marks)
        return First({ marks = marks, prices = { [B_LEGS] = { honor = legs[1], marks = legs[2] },
            [B_FEET] = { honor = feet[1], marks = feet[2] } } }).items
    end
    local lacking = { [WARSONG] = 30 }
    H.same(Priced({ 16500, { [WARSONG] = 15 } }, { 7500, { [DARKSPEAR] = 10 } }, lacking), { B_LEGS }, "their Honor is left")
    H.same(Priced({ 16501, { [WARSONG] = 15 } }, { 7500, { [DARKSPEAR] = 10 } }, lacking), { B_FEET }, "one Honor too few")
    local both = { [DARKSPEAR] = 10, [WARSONG] = 15 }
    H.same(Priced({ 9000, { [WARSONG] = 15 } }, { 7500, both }, lacking), { B_LEGS }, "15 Warsong Gulch marks are left")
    H.same(Priced({ 9000, { [WARSONG] = 16 } }, { 7500, both }, lacking), { B_FEET }, "a Warsong Gulch mark too few")
    H.same(Priced({ 9000, { [DARKSPEAR] = 5 } }, { 7500, { [DARKSPEAR] = 10 } }, { [DARKSPEAR] = 9 }), { B_FEET },
        "it would take marks the boots lack")
end)

H.test("FRV-1099: while the game does not tell the rank, what needs none is not held back", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, { honor = 15000, marks = FULL, rank = false }))
    H.eq(tostring(plan.steps[1].now) .. " " .. plan.steps[1].why, "true before", "the first step can be bought now")
    H.eq(plan.steps[1].price.honor <= 15000 - 5250, true, "and leaves the trinket's Honor")
    H.same(plan.aim.items, { TRINKET }, "the trinket stays the aim")
end)

H.test("a faction's and a class's rewards only, prices seen at the vendor before the built-in ones", function()
    local ns = Load()
    local state = Hunter(ns, { trinketFirst = false, values = { [B_HANDS] = 60 },
        prices = { [B_HANDS] = { honor = 100, marks = {} } } })
    H.eq(ns.MakePlan(state).steps[1].price.honor, 100, "seen")
    state.faction = "Horde"
    H.eq(#ns.MakePlan(state).steps, 0, "the Alliance's gauntlets are not for the Horde")
    state.faction, state.class = "Alliance", "MAGE"
    H.eq(#ns.MakePlan(state).steps, 0, "nor for a mage")
end)

H.test("every class and faction gets a plan that ends", function()
    local ns = Load()
    for class in pairs(ns.CLASS_BITS) do
        for _, faction in ipairs({ "Alliance", "Horde" }) do
            local values, count = {}, 0
            for id, item in pairs(ns.ITEMS) do
                if not item.essential then values[id] = item.quality * 10 + id % 7 end
            end
            local plan = ns.MakePlan(Hunter(ns, { class = class, faction = faction, values = values, worn = {},
                dual = class == "ROGUE" }))
            for _, step in ipairs(plan.steps) do
                count = count + #step.items
                H.eq(step.price.honor <= 25000, true, class .. " " .. faction .. ": no step costs more than the cap")
                for _, id in ipairs(step.items) do
                    H.eq(ns.IsForClass(id, class, faction), true, class .. " " .. faction .. " " .. id)
                end
            end
            H.eq(count > 8, true, class .. " " .. faction .. " has steps")
        end
    end
end)

H.test("when a rank is reached: the weekly cap, the pace, the rest of this week", function()
    local ns = Load()
    local totals = ns.RANK_TOTALS
    local rank = { level = 11, total = totals[11], weekLevel = 11 }
    local hours = ns.RankHours(rank, totals, nil, 10, 0.5)
    H.eq(hours[11] .. " " .. hours[12] .. " " .. hours[13] .. " " .. hours[14], "0 5 15 25", "with the cap")
    -- 1,000 Rank Points a week, none left under this week's cap: Rank 12 takes 2,500 from the next week on
    hours = ns.RankHours(rank, totals, 1000, 10, 1)
    H.eq(hours[12] .. " " .. hours[13], "35 61.5", "by the pace")
    -- a pace above the cap waits for the week
    hours = ns.RankHours(rank, totals, 9000, 10, 1)
    H.eq(string.format("%.1f", hours[12]), "12.8", "never before the week allows it")
    -- behind the cap: what this week still allows counts
    hours = ns.RankHours({ level = 5, total = 6140, weekLevel = 12 }, totals, 1000, 10, 1)
    H.eq(string.format("%.1f", hours[6]), "6.1", "610 Rank Points")
    H.eq(hours[5], 0, "held")
    -- a new week just began: what its cap allows is not there before it is earned
    -- the same week in Europe, whose cap is a rank ahead: it goes on from the cap the game tells (FRV-1166)
    H.eq(ns.RankHours({ level = 12, total = totals[12], weekLevel = 12 }, totals, nil, 10, 0.5)[14], 15, "the Americas")
    H.eq(ns.RankHours({ level = 12, total = totals[12], weekLevel = 13 }, totals, nil, 10, 0.5)[14], 5, "Europe")
    hours = ns.RankHours({ level = 12, total = totals[12], weekLevel = 13 }, totals, nil, 10, 1)
    H.eq(hours[12] .. " " .. tostring(hours[13] > 0), "0 true", "Rank 13 in a new week")
end)

H.test("the pace the plan counts on", function()
    local ns = Load()
    local none = ns.AllRates({})
    local pace, estimate = ns.PlanPace(none, nil, 10, nil, 0)
    H.eq(pace .. " " .. tostring(estimate), "2312.5 true", "the estimate")
    H.same({ ns.PlanPace(none, nil, 10, 1800, 2) }, { 1800, false }, "whole weeks")
    H.eq(select(2, ns.PlanPace(none, nil, 10, 300, 0)), true, "not a week's beginning")
    local rates = { all = { known = true, winRate = 0.5, rank = { queued = 200 } } }
    H.same({ ns.PlanPace(rates, { total = 18000, weekCap = 19100 }, 10, 1800, 2) }, { 2000, false }, "the games")
    H.same({ ns.PlanPace(rates, { total = 19100, weekCap = 19100 }, 10, 1800, 2) }, { nil, false }, "at the cap")
    H.same({ ns.PlanPace(rates, { total = 19100, weekCap = 21750 }, 10, 1800, 2) }, { 2000, false },
        "the next week, its cap not reached")
end)

H.test("a pinned reward the game has not loaded, in a slot that holds nothing", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, { pin = NECK, values = {}, worn = {} }))
    H.same(plan.aim.items, { NECK }, "still the aim")
    H.eq(plan.aim.gain, 0, "its worth is not known")
end)

-- An entry of ns.PlayRates as text: minutes, Honor and marks a game, estimate
local function Entry(entry)
    return string.format("%.1f %.1f %.2f %s", entry.hours * 60, entry.honor, entry.marks or 0, tostring(entry.estimate))
end

H.test("what the battlegrounds pay before the first game: the same everywhere, none is the best", function()
    local ns = Load()
    -- one left early, one at the Honor cap: neither tells what a game pays
    for _, list in ipairs({ {}, { { 2, "left", 4, 30, 0 } }, { { 2, "win", 20, 10, 3, { capped = true, marksFull = true } } } }) do
        local play = Play(ns, list)
        H.eq(play.best .. " " .. play.own, "any 0", "none known")
        H.eq(Entry(play.any), "20.0 400.0 0.00 true", "the built-in game")
        for _, mark in ipairs(ns.MARKS) do
            H.eq(Entry(play[mark.battleground]), "20.0 400.0 2.00 true", "the same in each")
        end
    end
end)

H.test("a battleground's own games count from the first one, filled up to three with the average of all", function()
    local ns = Load()
    local list = { { 3, "loss", 20, 400, 1 }, { 3, "loss", 20, 400, 1 }, { 3, "loss", 20, 400, 1 } }
    local play = Play(ns, list)
    H.eq(play.best .. " " .. play.own, "3 1", "the only one known")
    H.eq(Entry(play[3]), "20.0 400.0 1.00 nil", "three games: its own alone")
    H.eq(Entry(play[2]), "20.0 400.0 1.00 true", "none: the average of all")
    -- one won Warsong Gulch of 2,000 Honor in 10 minutes: the average of all is 800 in 17.5
    list[4] = { 2, "win", 10, 2000, 3 }
    play = Play(ns, list)
    H.eq(play.best .. " " .. play.own, "2 2", "it pays the most at once")
    H.eq(Entry(play[2]), "15.0 1200.0 2.00 true", "one of its own, two of the average")
    H.eq(Entry(play[3]), "20.0 400.0 1.00 nil", "Arathi Basin as before")
    H.eq(Entry(play[1]), "17.5 800.0 1.50 true", "one never played: the average alone, and not the best")
    -- a second one, lost: its own average 1,100 in 10 minutes, of all 680 in 16
    list[5] = { 2, "loss", 10, 200, 1 }
    H.eq(Entry(Play(ns, list)[2]), "12.0 960.0 1.80 true", "two of its own, one of the average")
    list[6] = { 2, "loss", 10, 200, 1 }
    H.eq(Entry(Play(ns, list)[2]), "10.0 800.0 1.67 nil", "three: its own alone")
end)

H.test("a game left early and one at the Honor cap count as from three games on", function()
    local ns = Load()
    -- left early: in the averages, but no game of its own
    local play = Play(ns, { { 3, "loss", 20, 400, 1 }, { 2, "left", 20, 800, 0 } })
    H.eq(play.best .. " " .. play.own, "3 1", "only Arathi Basin is known, whatever the other gave")
    H.eq(Entry(play[2]), "20.0 600.0 2.00 true", "the average of all")
    -- at the cap: no Honor and no length of its own, but its marks
    play = Play(ns, { { 3, "loss", 20, 400, 1 }, { 2, "win", 10, 5, 3, { capped = true } } })
    H.eq(play.best .. " " .. play.own, "3 1", "its Honor is not known")
    H.eq(Entry(play[2]), "15.0 300.0 2.33 true", "one win's marks, two of the estimate")
end)

H.test("what the battlegrounds pay: an own rate, or the average and the estimate of marks", function()
    local ns = Load()
    local games = {}
    for i = 1, 4 do
        games[i] = { battleground = i == 4 and 3 or 2, result = i < 3 and "win" or "loss", entered = i * 3600,
            left = i * 3600 + 900, queue = 300, honor = i == 4 and 100 or 500, marks = i < 4 and { [WARSONG] = 3 } or nil }
    end
    local play = ns.PlayRates(ns.AllRates(games))
    H.eq(play.best, 2, "the best Honor an hour")
    H.eq(string.format("%.3f %.0f %d %s", play[2].hours, play[2].honor, play[2].marks, tostring(play[2].estimate)),
        "0.333 500 3 nil", "its own")
    H.eq(string.format("%.3f %.0f %.2f %s", play[3].hours, play[3].honor, play[3].marks, tostring(play[3].estimate)),
        "0.333 300 1.33 true", "one game of 100 Honor without a mark, filled up with the average and the estimate")
    H.eq(string.format("%.3f %.0f %d %s", play[1].hours, play[1].honor, play[1].marks, tostring(play[1].estimate)),
        "0.333 400 2 true", "the average of all, the marks by the share of wins")
end)

H.test("FRV-1162: a battleground whose queue was never read has the average wait, and the Honor its games gave", function()
    local ns = Load()
    local games = {}
    for i = 1, 6 do
        local read = i > 3
        games[i] = { battleground = read and 2 or 3, result = "loss", entered = i * 7200, left = i * 7200 + 1200,
            queue = read and 600 or nil, honor = read and 400 or 300 }
    end
    local rates = ns.AllRates(games)
    local play = ns.PlayRates(rates)
    H.eq(Entry(play[3]), "30.0 300.0 1.00 nil", "20 minutes and the 10 of the others, 300 Honor")
    H.eq(Entry(play[2]), "30.0 400.0 1.00 nil", "its own wait")
    -- 900 Honor an hour inside, more than the other's 800 with its queue
    H.eq(play.best, 2, "the best with both waits counted")
    H.eq(string.format("%.0f %.0f", play[3].honor / play[3].hours, rates[3].honor.queued), "600 600", "the table's number")
end)

H.test("FRV-1255: Honor for a reward that waits for its rank comes from battlegrounds with Rank Points", function()
    local ns = Load()
    -- Alterac Valley pays 1,500 Honor an hour, Warsong Gulch 1,200
    local list = {}
    for i = 1, 3 do
        list[i] = { 1, "win", 20, 500, 0, { rank = 0 } }
        list[3 + i] = { 2, "win", 20, 400, 0, { rank = 100 } }
    end
    local rates = ns.AllRates(Games(list))
    local play = ns.PlayRates(rates)
    H.eq(play.best .. " " .. play.rankBest, "1 2", "the best, and the best with Rank Points")
    H.eq(ns.PlayRates(rates, { total = 5, weekCap = 5 }).rankBest, nil, "at the week's cap it makes no difference")
    H.eq(Play(ns, { unpack(list, 1, 3) }).rankBest, "any", "no other battleground known")
    H.eq(Play(ns, { unpack(list, 4, 6) }).rankBest, nil, "the best one gives them")
    -- the bow takes 12,000 Honor and Rank 14, the cloak Rank 3, which he has
    local function Aim(id, over)
        local state = { play = play, values = { [id] = 200 }, trinketFirst = false, marks = FULL }
        for key, value in pairs(over or {}) do state[key] = value end
        return ns.MakePlan(Hunter(ns, state)).aim
    end
    H.same(Aim(CLOAK).games, { [1] = 9 }, "4,500 Honor where it comes fastest")
    H.same(Aim(BOW).games, { [2] = 30 }, "12,000 Honor with Rank Points")
    H.same(Aim(BOW, { rank = { level = 14, total = 24750, weekLevel = 14 } }).games, { [1] = 24 }, "its rank is reached")
    local context = { play = play, rank = { level = 3, total = 2800, weekLevel = 3 }, rankTotals = ns.RANK_TOTALS, weekHours = 10,
        weekLeft = 1, pace = 1000, faction = "Alliance", name = function(id) return "Item " .. id end }
    Has(ns.StepLine(Aim(BOW), context), "Item 272841: 12,000 Honor to go: Warsong Gulch pays you best of those with Rank Points "
        .. "(about 1,200 an hour), about 10 h. It also needs Rank 14")
    context.play = Play(ns, { unpack(list, 1, 3) })
    Has(ns.StepLine(Aim(BOW, { play = context.play }), context), "Item 272841: 12,000 Honor to go: play any battleground but "
        .. "Alterac Valley, which gives no Rank Points: about 8 h (an estimate). It also needs Rank 14")
end)

H.test("FRV-1255: what is bought before an aim that waits for its rank is paid with Rank Points too", function()
    local ns = Load()
    local list = {}
    for i = 1, 3 do
        list[i] = { 1, "win", 20, 500, 0, { rank = 0 } }
        list[3 + i] = { 2, "win", 20, 400, 0, { rank = 100 } }
    end
    local rates = ns.AllRates(Games(list))
    local function Plan(over, rank)
        local state = { play = ns.PlayRates(rates, rank), trinketFirst = false, marks = FULL, pin = E_HEAD,
            values = { [B_HEAD] = VALUES[B_HEAD], [E_HEAD] = VALUES[E_HEAD] } }
        for key, value in pairs(over or {}) do state[key] = value end
        return ns.MakePlan(Hunter(ns, state))
    end
    local other = "Fastest Honor with Rank Points for you: Warsong Gulch (about 1,200 an hour)"
    -- the blue helm needs no rank, its seal Rank 13
    local plan = Plan()
    local step = ns.StepToDo(plan)
    H.same(step.items, { B_HEAD }, "the blue helm first")
    H.eq(step.rank .. " " .. step.wait .. " " .. plan.aim.rank, "0 0 13", "it needs no rank, the aim does")
    H.eq(step.games[1], nil, "none of its games in Alterac Valley")
    H.eq(string.format("%.3f", step.games[2] / 3), string.format("%.3f", step.earn), "20 minutes each")
    H.eq(ns.QueueAdvice(step, rates), other, "the advice")
    local context = { play = ns.PlayRates(rates), rank = { level = 3, total = 2800, weekLevel = 3 }, rankTotals = ns.RANK_TOTALS,
        weekHours = 10, weekLeft = 1, pace = 1000, faction = "Alliance", name = function(id) return "Item " .. id end }
    Has(ns.StepLine(step, context), "Warsong Gulch pays you best of those with Rank Points (about 1,200 an hour)")
    -- another reward that the saving rule buys before the bow, which waits for Rank 14
    plan = Plan({ pin = BOW, values = { [BOW] = 200, [CLOAK] = 100 } })
    H.same(plan.steps[1].items, { CLOAK }, "the cloak first")
    H.same(plan.steps[1].games, { [2] = 11.25 }, "4,500 Honor with Rank Points")
    H.same(plan.aim.items, { BOW }, "the aim stays the bow")
    -- at the week's cap it makes no difference
    plan = Plan(nil, { total = 5, weekCap = 5 })
    H.eq(ns.StepToDo(plan).games[2], nil, "at the week's cap")
end)

-- Arathi Basin: 500 Honor and a mark in 10 minutes, the others 200 in 30
local WORTH = { [WARSONG] = 100, [ARATHI] = 100, [ALTERAC] = 75, [DARKSPEAR] = 100, all = 500 }
local function RichPlay(ns)
    local list = {}
    for i = 1, 3 do
        list[#list + 1] = { 3, "loss", 10, 500, nil, { marks = { [ARATHI] = 1 } } }
        list[#list + 1] = { 2, "loss", 30, 200, 1 }
    end
    return ns.PlayRates(ns.AllRates(Games(list)), nil, WORTH)
end

H.test("the marks of the games for Honor are handed in: fewer hours, and none of those marks is left (FRV-1254)", function()
    local ns = Load()
    local play = RichPlay(ns)
    H.eq(play.best .. " " .. string.format("%.2f", play[3].gain), "3 533.33", "a mark is a third of a turn-in")
    H.eq(play.keep.best .. " " .. tostring(play.keep[3].gain), "3 nil", "and without them")
    local function Plan(over)
        local state = { play = play, trinketFirst = false, pin = B_HANDS, values = { [B_HANDS] = 100 } }
        for key, value in pairs(over) do state[key] = value end
        return ns.MakePlan(Hunter(ns, state))
    end
    -- 7,500 Honor and no mark missing
    local marks = { [WARSONG] = 10 }
    local step = Plan({ marks = marks }).steps[1]
    H.eq(string.format("%.2f %.3f", step.games[3], step.hours), "14.06 2.344", "with their marks")
    step = Plan({ marks = marks, play = play.keep }).steps[1]
    H.eq(string.format("%.3f %.3f", step.games[3], step.hours), "15.000 2.500", "all marks kept")
end)

H.test("marks that a later step would miss are kept: the plan goes without turn-ins (FRV-1254)", function()
    local ns = Load()
    local play = RichPlay(ns)
    -- the chest's 1,850 Honor beyond its 15 marks' games bring marks the cloak needs, whose own games bring more Honor
    -- than it costs
    local state = Hunter(ns, { play = play, trinketFirst = false, pin = B_CHEST, values = { [B_CHEST] = 100, [CLOAK] = 30 } })
    local plan = ns.MakePlan(state)
    H.same({ plan.steps[1].items[1], plan.steps[2].items[1] }, { B_CHEST, CLOAK })
    H.eq(plan.play, play.keep, "handing in would delay the cloak")
    H.eq(state.play, play.keep, "and the texts go by the same")
    local handing = plan.Times(0, {}, play)
    local keeping = plan.Times(0, {})
    H.eq(handing[1] < keeping[1] and handing[2] > keeping[2], true, "the chest earlier, the cloak later")
    H.eq(ns.NoneLater(keeping, handing), false)
    H.eq(ns.NoneLater({ 1, false, 3 }, { 1, 2, 3 }), true, "one out of sight does not count")
end)

H.test("the built-in weights: every class has a profile, every profile a name, ratings per percent", function()
    local ns = Load()
    for class in pairs(ns.CLASS_BITS) do
        H.eq(ns.WEIGHTS[ns.CLASS_WEIGHTS[class]] ~= nil, true, class)
    end
    H.eq(#ns.WEIGHTS_ORDER, 5, "profiles")
    for _, profile in ipairs(ns.WEIGHTS_ORDER) do
        H.eq(type(ns.L.PROFILES[profile]), "string", profile)
        H.eq(ns.WEIGHTS[profile].estimate == true, profile ~= "ranged", profile .. " is an estimate")
    end
    local weights = ns.WEIGHTS.ranged.stats
    H.eq(string.format("%.2f", ns.StatsValue({ ITEM_MOD_AGILITY_SHORT = 10, ITEM_MOD_STAMINA_SHORT = 10,
        ITEM_MOD_CRIT_RATING_SHORT = 14, ITEM_MOD_HIT_RANGED_RATING_SHORT = 10, RESISTANCE0_NAME = 100,
        ITEM_MOD_UNKNOWN_SHORT = 99 }, weights)), "41.80", "10 + 7 + 10.8 + 12 + 2")
    local dps = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 }
    H.eq(string.format("%.1f %.1f", ns.StatsValue(dps, weights, true), ns.StatsValue(dps, weights)), "42.8 3.0",
        "a bow and a sword")
end)

-- A hunter's client: env.stats = { [item] = GetItemStats' answer }, env.notLoaded = { [item] = true }, env.bags
local function Client(env)
    env.honor, env.bags, env.notLoaded = 9000, { { 6948, 1 }, { WARSONG, 10 } }, {}
    env.stats = {}
    env.names = { [B_HANDS] = "Premier Chainmail Gauntlets", [B_FEET] = "Premier Chainmail Boots",
        [E_FEET] = "Premier Knight-Commander's Boots" }
    env.UnitFactionGroup = function() return "Alliance" end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 3 or 0 end,
        GetContainerItemID = function(_, slot) return env.bags[slot] and env.bags[slot][1] end,
        GetContainerItemInfo = function(_, slot) return { stackCount = env.bags[slot][2] } end
    }
    env.GetInventoryItemID = function(_, slot) return slot == 10 and 15063 or nil end
    env.GetInventoryItemLink = function(_, slot) return slot == 10 and "|Hitem:15063:904::::|h[Devilsaur]|h" or nil end
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
    end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return { renownLevel = 5, renownReputationEarned = 890, renownLevelThreshold = 1500,
                currentWeekProgressiveMaxLevel = 12 }
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 1797998400 - env.clock end }
    env.asked = {}
    env.C_Item = {
        GetItemInfo = function(item)
            local id = type(item) == "number" and item or tonumber(item:match("item:(%d+)"))
            if env.notLoaded[id] then return nil end
            return env.names[id] or "Item " .. id, "|Hitem:" .. id .. "::::::|h[" .. (env.names[id] or id) .. "]|h"
        end,
        GetItemInfoInstant = function() return 1, "", "", "INVTYPE_HAND" end,
        GetItemStats = function(link)
            H.eq(link:find("item:%d+:904"), nil, "no enchant")
            return env.stats[tonumber(link:match("item:(%d+)"))]
        end,
        RequestLoadItemDataByID = function(id) env.asked[id] = (env.asked[id] or 0) + 1 end
    }
    env.stats = { [15063] = { ITEM_MOD_AGILITY_SHORT = 5 }, [B_HANDS] = { ITEM_MOD_AGILITY_SHORT = 30 },
        [B_FEET] = { ITEM_MOD_AGILITY_SHORT = 10 } }
end

local function Started(before, data)
    local ns, env = Load(nil, data, function(env)
        Client(env)
        if before then before(env) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    local function Type(text)
        env.printed = {}
        env.SlashCmdList.FPG(text)
        return P.Plain(env)
    end
    return ns, env, Type
end

local function Char(env)
    return env.ForeverPvPGearingDB.characters["6842-Elfiehu Ntress"]
end

H.test("/fpg plan: the aim, what comes after and what it rests on", function()
    local _, env, Type = Started()
    local text = Type("plan")
    Has(text, "[FPG] Your next PvP reward: |Hitem:274445")
    Has(text, "Worth 60.0 points more than your gear, costs 5,250 Honor + 1g 50s")
    Has(text, "|h[274445]|h: you can buy it now: Master Sergeant Biggins, Champion's Hall, Stormwind (75.2, 67.3)")
    Has(text, "Why now: the PvP trinket comes first")
    Has(text, "After it:")
    -- 9,000 Honor and the gauntlets' marks: they come sooner than both pieces together
    Has(text, "2. |Hitem:272715::::::|h[Premier Chainmail Gauntlets]|h: +25.0, costs 7,500 Honor + 10 Warsong Gulch marks, "
        .. "about 3.1 hours from now")
    Has(text, "3. |Hitem:272713::::::|h[Premier Chainmail Boots]|h: +30.0, costs 7,500 Honor + 10 Darkspear Islands marks, "
        .. "about 9.4 hours from now; completes a set's bonus for 2 pieces")
    Has(text, "Values: built-in weights Ranged physical, your class's starting choice (/fpg weights)")
    Has(text, "Times are hours in battlegrounds and their queues, at 10 a week")
    Has(text, "Still an estimate, with fewer than 3 games of your own: Warsong Gulch, Arathi Basin, Alterac Valley, "
        .. "Darkspear Islands")
    -- bought: the gauntlets next to each other
    env.bags[3] = { TRINKET, 1 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(2)
    H.eq(Type("plan"):find("274445"), nil, "the trinket is owned")
end)

H.test("/fpg plan with rates: the hours, the rank and what is missing", function()
    local _, env, Type = Started()
    local games = {}
    for i = 1, 4 do
        games[i] = { battleground = 2, result = "win", entered = env.clock - 86400 + i * 3600, queue = 60,
            left = env.clock - 86400 + i * 3600 + 900, honor = 320, rank = 100, marks = { [WARSONG] = 2 } }
    end
    Char(env).games = games
    env.honor = 1250
    local text = Type("plan")
    -- 1,200 Honor in an hour with the queue
    Has(text, "4,000 Honor to go: about 1,200 Honor an hour in Warsong Gulch, the only one I know yet: about 3 h 20 min")
    Has(text, "from now; completes a set's bonus for 2 pieces")
    Has(text, "Times are hours in battlegrounds and their queues, at 10 a week")
    Has(text, "Still an estimate, with fewer than 3 games of your own: Arathi Basin, Alterac Valley, Darkspear Islands")
    H.eq(text:find("The time to a rank is still an estimate"), nil, "the pace is measured")
end)

H.test("a plan for a class without weights of its own says they are an estimate", function()
    local _, _, Type = Started(function(env) env.UnitClass = function() return "Magier", "MAGE", 8 end end)
    Has(Type("plan"), "Values: built-in weights Caster damage, your class's starting choice (/fpg weights), an estimate")
end)

H.test("items the game has not loaded are asked for, then the plan is printed", function()
    local _, env, Type = Started(function(env) env.notLoaded[B_FEET] = true end)
    H.eq(Type("plan"), "", "it waits")
    H.eq(env.asked[B_FEET], 1, "asked once")
    env.notLoaded[B_FEET] = nil
    env.FireEvent("ITEM_DATA_LOAD_RESULT", B_FEET, true)
    env.Advance(1)
    Has(P.Plain(env), "Premier Chainmail Boots")
    H.eq(P.Plain(env):find("has not loaded"), nil, "all there")
    env.notLoaded[B_FEET] = true
    Type("weights healer")
    Type("plan")
    env.Advance(10)
    Has(P.Plain(env), "Not counted, the game has not loaded them yet: 1 items")
end)

H.test("the PvP trinket is asked for too: the plan names it", function()
    local _, env, Type = Started(function(env) env.notLoaded[TRINKET] = true end)
    H.eq(Type("plan"), "", "it waits")
    H.eq(env.asked[TRINKET], 1, "asked")
    env.notLoaded[TRINKET] = nil
    env.Advance(1)
    Has(P.Plain(env), "Your next PvP reward: |Hitem:274445")
end)

H.test("a reward whose rank the new week allows but the player lacks cannot be bought now", function()
    -- the last game ended at last week's cap
    local _, env, Type = Started(function(env)
        env.honor, env.bags[3] = 25000, { B_HEAD, 1 }
        env.C_MajorFactions.GetMajorFactionProgressionInfo = function()
            return { renownLevel = 12, renownReputationEarned = 0, renownLevelThreshold = 1000,
                currentWeekProgressiveMaxLevel = 13 }
        end
    end)
    Char(env).games = { { battleground = "WSG", entered = 1, left = 2, result = "win", rankCapped = true } }
    Type("pin " .. E_HEAD)
    local text = Type("plan")
    Has(text, "needs Rank 13. You are Rank 12 with 1,000 Rank Points to go; this week's cap allows Rank 13")
    H.eq(text:find("you can buy it now"), nil, "not now")
end)

H.test("ranks the client has not loaded are not held", function()
    local _, env, Type = Started()
    env.C_MajorFactions.GetTotalReputationForRenownLevel = function() return 0 end
    Type("pin " .. BOW)
    -- 81.6 hours at 10 a week
    Has(Type("plan"), "It also needs Rank 14. You are Rank 5 with 18,860 Rank Points to go; this week's cap allows Rank 12: "
        .. "about 8 weeks (an estimate)")
end)

H.test("pin, unpin and skip by a link, an ID or a name, saved per character", function()
    local _, env, Type = Started()
    Has(Type("pin |cff0070dd|Hitem:272715::::|h[Premier Chainmail Gauntlets]|h|r"), "Pinned, your aim until you buy it: |Hitem:272715")
    H.eq(Char(env).pin, B_HANDS, "by its link")
    Has(Type("plan"), "Your next PvP reward: |Hitem:272715")
    Has(P.Plain(env), "Why now: you pinned it")
    Type("pin chainmail boots")
    H.eq(Char(env).pin, B_FEET, "by its name")
    Has(Type("skip 272713"), "Left out of the plan: |Hitem:272713")
    H.eq(Char(env).pin, nil, "a skipped one is not pinned")
    H.same(Char(env).skip, { [B_FEET] = true }, "saved")
    H.eq(Type("plan"):find("Chainmail Boots"), nil, "not in the plan")
    Has(Type("skip"), "Left out of the plan (skip one again to bring it back):")
    Has(Type("skip 272713"), "Back in the plan: |Hitem:272713")
    Has(Type("skip"), "No reward is left out of the plan")
    Type("skip 272713")
    Type("pin 272713")
    H.same(Char(env).skip, {}, "pinning brings it back")
    Has(Type("unpin"), "No longer pinned: |Hitem:272713")
    Has(Type("unpin"), "No reward is pinned")
    Has(Type("pin premier chain"), "Failed to find one reward. 2 of your class's rewards have 'premier chain' in their name")
    Has(Type("pin dragon"), "Failed to find this PvP reward of your class")
    Has(Type("pin 272453"), "Failed to find this PvP reward of your class")
    Has(Type("pin"), "Wrong number of arguments for 'pin' (expected an item's link, ID or name)")
    -- bought: no longer pinned
    Type("pin 272715")
    env.bags[3] = { B_HANDS, 1 }
    Type("plan")
    H.eq(Char(env).pin, nil, "owned")
    Has(Type("pin 272715"), "You already have it")
end)

H.test("/fpg trinket and /fpg weights", function()
    local _, env, Type = Started()
    Has(Type("trinket"), "Buy the PvP trinket first: off")
    H.eq(env.ForeverPvPGearingSettings.trinketFirst, false, "saved")
    H.eq(Type("plan"):find("274445"), nil, "not in the plan")
    Has(Type("trinket"), "first: on")
    Has(Type("weights"), "What values the items: Ranged physical")
    Has(P.Plain(env), "2. Melee Agility (built-in)")
    Has(Type("weights 2"), "Items are valued by Melee Agility")
    H.same(Char(env).weights, { profile = "agility" }, "saved")
    Has(Type("plan"), "Values: built-in weights Melee Agility (/fpg weights), an estimate")
    Has(Type("weights healer"), "Items are valued by Healer")
    Has(Type("weights 9"), "Failed to find '9'")
end)

-- Pawn with two visible scales and one hidden; a value is the item's Agility times the scale's factor
local function Pawn(env)
    env.factor = { PvE = 1, ["My PvP"] = 2, Other = 9 }
    env.PawnIsReady = function() return true end
    env.PawnGetAllScalesEx = function()
        return { { Name = "PvE", LocalizedName = "PvE", IsVisible = true },
            { Name = "My PvP", LocalizedName = "My PvP", IsVisible = true },
            { Name = "Other", LocalizedName = "Other", IsVisible = false } }
    end
    env.PawnGetItemData = function(link) return { id = tonumber(link:match("item:(%d+)")) } end
    env.PawnGetSingleValueFromItem = function(item, scale)
        local value = (env.stats[item.id] or {}).ITEM_MOD_AGILITY_SHORT * env.factor[scale]
        return value + 100, value
    end
    env.PawnGetItemValue = function(stats, _, _, scale)
        return ((stats.Agility or 0) + (stats.Stamina or 0)) * env.factor[scale]
    end
    env.PawnResetTooltips = function() end
end

H.test("with Pawn: its PvP scale, without the enchants, flat worth on its points", function()
    local _, env, Type = Started(Pawn)
    local text = Type("plan")
    Has(text, "Values: Pawn's scale My PvP (/fpg weights)")
    -- 20 Agility and 20 Stamina are 34 by the built-in weights and 80 by this scale: the trinket's 60 becomes 141.2
    Has(text, "Worth 141.2 points")
    -- the gauntlets 60 - 10 worn, the boots 20 and the bonus' 40
    Has(text, "+50.0, costs 7,500 Honor + 10 Warsong Gulch marks")
    Has(text, "+60.0, costs 7,500 Honor + 10 Darkspear Islands marks")
    Has(Type("weights"), "3. Ranged physical (built-in)")
    Type("weights pve")
    H.same(Char(env).weights, { scale = "PvE" }, "chosen")
    Has(Type("plan"), "+25.0, costs 7,500 Honor + 10 Warsong Gulch marks")
    -- the scale changes in Pawn
    env.factor.PvE = 3
    env.PawnResetTooltips()
    Has(Type("plan"), "+75.0, costs 7,500 Honor + 10 Warsong Gulch marks")
    -- Pawn off at the next login: the class's profile
    env.PawnIsReady = nil
    Has(Type("plan"), "Values: built-in weights Ranged physical")
    H.same(Char(env).weights, { scale = "PvE" }, "the choice is kept")
end)

H.test("hidden and missing answers leave a plan or an error, never a Lua error", function()
    local _, env, Type = Started(function(env)
        env.C_Item.GetItemStats = function() return SECRET end
    end)
    Has(Type("plan"), "Your next PvP reward")
    env.C_Item = nil
    Type("weights healer")
    Type("plan")
    env.Advance(10)
    Has(P.Plain(env), "the game has not loaded them yet")
    _, env, Type = Started(function(env) env.UnitClass = function() return SECRET, SECRET end end)
    Has(Type("plan"), "Failed to make the plan. The game does not tell your class and faction now")
    Has(Type("debug"), "plan: the game does not tell your class and faction now")
end)

H.test("the plan is made again only after a change or a minute", function()
    local ns, env = Started()
    local plan = ns.GetPlan(true)
    H.eq(ns.GetPlan(), plan, "nothing changed")
    ns.PlanChanged()
    local new = ns.GetPlan()
    H.eq(new ~= plan, true, "after a change")
    local told = 0
    ns.OnPlanChanged(function(now)
        told = told + 1
        H.eq(now, ns.GetPlan(), "the new plan is told")
    end)
    env.Advance(1)
    H.eq(told, 1, "one change, told once")
    new = ns.GetPlan()
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(2)
    H.eq(told, 1, "a reading that brings nothing new is no change")
    for _ = 1, 3 do ns.PlanChanged() end
    env.Advance(2)
    H.eq(told, 2, "the changes of a moment are told once")
    new = ns.GetPlan()
    env.Advance(30)
    H.eq(ns.GetPlan(), new, "no change")
    env.Advance(31)
    H.eq(ns.GetPlan() ~= new, true, "the waits get shorter")
end)

H.test("FRV-1106: gold looted makes a new plan only while a price may lack it", function()
    local _, env, Type
    local ns
    ns, env, Type = Started(function(env)
        env.money = 14000
        env.GetMoney = function() return env.money end
    end)
    local told = 0
    ns.OnPlanChanged(function() told = told + 1 end)
    local function Money(money)
        env.money = money
        env.FireEvent("PLAYER_MONEY")
        env.Advance(2)
        return told
    end
    Has(Type("plan"), "10s to go")
    H.eq(ns.GetPlan().aim.now, false, "too little for the trinket")
    H.eq(Money(15000), 1, "enough now")
    H.eq(ns.GetPlan().aim.now, true, "it can be bought")
    H.eq(Money(16000), 1, "more changes nothing")
    H.eq(Char(env).money, 16000, "saved all the same")
    H.eq(Money(100), 2, "spent")
    H.eq(ns.GetPlan().aim.missing.gold, 14900, "missing again")
end)

H.test("an item the game does not have is asked for three times, then it no longer counts as loading", function()
    local ns, env = Started(function(new) new.notLoaded[BOW] = true end)
    for _ = 1, 5 do
        env.FireEvent("ITEM_DATA_LOAD_RESULT", BOW, false)
        env.Advance(2)
    end
    H.eq(env.asked[BOW], 3, "asked")
    H.eq(select(2, ns.GetPlan(true)).loading, 0, "loading")
    -- one that comes at the second try counts
    env.notLoaded = { [NECK] = true }
    ns.SetWeights({ profile = "caster" })
    env.Advance(1)
    H.eq(select(2, ns.GetPlan()).loading, 1, "its value is missing")
    env.FireEvent("ITEM_DATA_LOAD_RESULT", NECK, false)
    env.Advance(1)
    env.notLoaded = {}
    env.FireEvent("ITEM_DATA_LOAD_RESULT", NECK, true)
    env.Advance(1)
    H.eq(select(2, ns.GetPlan()).loading, 0, "there")
end)
