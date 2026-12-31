local _, ns = ...

-- The battleground log (FRV-679): every game from the moment the player enters to the one they leave, with what it
-- gave, read from the Honor, marks and Rank Points before and after it. No event tells an AddOn what a game paid in a
-- form it may read, and chat is never read for it. The records and the rates made of them are in Games.lua; here are
-- the events, the queue's wait, the result, the player's scoreboard row, the chat line after a game, /fpg games and
-- /fpg rates. The calls are in docs/forever-api-notes.md, PvP: no one of them is restricted, every answer can be
-- hidden (the scoreboard is while a match runs).

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret
local Short = ns.ShortNumber

local date = date
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local print = print
local tostring = tostring
local type = type
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- Marks and the end's Honor can come late: readings go on this many seconds after the player has left
local LATE = 30
-- Seconds after leaving: a reading, then the last one before the chat line
local READ_AFTER, LINE_AFTER = 3, 6
-- A game found at a login or /reload goes on when its last reading is not older than this
local SAME_GAME = 3600
-- /fpg games shows this many
local SHOWN_GAMES = 10
-- Enum.PvPMatchState, should the client not have it
local ENGAGED, COMPLETE = 3, 5

-- Whether the player is in the battleground of the running game (this character's char.game)
local inside = false
-- The game just left, while late readings still count: { game, rest = what ns.ReadGameLate compares with, stop }
local late
-- Seconds the wait of a queue that popped is kept for the game it leads into
local WAIT_KEPT = 180
-- The queues by their index: { since = when it began, and once it popped: wait = seconds, popped = when,
-- active = the client has said that the player goes in from it }
local queues = {}
-- The queue that popped last, until a game has its wait. Kept apart from the indexes: the client can name another status
-- or another index before it says "active", or say it late
local popped
-- Whether the running game's wait is of the queue told as its own ("active"), not only of the one that popped last
local settled = false

-- This character's table while its battlegrounds are recorded
local function Character()
    return ns.GetDB().enabled and ns.GetDB().recordGames and ns.GetCharacter() or nil
end

local function RunningGame()
    local char = inside and Character()
    return char and char.game or nil
end

-- The battleground the player is in (its BattlemasterList ID), nil outside one
local function CurrentBattleground()
    local ok, _, _, _, _, _, _, _, map = pcall(GetInstanceInfo)
    if not ok or IsSecret(map) then
        return nil
    end
    return ns.MAP_BATTLEGROUND[map or 0]
end

function ns.InBattleground()
    return CurrentBattleground() ~= nil
end

--------------------------------------------------------------------------------
-- The queue's wait
--------------------------------------------------------------------------------

local function Pop(queue, wait, now)
    queue.wait, queue.popped, popped = math_floor(wait + 0.5), now, queue
end

-- The player goes in from a queue: told right before the battleground is entered or some time after
local function GoIn(queue, now)
    local game = RunningGame()
    if queue.wait then
        if game and not settled and game.entered >= queue.popped then
            game.queue, settled = queue.wait, true
            if popped == queue then
                popped = nil
            end
        else
            queue.popped, queue.active, popped = now, true, queue
        end
    elseif popped then
        -- another queue moved to this index: the one that popped is the one gone in from
        return
    elseif game and not game.queue and queue.since <= game.entered and now - game.entered < WAIT_KEPT then
        game.queue, settled = math_floor(game.entered - queue.since + 0.5), true
    else
        Pop(queue, now - queue.since, now)
        queue.active = true
    end
end

local function ReadQueues()
    local now = ns.Now()
    if popped and now - popped.popped > WAIT_KEPT then
        popped = nil
    end
    for index = 1, ns.Number(ns.Ask(GetMaxBattlefieldID)) or 0 do
        local status, queue = ns.Ask(GetBattlefieldStatus, index), queues[index]
        local waited = (ns.Number(ns.Ask(GetBattlefieldTimeWaited, index)) or 0) / 1000
        if status == "queued" then
            if not queue or queue.wait then
                queue = { since = now }
                queues[index] = queue
            end
            if waited > 0 then
                queue.since = now - waited
            end
            -- a queue that began after the last one popped: that one was not gone in from
            if popped and queue.since > popped.popped then
                popped = nil
            end
        elseif status == "confirm" then
            -- first seen at its invitation: only the client can tell its wait
            if not queue and waited > 0 then
                queue = { since = now - waited }
                queues[index] = queue
            end
            if queue and not queue.wait then
                Pop(queue, waited > 0 and waited or now - queue.since, now)
            end
        elseif status == "active" and queue then
            queues[index] = nil
            GoIn(queue, now)
        elseif status ~= "locked" then
            queues[index] = nil
        end
    end
end

--------------------------------------------------------------------------------
-- The result and the scoreboard
--------------------------------------------------------------------------------

-- The player's own row of the scoreboard, nil while the client has none. Its fields can still be hidden
local function OwnRow()
    local api, guid = C_PvP, ns.Ask(UnitGUID, "player")
    if not (api and guid) then
        return nil
    end
    local row = ns.Ask(api.GetScoreInfoByPlayerGuid, guid)
    if type(row) == "table" then
        return row
    end
    for index = 1, ns.Number(ns.Ask(GetNumBattlefieldScores)) or 0 do
        row = ns.Ask(api.GetScoreInfo, index)
        if type(row) == "table" and not IsSecret(row.guid) and row.guid == guid then
            return row
        end
    end
    return nil
end

-- The answers that tell who won, and those that tell the player's side (0 Horde, 1 Alliance)
local function WinnerAnswers(winner)
    return { ns.Number(winner) or false, ns.Number(ns.Ask(C_PvP and C_PvP.GetActiveMatchWinner)) or false,
        ns.Number(ns.Ask(GetBattlefieldWinner)) or false }
end
local function SideAnswers(row)
    local _, faction = ns.ClassAndFaction()
    return { row and ns.Number(row.faction) or false, ns.Number(ns.Ask(GetBattlefieldArenaFaction)) or false,
        faction == "Alliance" and 1 or faction == "Horde" and 0 }
end

-- The scoreboard's rows as the client lists them now, and whether the player's own is among them; nil while one cannot
-- be read
local function ScoreRows()
    local guid, rows, mine = ns.Ask(UnitGUID, "player"), {}, false
    for index = 1, ns.Number(ns.Ask(GetNumBattlefieldScores)) or 0 do
        local row = ns.Ask(C_PvP and C_PvP.GetScoreInfo, index)
        if type(row) ~= "table" then
            return nil
        end
        rows[index] = row
        mine = mine or (not IsSecret(row.guid) and row.guid == guid)
    end
    return rows, mine
end

-- The rows with the player's own team among them. The scoreboard's tabs filter what the client lists: with the other side
-- picked there, all are asked for (-1, as its tab "All" does) and the player's filter is put back. nil without the team
local function TeamRows(own)
    local rows, mine = ScoreRows()
    if rows and #rows > 0 and not mine and SetBattlefieldScoreFaction and ns.Number(own.faction) then
        ns.Ask(SetBattlefieldScoreFaction, -1)
        rows, mine = ScoreRows()
        ns.Ask(SetBattlefieldScoreFaction, 1 - own.faction)
    end
    return mine and rows or nil
end

-- Whether the scoreboard is being read: a change of its filter may tell its event at once
local reading = false

-- Read the player's row and place once the match is over. They may be hidden a moment longer, so they are read again
-- until all is told
local function ReadScore()
    local game = RunningGame()
    if not game or not game.result or game.scored or reading then
        return
    end
    reading = true
    local row = OwnRow()
    local whole = row and ns.KeepScore(game, row, IsSecret)
    local rows = whole and TeamRows(row)
    if rows and ns.KeepPlaces(game, rows, row, IsSecret) then
        game.scored = true
    end
    reading = false
end

-- The match is over: keep the result and its length (winner and duration as the event gives them, if it was one). The
-- event's winner counts more than a result found before it
local function Complete(winner, duration)
    local game, told = RunningGame(), ns.Number(winner) ~= nil
    if not game or (game.result and game.result ~= "unknown" and not told) then
        return
    end
    local first = game.result == nil
    game.result = ns.GameResult(WinnerAnswers(winner), SideAnswers(OwnRow()))
    duration = ns.Number(duration) or ns.Number(ns.Ask(C_PvP and C_PvP.GetActiveMatchDuration))
    if duration and duration > 0 then
        game.length = math_floor(duration + 0.5)
    end
    if first then
        for _, delay in ipairs({ 1, READ_AFTER }) do
            C_Timer.After(delay, ReadScore)
        end
    end
    ReadScore()
end

-- Whether the match is over, for the moments its event does not tell (a /reload after the end)
local function CheckComplete()
    if not RunningGame() then
        return
    end
    local state = ns.Number(ns.Ask(C_PvP and C_PvP.GetActiveMatchState))
    local winner = ns.Number(ns.Ask(GetBattlefieldWinner))
    -- before the gates open the winner may still be the last match's
    if state == COMPLETE or ((winner == 0 or winner == 1) and (not state or state >= ENGAGED)) then
        Complete()
    end
    ReadScore()
end

--------------------------------------------------------------------------------
-- A game from entering to leaving
--------------------------------------------------------------------------------

-- "+588 Honor Points, +3 Warsong Gulch Marks, +150 Rank Points": what a game gave, or a turn-in (ns.TurnInGain)
local function GainsText(game)
    local parts = ns.ChatParts(game.honor, game.marks, game.rank)
    for i, part in ipairs(parts) do
        parts[i] = "+" .. part
    end
    if #parts == 0 then
        parts[1] = L.GAIN_NOTHING
    end
    if game.capped then
        parts[#parts + 1] = L.GAIN_CAPPED
    end
    return table_concat(parts, ", ")
end
ns.GainsText = GainsText

-- "Won Warsong Gulch" in green, "Lost ..." in red, any other result in yellow; white goes on behind it
local function ResultText(game)
    return COLOR[ns.RESULT_COLORS[game.result] or "YELLOW"] .. string_format(L.RESULTS[game.result] or L.RESULTS.unknown,
        L.BATTLEGROUNDS[game.battleground] or "?") .. COLOR.WHITE
end

local function Start(char, battleground)
    -- as it was before the loading screen: right after it a rank may not be loaded yet
    local rank = char.rank and char.rank.total
    ns.ReadCharacter()
    late = nil
    local before = ns.GameReading(char)
    if rank and before.rank then
        before.rank = math_max(before.rank, rank)
    end
    char.game = ns.StartGame(battleground, ns.Now(), before)
    char.game.queue, settled = popped and popped.wait, popped ~= nil and popped.active == true
    popped = nil
    char.game.group = math_max(1, ns.Number(ns.Ask(GetNumGroupMembers, LE_PARTY_CATEGORY_HOME or 1)) or 1)
    inside = true
end

-- The running game is over for the player. gone: found so at a login, its last reading is all there is to it
local function End(char, gone)
    if type(char.games) ~= "table" then
        char.games = {}
    end
    local game = char.game
    game.scored = nil
    local rest
    game, rest = ns.EndGame(char.games, game, gone and game.seen or ns.Now())
    char.game, inside = nil, false
    ns.PlanChanged(true)
    if gone then
        return
    end
    local mine = { game = game, rest = rest, stop = ns.Now() + LATE }
    late = mine
    C_Timer.After(READ_AFTER, ns.ReadCharacter)
    C_Timer.After(LINE_AFTER, function()
        if late == mine then
            ns.ReadCharacter()
        end
        if ns.GetDB().enabled and ns.GetDB().alertGame then
            local left = ns.AimLeftText()
            ns.Print(ResultText(game) .. ":", GainsText(game) .. (left and ": " .. left or ""))
        end
    end)
end

-- Every reading of the character is also one of the running game, or of the one just left (called by ns.ReadCharacter)
function ns.NoteGame(char)
    local now = ns.Now()
    if inside and char.game then
        ns.ReadGame(char.game, ns.GameReading(char), now)
    elseif late and now > late.stop then
        late = nil
    elseif late then
        ns.ReadGameLate(late.game, late.rest, ns.GameReading(char))
    end
end

-- A quest was handed in (TurnIns.lua): the Honor and marks that come from now on are not the game's just left, its Rank
-- Points still are unless the quest pays some (paysRank)
function ns.StopLateGame(paysRank)
    if paysRank then
        late = nil
    elseif late then
        late.rest.spent = true
    end
end

-- The AddOn or the recording was switched on or off: a game is recorded from its start or not at all
function ns.StopGame()
    local char = ns.GetCharacter()
    if char then
        char.game = nil
    end
    inside, late, popped, settled, queues = false, nil, nil, false, {}
end

-- Forget this character's recorded games (asked before: the window's Battlegrounds tab, the settings page)
function ns.ForgetGames()
    local char = ns.GetCharacter()
    if char then
        ns.Print(L.STATS_DELETED, ns.ResetGames(char))
        -- the plan's times and marks come from the games
        ns.PlanChanged(true)
        ns.RefreshSettingsPanel()
    end
end

-- login, reload: the player was not outside before, so a game without its first reading is not recorded
local function EnteringWorld(login, reload)
    local char = Character()
    if not char then
        return
    end
    local battleground, game, back = CurrentBattleground(), char.game, login or reload
    if game and back and game.battleground == battleground and ns.Now() - game.seen < SAME_GAME then
        inside = true
        CheckComplete()
        return
    end
    if game then
        End(char, back)
    end
    inside = false
    if battleground and not back then
        Start(char, battleground)
    end
end

local HANDLERS = {
    PLAYER_ENTERING_WORLD = function(login, reload)
        ReadQueues()
        EnteringWorld(login, reload)
    end,
    UPDATE_BATTLEFIELD_STATUS = ReadQueues,
    PVP_MATCH_COMPLETE = Complete,
    PVP_MATCH_STATE_CHANGED = CheckComplete,
    UPDATE_BATTLEFIELD_SCORE = CheckComplete,
    PVP_MATCH_INACTIVE = function()
        C_Timer.After(READ_AFTER, ns.ReadCharacter)
    end
}
local events = CreateFrame("Frame")
for event in pairs(HANDLERS) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, ...)
    if ns.GetDB().enabled then
        HANDLERS[event](...)
    end
end)

--------------------------------------------------------------------------------
-- /fpg games, /fpg rates
--------------------------------------------------------------------------------

-- The fields of the scoreboard that were readable: "5 killing blows, 1 death"
local function ScoreText(game)
    local parts = {}
    for _, name in ipairs({ "kills", "honorable", "deaths", "damage", "healing" }) do
        if game[name] then
            parts[#parts + 1] = string_format(L.SCORE[name], ns.Thousands(game[name]))
        end
    end
    return table_concat(parts, ", ")
end

-- The recorded games of a character, nil: the one that is played
local function Games(char)
    char = char or ns.GetCharacter()
    return char and type(char.games) == "table" and char.games or {}
end
ns.Games = Games

-- Print the last games, the newest first
function ns.PrintGames()
    local games = Games()
    if #games == 0 then
        ns.Print(L.GAMES_NONE)
        return
    end
    local shown = math_min(#games, SHOWN_GAMES)
    ns.Print(L.GAMES_HEADER, string_format(L.GAMES_SHOWN, shown, #games))
    for i = #games, #games - shown + 1, -1 do
        local game = games[i]
        local parts = { GainsText(game), ns.LengthText(game.left - game.entered) }
        if game.queue then
            parts[2] = parts[2] .. string_format(L.GAME_QUEUE, ns.WaitText(game.queue))
        end
        if (game.group or 1) > 1 then
            parts[#parts + 1] = string_format(L.GAME_GROUP, game.group)
        end
        local score = ScoreText(game)
        parts[#parts + 1] = score ~= "" and score or nil
        print(string_format("  %s%s %s: %s|r", COLOR.WHITE, date(L.GAME_DATE, game.entered), ResultText(game),
            table_concat(parts, "; ")))
    end
end

-- "382 Honor, 2.3 marks, 110 Rank Points" of one kind of the rates (game, hour or queued), "?" for what is not known,
-- "~382 Honor" with a queue that was never read
local function RateText(rates, kind)
    local parts, estimate = {}, kind == "queued" and rates.waitEstimate
    for _, name in ipairs({ "honor", "marks", "rank" }) do
        local number = rates[name] and Short(rates[name][kind])
        parts[#parts + 1] = string_format(L.RATE[name], number and estimate and string_format(L.ESTIMATED, number)
            or number or "?")
    end
    return table_concat(parts, ", ")
end

-- Print what each battleground gives a game and an hour
function ns.PrintRates()
    local rates = ns.AllRates(Games(), not ns.GetDB().leaveCapped)
    local play = ns.PlayRates(rates)
    ns.Print(L.RATES_HEADER, string_format(L.RATES_OF, ns.RATE_GAMES))
    for _, mark in ipairs(ns.MARKS) do
        local one, name = rates[mark.battleground], L.BATTLEGROUNDS[mark.battleground]
        local noRank = ns.GivesNoRank(mark.battleground, one) and ". " .. string_format(L.NO_RANK, name) or ""
        if one.games > 0 then
            local length = string_format(L.RATE_LENGTH, Short(one.minutes))
            if one.wait then
                length = length .. string_format(one.waitEstimate and L.RATE_WAIT_AVERAGE or L.RATE_WAIT, Short(one.wait))
            end
            ns.PrintLine(string_format("%s: %s, %s", name, string_format(L.RATE_GAMES, one.games, one.wins, one.losses,
                one.draws, one.left, one.winRate and math_floor(one.winRate * 100 + 0.5) .. "%" or "?"), length)
                .. (one.games < ns.RATE_KNOWN and ". " .. ns.FewGamesText(one.games) or "") .. noRank)
            for _, kind in ipairs({ "game", "hour", one.wait and "queued" or nil }) do
                ns.PrintLine(L.RATE_KINDS[kind] .. ": " .. RateText(one, kind), "    ")
            end
        else
            ns.PrintLine(name .. ": " .. string_format(L.RATE_UNKNOWN,
                Short(play[mark.battleground].marks)) .. noRank)
        end
    end
end

--------------------------------------------------------------------------------
-- /fpg debug
--------------------------------------------------------------------------------

-- What the client answers about the match now, and what is recorded, as lines of plain text
function ns.GamesDebugLines()
    local function List(answers)
        for i, answer in ipairs(answers) do
            answers[i] = tostring(answer or "none")
        end
        return table_concat(answers, ", ")
    end
    local row, running = OwnRow(), RunningGame()
    local state = ns.Number(ns.Ask(C_PvP and C_PvP.GetActiveMatchState))
    local lines = {
        string_format("battleground: %s, match state %s, games recorded %d", tostring(CurrentBattleground() or "none"),
            tostring(state or "none"), #Games()),
        "winner (event, GetActiveMatchWinner, GetBattlefieldWinner): " .. List(WinnerAnswers()),
        "your side (scoreboard row, GetBattlefieldArenaFaction, your faction): " .. List(SideAnswers(row))
    }
    if row then
        local parts = {}
        for field in pairs(ns.SCORE_FIELDS) do
            parts[#parts + 1] = field .. " " .. (IsSecret(row[field]) and "secret" or tostring(row[field]))
        end
        table.sort(parts)
        lines[#lines + 1] = "your scoreboard row: " .. table_concat(parts, ", ")
    end
    if running then
        lines[#lines + 1] = string_format("this game so far: Honor %s, Rank Points %s, queue %s s, group %s, result %s",
            tostring(running.honor), tostring(running.rank), tostring(running.queue), tostring(running.group),
            tostring(running.result))
    end
    for index = 1, ns.Number(ns.Ask(GetMaxBattlefieldID)) or 0 do
        local waited = ns.Number(ns.Ask(GetBattlefieldTimeWaited, index))
        lines[#lines + 1] = string_format("battlefield %d: status %s, waited %s s", index,
            tostring(ns.Ask(GetBattlefieldStatus, index) or "none told"), waited and math_floor(waited / 1000) or "?")
    end
    lines[#lines + 1] = "queue popped, not yet a game's: " .. (popped and popped.wait .. " s" or "none")
    return lines
end
