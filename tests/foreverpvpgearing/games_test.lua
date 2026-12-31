local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's battleground log (FRV-679): a game's record from the readings before and after it, the result from
-- the sides the client names, the scoreboard's hidden fields, the rates per battleground; and Battlegrounds.lua on a
-- faked client: a game played to its end, one left early, a /reload inside, the queue's wait and the chat line.

local Load, Has, SECRET = P.Load, P.Has, P.SECRET
local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895
local WSG, AB, AV = 2, 3, 1
local START = 1797500000

-- A reading with these marks (none of the others)
local function Reading(honor, rank, marks, more)
    local reading = { honor = honor, honorCap = 25000, rank = rank, rankCap = 19100,
        marks = { [WARSONG] = 0, [ARATHI] = 0, [ALTERAC] = 0, [DARKSPEAR] = 0 } }
    for mark, count in pairs(marks or {}) do reading.marks[mark] = count end
    for key, value in pairs(more or {}) do reading[key] = value end
    return reading
end

H.test("a game's record: what is there after it against before", function()
    local ns = Load()
    local games = {}
    local game = ns.StartGame(WSG, START, Reading(1000, 500, { [WARSONG] = 4, [ARATHI] = 2 }))
    H.eq(ns.ReadGame(game, Reading(1300, 500, { [WARSONG] = 4, [ARATHI] = 2 }), START + 600), true, "read inside")
    H.eq(game.seen, START + 600, "when it was read")
    game.result = "win"
    local rest
    game, rest = ns.EndGame(games, game, START + 900)
    H.eq(games[1], game, "saved")
    H.same(game, { battleground = WSG, entered = START, left = START + 900, result = "win", honor = 300, rank = 0 },
        "before the last reward")
    -- the marks and the end's Honor come late
    H.eq(ns.ReadGameLate(game, rest, Reading(1588, 650, { [WARSONG] = 7, [ARATHI] = 2 })), true, "late")
    H.same(game, { battleground = WSG, entered = START, left = START + 900, result = "win", honor = 588, rank = 150,
        marks = { [WARSONG] = 3 } }, "with them")
    -- a purchase is no part of the game, and ends its readings
    H.eq(ns.ReadGameLate(game, rest, Reading(88, 650, { [WARSONG] = 7, [ARATHI] = 2 })), false, "Honor spent")
    H.eq(ns.ReadGameLate(game, rest, Reading(1588, 650, { [WARSONG] = 1, [ARATHI] = 2 })), false, "marks spent")
    H.eq(game.honor, 588, "left as it was")
    -- the Rank Points come from the battleground alone, so those told later still count (FRV-1255)
    H.eq(ns.ReadGameLate(game, rest, Reading(9000, 685, { [WARSONG] = 9, [ARATHI] = 2 })), false, "still not the game's")
    H.eq(game.honor .. " " .. game.marks[WARSONG] .. " " .. game.rank, "588 3 185", "only its Rank Points")
end)

H.test("a game keeps the reputation with its battleground's faction (FRV-1256)", function()
    local ns = Load()
    local function Told(valley, honor)
        return Reading(honor or 100, 0, nil, { reputation = { [AV] = valley, [AB] = 700 } })
    end
    local game = ns.StartGame(AV, START, Told(10440))
    ns.ReadGame(game, Told(10560), START + 60)
    ns.ReadGame(game, Told(10960), START + 120)
    H.eq(game.reputation, 520)
    -- the marks handed in or Honor spent after it: that reading is not the game's
    local rest
    game, rest = ns.EndGame({}, game, START + 200)
    H.eq(ns.ReadGameLate(game, rest, Told(11060, 50)), false)
    H.eq(ns.ReadGameLate(game, rest, Told(11160, 500)), false)
    H.eq(game.reputation, 520, "left as it was")
    game = ns.StartGame(AV, START, Told(nil))
    ns.ReadGame(game, Told(500), START + 60)
    H.eq(game.reputation, nil, "nothing to compare with")
    -- a game that runs while the version without it is replaced
    game = ns.StartGame(AV, START, Reading(100, 0))
    H.eq(ns.ReadGame(game, Told(500), START + 60), true)
    H.eq(game.reputation, nil)
    local char = { faction = "Alliance", standings = { [730] = 10440, [509] = 1626 } }
    H.same(ns.GameReading(char).reputation, { [AV] = 10440, [AB] = 1626 }, "what the character's reading has")
    H.same(ns.GameReading({}).reputation, {}, "nothing read")
end)

H.test("a game left early, and values the client does not tell", function()
    local ns = Load()
    local games = {}
    local game = ns.StartGame(AB, START, Reading(nil, nil))
    ns.ReadGame(game, Reading(500, 900), START + 60)
    H.eq(game.honor, nil, "no Honor to compare with")
    game = ns.EndGame(games, game, START + 120)
    H.same(game, { battleground = AB, entered = START, left = START + 120, result = "left" }, "left")
    -- Rank Points below the ones before have not loaded
    game = ns.StartGame(AB, START, Reading(0, 900))
    ns.ReadGame(game, Reading(0, 0), START + 60)
    H.eq(game.rank, nil, "not loaded")
end)

H.test("the caps are flagged: Honor, the week's Rank Points, the marks", function()
    local ns = Load()
    local game = ns.StartGame(WSG, START, Reading(24800, 19000, { [WARSONG] = 28 }))
    ns.ReadGame(game, Reading(25000, 19100, { [WARSONG] = 30 }), START + 60)
    H.eq(game.capped, true, "Honor")
    H.eq(game.rankCapped, true, "Rank Points")
    H.eq(game.marksFull, true, "marks")
    H.eq(game.honor, 200, "what it still gave")
    game = ns.StartGame(WSG, START, Reading(100, 100, { [ARATHI] = 30 }))
    ns.ReadGame(game, Reading(200, 200, { [ARATHI] = 30 }), START + 60)
    H.eq(game.capped, nil, "no cap")
    H.eq(game.marksFull, nil, "another battleground's marks")
end)

H.test("the result from the sides the client names", function()
    local ns = Load()
    H.eq(ns.GameResult({ 1, false, false }, { 1 }), "win", "won")
    H.eq(ns.GameResult({ 0 }, { 1 }), "loss", "lost")
    H.eq(ns.GameResult({ false, 0, 1 }, { false, 0 }), "win", "the first that tells counts")
    H.eq(ns.GameResult({ 255, false, false }, { 1 }), "draw", "no side won")
    H.eq(ns.GameResult({ 255, 0, 0 }, { 1 }), "loss", "another answer names the winner")
    H.eq(ns.GameResult({ false, false, false }, { 1 }), "unknown", "no answer")
    H.eq(ns.GameResult({ 1 }, { false, false, false }), "unknown", "the player's side is not known")
end)

H.test("the scoreboard row: a hidden or missing field stays empty", function()
    local ns = Load()
    local function Hidden(value) return value == SECRET end
    local game = {}
    H.eq(ns.KeepScore(game, { killingBlows = 3, honorableKills = SECRET, deaths = 2, damageDone = SECRET }, Hidden), false,
        "not all")
    H.same(game, { kills = 3, deaths = 2 }, "the readable ones")
    H.eq(ns.KeepScore(game, { killingBlows = 4, honorableKills = 20, deaths = 2, damageDone = 51000, healingDone = 0 },
        Hidden), true, "all")
    H.same(game, { kills = 4, honorable = 20, deaths = 2, damage = 51000, healing = 0 }, "read again")
end)

H.test("the newest 500 games are kept", function()
    local ns = Load()
    local games = {}
    for i = 1, 503 do
        ns.EndGame(games, ns.StartGame(WSG, START + i * 1000, Reading(0, 0)), START + i * 1000 + 500)
    end
    H.eq(#games, 500, "games")
    H.eq(games[1].entered, START + 4000, "the oldest gone")
    H.eq(games[500].entered, START + 503000, "the newest there")
end)

-- Games one after the other, from a short form: { battleground, result, minutes, honor, marks, more }
local function Games(list)
    local games, at = {}, START
    for _, entry in ipairs(list) do
        local game = { battleground = entry[1], result = entry[2], entered = at, left = at + entry[3] * 60,
            honor = entry[4], marks = entry[5] and { [WARSONG] = entry[5] }, rank = 100 }
        for key, value in pairs(entry[6] or {}) do game[key] = value end
        games[#games + 1] = game
        at = game.left + 600
    end
    return games
end

H.test("the rates of a battleground, with and without its queue", function()
    local ns = Load()
    local games = Games({ { WSG, "win", 15, 600, 3, { queue = 300 } }, { AB, "loss", 30, 100, 0 },
        { WSG, "loss", 15, 300, 1, { queue = 300 } }, { WSG, "loss", 30, 300, 1, { queue = 300 } } })
    local rates = ns.GameRates(games, WSG)
    H.eq(rates.games .. "," .. rates.wins .. "," .. rates.losses .. "," .. rates.left, "3,1,2,0", "counted")
    H.eq(rates.known, true, "known from three on")
    H.eq(string.format("%.3f", rates.winRate), "0.333", "win rate")
    H.eq(rates.minutes, 20, "length")
    H.eq(rates.wait, 5, "queue")
    H.same(rates.honor, { game = 400, hour = 1200, queued = 960, count = 3 }, "Honor: 1200 in an hour, 75 minutes with the queues")
    H.eq(string.format("%.2f %.2f %.2f", rates.marks.game, rates.marks.hour, rates.marks.queued), "1.67 5.00 4.00", "marks")
    H.same(rates.rank, { game = 100, hour = 300, queued = 240, count = 3 }, "Rank Points")
    H.same(ns.GameRates(games).games, 4, "all battlegrounds")
end)

H.test("a queue that ran during the game before counts only from its end", function()
    local ns = Load()
    local games = Games({ { WSG, "win", 10, 100, 3, { queue = 120 } }, { WSG, "win", 10, 100, 3, { queue = 1000 } },
        { WSG, "win", 10, 100, 3 } })
    -- 2 minutes, then 10 of the 1000 seconds; the third was not read
    H.eq(string.format("%.3f", ns.GameRates(games, WSG).wait), "6.000", "the two that were read")
end)

H.test("a capped game is out of the Honor average, one at the mark limit out of the marks'", function()
    local ns = Load()
    local rates = ns.GameRates(Games({ { WSG, "win", 20, 600, 3 }, { WSG, "win", 20, 600, 3 },
        { WSG, "win", 20, 50, 1, { capped = true, marksFull = true, rankCapped = true, rank = 10 } } }), WSG)
    H.eq(rates.games, 3, "games")
    H.eq(rates.honor.game, 600, "Honor")
    H.eq(rates.honor.count, 2, "from two games")
    H.eq(rates.marks.game, 3, "marks")
    H.eq(rates.rank.game, 100, "Rank Points")
    H.same(rates.capped, { honor = 1, rank = 1, marks = 1 }, "how many are left out of each")
end)

H.test("not known under three games played to their end; the estimate of marks until then", function()
    local ns = Load()
    local rates = ns.AllRates({})
    H.same(rates.all, { games = 0, wins = 0, losses = 0, draws = 0, left = 0, known = false,
        capped = { honor = 0, rank = 0, marks = 0 } }, "no game")
    H.eq(rates[WSG].estimate, 2, "half of the games won")
    rates = ns.AllRates(Games({ { WSG, "win", 10, 100, 3 }, { WSG, "left", 5, 0, 0 }, { WSG, "loss", 10, 100, 1 } }))
    H.eq(rates[WSG].known, false, "one was left")
    rates = ns.AllRates(Games({ { WSG, "win", 10, 100, 3 }, { WSG, "loss", 10, 100, 1 }, { AB, "loss", 10, 100, 0 },
        { AB, "loss", 10, 100, 0 } }))
    H.eq(rates[WSG].known, false, "two each")
    H.eq(rates[AV].estimate, 1.5, "a quarter of all games won")
end)

H.test("only the newest 20 games count", function()
    local ns = Load()
    local list = {}
    for i = 1, 25 do list[i] = { WSG, i <= 5 and "win" or "loss", 10, i <= 5 and 9000 or 100, 1 } end
    local rates = ns.GameRates(Games(list), WSG)
    H.eq(rates.games .. "," .. rates.wins .. "," .. rates.honor.game, "20,0,100", "the first five are too old")
end)

H.test("the hours a week: the built-in ten until a week is over, then measured", function()
    local ns = Load()
    H.same({ ns.WeekHours({}, START) }, { 10, false }, "no game")
    local games = Games({ { WSG, "win", 60, 1, 1 }, { WSG, "win", 60, 1, 1 } })
    H.same({ ns.WeekHours(games, START + 86400) }, { 10, false }, "the first day")
    H.same({ ns.WeekHours(games, START + 7 * 86400) }, { 2, true }, "a week later")
    H.same({ ns.WeekHours(games, START + 14 * 86400) }, { 1, true }, "two")
    H.same({ ns.WeekHours(games, START + 60 * 86400) }, { 1, true }, "long ago: never less than one")
end)

-- A client in the world or a battleground: env.map = the instance map, env.honor, env.bags (marks), env.rankPoints,
-- env.queues = { { status, waited in ms } }, env.winner, env.state, env.row
local function Client(env)
    env.map, env.honor, env.bags, env.rankPoints, env.queues = 0, 1000, { { WARSONG, 4 }, { 6948, 1 } }, 300, {}
    env.UnitFactionGroup = function() return "Alliance" end
    env.GetInstanceInfo = function() return "Place", env.map == 0 and "none" or "pvp", 0, "", 0, 0, false, env.map end
    env.GetMaxBattlefieldID = function() return 3 end
    env.GetBattlefieldStatus = function(i) return env.queues[i] and env.queues[i][1] or "none", "Warsong Gulch" end
    env.GetBattlefieldTimeWaited = function(i) return env.queues[i] and env.queues[i][2] or 0 end
    env.GetNumGroupMembers = function() return env.group or 0 end
    env.GetBattlefieldWinner = function() return env.winner end
    env.GetBattlefieldArenaFaction = function() return 1 end
    env.C_PvP = {
        GetActiveMatchWinner = function() return env.winner or 0 end,
        GetActiveMatchDuration = function() return 777 end,
        GetActiveMatchState = function() return env.state end,
        GetScoreInfoByPlayerGuid = function(guid) return guid == "Player-6842-0B57A1" and env.row or nil end
    }
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemID = function(_, slot) return env.bags[slot] and env.bags[slot][1] end,
        GetContainerItemInfo = function(_, slot) return { stackCount = env.bags[slot][2] } end
    }
    env.GetInventoryItemID = function() return nil end
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
    end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return { renownLevel = 4, renownReputationEarned = env.rankPoints, renownLevelThreshold = 1350,
                currentWeekProgressiveMaxLevel = 12 }
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 1797998400 - env.clock end }
end

local function Started(data)
    local ns, env = Load(nil, data, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    return ns, env
end

local function Char(env)
    return env.ForeverPvPGearingDB.characters["6842-Elfiehu Ntress"]
end

-- Queue, wait and enter Warsong Gulch
local function Enter(env)
    env.queues[1] = { "queued", 20000 }
    env.FireEvent("UPDATE_BATTLEFIELD_STATUS", 1)
    env.Advance(100)
    env.queues[1] = { "confirm", 120000 }
    env.FireEvent("UPDATE_BATTLEFIELD_STATUS", 1)
    env.Advance(30)
    env.queues[1], env.map, env.state = { "active", 0 }, 489, 3
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    env.FireEvent("UPDATE_BATTLEFIELD_STATUS", 1)
end

local function Leave(env)
    env.queues, env.map, env.state = {}, 0, 0
    env.FireEvent("PVP_MATCH_INACTIVE")
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
end

H.test("a game to its end: the record and one line in the chat", function()
    local _, env = Started()
    env.group = 3
    Enter(env)
    local entered = env.clock
    env.Advance(700)
    env.honor = 1200
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    env.Advance(100)
    -- damage is hidden right after the end, a second later it is told
    env.winner, env.state = 1, 5
    env.row = { faction = 1, killingBlows = 3, honorableKills = 20, deaths = 2, damageDone = SECRET, healingDone = 0 }
    env.FireEvent("PVP_MATCH_COMPLETE", 1, 803)
    env.row.damageDone = 51000
    env.Advance(20)
    Leave(env)
    env.Advance(4)
    H.eq(#env.printed, 0, "the line waits for the late rewards")
    env.honor, env.bags[1], env.rankPoints = 1588, { WARSONG, 7 }, 450
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(10)
    H.same(Char(env).games, { { battleground = WSG, entered = entered, left = entered + 820, length = 803, queue = 120,
        group = 3, result = "win", honor = 588, rank = 150, marks = { [WARSONG] = 3 }, kills = 3, honorable = 20, deaths = 2,
        damage = 51000, healing = 0 } }, "games")
    H.eq(Char(env).game, nil, "no game runs")
    H.eq(P.Plain(env), "[FPG] Won Warsong Gulch: +588 Honor Points, +3 Warsong Gulch Marks, +150 Rank Points", "chat")
end)

-- Tell the client's answer for the battlefields (nil: "none") and let seconds pass
local function Tell(env, queues, seconds)
    env.queues = queues
    env.FireEvent("UPDATE_BATTLEFIELD_STATUS", 1)
    env.Advance(seconds or 0)
end

-- The loading screen into a battleground
local function GoIn(env, queues, map)
    env.map, env.state = map or 489, 2
    if queues then env.queues = queues end
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
end

H.test("the queue's wait reaches the game whatever the client names before \"active\"", function()
    for name, between in pairs({ locked = { { "locked", 0 } }, none = {}, ["another index"] = { nil, { "active", 0 } } }) do
        local _, env = Started()
        Tell(env, { { "queued", 20000 } }, 100)
        Tell(env, { { "confirm", 120000 } }, 10)
        Tell(env, between, 5)
        GoIn(env, name ~= "another index" and { { "active", 0 } } or nil)
        H.eq(Char(env).game.queue, 120, "confirm, " .. name .. ", active")
    end
end)

H.test("\"active\" told long after the loading screen, with and without an invitation seen", function()
    local _, env = Started()
    Tell(env, { { "queued", 20000 } }, 100)
    Tell(env, { { "confirm", 120000 } })
    GoIn(env)
    env.Advance(45)
    Tell(env, { { "active", 0 } })
    H.eq(Char(env).game.queue, 120, "with")
    _, env = Started()
    Tell(env, { { "queued", 20000 } }, 100)
    GoIn(env, { { "queued", 120000 } })
    env.Advance(45)
    Tell(env, { { "active", 0 } })
    H.eq(Char(env).game.queue, 120, "without: until the player was in")
end)

H.test("two invitations at once: the wait is that of the queue gone in from", function()
    local _, env = Started()
    Tell(env, { { "confirm", 300000 }, { "confirm", 60000 } })
    GoIn(env)
    env.Advance(45)
    Tell(env, { { "active", 0 }, { "confirm", 60000 } })
    H.eq(Char(env).game.queue, 300, "the first, though the second popped last")
end)

H.test("one game straight into the next: each has its own wait", function()
    local _, env = Started()
    Enter(env)
    env.Advance(60)
    Tell(env, { { "active", 0 }, { "queued", 30000 } }, 100)
    Tell(env, { { "active", 0 }, { "confirm", 130000 } }, 10)
    H.eq(Char(env).game.queue, 120, "the first keeps its own")
    Tell(env, { { "active", 0 }, { "active", 0 } })
    H.eq(Char(env).game.queue, 120, "also when the second is entered")
    GoIn(env, nil, 529)
    H.eq(Char(env).games[1].queue .. " " .. Char(env).game.queue, "120 130", "both")
end)

H.test("two invitations at once, both accepted: the second does not take over the first game", function()
    -- the second is entered before the loading screen tells of it, or with it; the first's "active" in time or late
    for _, case in ipairs({ { late = false, before = true }, { late = false }, { late = true, before = true }, { late = true } }) do
        local _, env = Started()
        Tell(env, { { "confirm", 300000 }, { "confirm", 60000 } })
        GoIn(env, not case.late and { { "active", 0 }, { "confirm", 60000 } } or nil)
        env.Advance(20)
        Tell(env, { { "active", 0 }, { "confirm", 60000 } }, 20)
        if case.before then Tell(env, { { "active", 0 }, { "active", 0 } }, 5) end
        GoIn(env, { { "active", 0 }, { "active", 0 } }, 529)
        H.eq(tostring(Char(env).games[1].queue) .. " " .. tostring(Char(env).game.queue), "300 60", "each its own")
    end
end)

H.test("a queue that was left, or an invitation let go, gives the next game none of its wait", function()
    local _, env = Started()
    Tell(env, { { "queued", 600000 } }, 10)
    Tell(env, {}, 10)
    GoIn(env, { { "active", 0 } })
    H.eq(Char(env).game.queue, nil, "left")
    _, env = Started()
    Tell(env, { { "confirm", 600000 } }, 90)
    Tell(env, {}, 100)
    GoIn(env, { { "active", 0 } })
    H.eq(Char(env).game.queue, nil, "let go more than three minutes before")
    _, env = Started()
    Tell(env, { { "confirm", 600000 } }, 60)
    Tell(env, {}, 10)
    Tell(env, { { "queued", 0 } }, 20)
    GoIn(env, { { "active", 0 } })
    H.eq(Char(env).game.queue, 20, "queued anew since")
end)

H.test("a game left before its end", function()
    local _, env = Started()
    Enter(env)
    env.Advance(60)
    Leave(env)
    env.Advance(10)
    local game = Char(env).games[1]
    H.eq(game.result, "left", "result")
    H.eq(game.length, nil, "no match length")
    H.eq(game.left - game.entered, 60, "time inside")
    H.eq(P.Plain(env), "[FPG] Left Warsong Gulch early: nothing gained", "chat")
end)

H.test("a loss from the scoreboard event alone; a hidden winner leaves the result open", function()
    local _, env = Started()
    Enter(env)
    env.winner = 0
    env.C_PvP.GetActiveMatchWinner = nil
    env.FireEvent("UPDATE_BATTLEFIELD_SCORE")
    env.Advance(5)
    Leave(env)
    env.Advance(10)
    H.eq(Char(env).games[1].result, "loss", "from GetBattlefieldWinner")
    Enter(env)
    env.winner = SECRET
    env.FireEvent("PVP_MATCH_COMPLETE", SECRET, SECRET)
    Leave(env)
    env.Advance(10)
    H.eq(Char(env).games[2].result, "unknown", "nobody tells")
    H.eq(Char(env).games[2].length, 777, "the duration from its function")
end)

H.test("the winner the match's end names counts more than one found before it", function()
    local _, env = Started()
    Enter(env)
    env.winner = 0
    env.FireEvent("UPDATE_BATTLEFIELD_SCORE")
    H.eq(Char(env).game.result, "loss", "found early")
    env.FireEvent("PVP_MATCH_COMPLETE", 1, 803)
    H.eq(Char(env).game.result .. " " .. Char(env).game.length, "win 803", "as the event says")
    env.FireEvent("UPDATE_BATTLEFIELD_SCORE")
    H.eq(Char(env).game.result, "win", "and stays")
end)

H.test("the winner of the match before does not end a game whose gates are closed", function()
    local _, env = Started()
    env.winner = 1
    Enter(env)
    env.state = 2
    env.FireEvent("UPDATE_BATTLEFIELD_SCORE")
    H.eq(Char(env).game.result, nil, "still open")
    env.winner, env.state = nil, 3
    env.FireEvent("UPDATE_BATTLEFIELD_SCORE")
    H.eq(Char(env).game.result, nil, "and while it runs")
end)

H.test("a /reload inside goes on with the game; a login elsewhere ends it as last seen", function()
    local _, env = Started()
    Enter(env)
    env.Advance(60)
    env.honor = 1100
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    env.Advance(5)
    local saved = env.ForeverPvPGearingDB
    local entered = Char(env).game.entered
    local _, again = Load(nil, saved, function(new)
        Client(new)
        new.map, new.honor, new.clock, new.state, new.winner = 489, 1100, env.clock, 5, 1
    end)
    again.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    again.Advance(10)
    again.honor = 1300
    Leave(again)
    again.Advance(10)
    local game = Char(again).games[1]
    H.eq(game.entered .. " " .. game.honor .. " " .. game.result, entered .. " 300 win", "one game")
    -- logged out inside, back outside the next day: what was last read, without today's Honor
    Enter(again)
    again.Advance(60)
    again.honor = 1400
    again.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    again.Advance(5)
    local _, later = Load({ alertAim = false }, again.ForeverPvPGearingDB, function(new)
        Client(new)
        new.honor, new.clock = 9000, again.clock + 86400
    end)
    later.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    later.Advance(40)
    game = Char(later).games[2]
    H.eq(game.honor .. " " .. game.result, "100 left", "as last seen")
    H.eq(game.left < again.clock + 1, true, "left then")
    H.eq(#later.printed, 0, "no line for it")
end)

H.test("no game without its first reading, and none while the AddOn is off", function()
    local _, env = Load(nil, nil, function(new)
        Client(new)
        new.map = 489
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    env.Advance(10)
    H.eq(Char(env).game, nil, "installed inside")
    Leave(env)
    env.Advance(10)
    H.eq(Char(env).games, nil, "nothing recorded")
    Enter(env)
    env.SlashCmdList.FPG("off")
    H.eq(Char(env).game, nil, "switched off inside")
    env.SlashCmdList.FPG("on")
    Leave(env)
    env.Advance(10)
    H.eq(Char(env).games, nil, "a half game is none")
end)

H.test("without the recording no game is kept; switched on inside one, that one is none", function()
    local ns, env = Started()
    ns.SetOption("recordGames", false)
    Enter(env)
    H.eq(Char(env).game, nil, "not started")
    ns.SetOption("recordGames", true)
    Leave(env)
    env.Advance(10)
    H.eq(Char(env).games, nil, "a half game is none")
    Enter(env)
    H.eq(Char(env).game ~= nil, true, "the next one runs")
    ns.SetOption("recordGames", false)
    H.eq(Char(env).game, nil, "switched off inside")
    Leave(env)
    env.Advance(10)
    H.eq(Char(env).games, nil, "nothing kept")
end)

H.test("a /reload inside a game keeps it for a character whose own settings record", function()
    local data = { version = 1, characters = { ["6842-Elfiehu Ntress"] = {} } }
    local ns, env = Load({ recordGames = false }, data, Client)
    ns.settings:CreateSet("Elfiehu Ntress")
    ns.SetOption("recordGames", true)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    Enter(env)
    local entered = Char(env).game.entered
    local _, again = Load(env.ForeverPvPGearingSettings, env.ForeverPvPGearingDB, function(new)
        Client(new)
        new.map, new.state, new.queues[1] = 489, 3, { "active", 0 }
    end)
    again.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    again.Advance(10)
    H.eq(Char(again).game and Char(again).game.entered, entered, "the same game")
end)

H.test("what is bought after a game is not taken off it", function()
    local _, env = Started()
    Enter(env)
    env.honor = 8000
    Leave(env)
    env.Advance(4)
    env.honor = 500
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    env.Advance(40)
    H.eq(Char(env).games[1].honor, 7000, "the game's")
end)

H.test("the line after a game: its result in its color, the gains white with the battleground's name", function()
    -- a game that gave this; won = the winner's side (the player's is 1), nil: left before the end
    local function Line(winner, honor, rank, marks, before)
        local _, env = Started()
        if before then before(env) end
        Enter(env)
        if winner ~= nil then
            env.winner = winner
            env.FireEvent("PVP_MATCH_COMPLETE", winner, 803)
        end
        env.honor, env.rankPoints = env.honor + honor, env.rankPoints + rank
        env.bags = marks or env.bags
        Leave(env)
        env.Advance(10)
        -- at the Honor cap an alert comes too
        local lines = {}
        for _, line in ipairs(env.printed) do
            if line:find("Warsong Gulch", 1, true) then lines[#lines + 1] = P.Marked(line) end
        end
        H.eq(#lines, 1, "one line")
        return lines[1]
    end
    local start = "<orange>[FPG] <yellow>"
    H.eq(Line(1, 588, 150, { { WARSONG, 7 } }), start .. "<green>Won Warsong Gulch<white>: <white>+588 Honor Points, "
        .. "+3 Warsong Gulch Marks, +150 Rank Points", "a win")
    H.eq(Line(0, 189, 25, { { WARSONG, 5 } }), start .. "<red>Lost Warsong Gulch<white>: <white>+189 Honor Points, "
        .. "+1 Warsong Gulch Mark, +25 Rank Points", "a loss, one mark")
    H.eq(Line(255, 0, 0, { { WARSONG, 5 }, { ALTERAC, 2 } }), start .. "<yellow>Draw in Warsong Gulch<white>: <white>"
        .. "+1 Warsong Gulch Mark, +2 Alterac Valley Marks", "a draw, marks of two kinds")
    H.eq(Line(nil, 0, 0), start .. "<yellow>Left Warsong Gulch early<white>: <white>nothing gained", "left early")
    H.eq(Line(SECRET, 10, 0), start .. "<yellow>Played Warsong Gulch<white>: <white>+10 Honor Points", "not known")
    H.eq(Line(1, 100, 0, nil, function(env)
        env.honor = 24900
        env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
        env.Advance(5)
        env.printed = {}
    end), start .. "<green>Won Warsong Gulch<white>: <white>+100 Honor Points, Honor cap reached", "the cap")
end)

H.test("/fpg games and /fpg rates", function()
    local _, env = Started()
    local function Type(text)
        env.printed = {}
        env.SlashCmdList.FPG(text)
        return P.Plain(env)
    end
    Has(Type("games"), "No battleground recorded yet")
    Has(Type("rates"), "Warsong Gulch: no game yet, estimate: 2 marks a game")
    Char(env).games = Games({ { WSG, "win", 15, 600, 3 } })
    -- the same numbers as in the Battlegrounds tab's table, from the first game on (FRV-1255)
    Has(Type("rates"), "Warsong Gulch: games 1 (won 1, lost 0, draws 0, left early 0), win rate 100%, 15 min a game. "
        .. "Only 1 game so far, this will still change a lot")
    Has(Type("rates"), "a game: 600 Honor, 3 marks, 100 Rank Points")
    env.date = os.date
    Char(env).games = Games({ { WSG, "win", 15, 600, 3, { queue = 300, group = 2, kills = 4, deaths = 1 } },
        { WSG, "loss", 15, 300, 1, { queue = 300 } }, { WSG, "loss", 30, 300, 1, { queue = 300, capped = true } } })
    local text = Type("games")
    Has(text, "Your last battlegrounds: 3 of 3")
    Has(text, "Won Warsong Gulch: +600 Honor Points, +3 Warsong Gulch Marks, +100 Rank Points; 15 min (queue 5 min); "
        .. "group of 2; killing blows 4, deaths 1")
    H.eq(text:find("Honor cap reached") < text:find("Won Warsong Gulch"), true, "the newest first")
    Has(P.Marked(env.printed[4]), "<green>Won Warsong Gulch<white>: +600 Honor Points, ")
    Has(P.Marked(env.printed[3]), "<red>Lost Warsong Gulch<white>: +300 Honor Points, +1 Warsong Gulch Mark, ")
    -- a wait under two minutes in seconds, the length still in minutes; one that was not read is not named (FRV-1149)
    local games = Char(env).games
    for wait, said in pairs({ [20] = "20 s", [34] = "34 s", [119] = "119 s", [120] = "2 min", [600] = "10 min" }) do
        games[1].queue = wait
        Has(Type("games"), "15 min (queue " .. said .. "); group of 2")
    end
    games[1].queue = nil
    Has(Type("games"), "15 min; group of 2")
    games[1].queue = 300
    text = Type("rates")
    Has(text, "Warsong Gulch: games 3 (won 1, lost 2, draws 0, left early 0), win rate 33%, 20 min a game and "
        .. "5 min in the queue")
    Has(text, "a game: 450 Honor, 1.7 marks, 100 Rank Points")
    Has(text, "an hour: 1,800 Honor, 5 marks, 300 Rank Points")
    Has(text, "an hour with the queue: 1,350 Honor, 4 marks, 240 Rank Points")
    Has(text, "Alterac Valley: no game yet, estimate: 1.7 marks a game. Alterac Valley gives no Rank Points")
    H.eq(text:find("Only", 1, true), nil, "three games are not few")
    -- a queue never read: the average wait of all (FRV-1162)
    H.eq(text:find("~", 1, true), nil, "no estimate")
    for i = 1, 3 do
        games[3 + i] = { battleground = AB, result = "loss", entered = START + i * 86400, left = START + i * 86400 + 900,
            honor = 200, rank = 100, marks = { [ARATHI] = 1 } }
    end
    text = Type("rates")
    Has(text, "Arathi Basin: games 3 (won 0, lost 3, draws 0, left early 0), win rate 0%, 15 min a game and ~5 min in the "
        .. "queue (not read yet: the average of your other battlegrounds)")
    Has(text, "an hour: 800 Honor, 4 marks, 400 Rank Points")
    Has(text, "an hour with the queue: ~600 Honor, ~3 marks, ~300 Rank Points")
end)

H.test("/fpg debug names what the client answers about the match", function()
    local _, env = Started()
    Enter(env)
    env.winner, env.row = 1, { faction = 1, killingBlows = 2, damageDone = SECRET }
    env.printed = {}
    env.SlashCmdList.FPG("debug")
    local text = P.Plain(env)
    Has(text, "battleground: 2, match state 3, games recorded 0")
    Has(text, "winner (event, GetActiveMatchWinner, GetBattlefieldWinner): none, 1, 1")
    Has(text, "your side (scoreboard row, GetBattlefieldArenaFaction, your faction): 1, 1, 1")
    Has(text, "damageDone secret")
    Has(text, "queue 120 s")
    Has(text, "battlefield 1: status active, waited 0 s")
    Has(text, "battlefield 3: status none, waited 0 s")
    Has(text, "queue popped, not yet a game's: none")
    -- while the invitation shows, with an answer that is hidden
    Tell(env, { { "active", 0 }, { "confirm", 90500 }, { SECRET, SECRET } })
    env.printed = {}
    env.SlashCmdList.FPG("debug")
    text = P.Plain(env)
    Has(text, "battlefield 2: status confirm, waited 90 s")
    Has(text, "battlefield 3: status none told, waited ? s")
    Has(text, "queue popped, not yet a game's: 91 s")
end)

--------------------------------------------------------------------------------
-- FRV-1163: the place in the own team
--------------------------------------------------------------------------------

local ME = "Player-6842-0B57A1"

-- 10 rows of the Alliance, the player's first, and 10 of the Horde, each of these with more of both
local function Scoreboard(damage, healing)
    local rows = {}
    for i = 1, 10 do
        rows[i] = { guid = i == 1 and ME or "Player-1-" .. i, faction = 1, killingBlows = 1, honorableKills = 1, deaths = 1,
            damageDone = i == 1 and damage or i * 1000, healingDone = i == 1 and healing or i * 100 }
        rows[10 + i] = { guid = "Player-2-" .. i, faction = 0, damageDone = 90000 + i, healingDone = 80000 + i }
    end
    return rows
end

H.test("the place counts the own team only, equal numbers share the better one, nothing healed has none", function()
    local ns = Load()
    local function Hidden(value) return value == SECRET end
    local function Places(rows)
        local game = {}
        return ns.KeepPlaces(game, rows, rows[1], Hidden), game
    end
    local told, game = Places(Scoreboard(8500, 450))
    H.eq(told, true, "told")
    H.same(game, { team = 10, damagePlace = 3, healingPlace = 7 }, "the Horde's more changes nothing")
    _, game = Places(Scoreboard(9000, 0))
    H.same(game, { team = 10, damagePlace = 2 }, "a tie with the second, no healing")
    _, game = Places(Scoreboard(10001, 1001))
    H.same(game, { team = 10, damagePlace = 1, healingPlace = 1 }, "the most")
    local rows = Scoreboard(8500, 450)
    rows[4].healingDone = SECRET
    told, game = Places(rows)
    H.eq(told, false, "one of the team is hidden")
    H.same(game, {}, "no place among some of them")
    rows = Scoreboard(8500, 450)
    rows[14].damageDone = SECRET
    H.eq(Places(rows), true, "one of the other side is hidden")
    -- the side played on counts, whatever the character's own faction is
    rows[1].faction = 0
    _, game = Places(rows)
    H.eq(game.damagePlace, nil, "with the Horde, one of whom is hidden")
    rows[14].damageDone = 5
    _, game = Places(rows)
    H.same(game, { team = 11, damagePlace = 10, healingPlace = 11 }, "with the Horde")
end)

-- The client's list of the scoreboard: env.rows, filtered to env.side (-1: all) as its tabs do
local function List(env)
    env.side, env.filters = -1, {}
    local function Listed()
        local list = {}
        for _, row in ipairs(env.rows or {}) do
            if env.side == -1 or row.faction == env.side then list[#list + 1] = row end
        end
        return list
    end
    env.GetNumBattlefieldScores = function() return #Listed() end
    env.C_PvP.GetScoreInfo = function(index) return Listed()[index] end
    env.SetBattlefieldScoreFaction = function(side)
        env.side = side
        env.filters[#env.filters + 1] = side
        -- as the client may: the event at once
        env.FireEvent("UPDATE_BATTLEFIELD_SCORE")
    end
end

-- A game played to its end with these rows; change(env) runs right after the end
local function Played(rows, change, side)
    local _, env = Started()
    List(env)
    Enter(env)
    env.Advance(800)
    env.rows, env.row, env.winner, env.state, env.side = rows, rows[1], 1, 5, side or -1
    env.FireEvent("PVP_MATCH_COMPLETE", 1, 803)
    if change then change(env) end
    env.Advance(20)
    Leave(env)
    env.Advance(10)
    return Char(env).games[1], env
end

H.test("the place is saved at the end, once every row of the team can be read", function()
    local game = Played(Scoreboard(8500, 450))
    H.eq(game.damagePlace .. " " .. game.healingPlace .. " " .. game.team, "3 7 10", "at once")
    local rows = Scoreboard(8500, 450)
    rows[4].damageDone = SECRET
    game = Played(rows, function(env)
        H.eq(Char(env).game.damagePlace, nil, "not among nine")
        rows[4].damageDone = 20000
    end)
    H.eq(game.damagePlace, 4, "read a moment later")
    rows[4].damageDone = SECRET
    game = Played(rows)
    H.eq(game.damagePlace, nil, "never told")
    H.eq(game.damage, 8500, "the own number is kept")
    H.eq(game.scored, nil, "nothing of the reading is saved")
end)

H.test("a scoreboard filtered to the other side is read whole, and its filter put back", function()
    local game, env = Played(Scoreboard(8500, 450), nil, 0)
    H.eq(game.damagePlace, 3, "the place")
    H.eq(table.concat(env.filters, " "), "-1 0", "all, then the player's filter")
    game, env = Played(Scoreboard(8500, 450), nil, 1)
    H.eq(game.damagePlace, 3, "filtered to the own side")
    H.eq(#env.filters, 0, "left alone")
end)

H.test("a game left before its end has no place", function()
    local _, env = Started()
    List(env)
    Enter(env)
    env.rows = Scoreboard(8500, 450)
    env.row = env.rows[1]
    env.FireEvent("UPDATE_BATTLEFIELD_SCORE")
    env.Advance(100)
    Leave(env)
    env.Advance(10)
    H.eq(Char(env).games[1].result, "left", "left")
    H.eq(Char(env).games[1].damagePlace, nil, "no place")
end)
