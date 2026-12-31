local _, ns = ...

-- Field of Honor (FRV-690), pure logic without game calls (tested in tests/foreverpvpgearing/weekly_test.lua): the
-- season's week, which quest is open, its line, its tooltip and what the advice adds of it, what a turn-in gave, and the
-- Rank Points a week the turn-ins bring. The quests are in Data/Weekly.lua; Character.lua reads their states, TurnIns.lua
-- the turn-ins.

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

local WEEK = 7 * 24 * 3600
-- Midnight UTC before the season's first week began: on 3 November 2026 in the Americas, some hours to two days later in
-- the other regions
local SEASON_START = 1793664000

-- The season's week that ends at weekEnd, the region's weekly reset (ns.WeekEnd); nil while the client does not tell it.
-- Not by the week's Rank Point cap: that one is a rank higher in Europe than in the Americas in the same week
function ns.SeasonWeek(weekEnd)
    return weekEnd and math_floor((weekEnd - SEASON_START) / WEEK) or nil
end

-- When a week of the season begins, by the end of the running one
function ns.WeekOpens(number, weekEnd)
    return weekEnd + (number - ns.SeasonWeek(weekEnd) - 1) * WEEK
end

-- The Field of Honor week the player can do now: { number, quest, state = "on" (in the quest log), "ready" (to be handed
-- in) or "off" (not taken yet), kind, count, battleground, reward (Data/Weekly.lua) }. One in the quest log, else the
-- first that is not done, since each needs the one before it. nil: none, or the player is too low for them, or its week of
-- the season has not begun or is not known (season: ns.SeasonWeek), or the game did not tell the quests
function ns.OpenWeek(char, season)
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
    if not state or (state == "off" and open > (season or 0)) then
        return nil
    end
    return { number = open, quest = week.quest, state = state, kind = week.kind, count = week.count,
        battleground = week.battleground, reward = week.reward }
end

-- "3 Arathi Basin battles"; with its progress (ns.QuestProgress) "1 of 3 Arathi Basin battles"
function ns.WeekObjective(week, progress)
    local count = progress and not progress.goals and string_format(ns.L.WEEKLY_PROGRESS, progress.have, progress.need)
    return string_format(ns.L.WEEKLY_OBJECTIVES[week.kind], count or week.count, ns.L.BATTLEGROUNDS[week.battleground])
end

-- For the chat: "week 4 is open (3 Arathi Basin battles): Wizzik Dustfizz, Gadgetzan, Tanaris (about 51.9, 27.2)", in the
-- quest log "week 4 is not finished yet: 1 of 3 Arathi Basin battles". Only one the client calls finished names who takes
-- it. todo colors the objective (ns.ToDo). progress (ns.QuestProgress) and goal, the client's own text of the objective
-- for a week without a kind (ns.QuestGoal): of a week in the quest log, nil while the client does not tell them
function ns.WeekText(week, todo, progress, goal)
    local L, place = ns.L, ns.VendorPlace(ns.QUEST_GIVERS[ns.WEEKLY_GIVER])
    if week.state == "ready" then
        return string_format(L.WEEKLY_READY, week.number, place)
    elseif week.state == "on" then
        local left = week.kind and ns.WeekObjective(week, progress) or goal
        if not left then
            return string_format(L.WEEKLY_ON_UNKNOWN, week.number)
        end
        local all = progress and progress.have >= progress.need
        return string_format(all and L.WEEKLY_ON_ALL or L.WEEKLY_ON, week.number, (todo or ns.Plain)(left))
    elseif not week.kind then
        return string_format(L.WEEKLY_OPEN_ONLY, week.number, place)
    end
    return string_format(L.WEEKLY_OPEN, week.number, (todo or ns.Plain)(ns.WeekObjective(week)), place)
end

-- For the Plan tab: "Field of Honor: week 8 is open (Quests tab)"
function ns.WeekTask(week)
    return ns.L.WEEKLY_NAME .. " " .. string_format(ns.L.WEEKLY_TASKS[week.state], week.number)
end

-- The lines of the week's tooltip on the Plan tab. rewards: ForeverPvPGearingDB.rewards, perk: char.honorPerk
function ns.WeekTip(week, rewards, faction, name, perk)
    local L = ns.L
    local lines = { string_format(L.WEEKLY_TITLE, week.number), string_format(L.REWARD, ns.RewardText(
        ns.QuestReward(week.reward, rewards and rewards[week.quest], perk), faction, name)) }
    if week.kind then
        lines[#lines + 1] = ns.WeekObjective(week)
    end
    if week.state == "off" then
        lines[#lines + 1] = L.WEEKLY_TAKE
    end
    lines[#lines + 1] = L.CLICK_QUESTS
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

-- What the Battlegrounds tab adds to its advice for one battleground (nil, "any" or "all": it names no single one): ", and
-- it counts for Field of Honor week 4", or in a sentence of its own the battleground that does
function ns.WeekAdvice(week, battleground)
    if not (week and week.battleground) or week.state == "ready" then
        return ""
    elseif week.battleground == battleground then
        return ns.WeekSuffix(week, { [battleground] = true }, true)
    end
    return ". " .. CountsText(week, ns.L.BATTLEGROUNDS[week.battleground])
end

--------------------------------------------------------------------------------
-- What a turn-in gave
--------------------------------------------------------------------------------

-- [quest] = the number of its Field of Honor week, or 0 for another quest that pays Honor outside of the battlegrounds:
-- one that takes marks, or a battleground's
local TRACKED = {}
-- [quest] = true for one that is offered to one bracket of levels only, so that what it pays is the same for each
-- character that can take it
local BRACKET = {}
for number, week in ipairs(ns.WEEKLY_QUESTS) do
    TRACKED[week.quest] = number
end
for _, entry in pairs(ns.MARK_QUESTS) do
    for _, faction in ipairs({ "Alliance", "Horde" }) do
        for _, list in ipairs({ entry[faction].first, entry[faction].again }) do
            for i, quest in ipairs(list) do
                TRACKED[quest], BRACKET[quest] = 0, entry.brackets[i].to ~= nil or nil
            end
        end
    end
end
for _, rows in pairs(ns.BATTLE_QUESTS) do
    for _, row in ipairs(rows) do
        for _, one in ipairs(row.reward.honor and row.quests or {}) do
            TRACKED[one.quest], BRACKET[one.quest] = 0, one.to ~= nil or nil
        end
    end
end

-- Whether a quest pays Rank Points: only the Field of Honor weeks do
function ns.PaysRankPoints(quest)
    return (TRACKED[quest] or 0) > 0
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
-- level 51 on, whether they pay the same there is not known; a lower bracket's own quest counts), and in char.turnIns
-- ({ [quest] = { time, rank } }) for the pace
function ns.EndTurnIn(char, rewards, watch, gain, reading, now)
    local honor = not gain.capped and gain.honor or nil
    -- Rank Points that come with another quest are those of the battleground just left, told late
    local rank = watch.week and not (reading.rankCap and reading.rank and reading.rank >= reading.rankCap) and gain.rank or nil
    if not watch.mixed and (honor or rank) and (BRACKET[watch.quest] or (char.level or 0) >= ns.WEEKLY_LEVEL) then
        local known = type(rewards[watch.quest]) == "table" and rewards[watch.quest] or {}
        rewards[watch.quest] = { honor = honor or known.honor, rank = watch.week and (rank or known.rank) or nil,
            time = now }
    end
    if watch.week then
        char.turnIns = type(char.turnIns) == "table" and char.turnIns or {}
        char.turnIns[watch.quest] = { time = now, rank = gain.rank or 0 }
    end
end

--------------------------------------------------------------------------------
-- The Rank Points the turn-ins bring
--------------------------------------------------------------------------------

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
