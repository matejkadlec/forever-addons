local _, ns = ...

-- Field of Honor and the marks to hand in (FRV-690), pure logic without game calls (tested in
-- tests/foreverpvpgearing/weekly_test.lua): which week is open, its line, its tooltip and what the advice adds of it,
-- the marks the plan does not need and what they can be handed in for, what a turn-in gave, and the Rank Points a week
-- the turn-ins bring. The quests are in Data/Weekly.lua; Character.lua reads their states, TurnIns.lua the turn-ins.

local ipairs = ipairs
local pairs = pairs
local type = type
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat

--------------------------------------------------------------------------------
-- The open week
--------------------------------------------------------------------------------

-- The season's week by the rank its Rank Point cap reaches, the last one while the game does not tell it. No later week
-- of the quests is taken for open
local function SeasonWeek(rank)
    for week, level in ipairs(ns.RANK_WEEKS) do
        if rank and rank.weekLevel and level >= rank.weekLevel then
            return week
        end
    end
    return #ns.WEEKLY_QUESTS
end

-- The Field of Honor week the player can do now: { number, quest, state = "on" (in the quest log), "ready" (to be handed
-- in) or "off" (not taken yet), kind, count, battleground (Data/Weekly.lua), maybe = it may not be offered yet }. One in
-- the quest log, else the first that is not done, since each needs the one before it. nil: none, or the player is too low
-- for them, or the game did not tell. rank: its rank with the running week's cap where the saved one is older
-- (ns.RankNow)
function ns.OpenWeek(char, rank)
    if (char.level or 0) < ns.WEEKLY_LEVEL then
        return nil
    end
    local quests, open = char.quests or {}, nil
    for number, week in ipairs(ns.WEEKLY_QUESTS) do
        local state = quests[week.quest]
        if state == "on" or state == "ready" then
            open = number
            break
        elseif state ~= "done" and not open then
            open = number
        end
    end
    local week = ns.WEEKLY_QUESTS[open or 0]
    local state = week and quests[week.quest]
    if not state or (state == "off" and open > SeasonWeek(rank or char.rank)) then
        return nil
    end
    return { number = open, quest = week.quest, state = state, kind = week.kind, count = week.count,
        battleground = week.battleground, maybe = state == "off" and not week.kind or nil }
end

-- "week 4 is open (3 Arathi Basin battles): Wizzik Dustfizz, Gadgetzan, Tanaris (about 51.9, 27.2)". todo
-- colors the objective (ns.ToDo in the chat, nil in the window)
function ns.WeekText(week, todo)
    local L, place = ns.L, ns.VendorPlace(ns.QUEST_GIVERS[ns.WEEKLY_GIVER])
    if week.maybe then
        return string_format(L.WEEKLY_MAYBE, week.number, place)
    elseif week.state == "ready" then
        return string_format(L.WEEKLY_READY, week.number, place)
    elseif not week.kind then
        return string_format(L.WEEKLY_ON_LOG, week.number, place)
    end
    local objective = string_format(L.WEEKLY_OBJECTIVES[week.kind], week.count, L.BATTLEGROUNDS[week.battleground])
    return string_format(week.state == "on" and L.WEEKLY_ON or L.WEEKLY_OPEN, week.number, (todo or ns.Plain)(objective),
        place)
end

-- What a quest pays as it was measured, by the quests to look for in rewards (ns.EndTurnIn): "300 Honor, 750 Rank
-- Points". What was not measured is "not known yet"
local function RewardText(rewards, quests, withRank)
    local L = ns.L
    for _, quest in ipairs(quests) do
        local reward = rewards and rewards[quest]
        if type(reward) == "table" and (reward.honor or reward.rank) then
            local parts = { reward.honor and string_format(L.PRICE_HONOR, ns.Thousands(reward.honor))
                or string_format(L.REWARD_PART, L.HONOR) }
            if withRank then
                parts[2] = reward.rank and string_format(L.TO_GO_POINTS, ns.Thousands(reward.rank))
                    or string_format(L.REWARD_PART, L.RANK_POINTS)
            end
            return string_format(L.REWARD, table_concat(parts, ", "))
        end
    end
    return L.REWARD_UNKNOWN
end

-- The lines of the week's tooltip. rewards: ForeverPvPGearingDB.rewards
function ns.WeekTip(week, rewards)
    local L = ns.L
    local lines = { string_format(L.WEEKLY_TITLE, week.number), RewardText(rewards, { week.quest }, true) }
    if week.state == "off" then
        lines[#lines + 1] = L.WEEKLY_TAKE
    end
    lines[#lines + 1] = L.CLICK_WAY
    return lines
end

-- "it counts for Field of Honor week 4"; a week not taken yet counts once the player has its quest
local function CountsText(week, name)
    local L = ns.L
    return string_format(week.state == "off" and L.WEEKLY_COUNTS_TAKE or L.WEEKLY_COUNTS, name, week.number)
end

-- What the line adds when one of its battlegrounds ({ [ID] = anything }) serves the open week: ", and Arathi Basin counts
-- for Field of Honor week 4", or "it counts" when the line names no other (only); "" when none does. A week to be handed
-- in needs no more battles
function ns.WeekSuffix(week, battlegrounds, only)
    if not (week and week.battleground and battlegrounds[week.battleground]) or week.state == "ready" then
        return ""
    end
    return string_format(ns.L.WEEKLY_AND, CountsText(week, only and ns.L.WEEKLY_IT
        or ns.L.BATTLEGROUNDS[week.battleground]))
end

-- What the Battlegrounds tab adds to its advice for one battleground (nil: it names none to queue for): ", and it counts
-- for Field of Honor week 4", or in a sentence of its own the battleground that does
function ns.WeekAdvice(week, battleground)
    if not (week and week.battleground) or week.state == "ready" then
        return ""
    elseif week.battleground == battleground then
        return ns.WeekSuffix(week, { [battleground] = true }, true)
    end
    return ". " .. CountsText(week, ns.L.BATTLEGROUNDS[week.battleground])
end

--------------------------------------------------------------------------------
-- Marks to hand in
--------------------------------------------------------------------------------

-- What there is of a mark (an entry of ns.StatusOf's marks) above what the plan's purchases take: { item, battleground,
-- held, full, spare, turnIns = how many times they can be handed in }
function ns.SpareMark(plan, mark)
    local spare = math_max(0, mark.held - (plan.total.marks[mark.item] or 0))
    return { item = mark.item, battleground = mark.battleground, held = mark.held, full = mark.full, spare = spare,
        turnIns = math_floor(spare / ns.TURN_IN_MARKS) }
end

-- The marks worth a line, in the order of ns.MARKS: enough to spare for a turn-in, or nearly full
function ns.SpareMarks(plan, status)
    local list = {}
    for _, mark in ipairs(status.marks) do
        local entry = ns.SpareMark(plan, mark)
        if entry.turnIns > 0 or entry.full then
            list[#list + 1] = entry
        end
    end
    return list
end

-- "7 Alterac Valley marks are spare: 2 turn-ins"; nearly full and all needed: what to do before more are lost
function ns.SpareText(entry)
    local L, name = ns.L, ns.L.BATTLEGROUNDS[entry.battleground]
    if entry.turnIns == 0 then
        return string_format(L.MARKS_NEEDED, name, entry.held, ns.MAX_MARKS, ns.TURN_IN_MARKS)
    end
    local text = string_format(entry.turnIns == 1 and L.MARKS_SPARE_ONE or L.MARKS_SPARE, entry.spare, name,
        entry.turnIns)
    return entry.full and text .. L.MARKS_BEFORE_LOST or text
end

-- The same after "28 of 30", for the alert and the status bar's tooltip, with who takes them
function ns.TurnInText(entry, faction)
    local L, giver = ns.L, ns.QUEST_GIVERS[ns.TURN_IN_GIVERS[faction]]
    local place = giver and ns.VendorPlace(giver) or "?"
    if entry.turnIns == 0 then
        return string_format(L.TURN_IN_NEEDED, ns.TURN_IN_MARKS, place)
    end
    return string_format(entry.turnIns == 1 and L.TURN_IN_SPARE_ONE or L.TURN_IN_SPARE, entry.spare, entry.turnIns,
        ns.TURN_IN_MARKS, place)
end

-- The lines of a spare mark's tooltip for a character. What a turn-in pays is measured at level 60 only (ns.EndTurnIn):
-- below it nothing is promised, and what the quests of level 60 pay is not shown
function ns.SpareTip(entry, char, rewards)
    local L, faction = ns.L, char.faction
    local quests = ns.MARK_TURN_INS[entry.item][faction] or {}
    -- the one that can be handed in again and again pays from the second time on
    local reward = (char.level or 0) >= ns.WEEKLY_LEVEL and RewardText(rewards, { quests[2], quests[1] })
        or L.REWARD_NOT_KNOWN
    return { string_format(L.TURN_IN_TITLE, ns.TURN_IN_MARKS, L.BATTLEGROUNDS[entry.battleground]),
        ns.VendorPlace(ns.QUEST_GIVERS[ns.TURN_IN_GIVERS[faction]]), reward, L.CLICK_WAY }
end

--------------------------------------------------------------------------------
-- What a turn-in gave
--------------------------------------------------------------------------------

-- [quest] = the number of its Field of Honor week, or 0 for one that takes marks
local TRACKED = {}
for number, week in ipairs(ns.WEEKLY_QUESTS) do
    TRACKED[week.quest] = number
end
for _, sides in pairs(ns.MARK_TURN_INS) do
    for _, quests in pairs(sides) do
        for _, quest in ipairs(quests) do
            TRACKED[quest] = 0
        end
    end
end

-- A quest was handed in: the watch for what it gives, nil for a quest that is none of these. before: the reading
-- (ns.GameReading) from before it. watch: the one still running; any other quest makes it mixed, what each gave cannot be
-- told apart then
function ns.StartTurnIn(watch, quest, before)
    local number = TRACKED[quest]
    if watch then
        watch.mixed = true
        if number and number > 0 and not watch.week then
            watch.quest, watch.week = quest, number
        end
        return watch
    elseif not number then
        return nil
    end
    return { quest = quest, week = number > 0 and number or nil, before = before }
end

-- What the turn-in of a watch gave until this reading: { honor, rank, capped = the Honor cap was reached }, a part nil
-- when nothing of it came or it cannot be read; and whether all that can come is there
function ns.TurnInGain(watch, reading)
    local before = watch.before
    local function Gain(name)
        local gain = reading[name] and before[name] and reading[name] - before[name] or 0
        return gain > 0 and gain or nil
    end
    local gain = { honor = Gain("honor"), rank = Gain("rank") }
    gain.capped = reading.honor and reading.honorCap and reading.honor >= reading.honorCap or nil
    return gain, (gain.honor or gain.capped) and (gain.rank or not watch.week) and true or false
end

-- Keep what a turn-in gave: in rewards (of all characters, { [quest] = { honor, rank, time } }) as what the quest pays,
-- unless it was mixed with another one, cut by a cap or below level 60 (the Alterac Valley quests can be handed in from
-- level 51 on, whether they pay the same there is not known), and in char.turnIns ({ [quest] = { time, rank } }) for the
-- pace
function ns.EndTurnIn(char, rewards, watch, gain, reading, now)
    local honor = not gain.capped and gain.honor or nil
    local rank = not (reading.rankCap and reading.rank and reading.rank >= reading.rankCap) and gain.rank or nil
    if not watch.mixed and (honor or rank) and (char.level or 0) >= ns.WEEKLY_LEVEL then
        local known = type(rewards[watch.quest]) == "table" and rewards[watch.quest] or {}
        rewards[watch.quest] = { honor = honor or known.honor, rank = rank or known.rank, time = now }
    end
    if watch.week then
        char.turnIns = type(char.turnIns) == "table" and char.turnIns or {}
        char.turnIns[watch.quest] = { time = now, rank = gain.rank or 0 }
    end
end

--------------------------------------------------------------------------------
-- The Rank Points the turn-ins bring
--------------------------------------------------------------------------------

local WEEK = 7 * 24 * 3600
-- Turn-ins older than this many weeks do not count, as the weeks of ns.RankPace
local PACE_WEEKS = 4

-- The Rank Points a week the player's Field of Honor turn-ins bring, a source beside the battlegrounds: the average of
-- one, times how many a week. One week is offered per PvP week, so several caught up on together count as one a week. 0
-- without any, and once every week is done
function ns.TurnInPace(char, now)
    local sum, count, oldest = 0, 0, now
    for _, turnIn in pairs(type(char.turnIns) == "table" and char.turnIns or {}) do
        if now - turnIn.time < PACE_WEEKS * WEEK then
            sum, count, oldest = sum + turnIn.rank, count + 1, math_min(oldest, turnIn.time)
        end
    end
    local left = false
    for _, week in ipairs(ns.WEEKLY_QUESTS) do
        left = left or (char.quests or {})[week.quest] ~= "done"
    end
    if count == 0 or not left then
        return 0
    end
    return sum / count * math_min(1, count / math_max(1, (now - oldest) / WEEK))
end
