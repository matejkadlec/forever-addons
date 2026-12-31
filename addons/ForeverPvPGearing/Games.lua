local _, ns = ...

-- The battleground log's logic (FRV-679), no game calls (tested in tests/foreverpvpgearing/games_test.lua): a game from its
-- readings before and after it, its result and the player's places, the late readings, and what the games pay. The events
-- and the chat line are in Battlegrounds.lua.

local ipairs = ipairs
local pairs = pairs
local type = type
local math_max = math.max
local math_min = math.min
local table_remove = table.remove

local WEEK = 7 * 24 * 3600
-- The hours a week are measured over at most this many weeks
local PACE_WEEKS = 4

--------------------------------------------------------------------------------
-- Battleground games (FRV-679)
--------------------------------------------------------------------------------

-- A character keeps its newest games only
ns.MAX_GAMES = 500
-- A character can carry this many marks of one battleground: a game that fills them pays less than it would
ns.MAX_MARKS = 30

-- What a game is measured by, from a character's last reading: { honor, honorCap, rank, rankCap = this week's, marks =
-- { [mark] = in the bags and the bank (noBank: in the bags alone) }, reputation = { [battleground] = that with its
-- faction, nil while the game did not tell it } }
function ns.GameReading(char, noBank)
    local reputation = {}
    for battleground, key in pairs(ns.BATTLEGROUND_REPUTATION) do
        local faction = ns.REPUTATIONS[key][char.faction or ""]
        reputation[battleground] = faction and (char.standings or {})[faction.id]
    end
    local honor, rank, marks, bank = char.honor or {}, char.rank or {}, {}, not noBank and char.bank or {}
    for _, mark in ipairs(ns.MARKS) do
        marks[mark.item] = ((char.bags or {})[mark.item] or 0) + (bank[mark.item] or 0)
    end
    return { honor = honor.amount, honorCap = honor.cap, rank = rank.total, rankCap = rank.weekCap, marks = marks,
        reputation = reputation }
end

-- A game that begins. before: the reading as the player enters; it stays in the game while it runs (AGENTS.md, Saved
-- data), so a /reload inside does not lose it
function ns.StartGame(battleground, now, before)
    return { battleground = battleground, entered = now, seen = now, before = before, last = before }
end

-- The Rank Points a game gave until a reading. Fewer than before are ones the client has not loaded
local function ReadRank(game, before, reading)
    if reading.rank and before.rank and reading.rank >= before.rank then
        game.rank = reading.rank - before.rank
        game.rankCapped = reading.rankCap ~= nil and reading.rank >= reading.rankCap or nil
    end
end

-- Another reading of a game. What it gave is what is there now against before. Returns false, the game left as it was,
-- once Honor or a mark got less: the player has spent something, so the reading is not the game's any more
function ns.ReadGame(game, reading, now)
    local before, last = game.before, game.last
    if reading.honor and last.honor and reading.honor < last.honor then
        return false
    end
    for mark, count in pairs(last.marks) do
        if (reading.marks[mark] or 0) < count then
            return false
        end
    end
    if reading.honor and before.honor then
        game.honor = reading.honor - before.honor
        game.capped = reading.honorCap ~= nil and reading.honor >= reading.honorCap or nil
    end
    ReadRank(game, before, reading)
    -- a game that began before 1.9.0 has none to compare with
    local from = (before.reputation or {})[game.battleground]
    local to = (reading.reputation or {})[game.battleground]
    if from and to and to >= from then
        game.reputation = to - from
    end
    game.marks, game.marksFull = nil, nil
    for mark, count in pairs(reading.marks) do
        if count > (before.marks[mark] or 0) then
            game.marks = game.marks or {}
            game.marks[mark] = count - (before.marks[mark] or 0)
        end
        if count >= ns.MAX_MARKS and mark == ns.BATTLEGROUND_MARK[game.battleground] then
            game.marksFull = true
        end
    end
    game.last, game.seen = reading, now
    return true
end

-- Who won: "win", "loss" or "draw" from the sides the client names (0 Horde, 1 Alliance), "unknown" when it names none.
-- winners and sides are lists of answers, false for a missing one; the first that is a side counts
function ns.GameResult(winners, sides)
    local function Side(answers)
        local told = false
        for _, answer in ipairs(answers) do
            if answer == 0 or answer == 1 then
                return answer, true
            end
            told = told or answer ~= false
        end
        return nil, told
    end
    local winner, told = Side(winners)
    local side = Side(sides)
    if winner and side then
        return winner == side and "win" or "loss"
    end
    return told and not winner and "draw" or "unknown"
end

-- The fields of the player's own scoreboard row that are kept, by their name in the client's answer
ns.SCORE_FIELDS = { killingBlows = "kills", honorableKills = "honorable", deaths = "deaths", damageDone = "damage",
    healingDone = "healing" }

-- Keep the player's scoreboard row in a game: each field only when it is a number that isHidden does not call hidden.
-- Returns whether every one was
function ns.KeepScore(game, row, isHidden)
    local all = true
    for field, name in pairs(ns.SCORE_FIELDS) do
        local value = row[field]
        if not isHidden(value) and type(value) == "number" then
            game[name] = value
        else
            all = false
        end
    end
    return all
end

-- [field] = the name under which the player's place by it is kept
local PLACES = { damageDone = "damagePlace", healingDone = "healingPlace" }

-- Keep the player's place in the own team by damage and healing (FRV-1163): 1 = the most, equal numbers share the better
-- place, and team = of how many. Nothing dealt or healed has no place. own: the player's row, rows: the scoreboard's.
-- Returns false, nothing kept, while a number of the own team is hidden: a place among only some of them would be wrong
function ns.KeepPlaces(game, rows, own, isHidden)
    if isHidden(own.faction) or own.faction == nil then
        return false
    end
    local team, better = 0, {}
    for _, row in ipairs(rows) do
        if isHidden(row.faction) then
            return false
        elseif row.faction == own.faction then
            team = team + 1
            for field in pairs(PLACES) do
                local value, mine = row[field], own[field]
                if isHidden(value) or isHidden(mine) or type(value) ~= "number" or type(mine) ~= "number" then
                    return false
                end
                better[field] = (better[field] or 0) + (value > mine and 1 or 0)
            end
        end
    end
    if team == 0 then
        return false
    end
    game.team = team
    for field, name in pairs(PLACES) do
        game[name] = own[field] > 0 and better[field] + 1 or nil
    end
    return true
end

-- A game that is over, put at the end of games (the oldest above MAX_GAMES go). left: when the player left it. Returns
-- the saved game and what its late readings are compared with ({ before, last })
function ns.EndGame(games, game, left)
    local rest = { before = game.before, last = game.last }
    game.left = math_max(left, game.entered)
    game.result = game.result or "left"
    game.before, game.last, game.seen = nil, nil, nil
    games[#games + 1] = game
    while #games > ns.MAX_GAMES do
        table_remove(games, 1)
    end
    return game, rest
end

-- A reading after the player has left: marks and the end's Honor can be told late. False once the player has spent some or
-- handed marks in (rest.spent): then only its Rank Points still count, which neither changes (FRV-1255)
function ns.ReadGameLate(game, rest, reading)
    if not rest.spent then
        game.before, game.last = rest.before, rest.last
        rest.spent = not ns.ReadGame(game, reading)
        rest.last = game.last
        game.before, game.last = nil, nil
    end
    if rest.spent then
        ReadRank(game, rest.before, reading)
    end
    return not rest.spent
end

--------------------------------------------------------------------------------
-- What the games pay (FRV-679)
--------------------------------------------------------------------------------

-- The newest games of a battleground the rates are made of, and from how many played to their end on they count alone
ns.RATE_GAMES = 20
ns.RATE_KNOWN = 3
-- The built-in estimate until then: the marks for a win and for any other end (what other players report), and the share
-- of wins before the player's own is known
local MARKS_WIN, MARKS_LOSS, WIN_SHARE = 3, 1, 0.5

-- The wait for the i-th game in seconds, nil when it was not read: only what was waited after the game before, so a
-- queue that ran during that one is not counted twice
local function GameWait(games, i)
    local game, before = games[i], games[i - 1]
    if not game.queue then
        return nil
    end
    return math_max(0, math_min(game.queue, before and game.entered - before.left or game.queue))
end

-- What the newest games of a battleground (nil: of all) gave, or with since (epoch seconds) every one entered from then
-- on: { games, wins, losses, draws, left, known, winRate (nil without a result), minutes = in a game, wait = minutes in
-- its queue, honor, rank, marks }, the last three { game = a game's average, hour, queued = an hour with the queue's
-- wait, count = the games it is made of }, nil when no game tells it, and capped = { honor, rank, marks }, how many games
-- are left out of each. Games at the Honor cap do not count for Honor
-- (withCapped: they do), those at the week's Rank Point cap not for Rank Points, and those that filled the marks not for
-- marks. When none of the games has its wait read, averageWait (minutes, that of all battlegrounds) stands in for it and
-- waitEstimate is true (FRV-1162); without one either wait is nil and queued is the same as hour
function ns.GameRates(games, battleground, since, withCapped, averageWait)
    local capped = { honor = 0, rank = 0, marks = 0 }
    local rates = { games = 0, wins = 0, losses = 0, draws = 0, left = 0, capped = capped }
    local sums = { honor = { 0, 0, 0 }, rank = { 0, 0, 0 }, marks = { 0, 0, 0 } }
    local hours, wait, waits = 0, 0, 0
    local function Add(sum, amount, time)
        sum[1], sum[2], sum[3] = sum[1] + amount, sum[2] + time, sum[3] + 1
    end
    for i = #games, 1, -1 do
        local game = games[i]
        if (not battleground or game.battleground == battleground) and game.entered >= (since or 0) then
            rates.games = rates.games + 1
            local result = ({ win = "wins", loss = "losses", draw = "draws", left = "left" })[game.result]
            if result then
                rates[result] = rates[result] + 1
            end
            local time, waited = (game.left - game.entered) / 3600, GameWait(games, i)
            hours = hours + time
            if waited then
                wait, waits = wait + waited / 3600, waits + 1
            end
            if game.honor and (withCapped or not game.capped) then
                Add(sums.honor, game.honor, time)
            end
            if game.rank and not game.rankCapped then
                Add(sums.rank, game.rank, time)
            end
            if not game.marksFull then
                local marks = 0
                for _, count in pairs(game.marks or {}) do
                    marks = marks + count
                end
                Add(sums.marks, marks, time)
            end
            capped.honor = capped.honor + (game.capped and not withCapped and 1 or 0)
            capped.rank = capped.rank + (game.rankCapped and 1 or 0)
            capped.marks = capped.marks + (game.marksFull and 1 or 0)
            if not since and rates.games == ns.RATE_GAMES then
                break
            end
        end
    end
    rates.known = rates.games - rates.left >= ns.RATE_KNOWN
    local decided = rates.wins + rates.losses + rates.draws
    rates.winRate = decided > 0 and rates.wins / decided or nil
    if rates.games > 0 then
        rates.minutes = hours * 60 / rates.games
    end
    if waits > 0 then
        rates.wait = wait / waits * 60
    elseif rates.games > 0 and averageWait then
        rates.wait, rates.waitEstimate = averageWait, true
    end
    for name, sum in pairs(sums) do
        local amount, time, count = sum[1], sum[2], sum[3]
        if count > 0 and time > 0 then
            rates[name] = { game = amount / count, hour = amount / time,
                queued = amount / (time + count * (rates.wait or 0) / 60), count = count }
        end
    end
    return rates
end

-- The reputation with the battleground's faction a game gives the player: the average of the newest games played to their
-- end that tell it, nil while fewer than RATE_KNOWN do (FRV-1256)
function ns.ReputationAGame(games, battleground)
    local sum, count = 0, 0
    for i = #games, 1, -1 do
        local game = games[i]
        if count < ns.RATE_GAMES and game.battleground == battleground and game.result ~= "left" and game.reputation then
            sum, count = sum + game.reputation, count + 1
        end
    end
    return count >= ns.RATE_KNOWN and sum > 0 and sum / count or nil
end

-- The rates of every battleground and of all together: { [battleground] = ns.GameRates, all = ... }. Each battleground
-- counts the average wait of all while its own was never read, and has estimate = the marks of a game by the built-in
-- estimate and the player's share of wins, for as long as its own games do not tell them. withCapped: as ns.GameRates
function ns.AllRates(games, withCapped)
    local all = ns.GameRates(games, nil, nil, withCapped)
    local rates = { all = all }
    local share = all.known and all.winRate or WIN_SHARE
    for _, mark in ipairs(ns.MARKS) do
        local one = ns.GameRates(games, mark.battleground, nil, withCapped, all.wait)
        one.estimate = MARKS_WIN * share + MARKS_LOSS * (1 - share)
        rates[mark.battleground] = one
    end
    return rates
end

-- The hours of battlegrounds a week, queues counted, over at most the last PACE_WEEKS weeks, and whether they are
-- measured: before the first week since the oldest game is over they are at least the built-in 10
local WEEK_HOURS, LEAST_WEEK_HOURS = 10, 1
function ns.WeekHours(games, now)
    local since, hours = now - PACE_WEEKS * WEEK, 0
    for i, game in ipairs(games) do
        if game.entered >= since then
            hours = hours + (game.left - game.entered + (GameWait(games, i) or 0)) / 3600
        end
    end
    local weeks = games[1] and math_min(PACE_WEEKS, (now - games[1].entered) / WEEK) or 0
    if weeks < 1 then
        return math_max(WEEK_HOURS, hours), false
    end
    return math_max(LEAST_WEEK_HOURS, hours / weeks), true
end
