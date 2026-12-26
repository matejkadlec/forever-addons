local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's marks the plan does not need (FRV-1167, Marks.lua): which quest takes them for whom, what can be
-- handed in now and for how much Honor, the texts and the tooltip, and that the Plan tab, the alert and the marks'
-- tooltip say the same.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895
local GENERAL = "Alliance Brigadier General (Stormwind)"

-- What Marks.lua asks for: held and needed = { [mark] = how many }; over: { level, faction, honor, cap, done = quests
-- done, rewards = measured, bags }
local function Case(ns, held, needed, over)
    over = over or {}
    local marks = {}
    for i, mark in ipairs(ns.MARKS) do
        local count = held[mark.item] or 0
        marks[i] = { item = mark.item, battleground = mark.battleground, held = count, full = count >= 27 }
    end
    local plan = { total = { marks = needed or {} } }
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

H.test("spare marks: threes of what no purchase of the plan needs", function()
    local ns = Load()
    H.same(Texts(ns, { [ARATHI] = 7 }), { "Exchange 6 Arathi Basin marks for 200 Honor Points at " .. GENERAL }, "7: 6")
    H.same(Texts(ns, { [ARATHI] = 2 }), {}, "too few")
    H.same(Texts(ns, { [ARATHI] = 20 }, { [ARATHI] = 18 }), {}, "a later step needs them")
    H.same(Texts(ns, { [ARATHI] = 20 }, { [ARATHI] = 30 }), {}, "more than there are")
    H.same(Texts(ns, { [ARATHI] = 20 }, { [ARATHI] = 16 }), { "Exchange 3 Arathi Basin marks for 100 Honor Points at "
        .. GENERAL }, "what is above it")
end)

H.test("several kinds: the most Honor first, and the quest that takes all four before them", function()
    local ns = Load()
    H.same(Texts(ns, { [WARSONG] = 3, [ALTERAC] = 12 }), {
        "Exchange 12 Alterac Valley marks for 300 Honor Points at " .. GENERAL,
        "Exchange 3 Warsong Gulch marks for 100 Honor Points at " .. GENERAL }, "two kinds")
    H.same(Texts(ns, { [WARSONG] = 3, [ARATHI] = 3 })[1], "Exchange 3 Warsong Gulch marks for 100 Honor Points at "
        .. GENERAL, "as much each: in the order of the marks")
    local all = { [WARSONG] = 3, [ARATHI] = 4, [ALTERAC] = 5, [DARKSPEAR] = 3 }
    H.same(Texts(ns, all), { "Exchange 3 marks of each battleground for 500 Honor Points at " .. GENERAL }, "all four")
    all[ARATHI] = 10
    H.same(Texts(ns, all), { "Exchange 3 marks of each battleground for 500 Honor Points at " .. GENERAL,
        "Exchange 6 Arathi Basin marks for 200 Honor Points at " .. GENERAL }, "and what is left of one")
    H.eq(#Texts(ns, all, { [DARKSPEAR] = 1 }), 3, "one of them needed: each by itself")
end)

H.test("not more than fits under the Honor cap, all lines together", function()
    local ns = Load()
    local held = { [WARSONG] = 9, [ARATHI] = 6 }
    H.eq(#Texts(ns, held, nil, { honor = 25000 }), 0, "full")
    H.eq(#Texts(ns, held, nil, { honor = 24901 }), 0, "a turn-in would lose some")
    H.same(Texts(ns, held, nil, { honor = 24750 }), { "Exchange 6 Warsong Gulch marks for 200 Honor Points at " .. GENERAL },
        "two of five")
    H.same(Texts(ns, held, nil, { honor = 24600 }), { "Exchange 9 Warsong Gulch marks for 300 Honor Points at " .. GENERAL,
        "Exchange 3 Arathi Basin marks for 100 Honor Points at " .. GENERAL }, "four of five")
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
        "Exchange 6 Arathi Basin marks for 220 Honor Points at " .. GENERAL })
    -- below level 60, and the Horde
    H.same(Texts(ns, { [ARATHI] = 7, [ALTERAC] = 9 }, nil, { level = 45, faction = "Horde" }), {
        "Exchange 6 Arathi Basin marks for 80 Honor Points at Horde Warbringer (Orgrimmar)" })
    H.same(Texts(ns, { [DARKSPEAR] = 30 }, nil, { level = 29 }), {}, "none it can take")
end)

H.test("without a known number it says so", function()
    local ns = Load()
    for _, bracket in ipairs(ns.MARK_QUESTS[ARATHI].brackets) do bracket.honor = nil end
    H.same(Texts(ns, { [ARATHI] = 7 }), { "Exchange 6 Arathi Basin marks for Honor at " .. GENERAL })
end)

H.test("the tooltip: the quest, how often, what it pays, the time it saves, the bank", function()
    local ns = Load()
    local offers, _, _, char = Case(ns, { [ARATHI] = 7 })
    local play = { best = 2, [2] = { hours = 0.25, honor = 300, marks = 2 } }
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
        "Also: Exchange 3 Alterac Valley marks for 75 Honor Points at " .. GENERAL, "those without a line")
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
        local offers, plan, status, char = Case(ns, ...)
        local texts = {}
        for i, task in ipairs(ns.MarkTasks(plan, status, offers, char)) do texts[i] = task.text end
        return texts, ns.FullMarkText(plan, status.marks[2], offers, char)
    end
    local lines, reason = Full({ [ARATHI] = 28 }, { [ARATHI] = 20 })
    H.eq(reason, "Exchange 6 Arathi Basin marks for 200 Honor Points at " .. GENERAL)
    H.same(lines, { reason .. ". Do it before more are lost" })
    lines, reason = Full({ [ARATHI] = 28 }, { [ARATHI] = 28 })
    H.eq(reason, "The plan needs them: buy with them, or hand in 3 at " .. GENERAL .. " before more are lost")
    H.same(lines, { "Your Arathi Basin marks are nearly full (28 of 30). " .. reason })
    lines, reason = Full({ [ARATHI] = 28 }, nil, { honor = 24990 })
    H.eq(reason, "Your Honor has no room for what they pay: spend Honor first")
    H.same(lines, { "Your Arathi Basin marks are nearly full (28 of 30). " .. reason })
    _, reason = Full({ [ARATHI] = 28 }, nil, { level = 19 })
    H.eq(reason, "They can be handed in from level 20 on")
    H.same(Full({ [ARATHI] = 7 }), { "Exchange 6 Arathi Basin marks for 200 Honor Points at " .. GENERAL }, "not full")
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
    H.same(Lines(tab), { "Exchange 6 Arathi Basin marks for 200 Honor Points at " .. GENERAL,
        "Exchange 3 Warsong Gulch marks for 100 Honor Points at " .. GENERAL }, "two lines at most")
    tab.offers[2].scripts.OnEnter(tab.offers[2])
    Has(table.concat(env.tip, "\n"), "Also: Exchange 3 Alterac Valley marks for 75 Honor Points")
    tab.offers[1].scripts.OnEnter(tab.offers[1])
    H.eq(table.concat(env.tip, "\n"):find("Also:", 1, true), nil, "in the last one's only")
    tab.offers[1].scripts.OnClick(tab.offers[1])
    H.eq(P.Plain(env), "[FPG] Your quest giver: Alliance Brigadier General, Stormwind (about 81.2, 38.3)", "the way")
    -- three of them handed in
    env.bags[1][2] = 4
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(2)
    H.eq(Lines(tab)[1], "Exchange 3 Warsong Gulch marks for 100 Honor Points at " .. GENERAL)
    H.eq(Lines(tab)[2], "Exchange 3 Arathi Basin marks for 100 Honor Points at " .. GENERAL)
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
