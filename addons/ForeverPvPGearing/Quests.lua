local _, ns = ...

-- The rows of the window's Quests tab (FRV-1166), pure logic without game calls (tested in
-- tests/foreverpvpgearing/quests_test.lua): every PvP quest the character can take, in groups, with what to do, who has
-- it, what it pays and how it stands. The quests are in Data/Weekly.lua and Data/Quests.lua, their states come from
-- QuestLog.lua; QuestsTab.lua draws the rows.

local ipairs = ipairs
local pairs = pairs
local type = type
local date = date
local math_floor = math.floor
local math_huge = math.huge
local math_min = math.min
local string_format = string.format
local string_upper = string.upper
local table_concat = table.concat
local table_insert = table.insert

-- The reputation at which each standing begins (ns.L.STANDINGS), and the end of the last one
local STANDINGS = { { 42000, 8 }, { 21000, 7 }, { 9000, 6 }, { 3000, 5 } }
local STANDING_END = 42999

--------------------------------------------------------------------------------
-- What a quest pays
--------------------------------------------------------------------------------

-- What a quest pays: the shipped reward (Data/Weekly.lua, Data/Quests.lua) with the Honor and Rank Points the player's
-- own turn-in was measured to give (measured: an entry of ForeverPvPGearingDB.rewards) in place of its own. perk: the
-- percent more Honor the character's Legacy perk For Great Honor gives (char.honorPerk, FRV-1254; nil: none), which only
-- the shipped number lacks. nil: nothing is known
function ns.QuestReward(shipped, measured, perk)
    local more = shipped and type(shipped.honor) == "number" and (perk or 0) > 0
    local known = type(measured) == "table" and (measured.honor or measured.rank)
    if not (known or more) then
        return shipped
    end
    local reward = {}
    for key, value in pairs(shipped or {}) do
        reward[key] = value
    end
    if more then
        reward.honor = math_floor(shipped.honor * (100 + perk) / 100 + 0.0001)
    end
    if not known then
        return reward
    end
    reward.honor, reward.rank = measured.honor or reward.honor, measured.rank or reward.rank
    return reward
end

-- "100 reputation with the Stormpike Guard and Ironforge", "100 reputation with the Stormpike Guard, 125 with Ironforge"
local function ReputationText(list, faction)
    local L, parts, last = ns.L, {}, nil
    for i, entry in ipairs(list) do
        local who = ns.REPUTATIONS[entry[1]][faction].name
        if entry[2] == last then
            parts[#parts] = parts[#parts] .. (i == #list and L.REWARD_AND or L.REWARD_COMMA) .. who
        else
            parts[#parts + 1] = string_format(#parts == 0 and L.REWARD_REPUTATION or L.REWARD_REPUTATION_ALSO, entry[2], who)
        end
        last = entry[2]
    end
    return table_concat(parts, L.REWARD_COMMA)
end

-- "300 Honor, 1,000 Rank Points, 1 Legacy Point"; "Not known yet" where no source has it. name gives an item's name
function ns.RewardText(reward, faction, name)
    local L, parts = ns.L, {}
    if not reward then
        return L.REWARD_NOT_YET
    end
    if reward.honor then
        parts[1] = reward.honor == true and L.REWARD_HONOR_UNKNOWN
            or string_format(L.PRICE_HONOR, ns.Thousands(reward.honor))
    end
    if reward.rank then
        parts[#parts + 1] = string_format(L.TO_GO_POINTS, ns.Thousands(reward.rank))
    end
    if reward.legacy then
        parts[#parts + 1] = string_format(L.REWARD_LEGACY, reward.legacy)
    end
    for _, id in ipairs(reward.items or {}) do
        parts[#parts + 1] = name(id)
    end
    if reward.choice then
        local names = {}
        for i, id in ipairs(reward.choice) do
            names[i] = name(id)
        end
        parts[#parts + 1] = string_format(L.REWARD_CHOICE, table_concat(names, L.REWARD_COMMA))
    end
    if reward.reputation then
        parts[#parts + 1] = ReputationText(reward.reputation, faction)
    end
    if reward.more and not (type(reward.honor) == "number" and reward.rank) then
        parts[#parts + 1] = L.REWARD_MORE
    end
    return table_concat(parts, L.REWARD_COMMA)
end

--------------------------------------------------------------------------------
-- The rows
--------------------------------------------------------------------------------

-- "in your quest log: 12 of 25", "2 of 4 goals"; progress = { have, need, goals = there are several }
local function OnText(progress)
    local L = ns.L
    if not progress then
        return L.QUEST_ON
    end
    return string_format(progress.goals and L.QUEST_ON_GOALS or L.QUEST_ON_COUNT, progress.have, progress.need)
end

local function StandingName(needed)
    if needed >= STANDING_END then
        return ns.L.STANDING_END
    end
    for _, standing in ipairs(STANDINGS) do
        if needed >= standing[1] then
            return ns.L.STANDINGS[standing[2]]
        end
    end
end

-- A quest's state as the row shows it: kind = "on", "ready", "take", "done", "later" (the character cannot take it yet) or
-- "unknown", and its text
local function StateOf(state, progress)
    local L = ns.L
    if state == "ready" then
        return "ready", L.QUEST_READY
    elseif state == "on" then
        return "on", OnText(progress)
    elseif state == "done" then
        return "done", L.QUEST_DONE
    elseif state == "off" then
        return "take", L.QUEST_TAKE
    end
    return "unknown", L.QUEST_UNKNOWN
end

-- The second line: what to do, who and where; a finished one names who takes it
local function Line(row, todo)
    local L, npc = ns.L, row.npc
    row.line = string_format(L.QUEST_LINE, row.kind == "ready" and L.QUEST_HAND_IN or todo,
        ns.VendorPlace(ns.QUEST_GIVERS[npc]))
    return row
end

-- The Field of Honor weeks: every one not done, the first ones done as one closed line
local function WeekRows(input)
    local L, char, rows, done = ns.L, input.char, {}, {}
    local quests = char.quests or {}
    local leading = 0
    while ns.WEEKLY_QUESTS[leading + 1] and quests[ns.WEEKLY_QUESTS[leading + 1].quest] == "done" do
        leading = leading + 1
    end
    local before
    for number, week in ipairs(ns.WEEKLY_QUESTS) do
        local row = { quest = week.quest, name = string_format(L.WEEKLY_TITLE, number), npc = ns.WEEKLY_GIVER,
            reward = ns.QuestReward(week.reward, input.rewards[week.quest], char.honorPerk) }
        row.kind, row.state = StateOf(quests[week.quest], quests[week.quest] == "on" and input.Progress(week.quest))
        local waits = row.kind == "take" or row.kind == "unknown"
        if waits and (char.level or 0) < ns.WEEKLY_LEVEL then
            row.kind, row.state = "later", string_format(L.QUEST_LEVEL, ns.WEEKLY_LEVEL)
        elseif waits and input.season and number > input.season then
            row.kind = "later"
            row.state = string_format(L.QUEST_OPENS, date(L.QUEST_DATE, ns.WeekOpens(number, input.weekEnd)))
        elseif row.kind == "take" and not (input.season and (number == 1 or before == "done")) then
            -- the one before it is not done, or the client does not tell the week
            row.kind, row.state = "later", input.season and string_format(L.QUEST_AFTER_WEEK, number - 1)
                or L.QUEST_NOT_OPEN
        end
        Line(row, week.kind and ns.WeekObjective(week):gsub("^%l", string_upper) or L.QUEST_TODO_UNKNOWN)
        before = quests[week.quest]
        local list = number <= leading and done or rows
        list[#list + 1] = row
    end
    if leading > 0 then
        table_insert(rows, 1, { closed = "weeks", rows = done,
            text = string_format(leading == 1 and L.QUEST_WEEK_DONE or L.QUEST_WEEKS_DONE, leading) })
    end
    return rows
end

-- The quests that take marks: how often the marks held are enough. All of them can be done again and again
local function MarkRows(input)
    local L, char, rows = ns.L, input.char, {}
    local every, needed = math_huge, false
    local function Add(key, todo, held, needs)
        local turnIn = ns.MarkTurnIn(key, char.faction, char.level, input.rewards, input.Done, char.honorPerk)
        local turnIns = math_floor(held / ns.TURN_IN_MARKS)
        local row = { quest = turnIn.quest, name = turnIn.name, npc = ns.TURN_IN_GIVERS[char.faction], kind = "take",
            reward = turnIn.reward }
        if turnIn.low then
            row.kind, row.state = "later", string_format(L.QUEST_LEVEL, turnIn.low)
        elseif turnIns == 0 then
            row.kind = "later"
            row.state = key == "all" and L.QUEST_MARKS_FEW_ALL or string_format(L.QUEST_MARKS_FEW, held, ns.TURN_IN_MARKS)
        else
            row.state = string_format(turnIns == 1 and L.QUEST_MARKS_ONCE or L.QUEST_MARKS_ENOUGH, turnIns)
            row.note = needs and L.QUEST_MARKS_PLAN or nil
        end
        rows[#rows + 1] = Line(row, todo)
    end
    for _, mark in ipairs(ns.MARKS) do
        local held, needs = input.held[mark.item] or 0, input.needs[mark.item] ~= nil
        every, needed = math_min(every, held), needed or needs
        Add(mark.item, string_format(L.QUEST_TODO_MARKS, ns.TURN_IN_MARKS, L.BATTLEGROUNDS[mark.battleground]), held, needs)
    end
    Add("all", string_format(L.QUEST_TODO_MARKS_ALL, ns.TURN_IN_MARKS), every, needed)
    return rows
end

-- The state of a quest that has one ID per bracket of levels, of which a character can do one, and the ID that counts for
-- its level: the first that is taken or done, else the bracket's own
local function Bracket(input, entry)
    local level, own = input.char.level or 0, entry.quests[1]
    for _, one in ipairs(entry.quests) do
        local state = input.State(one.quest, entry.again)
        if state == "done" or state == "on" or state == "ready" then
            return one, state
        elseif level >= one.level then
            own = one
        end
    end
    return own, input.State(own.quest, entry.again)
end

-- Whether the quest that has to be done before another one is done. When it is only in another bracket of levels: true and
-- { name, level } of the one asked for, since nothing tells whether the other bracket's counts
local function DoneBefore(input, quest)
    if input.Done(quest) then
        return true
    end
    for _, entry in ipairs(ns.BATTLE_QUESTS[input.char.faction]) do
        local asked, other = nil, false
        for _, one in ipairs(entry.quests) do
            if one.quest == quest then
                asked = { name = entry.name, level = one.level }
            else
                other = other or input.Done(one.quest) == true
            end
        end
        if asked then
            return other, other and asked or nil
        end
    end
    return false
end

-- The quests of one battleground; those done go into done
local function BattleRows(input, battleground, done)
    local L, char, rows = ns.L, input.char, {}
    for _, entry in ipairs(ns.BATTLE_QUESTS[char.faction]) do
        local one, state = Bracket(input, entry)
        local taken = state == "on" or state == "ready"
        -- one that follows another quest is there once that one is done
        local there, doubt = true, nil
        if entry.after and not taken and state ~= "done" then
            there, doubt = DoneBefore(input, entry.after)
        end
        if entry.battleground == battleground and there then
            local shipped = entry.reward
            if one.honor then
                shipped = ns.QuestReward(shipped, { honor = one.honor })
            end
            local row = { quest = one.quest, name = entry.name, npc = taken and entry.taker or entry.giver,
                reward = ns.QuestReward(shipped, input.rewards[one.quest], input.char.honorPerk) }
            row.kind, row.state = StateOf(state, taken and input.Progress(one.quest))
            local waits = row.kind == "take" or row.kind == "unknown"
            local people = entry.standing and ns.REPUTATIONS[entry.standing[1]][char.faction]
            local standing = people and input.Standing(people.id)
            if waits and (char.level or 0) < one.level then
                row.kind, row.state = "later", string_format(L.QUEST_LEVEL, one.level)
            elseif waits and people and not (standing and standing >= entry.standing[2]) then
                local name = StandingName(entry.standing[2])
                row.kind, row.state = "later", string_format(L.QUEST_STANDING, name)
                row.note = string_format(L.QUEST_STANDING_NOTE, name, people.name)
            elseif waits and doubt then
                row.kind, row.state = "unknown", string_format(L.QUEST_BRACKET, doubt.level)
                row.note = string_format(L.QUEST_BRACKET_NOTE, doubt.name, doubt.level)
            end
            Line(row, entry.todo)
            local list = row.kind == "done" and done or rows
            list[#list + 1] = row
        end
    end
    return rows
end

-- The groups of the tab from top to bottom, for the character that is played: { { header, rows = { { quest, name, npc = who
-- a click shows the way to, kind, state, line, reward, note = a line of the tooltip }, or { closed = its key, text, rows }
-- for a line that opens }, closed = its key for a group that opens }, ... }. input = { char, season (ns.SeasonWeek),
-- weekEnd, rewards = the measured ones, held = { [mark] = how many }, needs = { [mark] = how many the plan takes },
-- State(quest, again), Done(quest), Progress(quest), Standing(faction) } (QuestLog.lua)
function ns.QuestGroups(input)
    local L, groups, done = ns.L, {}, {}
    if not ns.BATTLE_QUESTS[input.char.faction or ""] then
        return groups
    end
    groups[1] = { header = L.QUEST_GROUPS.weekly, rows = WeekRows(input) }
    groups[2] = { header = L.QUEST_GROUPS.marks, rows = MarkRows(input) }
    for _, battleground in ipairs(ns.QUEST_BATTLEGROUNDS) do
        local rows = BattleRows(input, battleground, done)
        if #rows > 0 then
            groups[#groups + 1] = { header = L.BATTLEGROUNDS[battleground], rows = rows }
        end
    end
    if #done > 0 then
        groups[#groups + 1] = { header = string_format(L.QUEST_GROUPS.done, #done), rows = done, closed = "done" }
    end
    return groups
end
