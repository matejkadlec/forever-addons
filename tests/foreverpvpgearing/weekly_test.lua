local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's Field of Honor weeks and spare marks (FRV-690): the open week from the quests' states, its line and
-- what the advice adds of it, the marks above the plan's needs, what a turn-in gave and its place in the Rank Point pace
-- (Weekly.lua); then TurnIns.lua, the window and the reminder on a faked client.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895
local WSG, AB, AV = 2, 3, 1
local WIZZIK = "Wizzik Dustfizz, Gadgetzan, Tanaris (about 51.9, 27.2)"
local GENERAL = "Alliance Brigadier General, Stormwind (about 81.2, 38.3)"
local WEEK, NOW = 7 * 24 * 3600, 1797500000

-- The quest of a week
local function Quest(number) return 96911 + number end

-- A character of level 60 whose weeks have these states: the first ones done, then those named by their number
local function Char(done, states, over)
    local char = { level = 60, quests = {}, rank = { level = 5, total = 6140, weekLevel = 13 } }
    for number = 1, 10 do char.quests[Quest(number)] = number <= done and "done" or "off" end
    for number, state in pairs(states or {}) do char.quests[Quest(number)] = state end
    for key, value in pairs(over or {}) do char[key] = value end
    return char
end

local function Open(ns, char)
    local week = ns.OpenWeek(char)
    return week and week.number .. " " .. week.state .. (week.maybe and " maybe" or "")
end

H.test("the shipped weeks: ten quests, their battlegrounds and people known to the AddOn", function()
    local ns = Load()
    H.eq(#ns.WEEKLY_QUESTS, 10)
    for number, week in ipairs(ns.WEEKLY_QUESTS) do
        H.eq(week.quest, Quest(number), "in the order of the client's quest line")
        H.eq(week.kind ~= nil, number <= 8, "what week " .. number .. " asks for")
        if week.kind then
            H.eq(type(ns.L.WEEKLY_OBJECTIVES[week.kind]), "string", week.kind)
            H.eq(week.battleground ~= nil, week.kind == "battles" or week.kind == "kills", "a battleground")
        end
    end
    for _, mark in ipairs(ns.MARKS) do
        for faction, npc in pairs(ns.TURN_IN_GIVERS) do
            H.eq(#ns.MARK_TURN_INS[mark.item][faction], 2, "the first and the later turn-ins")
            Has(ns.VendorPlace(ns.QUEST_GIVERS[npc]), faction == "Horde" and "Orgrimmar (about" or "Stormwind (about")
        end
    end
    H.eq(ns.VendorPlace(ns.QUEST_GIVERS[ns.WEEKLY_GIVER]), WIZZIK)
end)

H.test("the open week: one in the quest log, else the first that is not done", function()
    local ns = Load()
    H.eq(Open(ns, Char(0)), "1 off", "none done")
    H.eq(Open(ns, Char(3)), "4 off", "three done")
    H.eq(Open(ns, Char(3, { [4] = "on" })), "4 on", "taken")
    H.eq(Open(ns, Char(3, { [4] = "ready" })), "4 ready", "to be handed in")
    H.eq(Open(ns, Char(3, { [6] = "on" })), "6 on", "one in the quest log is open, whatever the order")
    H.eq(Open(ns, Char(10)), nil, "all done")
    H.eq(Open(ns, Char(3, nil, { level = 59 })), nil, "too low")
    H.eq(Open(ns, { quests = {} }), nil, "level not told")
    H.eq(Open(ns, Char(3, nil, { quests = {} })), nil, "quests not told")
    -- the week of the season: Rank 7 is what the fourth week's cap reaches
    H.eq(Open(ns, Char(3, nil, { rank = { weekLevel = 7 } })), "4 off", "this week's")
    H.eq(Open(ns, Char(4, nil, { rank = { weekLevel = 7 } })), nil, "not before its week")
    H.eq(Open(ns, Char(4, { [5] = "on" }, { rank = { weekLevel = 7 } })), "5 on", "but one the player has")
    H.eq(Open(ns, Char(4, nil, { rank = false })), "5 off", "the rank not told")
    -- what weeks 9 and 10 ask for is not known, nor that they are offered
    H.eq(Open(ns, Char(8)), "9 off maybe")
    H.eq(Open(ns, Char(8, { [9] = "on" })), "9 on", "in the quest log it is there")
end)

H.test("the week's line and tooltip", function()
    local ns = Load()
    local function Text(...) return ns.WeekText(ns.OpenWeek(Char(...))) end
    H.eq(Text(3), "week 4 is open (3 Arathi Basin battles): " .. WIZZIK)
    H.eq(Text(0), "week 1 is open (win 10 duels): " .. WIZZIK)
    H.eq(Text(2), "week 3 is open (25 enemy players killed in Warsong Gulch): " .. WIZZIK)
    H.eq(Text(7), "week 8 is open (25 players killed in the Battle Ring at Gurubashi Arena): " .. WIZZIK)
    H.eq(Text(3, { [4] = "on" }), "week 4 is in your quest log (3 Arathi Basin battles). Hand it in to " .. WIZZIK)
    H.eq(Text(3, { [4] = "ready" }), "week 4 is finished. Hand it in to " .. WIZZIK)
    H.eq(Text(8), "week 9 may be open, what it asks for is not known: " .. WIZZIK)
    H.eq(Text(8, { [9] = "on" }), "week 9 is in your quest log. Hand it in to " .. WIZZIK)
    -- in the chat the objective is light blue, and nothing else
    local function Chat(...) return P.Marked(ns.WeekText(ns.OpenWeek(Char(...)), ns.ToDo)) end
    H.eq(Chat(0), "week 1 is open (<blue>win 10 duels<white>): " .. WIZZIK)
    H.eq(Chat(3, { [4] = "on" }), "week 4 is in your quest log (<blue>3 Arathi Basin battles<white>). Hand it in to "
        .. WIZZIK)
    H.eq(Chat(3, { [4] = "ready" }), "week 4 is finished. Hand it in to " .. WIZZIK)
    H.eq(Chat(8), "week 9 may be open, what it asks for is not known: " .. WIZZIK)
    H.eq(Chat(8, { [9] = "on" }), "week 9 is in your quest log. Hand it in to " .. WIZZIK)
    local week = ns.OpenWeek(Char(3))
    H.same(ns.WeekTip(week, nil), { "Field of Honor week 4", "Reward: not known yet, it is measured when you hand it in",
        "Take the quest first: only what you do after that counts", "Click: show the way" }, "not measured")
    week = ns.OpenWeek(Char(3, { [4] = "on" }))
    H.same(ns.WeekTip(week, { [Quest(4)] = { honor = 300, rank = 1750 } }), { "Field of Honor week 4",
        "Reward: 300 Honor, 1,750 Rank Points", "Click: show the way" }, "measured")
    H.eq(ns.WeekTip(week, { [Quest(4)] = { rank = 750 } })[2], "Reward: Honor not known, 750 Rank Points", "a part")
end)

H.test("the advice names the week a battleground serves", function()
    local ns = Load()
    local on, off = ns.OpenWeek(Char(3, { [4] = "on" })), ns.OpenWeek(Char(3))
    local aim = { missing = { honor = 0, marks = { [ARATHI] = 6 } } }
    local rates = ns.AllRates({})
    local advice = "Queue Arathi Basin: you need 6 of its marks (about 3 games, an estimate)"
    H.eq(ns.QueueAdvice(aim, rates, nil, on), advice .. ", and it counts for Field of Honor week 4", "in the quest log")
    H.eq(ns.QueueAdvice(aim, rates, nil, off), advice .. ", and it counts for Field of Honor week 4 once you have its quest",
        "not taken yet")
    H.eq(ns.QueueAdvice(aim, rates, nil, ns.OpenWeek(Char(3, { [4] = "ready" }))), advice, "finished")
    H.eq(ns.QueueAdvice(aim, rates, nil, ns.OpenWeek(Char(0, { [1] = "on" }))), advice, "duels")
    H.eq(ns.QueueAdvice(aim, rates, { total = 5, weekCap = 5 }, on), advice .. ", and it counts for Field of Honor week 4. "
        .. ns.L.ADVICE_CAP, "at the cap")
    aim.missing.marks = { [WARSONG] = 6 }
    H.eq(ns.QueueAdvice(aim, rates, nil, on), "Queue Warsong Gulch: you need 6 of its marks (about 3 games, an estimate). "
        .. "Arathi Basin counts for Field of Honor week 4", "another battleground")

    -- the line of a step
    local play = { best = AB, own = 2, [WSG] = { hours = 0.25, honor = 300, marks = 2 }, [AB] = { hours = 0.5, honor = 300, marks = 2 } }
    local context = { name = function() return "Boots" end, faction = "Alliance", weekHours = 10, weekLeft = 1,
        rank = { level = 9, total = 1 }, rankTotals = {}, play = play, week = on }
    local step = { items = { 272713 }, price = { honor = 1, gold = 0, marks = {} }, rank = 0, wait = 0, now = false,
        missing = { honor = 600, marks = {} }, earn = 1, games = { [AB] = 2 }, bonuses = {} }
    H.eq((ns.StepLine(step, context)), "Boots: 600 Honor to go: Arathi Basin pays you best (about 600 an hour), about 1 h, "
        .. "and it counts for Field of Honor week 4", "Honor")
    step.missing, step.games = { honor = 0, marks = { [WARSONG] = 2, [ARATHI] = 2 } }, { [WSG] = 1, [AB] = 1 }
    H.eq((ns.StepLine(step, context)), "Boots: 2 Warsong Gulch marks and 2 Arathi Basin marks to go, about 1 Warsong Gulch "
        .. "and 1 Arathi Basin games (about 1 h at your rates), and Arathi Basin counts for Field of Honor week 4", "marks")
    step.missing.marks[ARATHI], step.games[AB] = nil, nil
    H.eq((ns.StepLine(step, context)):find("Field of Honor", 1, true), nil, "none of its battlegrounds")
end)

H.test("spare marks: what is there above the plan's needs, three for a turn-in", function()
    local ns = Load()
    local plan = { total = { marks = { [WARSONG] = 10, [ARATHI] = 30, [DARKSPEAR] = 4 } } }
    local status = { marks = { { item = WARSONG, battleground = WSG, held = 12, full = false },
        { item = ARATHI, battleground = AB, held = 28, full = true }, { item = ALTERAC, battleground = AV, held = 7 },
        { item = DARKSPEAR, battleground = 1157, held = 29, full = true } } }
    local texts = {}
    for i, entry in ipairs(ns.SpareMarks(plan, status)) do texts[i] = ns.SpareText(entry) end
    H.same(texts, { "Your Arathi Basin marks are nearly full (28 of 30) and the plan needs them: buy with them, or hand in 3 "
        .. "before more are lost", "7 Alterac Valley marks are spare: 2 turn-ins",
        "25 Darkspear Islands marks are spare: 8 turn-ins. Hand them in before more are lost" }, "two Warsong Gulch are too few")
    plan.total.marks[ALTERAC] = 4
    local alterac = ns.SpareMark(plan, status.marks[3])
    H.eq(ns.SpareText(alterac), "3 Alterac Valley marks are spare: 1 turn-in", "one")
    H.eq(ns.TurnInText(alterac, "Alliance"), "3 are spare: 1 turn-in (3 marks) at " .. GENERAL)
    H.eq(ns.TurnInText(ns.SpareMark(plan, status.marks[4]), "Horde"), "25 are spare: 8 turn-ins (3 marks each) at "
        .. "Horde Warbringer, Orgrimmar (about 80.7, 30.5)")
    local char = { level = 60, faction = "Alliance" }
    H.same(ns.SpareTip(alterac, char, nil), { "A turn-in takes 3 Alterac Valley marks", GENERAL,
        "Reward: not known yet, it is measured when you hand it in", "Click: show the way" })
    H.eq(ns.SpareTip(alterac, char, { [8375] = { honor = 100 } })[3], "Reward: 100 Honor", "the first time's")
    local rewards = { [8375] = { honor = 100 }, [8383] = { honor = 75 } }
    H.eq(ns.SpareTip(alterac, char, rewards)[3], "Reward: 75 Honor", "what the next one pays")
    -- nothing is measured below level 60, and what is measured at 60 is no promise there
    char.level = 59
    H.same(ns.SpareTip(alterac, char, rewards), { "A turn-in takes 3 Alterac Valley marks", GENERAL, "Reward: not known",
        "Click: show the way" }, "level 59")
    char.level = nil
    H.eq(ns.SpareTip(alterac, char, nil)[3], "Reward: not known", "level not told")
end)

local function Reading(honor, rank) return { honor = honor, honorCap = 25000, rank = rank, rankCap = 19100 } end

H.test("what a turn-in gave, and when it is no measure of what the quest pays", function()
    local ns = Load()
    H.eq(ns.StartTurnIn(nil, 7, Reading(0, 0)), nil, "another quest")
    local watch = ns.StartTurnIn(nil, Quest(4), Reading(1000, 5000))
    H.same({ ns.TurnInGain(watch, Reading(1000, 5000)) }, { {}, false }, "nothing yet")
    H.same({ ns.TurnInGain(watch, Reading(1300, 5000)) }, { { honor = 300 }, false }, "the Rank Points are missing")
    local after = Reading(1300, 5750)
    local gain, whole = ns.TurnInGain(watch, after)
    H.same({ gain, whole }, { { honor = 300, rank = 750 }, true })
    local char, rewards = { level = 60 }, {}
    ns.EndTurnIn(char, rewards, watch, gain, after, NOW)
    H.same(rewards, { [Quest(4)] = { honor = 300, rank = 750, time = NOW } }, "for every character")
    H.same(char, { level = 60, turnIns = { [Quest(4)] = { time = NOW, rank = 750 } } }, "for the pace")

    -- cut by a cap: the part is no measure, and an earlier one stays
    after = Reading(25000, 19100)
    gain = ns.TurnInGain(ns.StartTurnIn(nil, Quest(4), Reading(24900, 19000)), after)
    H.same(gain, { honor = 100, rank = 100, capped = true })
    ns.EndTurnIn(char, rewards, watch, gain, after, NOW + 5)
    H.same(rewards[Quest(4)], { honor = 300, rank = 750, time = NOW }, "kept")
    H.eq(char.turnIns[Quest(4)].rank, 100, "what the week had of it")

    -- marks give no Rank Points; two at once cannot be told apart
    watch = ns.StartTurnIn(nil, 8403, Reading(0, 5000))
    H.same({ ns.TurnInGain(watch, Reading(100, 5000)) }, { { honor = 100 }, true }, "marks")
    char, rewards = { level = 60 }, {}
    ns.StartTurnIn(watch, 8408, Reading(0, 5000))
    ns.EndTurnIn(char, rewards, watch, { honor = 200 }, Reading(200, 5000), NOW)
    H.same({ char, rewards }, { { level = 60 }, {} }, "nothing kept")

    -- the Alterac Valley quests can be handed in from level 51 on: no measure of what they pay at 60
    for level, kept in pairs({ [51] = false, [59] = false, [60] = true }) do
        rewards = {}
        ns.EndTurnIn({ level = level }, rewards, ns.StartTurnIn(nil, 8375, Reading(0, 5000)), { honor = 100 },
            Reading(100, 5000), NOW)
        H.eq(rewards[8375] ~= nil, kept, "level " .. level)
    end
end)

H.test("the Rank Points of the turn-ins are a source of their own in the pace", function()
    local ns = Load()
    H.eq(ns.TurnInPace(Char(0), NOW), 0, "none yet")
    local char = Char(1, nil, { turnIns = { [Quest(1)] = { time = NOW - 100, rank = 500 } } })
    H.eq(ns.TurnInPace(char, NOW), 500, "one this week")
    char.turnIns[Quest(2)] = { time = NOW - 50, rank = 700 }
    H.eq(ns.TurnInPace(char, NOW), 600, "several caught up on: one a week")
    char.turnIns = { [Quest(1)] = { time = NOW - 2 * WEEK, rank = 500 }, [Quest(2)] = { time = NOW - 5 * WEEK, rank = 900 } }
    H.eq(ns.TurnInPace(char, NOW), 250, "one in two weeks, the old one out")
    H.eq(ns.TurnInPace(Char(10, nil, { turnIns = char.turnIns }), NOW), 0, "none is left to come")

    local rates = { all = { known = true, winRate = 0.5, rank = { queued = 200 } } }
    H.same({ ns.PlanPace(rates, nil, 10, nil, 0, 500) }, { 2500, false }, "beside the games'")
    H.same({ ns.PlanPace(rates, nil, 10, 2700, 2, 500) }, { 2700, false }, "whole weeks have both in them already")
    H.same({ ns.PlanPace(ns.AllRates({}), nil, 10, nil, 0, 500) }, { 2812.5, true }, "beside the estimate")
    H.same({ ns.PlanPace(ns.AllRates({}), nil, 10, 1800, 2, 500) }, { 1800, false }, "only the weeks known")
    H.same({ ns.PlanPace(rates, { total = 5, weekCap = 5 }, 10, nil, 0, 500) }, { nil, false }, "at the cap")
end)

--------------------------------------------------------------------------------
-- In the game
--------------------------------------------------------------------------------

-- A hunter of level 60 at Rank 5; env.done = the weeks done, env.log = { [quest] = "on" or "ready" }, env.total = the
-- Rank Points, env.bags = { { item, count }, ... }. env.other = a finished quest beside the weeks (false: none),
-- env.listed and env.flagged = the clock from which on the client lists finished quests and answers for one
local function Client(env)
    env.honor, env.total, env.done, env.log, env.instance = 1000, 5300, 3, {}, 0
    env.bags = { { 6948, 1 }, { ALTERAC, 7 } }
    env.other, env.listed, env.flagged = 5261, 0, 0
    env.UnitFactionGroup = function() return "Alliance" end
    env.UnitLevel = function() return 60 end
    env.GetInstanceInfo = function() return "", "", 0, "", 0, 0, false, env.instance end
    env.GetInventoryItemID = function() return nil end
    env.C_QuestLog = {
        IsQuestFlaggedCompleted = function(id)
            return env.clock >= env.flagged and (id == env.other or id >= Quest(1) and id <= Quest(env.done))
        end,
        GetAllCompletedQuestIDs = function()
            local list = {}
            if env.clock < env.listed then return list end
            list[1] = env.other or nil
            for number = 1, env.done do list[#list + 1] = Quest(number) end
            return list
        end,
        IsOnQuest = function(id) return env.log[id] ~= nil end,
        ReadyForTurnIn = function(id) return env.log[id] == "ready" or nil end
    }
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 5 or 0 end,
        GetContainerItemID = function(_, slot) return env.bags[slot] and env.bags[slot][1] end,
        GetContainerItemInfo = function(_, slot) return { stackCount = env.bags[slot][2] } end
    }
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
    end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return { renownLevel = 5, renownReputationEarned = env.total - 5000, renownLevelThreshold = 1500,
                currentWeekProgressiveMaxLevel = 13 }
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_Item = {
        GetItemInfo = function(id) return "Item " .. id, "[Item " .. id .. "]", 3 end,
        GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 5 } end
    }
    -- every frame made, to read the window's rows
    local create = env.CreateFrame
    env.made = {}
    env.CreateFrame = function(...)
        local frame = create(...)
        env.made[#env.made + 1] = frame
        return frame
    end
end

local function Started(settings, before, data)
    local ns, env = Load(settings, data, function(new)
        Client(new)
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    local text = P.Plain(env)
    env.printed = {}
    return ns, env, text
end

-- Hand a quest in: gone from the log, its pay there right after the event, or right before it (first)
local function HandIn(env, quest, honor, rank, first)
    local function Pay()
        env.honor, env.total = env.honor + honor, env.total + rank
        env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    end
    env.FireEvent("QUEST_COMPLETE")
    env.log[quest] = nil
    if quest == Quest(env.done + 1) then env.done = env.done + 1 end
    if first then Pay() end
    env.FireEvent("QUEST_TURNED_IN", quest, 0, 0)
    if not first then Pay() end
end

-- The window's rows that show a text and lead somewhere
local function Tasks(env)
    local rows = {}
    for _, frame in ipairs(env.made) do
        if frame.line and frame.line.way and frame:IsShown() then rows[#rows + 1] = frame end
    end
    return rows
end

H.test("the window names the open week and the spare marks, and a click shows the way", function()
    local ns, env = Started()
    env.SlashCmdList.FPG("")
    local rows = Tasks(env)
    H.eq(rows[1].text:GetText(), "Field of Honor: week 4 is open (3 Arathi Basin battles): " .. WIZZIK)
    H.eq(rows[2] and rows[2].text:GetText(), nil, "the plan needs the Alterac Valley marks, or they are too few")
    rows[1].scripts.OnEnter(rows[1])
    H.same(env.tip, ns.WeekTip(ns.OpenWeek(ns.GetCharacter()), nil), "its tooltip")
    env.printed = {}
    rows[1].scripts.OnClick(rows[1], "LeftButton")
    H.eq(P.Plain(env), "[FPG] Your quest giver: " .. WIZZIK, "the way")
    -- every reward left out: no purchase needs a mark any more
    for id in pairs(ns.ITEMS) do ns.GetCharacter().skip = ns.GetCharacter().skip or {}; ns.GetCharacter().skip[id] = true end
    ns.PlanChanged()
    env.Advance(3)
    rows = Tasks(env)
    H.eq(rows[2].text:GetText(), "7 Alterac Valley marks are spare: 2 turn-ins")
    env.printed = {}
    rows[2].scripts.OnClick(rows[2], "LeftButton")
    H.eq(P.Plain(env), "[FPG] Your quest giver: " .. GENERAL)
end)

H.test("a week handed in: told and measured once, gone from the window, the next one open", function()
    local ns, env = Started(nil, function(new) new.log[Quest(4)] = "ready" end)
    env.SlashCmdList.FPG("")
    Has(Tasks(env)[1].text:GetText(), "week 4 is finished")
    env.printed = {}
    HandIn(env, Quest(4), 300, 750)
    env.Advance(12)
    H.eq(P.Plain(env), "[FPG] Field of Honor week 4 handed in: +300 Honor Points, +750 Rank Points", "one line")
    Has(Tasks(env)[1].text:GetText(), "week 5 is open (25 enemy players killed in Arathi Basin)")
    local char = ns.GetCharacter()
    H.eq(char.quests[Quest(4)], "done")
    H.eq(char.turnIns[Quest(4)].rank, 750)
    H.eq(env.ForeverPvPGearingDB.rewards[Quest(4)].honor, 300, "saved for all characters")
    -- marks are measured without a line
    env.printed = {}
    HandIn(env, 8375, 100, 0, true)
    env.Advance(12)
    H.eq(P.Plain(env), "")
    H.eq(env.ForeverPvPGearingDB.rewards[8375].honor, 100)
    H.eq(env.ForeverPvPGearingDB.rewards[8375].rank, nil)
    env.SlashCmdList.FPG("debug")
    Has(P.Plain(env), "Field of Honor: level 60, week 5 (quest 96916) off")
    Has(P.Plain(env), "quest 96915: Honor 300, Rank Points 750")
end)

local function AfterGame(first)
    local ns, env = Started(nil, function(new) new.log[Quest(4)] = "ready" end)
    env.instance = 529
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    env.Advance(600)
    env.instance = 0
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    env.honor, env.total = env.honor + 400, env.total + 150
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    env.Advance(10)
    -- the game's late readings still go on
    HandIn(env, Quest(4), 300, 750, first)
    env.Advance(30)
    local char = ns.GetCharacter()
    H.eq(#char.games, 1)
    H.eq(char.games[1].honor .. " " .. char.games[1].rank, "400 150", "the game's own")
    H.eq(ns.AllRates(char.games).all.rank.game, 150, "and its rate")
    H.eq(char.turnIns[Quest(4)].rank, 750, "the turn-in's")
    H.eq(ns.TurnInPace(char, ns.Now()), 750, "in the pace")
end

H.test("a turn-in right after a battleground is not the battleground's", function()
    AfterGame(false)
    AfterGame(true)
end)

H.test("the reminder at login: once, only while a week is open, with its switch", function()
    local _, env, text = Started()
    Has(text, "[FPG] Field of Honor: week 4 is open (3 Arathi Basin battles): " .. WIZZIK)
    env.FireEvent("QUEST_ACCEPTED", Quest(4))
    env.log[Quest(4)] = "on"
    env.Advance(5)
    H.eq(P.Plain(env):find("Field of Honor", 1, true), nil, "not again")
    local function Told(...) return (select(3, Started(...))):find("Field of Honor", 1, true) ~= nil end
    H.eq(Told({ alertWeekly = false }), false, "switched off")
    H.eq(Told(nil, function(new) new.done = 10 end), false, "all done")
    H.eq(Told(nil, function(new) new.done = 8 end), false, "one that may not be offered yet")
    H.eq(Told(nil, function(new) new.UnitLevel = function() return 40 end end), false, "level 40")
end)

-- A login on a client that tells the finished quests only listed and flagged seconds later (FRV-1118). Runs 60 seconds
-- in small steps with an event of the bags in each of the first ones, Look(ns, env) at every step; returns the
-- namespace, the environment and { { seconds, line }, ... } of the Field of Honor lines
local function LateLogin(done, listed, flagged, data, Look, before)
    local ns, env = Load(nil, data, function(new)
        Client(new)
        new.done, new.listed, new.flagged = done, new.clock + listed, new.clock + flagged
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    local told = {}
    for step = 1, 240 do
        if step <= 80 then env.FireEvent("BAG_UPDATE_DELAYED") end
        env.printed = {}
        env.Advance(0.25)
        for _, line in ipairs(env.printed) do
            if line:find("Field of Honor", 1, true) then told[#told + 1] = { step / 4, line } end
        end
        if Look then Look(ns, env) end
    end
    return ns, env, told
end

-- What a session saves of a character with these weeks done
local function SavedWith(done)
    local ns, env = LateLogin(done, 0, 0)
    H.eq(ns.GetCharacter().quests[Quest(1)], done > 0 and "done" or "off", "read")
    return env.ForeverPvPGearingDB
end

-- When the client tells the finished quests: at once, the list and the answers together, and the answers after the list
local LATE = { { 0, 0 }, { 2, 2 }, { 12, 12 }, { 1, 9 } }

H.test("a client that answers \"not done\" at first: weeks saved as done stay done, no line about week 1", function()
    for _, late in ipairs(LATE) do
        local _, _, told = LateLogin(8, late[1], late[2], SavedWith(8), function(ns)
            local char = ns.GetCharacter()
            for number = 1, 8 do H.eq(char.quests[Quest(number)], "done", "week " .. number) end
            H.eq(Open(ns, char), "9 off maybe", "at every moment")
        end)
        H.eq(#told, 0, "nothing to tell")
    end
end)

H.test("the same with nothing saved: the right week is told, once, after the quests are known", function()
    for _, late in ipairs(LATE) do
        local _, _, told = LateLogin(3, late[1], late[2], nil, function(ns)
            local open = Open(ns, ns.GetCharacter())
            H.eq(open == nil or open == "4 off", true, tostring(open))
        end)
        H.eq(#told, 1, "once")
        Has(told[1][2], "week 4 is open")
        H.eq(told[1][1] >= late[2] + 5 and told[1][1] <= late[2] + 8, true, "a moment after them: " .. told[1][1])
    end
end)

H.test("a week done while the AddOn was off is not told as open from what was saved", function()
    local ns, _, told = LateLogin(5, 6, 6, SavedWith(3))
    H.eq(#told, 1)
    Has(told[1][2], "week 6 is open")
    H.eq(ns.GetCharacter().quests[Quest(4)], "done")
end)

H.test("a character that has done no week is told week 1, also one that has finished no quest at all", function()
    local _, _, told = LateLogin(0, 0, 0)
    H.eq(#told, 1)
    Has(told[1][2], "week 1 is open")
    H.eq(told[1][1] <= 8, true, "some seconds after the login: " .. told[1][1])
    _, _, told = LateLogin(0, 0, 0, nil, nil, function(new) new.other = false end)
    H.eq(#told, 1)
    Has(told[1][2], "week 1 is open")
    H.eq(told[1][1] >= 30 and told[1][1] <= 40, true, "after a longer wait: " .. told[1][1])
end)

H.test("a quest in the log counts at once, one given up only once the quests are known", function()
    local ns, env = Load(nil, SavedWith(3), function(new)
        Client(new)
        new.log[Quest(4)] = "on"
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(3)
    H.eq(Open(ns, ns.GetCharacter()), "4 on", "taken")
    env.log[Quest(4)] = nil
    env.FireEvent("QUEST_REMOVED", Quest(4))
    env.Advance(1)
    H.eq(Open(ns, ns.GetCharacter()), "4 on", "not believed yet")
    env.Advance(2)
    H.eq(Open(ns, ns.GetCharacter()), "4 off", "believed")
    env.log[Quest(4)] = "on"
    env.FireEvent("QUEST_ACCEPTED", Quest(4))
    env.Advance(1)
    env.log[Quest(4)] = nil
    env.FireEvent("QUEST_REMOVED", Quest(4))
    env.Advance(1)
    H.eq(Open(ns, ns.GetCharacter()), "4 off", "at once from then on")
end)

H.test("/fpg debug tells when the first finished quest was told", function()
    local function Debug(env)
        env.printed = {}
        env.SlashCmdList.FPG("debug")
        return P.Plain(env)
    end
    local _, env = LateLogin(3, 2, 4)
    Has(Debug(env), "first finished quest told: 4.0 s after the login; \"not done\" counts: yes")
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    env.Advance(10)
    Has(Debug(env), "told: 4.0 s after the login", "another zone is no login")
    _, env = Load(nil, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    Has(Debug(env), "told: 0.0 s after the /reload; \"not done\" counts: not yet")
    _, env = LateLogin(0, 0, 0, nil, nil, function(new) new.other = false end)
    Has(Debug(env), "told: not yet, or never; \"not done\" counts: yes")
end)

H.test("the way ends when the player talks to the quest giver", function()
    local ns, env = Started(nil, function(new)
        new.UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, position = { x = x, y = y } } end }
        new.C_Map = new.C_Map or {}
        new.C_Map.CanSetUserWaypointOnMap = function() return true end
        new.C_Map.HasUserWaypoint = function() return new.pin ~= nil end
        new.C_Map.GetUserWaypoint = function() return new.pin end
        new.C_Map.ClearUserWaypoint = function() new.pin = nil end
        new.C_Map.SetUserWaypoint = function(point)
            new.pin = point
            return true
        end
    end)
    for _, event in ipairs({ "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING" }) do
        ns.ShowWay(ns.WEEKLY_GIVER)
        H.eq(env.pin.uiMapID, 1446, "Tanaris")
        env.npcGUID = "Creature-0-6842-1-11-1234-00001234"
        env.FireEvent(event)
        H.eq(env.pin ~= nil, true, "someone else")
        env.npcGUID = "Creature-0-6842-1-11-267525-00001234"
        env.FireEvent(event)
        H.eq(env.pin, nil, event)
    end
end)
