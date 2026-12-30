local _, ns = ...

-- The battlegrounds' statistics (FRV-686), pure logic without game calls (tested in tests/foreverpvpgearing/
-- stats_test.lua): the games of a period by battleground, their order by a column, the line that says what to queue for,
-- the Rank Points of the week with the weeks to the next rank, and the reset. StatsTab.lua shows them.

local ipairs = ipairs
local pairs = pairs
local type = type
local date = date
local math_abs = math.abs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

local WEEK = 7 * 24 * 3600

-- The table's periods, in the order of their switch (L.PERIODS)
ns.PERIODS = { "week", "days", "all" }
-- The list below the table has this many games
ns.LAST_GAMES = 20

-- 0.5 as "0.5", 12.34 as "12"
function ns.ShortNumber(number)
    return number < 10 and (string_format("%.1f", number):gsub("%.0$", "")) or ns.Thousands(number)
end

--------------------------------------------------------------------------------
-- The table
--------------------------------------------------------------------------------

-- When a period begins (epoch seconds): "week" the PvP week that ends at weekEnd (nil: the game does not tell the reset
-- now, then as "days"), "days" the last 7 days, "all" everything. A game belongs to the period it was entered in
function ns.PeriodStart(period, now, weekEnd)
    if period == "all" then
        return 0
    end
    return period == "week" and weekEnd and weekEnd - WEEK or now - WEEK
end

-- The table's rows: one per battleground in the order of ns.MARKS and one of all (total = true), each as ns.GameRates
-- gives it for the games entered from since on (withCapped: as there), the average wait being that of the period
function ns.StatRows(games, since, withCapped)
    local rows, total = {}, ns.GameRates(games, nil, since, withCapped)
    for i, mark in ipairs(ns.MARKS) do
        rows[i] = ns.GameRates(games, mark.battleground, since, withCapped, total.wait)
        rows[i].battleground = mark.battleground
    end
    total.total = true
    rows[#rows + 1] = total
    return rows
end

-- An average of a row (rate: honor, rank or marks; kind: game, hour or queued), nil when no game tells it
local function Average(row, rate, kind)
    return row[rate] and row[rate][kind]
end

-- How many games tell an average, nil without one
local function Count(rate)
    return function(row) return row[rate] and row[rate].count end
end
local function Games(row) return row.games end

-- Whether a row's Honor an hour is an estimate: it counts the average wait of all battlegrounds (FRV-1162)
function ns.IsHourEstimate(row, queue)
    return queue and row.waitEstimate and Average(row, "honor", "queued") ~= nil or false
end

-- The table's columns, left to right: value(row, queue) = its number (or text) to sort by, nil for "?", show(value) =
-- the number as text, estimate(row, queue) = whether it is one, tip(entry) = the cell's tooltip, count(row) = the games that
-- tell the number (ns.IsFew); queue: the hours count the queues' wait
ns.STAT_COLUMNS = {
    { key = "battleground", text = true, value = function(row)
        return ns.L.BATTLEGROUNDS[row.battleground] or ns.L.STATS_TOTAL
    end },
    { key = "games", count = Games, value = Games },
    { key = "wins", count = Games, value = function(row) return row.wins end },
    { key = "losses", count = Games, value = function(row) return row.losses end },
    { key = "winRate", count = function(row) return row.wins + row.losses + row.draws end,
        value = function(row) return row.winRate end,
        show = function(value) return math_floor(value * 100 + 0.5) .. "%" end },
    { key = "minutes", count = Games, value = function(row) return row.minutes end,
        show = function(value) return string_format(ns.L.MINUTES, math_floor(value + 0.5)) end },
    { key = "honor", count = Count("honor"), value = function(row) return Average(row, "honor", "game") end, show = ns.Thousands },
    { key = "hour", count = Count("honor"),
        value = function(row, queue) return Average(row, "honor", queue and "queued" or "hour") end, show = ns.Thousands, estimate = ns.IsHourEstimate },
    { key = "rank", count = Count("rank"), value = function(row) return Average(row, "rank", "game") end,
        show = ns.Thousands },
    { key = "marks", count = Count("marks"), value = function(row) return Average(row, "marks", "game") end,
        show = ns.ShortNumber }
}

-- Whether fewer than three games tell a cell's number: it is shown in grey, since the next one can change it a lot
-- (FRV-1255)
function ns.IsFew(column, row)
    return column.count ~= nil and (column.count(row) or 0) < ns.RATE_KNOWN
end

-- "Only 1 game so far, this will still change a lot"
function ns.FewGamesText(games)
    return string_format(games == 1 and ns.L.STATS_FEW_ONE or ns.L.STATS_FEW, games)
end

-- What stands in a row's cell without a number: "-" while nothing was played, else "?"
function ns.StatUnknown(row)
    return row.games == 0 and "-" or "?"
end

-- A row's tooltip, nil for a battleground not played of which there is nothing to say: that few games tell the numbers, the
-- draws and the games left early, why a number is not known, the queue's estimate, and that no Rank Points come from it
function ns.StatRowTip(row, queue)
    local L, parts = ns.L, {}
    local noRank = ns.GivesNoRank(row.battleground, row)
    if row.games > 0 then
        if row.games < ns.RATE_KNOWN then
            parts[1] = ns.FewGamesText(row.games)
        end
        parts[#parts + 1] = string_format(L.STATS_ROW_TIP, row.draws, row.left, row.honor and row.honor.count or 0,
            row.games)
        for _, rate in ipairs({ "honor", "rank", "marks" }) do
            if not row[rate] and row.capped[rate] == row.games and not (rate == "rank" and noRank) then
                parts[#parts + 1] = L.STATS_ALL_CAPPED[rate]
            end
        end
        if ns.IsHourEstimate(row, queue) then
            parts[#parts + 1] = string_format(L.STATS_WAIT_TIP, ns.WaitText(row.wait * 60))
        end
    end
    if noRank then
        parts[#parts + 1] = string_format(L.NO_RANK, L.BATTLEGROUNDS[row.battleground])
    end
    return #parts > 0 and table_concat(parts, ". ") or nil
end

--------------------------------------------------------------------------------
-- The last games
--------------------------------------------------------------------------------

-- The newest games, the newest first
function ns.LastGames(games, count)
    local last = {}
    for i = #games, math_max(1, #games - count + 1), -1 do
        last[#last + 1] = games[i]
    end
    return last
end

-- A game's length as text: "12 min"
function ns.LengthText(seconds)
    return string_format(ns.L.MINUTES, math_floor(seconds / 60 + 0.5))
end

-- A wait in the queue as text: "34 s", from two minutes on "2 min" (FRV-1149)
function ns.WaitText(seconds)
    -- half a second is none yet
    local whole = math_ceil(seconds - 0.5)
    return whole < 120 and string_format(ns.L.SECONDS, whole) or ns.LengthText(seconds)
end

-- 1 as "1st", 12 as "12th"
function ns.Ordinal(number)
    local teen = math_floor(number / 10) % 10 == 1
    return string_format(not teen and ns.L.ORDINALS[number % 10] or ns.L.ORDINAL, number)
end

-- A game's result in its color, a name of ns.TEXT_COLORS; the other results have none
ns.RESULT_COLORS = { win = "GREEN", loss = "RED" }

-- The columns of the last games: as ns.STAT_COLUMNS, nil is an empty cell. color: that of a cell's text, white without
ns.GAME_COLUMNS = {
    { key = "entered", value = function(game) return game.entered end,
        show = function(value) return date(ns.L.GAME_DATE, value) end },
    { key = "battleground", text = true, value = function(game) return ns.L.BATTLEGROUNDS[game.battleground] or "?" end },
    { key = "result", text = true, value = function(game) return ns.L.RESULTS_SHORT[game.result] end,
        color = function(game) return ns.TEXT_COLORS[ns.RESULT_COLORS[game.result] or "WHITE"] end },
    { key = "minutes", value = function(game) return game.left - game.entered end, show = ns.LengthText },
    { key = "queue", value = function(game) return game.queue end, show = ns.WaitText },
    { key = "honor", value = function(game) return game.honor end, show = ns.Thousands },
    { key = "marks", value = function(game)
        local marks = 0
        for _, count in pairs(game.marks or {}) do
            marks = marks + count
        end
        return marks
    end },
    { key = "rank", value = function(game) return game.rank end, show = ns.Thousands,
        tip = function(game)
            return game.rank == 0 and ns.NO_RANK_POINTS[game.battleground]
                and string_format(ns.L.NO_RANK, ns.L.BATTLEGROUNDS[game.battleground]) or nil
        end }
}
-- the own row of the scoreboard, where the client let it be read
for _, field in ipairs({ "kills", "honorable", "deaths", "damage", "healing" }) do
    ns.GAME_COLUMNS[#ns.GAME_COLUMNS + 1] = { key = field, value = function(game) return game[field] end,
        show = ns.Thousands }
    if field == "damage" or field == "healing" then
        -- the place in the own team by it (ns.KeepPlaces). ascending: the first click sorts from 1 on
        local place = field .. "Place"
        ns.GAME_COLUMNS[#ns.GAME_COLUMNS + 1] = { key = place, ascending = true,
            value = function(game) return game[place] end,
            tip = function(game)
                return game[place] and game.team and string_format(ns.L.PLACE_TIPS[field], ns.Ordinal(game[place]),
                    game.team) or nil
            end }
    end
end

-- What a cell says: its value as text, "~750" for an estimate, unknown without one
function ns.CellText(column, entry, unknown, queue)
    local value = column.value(entry, queue)
    if value == nil then
        return unknown
    end
    local text = column.show and column.show(value) or value
    return column.estimate and column.estimate(entry, queue) and string_format(ns.L.ESTIMATED, text) or text
end

-- A list put in the order of a column's values; one without a value is last either way, equal ones stay as they were
function ns.SortBy(list, column, descending, queue)
    local place, values = {}, {}
    for i, entry in ipairs(list) do
        place[entry], values[entry] = i, column.value(entry, queue)
    end
    table_sort(list, function(a, b)
        local valueA, valueB = values[a], values[b]
        if valueA == valueB then
            return place[a] < place[b]
        elseif valueA == nil or valueB == nil then
            return valueB == nil
        elseif descending then
            return valueA > valueB
        end
        return valueA < valueB
    end)
    return list
end

--------------------------------------------------------------------------------
-- What to queue for
--------------------------------------------------------------------------------

-- The battleground whose marks the aim lacks: { battleground, count, games = in about how many they are won as the plan
-- counts them (play: ns.PlayRates), estimate = with fewer than three games of its own }; of several the one that takes the
-- most games. nil when it lacks none
local function LackedMarks(aim, rates, play)
    local lacked
    for _, mark in ipairs(ns.MARKS) do
        local count = aim and aim.missing.marks[mark.item]
        if count then
            local one = rates[mark.battleground]
            local own = one.known and one.marks and one.marks.game > 0
            local games = math_ceil(count / play[mark.battleground].marks - 0.0001)
            if not lacked or games > lacked.games then
                lacked = { battleground = mark.battleground, count = count, games = games, estimate = not own }
            end
        end
    end
    return lacked
end

-- What a battleground (ns.PlayFor) pays: "Arathi Basin pays you best: ..." when others are known too, else that it is the
-- only one known. The Honor an hour is what its own games gave, not the plan's number, which fills up fewer than three
-- games with the average of all; an estimate while fewer than three tell it (those at the Honor cap do not), and while the
-- plan has fewer than three played to their end (one left early is no such game, FRV-1140). "~750" as in the table when
-- its queue was never read; of the only one the text says "about" anyway. One that is only the best of those with Rank
-- Points is called that
local function BestText(play, rates, battleground)
    local L, best = ns.L, rates[battleground]
    local honor, name = best.honor, L.BATTLEGROUNDS[battleground]
    local pays = ns.Thousands(honor.queued)
    local texts = battleground == play.best and L.ADVICE_BEST or L.ADVICE_BEST_RANK
    local text = play.own > 1 and string_format(honor.count == 1 and texts.one or texts.several, name,
        best.waitEstimate and string_format(L.ESTIMATED, pays) or pays, honor.count)
        or string_format(L.ADVICE_ONLY, pays, name)
    local estimate = play[battleground].estimate or honor.count < ns.RATE_KNOWN
    return estimate and text .. L.ADVICE_ESTIMATE or text
end

-- What the advice adds of this week's Call to Arms (ns.CallToArms, nil: not told), for the battleground it names: ", and it
-- is this week's Call to Arms", else which one is. weekText: what it added of the Field of Honor week before, capped: no
-- more Rank Points can come this week
local function CallAdvice(call, battleground, weekText, capped)
    local L = ns.L
    if not call then
        return ""
    elseif call.battleground ~= battleground then
        return string_format(capped and L.ADVICE_CALL_CAPPED or L.ADVICE_CALL, L.BATTLEGROUNDS[call.battleground])
    end
    return weekText == "" and L.ADVICE_CALL_IT or string_format(L.ADVICE_CALL_THIS, L.BATTLEGROUNDS[call.battleground])
end

-- The line above the table: "Queue Arathi Basin: you need 6 of its marks (about 4 games)" while the aim (nil: none) lacks
-- marks, else the battleground that pays the most Honor an hour, for an aim that waits for its rank of those with Rank
-- Points (said too when the marks come from one without), else that none is known yet; and at the week's cap of
-- Rank Points, that more games give none. The open Field of Honor week (ns.OpenWeek, nil: none) is named with its
-- battleground, and so is this week's Call to Arms (call: ns.CallToArms), which does not change the advice. rates:
-- ns.AllRates, rank: the character's, nil when it is not told
function ns.QueueAdvice(aim, rates, rank, week, call)
    local L, text = ns.L, nil
    local play, capped = ns.PlayRates(rates, rank), ns.AtWeekCap(rank)
    local best = ns.PlayFor(play, aim)
    local lacked = LackedMarks(aim, rates, play)
    if lacked then
        text = string_format(L.ADVICE_MARKS, L.BATTLEGROUNDS[lacked.battleground], lacked.count,
            string_format(lacked.games == 1 and L.ADVICE_GAME or L.ADVICE_GAMES, lacked.games)
                .. (lacked.estimate and L.ADVICE_ESTIMATE or ""))
        if ns.WaitsForRank(aim) and not capped and ns.GivesNoRank(lacked.battleground, rates[lacked.battleground]) then
            text = text .. ". " .. string_format(L.NO_RANK, L.BATTLEGROUNDS[lacked.battleground])
        end
    elseif play.best == "any" then
        text = L.ADVICE_UNKNOWN
    elseif best == "any" then
        text = string_format(L.ADVICE_RANK_ANY, L.BATTLEGROUNDS[play.best])
    else
        text = BestText(play, rates, best)
    end
    local advised = lacked and lacked.battleground or best
    local weekText = ns.WeekAdvice(week, advised)
    text = text .. weekText .. CallAdvice(call, advised, weekText, capped)
    if capped then
        text = text .. ". " .. L.ADVICE_CAP
    end
    return text
end

--------------------------------------------------------------------------------
-- The Rank Points of the week
--------------------------------------------------------------------------------

-- The rank the pace line speaks of: the next one the plan waits for, else the one after the rank held; nil at the last
local function NextRank(plan, level, ranks)
    for _, step in ipairs(plan and plan.steps or {}) do
        if step.rank > level then
            return step.rank
        end
    end
    return level < ranks and level + 1 or nil
end

-- What the running week (as ns.NoteWeek keeps it, nil: not known) has brought against its cap
local function WeekText(week, rank)
    local L = ns.L
    if not week then
        return L.PACE_UNKNOWN
    end
    local gained = ns.Thousands((week.last or week.start) - week.start)
    local cap = (rank.weekCap or 0) > 0 and rank.weekLevel and rank.weekCap or nil
    if cap and not week.partial then
        return string_format(L.PACE_OF, gained, ns.Thousands(math_max(0, cap - week.start)), rank.weekLevel)
    end
    -- partial: the week had begun before the first reading, so it may have brought more
    local text = week.partial and string_format(L.PACE_SINCE, gained) or gained
    if cap then
        text = text .. string_format(L.PACE_TO_CAP, ns.Thousands(math_max(0, cap - rank.total)), rank.weekLevel)
    end
    return text
end

-- "Rank Points this week: 620 of 2,370 (cap: Rank 8). Rank 9 in about 2 weeks at your pace". weeks: the character's
-- (ns.NoteWeek), weekEnd: the running one's end (nil: not told), context: ns.LineContext
function ns.PaceLine(plan, weeks, weekEnd, context)
    local L, rank = ns.L, context.rank
    if not rank then
        return L.PACE_NO_RANK
    end
    local week
    for at, known in pairs(weekEnd and weeks or {}) do
        -- the end is worked out anew each time and may be a second off
        if math_abs(at - weekEnd) < WEEK / 2 then
            week = known
        end
    end
    local text = string_format(L.PACE_WEEK, WeekText(week, rank)) .. ". "
    local target = NextRank(plan, rank.level, #context.rankTotals)
    if not target then
        return text .. L.PACE_LAST_RANK
    end
    local ahead = ns.WeeksAhead(ns.RankHours(rank, context.rankTotals, context.pace, context.weekHours,
        context.weekLeft)[target], context)
    if not ahead then
        text = text .. string_format(L.PACE_NEVER, target)
    elseif ahead == 0 then
        text = text .. string_format(L.PACE_THIS_WEEK, target)
    else
        text = text .. string_format(ahead == 1 and L.PACE_IN_WEEK or L.PACE_IN_WEEKS, target, ahead)
    end
    return context.paceEstimate and text .. L.LINE_ESTIMATE or text
end

--------------------------------------------------------------------------------
-- The reset
--------------------------------------------------------------------------------

-- Forget a character's recorded games (the one running stays, it is not over); returns how many there were
function ns.ResetGames(char)
    local count = type(char.games) == "table" and #char.games or 0
    char.games = {}
    return count
end
