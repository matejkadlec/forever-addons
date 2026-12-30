local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's battleground statistics (FRV-686, Stats.lua): the rows of a period from a list of games, the grey
-- numbers under three games, the battleground without Rank Points (FRV-1255), the games left out at a cap, an hour with and without the queue, the order by a column, each form of
-- the advice and of the Rank Points' line, the reset; then the window's tab (StatsTab.lua) on a faked client.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI = 20558, 20559
local WSG, AB, AV, DI = 2, 3, 1, 1157
local HOUR, DAY = 3600, 86400
local WEEK = 7 * DAY
local NOW = 1797500000
local FEET, HANDS = 272713, 272715

-- Games from { battleground, result, ago = hours before NOW it was entered, minutes, honor, marks, more }, oldest first
local function Games(list)
    local games = {}
    for i, game in ipairs(list) do
        local entered = NOW - game[3] * HOUR
        games[i] = { battleground = game[1], result = game[2], entered = entered, left = entered + game[4] * 60,
            honor = game[5], rank = 100, marks = (game[6] or 0) > 0 and { [WARSONG] = game[6] } or nil }
        for key, value in pairs(game[7] or {}) do games[i][key] = value end
    end
    return games
end

-- A row's cells as one text
local function Cells(ns, row, queue)
    local cells = {}
    for i, column in ipairs(ns.STAT_COLUMNS) do cells[i] = tostring(ns.CellText(column, row, ns.StatUnknown(row), queue)) end
    return table.concat(cells, " | ")
end

-- Keeps a text's color as "r g b"
local function Watch(cell) function cell:SetTextColor(r, g, b) self.color = r .. " " .. g .. " " .. b end end

H.test("the periods: the PvP week from reset to reset, the last 7 days, everything", function()
    local ns = Load()
    local weekEnd = NOW + 2 * DAY
    H.eq(ns.PeriodStart("week", NOW, weekEnd), weekEnd - WEEK, "since the last reset")
    H.eq(ns.PeriodStart("days", NOW, weekEnd), NOW - WEEK, "7 days")
    H.eq(ns.PeriodStart("all", NOW, weekEnd), 0, "all")
    H.eq(ns.PeriodStart("week", NOW, nil), NOW - WEEK, "the reset not told")
    -- the last reset was 120 hours ago: a game entered in its second counts, one a second before does not
    local games = Games({ { WSG, "win", 400, 10, 100 }, { WSG, "win", 150, 10, 100 }, { WSG, "win", 120, 10, 100 },
        { WSG, "win", 1, 10, 100 } })
    games[2].entered = weekEnd - WEEK - 1
    H.eq(ns.StatRows(games, ns.PeriodStart("week", NOW, weekEnd))[1].games, 2, "this week")
    games[2].entered = NOW - 150 * HOUR
    H.eq(ns.StatRows(games, ns.PeriodStart("days", NOW, weekEnd))[1].games, 3, "the last 7 days")
    H.eq(ns.StatRows(games, 0)[1].games, 4, "all time")
end)

H.test("one row per battleground and one of all, numbers from the first game on", function()
    local ns = Load()
    local games = Games({ { WSG, "win", 50, 15, 600, 3, { queue = 300 } }, { AB, "loss", 40, 30, 100 },
        { WSG, "loss", 30, 15, 300, 1, { queue = 300 } }, { AB, "left", 20, 30, 50 },
        { WSG, "loss", 10, 30, 300, 1, { queue = 300 } } })
    local rows = ns.StatRows(games, 0)
    H.eq(#rows, #ns.MARKS + 1, "rows")
    local byName = {}
    for _, row in ipairs(rows) do byName[row.battleground or "all"] = row end
    H.eq(Cells(ns, byName[WSG]), "Warsong Gulch | 3 | 1 | 2 | 33% | 20 min | 400 | 1,200 | 100 | 1.7", "three games")
    H.eq(Cells(ns, byName[WSG], true), "Warsong Gulch | 3 | 1 | 2 | 33% | 20 min | 400 | 960 | 100 | 1.7", "with the queue")
    H.eq(Cells(ns, byName[AB]), "Arathi Basin | 2 | 0 | 1 | 0% | 30 min | 75 | 150 | 100 | 0", "two games")
    H.eq(Cells(ns, byName[AV]), "Alterac Valley | 0 | 0 | 0 | - | - | - | - | - | -", "none")
    H.eq(rows[#rows].total, true, "the last row")
    H.eq(Cells(ns, rows[#rows]), "All battlegrounds | 5 | 1 | 3 | 25% | 24 min | 270 | 675 | 100 | 1", "all")
end)

-- The maintainer's games of FRV-1162: nine in Arathi Basin before the queue was recorded, three in Warsong Gulch with it
local function UnreadQueue()
    local list = {}
    for i = 1, 9 do list[i] = { AB, "loss", 40 - i, 8319 / 9 / 60, 275 } end
    for i = 1, 3 do list[9 + i] = { WSG, "win", 10 - i, 791 / 3 / 60, 440, 0, { queue = 402 } } end
    return list
end

local HOUR_COLUMN = 8

H.test("FRV-1162: a queue never read counts with the average wait of all battlegrounds, as an estimate", function()
    local ns = Load()
    local column = ns.STAT_COLUMNS[HOUR_COLUMN]
    H.eq(column.key, "hour", "the column")
    local function Hours(list, queue)
        local cells = {}
        for i, row in ipairs(ns.StatRows(Games(list), 0)) do cells[i] = ns.CellText(column, row, ns.StatUnknown(row), queue) end
        return table.concat(cells, " ")
    end
    local list = UnreadQueue()
    -- in the order of ns.MARKS, then all: 2,475 Honor in 8,319 s inside and nine waits of 402 s
    H.eq(Hours(list, true), "2,380 ~746 - - 980", "the total lies between the two")
    H.eq(Hours(list, false), "6,008 1,071 - - 1,500", "without the queue nothing is an estimate")
    local rows = ns.StatRows(Games(list), 0)
    ns.SortBy(rows, column, false, true)
    H.eq(rows[1].battleground, AB, "sorted by the number shown")
    -- one read: its own average, 60 s, and that of all is 316.5 s
    list[1][7] = { queue = 60 }
    H.eq(Hours(list, true), "2,380 1,006 - - 1,058", "its own average from the first one read")
    for _, game in ipairs(list) do game[7] = nil end
    H.eq(Hours(list, true), Hours(list, false), "none read anywhere: no wait, no estimate")
end)

H.test("all time is not cut at the newest 20 games, and the queue still counts from the game before", function()
    local ns = Load()
    local list = {}
    for i = 1, 25 do list[i] = { WSG, i <= 5 and "win" or "loss", 100 - i, 10, i <= 5 and 900 or 100, 1 } end
    local row = ns.StatRows(Games(list), 0)[1]
    H.eq(row.games .. "," .. row.wins .. "," .. row.honor.game, "25,5,260", "every game")
    -- the second game's queue ran for 1000 s, of which 600 after the game before it, which is out of the period
    local games = Games({ { AB, "win", 5, 10, 100 }, { WSG, "win", 5 - 20 / 60, 10, 100, 0, { queue = 1000 } } })
    H.eq(string.format("%.3f", ns.StatRows(games, games[2].entered)[1].wait), "10.000", "minutes waited")
end)

H.test("games at a cap are left out of that average; when none is left it is not known, and the tooltip says why", function()
    local ns = Load()
    local capped = { capped = true, rankCapped = true, marksFull = true, rank = 1 }
    local list = { { WSG, "win", 9, 20, 600, 3 }, { WSG, "win", 8, 20, 600, 3 }, { WSG, "win", 7, 20, 10, 1, capped } }
    H.eq(Cells(ns, ns.StatRows(Games(list), 0)[1]), "Warsong Gulch | 3 | 3 | 0 | 100% | 20 min | 600 | 1,800 | 100 | 3",
        "two left")
    local rows = ns.StatRows(Games({ list[3], list[3], list[3] }), 0)
    H.eq(Cells(ns, rows[1]), "Warsong Gulch | 3 | 3 | 0 | 100% | 20 min | ? | ? | ? | ?", "none left")
    H.eq(ns.StatRowTip(rows[1]), "Draws: 0, left early: 0. The Honor comes from 0 of 3 games. Its Honor is not known: every "
        .. "game ended at the Honor cap. Its Rank Points are not known: every game ended at the week's cap. Its marks are not "
        .. "known: every game filled your marks", "why")
    H.eq(ns.StatRows(Games({ list[3] }), 0, true)[1].honor.game, 10, "the setting counts those at the Honor cap")
    list[4] = { WSG, "win", 6, 20, 600, 3 }
    H.eq(Cells(ns, ns.StatRows(Games(list), 0)[1]), "Warsong Gulch | 4 | 4 | 0 | 100% | 20 min | 600 | 1,800 | 100 | 3",
        "three left")
end)

H.test("a column sorts both ways, what is not known stays last", function()
    local ns = Load()
    local list = {}
    for i = 1, 3 do
        list[#list + 1] = { WSG, "win", 60 - i, 10, 300 }
        list[#list + 1] = { AB, "win", 50 - i, 10, 500 }
    end
    local rows = ns.StatRows(Games(list), 0)
    table.remove(rows)
    local function Order(key, descending)
        for _, column in ipairs(ns.STAT_COLUMNS) do
            if column.key == key then ns.SortBy(rows, column, descending) end
        end
        local names = {}
        for i, row in ipairs(rows) do names[i] = ns.L.BATTLEGROUNDS_SHORT[row.battleground] end
        return table.concat(names, " ")
    end
    H.eq(Order("battleground", false), "AV AB DI WSG", "by name")
    H.eq(Order("honor", true), "AB WSG AV DI", "the most Honor first")
    H.eq(Order("honor", false), "WSG AB AV DI", "the least first")
    H.eq(Order("games", true), "WSG AB AV DI", "equal ones stay as they were")
end)

H.test("the last games: the newest 20, what was not told is empty", function()
    local ns = Load()
    local list = {}
    for i = 1, 25 do list[i] = { WSG, "loss", 100 - i, 10, i } end
    list[25] = { AB, "win", 75, 25, 438, 3, { queue = 130, kills = 5, damage = 12345 } }
    list[24][2], list[24][5] = "unknown", nil
    local last = ns.LastGames(Games(list), ns.LAST_GAMES)
    H.eq(#last .. "," .. last[1].honor .. "," .. last[20].honor, "20,438,6", "the newest first")
    H.eq(#ns.LastGames({}, 20), 0, "none")
    local function Line(game)
        local cells = {}
        for i, column in ipairs(ns.GAME_COLUMNS) do
            if i > 1 then cells[i - 1] = tostring(ns.CellText(column, game, "")) end
        end
        return table.concat(cells, "|")
    end
    H.eq(Line(last[1]), "Arathi Basin|Won|25 min|2 min|438|3|100|5|||12,345|||", "a game")
    H.eq(Line(last[2]), "Warsong Gulch|?|10 min|||0|100|||||||", "little told")
    ns.SortBy(last, ns.GAME_COLUMNS[6], false)
    H.eq(last[1].honor .. "," .. tostring(last[20].honor), "6,nil", "one without Honor is last")
    ns.SortBy(last, ns.GAME_COLUMNS[6], true)
    H.eq(last[1].honor .. "," .. tostring(last[20].honor), "438,nil", "the other way round too")
end)

H.test("FRV-1149: a wait in the queue is told in seconds under two minutes, sorted by its length", function()
    local ns = Load()
    local queue
    for i, column in ipairs(ns.GAME_COLUMNS) do
        if column.key == "queue" then queue = i end
    end
    local function Cell(wait) return ns.CellText(ns.GAME_COLUMNS[queue], { queue = wait }, "") end
    for wait, text in pairs({ [0] = "0 s", [0.5] = "0 s", [20] = "20 s", [34] = "34 s", [119] = "119 s", [119.7] = "2 min",
        [120] = "2 min", [600] = "10 min" }) do
        H.eq(Cell(wait), text, wait .. " seconds")
    end
    H.eq(Cell(nil), "", "not read")
    local games = { { queue = 120 }, { queue = 34 }, {}, { queue = 119 } }
    ns.SortBy(games, ns.GAME_COLUMNS[queue], false)
    H.eq(games[1].queue .. " " .. games[2].queue .. " " .. games[3].queue, "34 119 120", "not by the text")
end)

-- An aim that lacks these marks
local function Aim(marks) return { missing = { honor = 100, marks = marks or {} } } end

H.test("the advice: the marks the aim lacks come first", function()
    local ns = Load()
    local list = {}
    for i = 1, 4 do list[i] = { AB, "win", 20 - i, 20, 300, 0, { marks = { [ARATHI] = i % 2 + 1 } } } end
    local rates = ns.AllRates(Games(list))
    H.eq(ns.QueueAdvice(Aim({ [ARATHI] = 6 }), rates), "Queue Arathi Basin: you need 6 of its marks (about 4 games)",
        "by the own games")
    H.eq(ns.QueueAdvice(Aim({ [ARATHI] = 1 }), rates), "Queue Arathi Basin: you need 1 of its marks (about 1 game)", "one")
    -- every game was won, so the estimate is 3 marks a game
    H.eq(ns.QueueAdvice(Aim({ [WARSONG] = 7 }), rates),
        "Queue Warsong Gulch: you need 7 of its marks (about 3 games, an estimate)", "not played yet")
    H.eq(ns.QueueAdvice(Aim({ [WARSONG] = 7, [ARATHI] = 6 }), rates),
        "Queue Arathi Basin: you need 6 of its marks (about 4 games)", "two lacked: the longer one")
    H.eq(ns.QueueAdvice(Aim({ [ARATHI] = 6 }), ns.AllRates({})),
        "Queue Arathi Basin: you need 6 of its marks (about 3 games, an estimate)", "no game at all")
end)

H.test("the advice: else the battleground that pays best, else what is not known", function()
    local ns = Load()
    local list = {}
    for i = 1, 9 do
        -- 382.5 Honor in 10 minutes and 5 in the queue
        list[#list + 1] = { WSG, "win", 60 - 2 * i, 10, 382.5, 0, { queue = 300 } }
        -- more in an hour inside, less with its queue
        list[#list + 1] = { AB, "win", 59 - 2 * i, 10, 400, 0, { queue = 1200 } }
    end
    local best = "Warsong Gulch pays you best: 1,530 Honor an hour over your last 9 games"
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games(list))), best, "with the queue")
    H.eq(ns.QueueAdvice(nil, ns.AllRates(Games(list))), best, "no aim left")
    local cap = ". You reached this week's cap of Rank Points: more games give Honor and marks only"
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games(list)), { total = 6750, weekCap = 6750 }), best .. cap, "at the week's cap")
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games(list)), { total = 6749, weekCap = 6750 }), best, "just below it")
    H.eq(ns.QueueAdvice(Aim({ [ARATHI] = 6 }), ns.AllRates({}), { total = 1, weekCap = 1 }),
        "Queue Arathi Basin: you need 6 of its marks (about 3 games, an estimate)" .. cap, "marks at the week's cap")
    local unknown = "Which battleground pays you best is not known yet: play one to the end, below the Honor cap"
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates({})), unknown, "no game")
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games({ { AB, "left", 7, 10, 300 } }))), unknown, "one left early")
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games({ { AB, "win", 7, 10, 5, 0, { capped = true } } }))), unknown, "at the cap")
end)

H.test("FRV-1162: the advice calls the battleground best that has the highest Honor/h in the table", function()
    local ns = Load()
    local list = UnreadQueue()
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games(list))),
        "Warsong Gulch pays you best: 2,380 Honor an hour over your last 3 games", "its queue was read")
    -- 900 Honor an hour with the queue: below Arathi Basin's 1,071 without one, above its 746
    for i = 10, 12 do list[i][5] = 166.4 end
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games(list))),
        "Warsong Gulch pays you best: 900 Honor an hour over your last 3 games", "Arathi Basin's wait counts")
    for i = 10, 12 do list[i][5] = 100 end
    H.eq(ns.QueueAdvice(Aim(), ns.AllRates(Games(list))),
        "Arathi Basin pays you best: ~746 Honor an hour over your last 9 games", "the best is the estimate")
end)

H.test("the advice from the first game on: the only battleground known, then the best by what its own games gave", function()
    local ns = Load()
    local list = { { AB, "loss", 9, 20, 400, 1 } }
    local function Advice() return ns.QueueAdvice(Aim(), ns.AllRates(Games(list))) end
    local only = "About 1,200 Honor an hour in Arathi Basin, the only one I know yet"
    H.eq(Advice(), only .. ", an estimate", "one game")
    list[2], list[3] = { AB, "loss", 8, 20, 400, 1 }, { AB, "loss", 7, 20, 400, 1 }
    H.eq(Advice(), only, "three")
    list[3][2] = "left"
    H.eq(Advice(), only .. ", an estimate", "three, one of them left early (FRV-1140)")
    list[3][2] = "loss"
    -- the plan counts it with 1,200 Honor a game, the text says what the game gave
    list[4] = { WSG, "win", 6, 20, 2000, 3 }
    H.eq(Advice(), "Warsong Gulch pays you best: 6,000 Honor an hour in one game, an estimate", "another, one game")
    list[5], list[6] = { WSG, "win", 5, 20, 5, 3, { capped = true } }, { WSG, "win", 4, 20, 5, 3, { capped = true } }
    H.eq(Advice(), "Warsong Gulch pays you best: 6,000 Honor an hour in one game, an estimate",
        "three, but two at the Honor cap do not tell")
    list[5], list[6] = { WSG, "win", 5, 20, 1000, 3 }, nil
    H.eq(Advice(), "Warsong Gulch pays you best: 4,500 Honor an hour over your last 2 games, an estimate", "two")
    -- the marks of a game as the plan counts them: one won game's 3 and two of the estimate, 2
    H.eq(ns.QueueAdvice(Aim({ [WARSONG] = 7 }), ns.AllRates(Games({ { WSG, "win", 9, 20, 400, 3 } }))),
        "Queue Warsong Gulch: you need 7 of its marks (about 3 games, an estimate)", "marks")
    H.eq(ns.QueueAdvice(Aim({ [WARSONG] = 7 }), ns.AllRates(Games({ { WSG, "loss", 9, 20, 400, 1 } }))),
        "Queue Warsong Gulch: you need 7 of its marks (about 5 games, an estimate)", "a lost one")
end)

H.test("the week's Rank Points against the cap, and the weeks to the next rank", function()
    local ns = Load()
    local weekEnd = NOW + 3 * DAY
    local function Context(over)
        local context = { rank = { level = 7, total = 9020, weekLevel = 8, weekCap = 10200 }, rankTotals = ns.RANK_TOTALS,
            pace = 1500, weekHours = 10, weekLeft = 0.5 }
        for key, value in pairs(over or {}) do context[key] = value end
        return context
    end
    local weeks = { [weekEnd + 1] = { start = 8400, last = 9020 }, [weekEnd - WEEK] = { start = 0, last = 8400 } }
    local plan = { steps = { { rank = 0 }, { rank = 9 } } }
    H.eq(ns.PaceLine(plan, weeks, weekEnd, Context()),
        "Rank Points this week: 620 of 1,800 (cap: Rank 8). Rank 9 in about 2 weeks at your pace", "the plan's rank")
    H.eq(ns.PaceLine({ steps = {} }, weeks, weekEnd, Context({ pace = 4000 })),
        "Rank Points this week: 620 of 1,800 (cap: Rank 8). Rank 8 this week at your pace", "else the next one")
    H.eq(ns.PaceLine(plan, weeks, weekEnd, Context({ paceEstimate = true })),
        "Rank Points this week: 620 of 1,800 (cap: Rank 8). Rank 9 in about 2 weeks at your pace (an estimate)", "estimated")
    H.eq(ns.PaceLine(plan, weeks, weekEnd, Context({ pace = 0 })),
        "Rank Points this week: 620 of 1,800 (cap: Rank 8). Rank 9 is not in sight at your pace", "no Rank Points")
    weeks[weekEnd + 1].partial = true
    Has(ns.PaceLine(plan, weeks, weekEnd, Context()), "Rank Points this week: 620 or more, 1,180 to the cap (Rank 8). Rank 9")
    Has(ns.PaceLine(plan, weeks, nil, Context()), "Rank Points this week: not known now. Rank 9")
    Has(ns.PaceLine(plan, nil, weekEnd, Context()), "Rank Points this week: not known now. Rank 9")
    weeks[weekEnd + 1].partial = nil
    H.eq(ns.PaceLine({ steps = {} }, weeks, weekEnd, Context({ rank = { level = 14, total = 24750 } })),
        "Rank Points this week: 620. You have the highest rank", "Rank 14, no cap told")
    local none = Context()
    none.rank = nil
    H.eq(ns.PaceLine(plan, weeks, weekEnd, none), "The game does not tell your rank now", "no rank")
end)

H.test("a reset forgets this character's games only, and not the one running", function()
    local ns = Load()
    local mine = { games = Games({ { WSG, "win", 9, 10, 1 }, { AB, "win", 8, 10, 1 } }), game = { battleground = WSG },
        weeks = { [NOW] = {} } }
    local other = { games = Games({ { AV, "win", 9, 10, 1 } }) }
    H.eq(ns.ResetGames(mine), 2, "how many")
    H.same(mine, { games = {}, game = { battleground = WSG }, weeks = { [NOW] = {} } }, "the rest stays")
    H.eq(#other.games, 1, "another character's")
    H.eq(ns.ResetGames({}), 0, "nothing recorded")
end)

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

local ME = "6842-Elfiehu Ntress"

-- The window open on its second tab, with these games saved
local function Opened(games, before)
    local data = { characters = { [ME] = { games = games }, ["6842-Other"] = { games = Games({ { AV, "win", 9, 10, 1 } }) } } }
    local ns, env = Load(nil, data, function(new)
        new.C_CurrencyInfo = { GetCurrencyInfo = function(id)
            return id == 1792 and { quantity = 5300, maxQuantity = 25000 } or nil
        end }
        new.C_Item = {
            GetItemInfo = function(id) return "Item " .. id, "|Hitem:" .. id .. "::::|h[Item]|h", 3 end,
            GetItemStats = function(link)
                return link:find(tostring(FEET)) and { ITEM_MOD_AGILITY_SHORT = 30 } or { ITEM_MOD_AGILITY_SHORT = 5 }
            end
        }
        new.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 2 * DAY end }
        new.pages = {}
        local create = new.CreateFrame
        new.CreateFrame = function(...)
            local frame = create(...)
            new.pages[#new.pages + 1] = frame
            return frame
        end
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(12)
    ns.ShowWindow()
    env.ForeverPvPGearingFrameTab2.scripts.OnClick()
    for _, frame in ipairs(env.pages) do
        if frame.advice then env.tab = frame end
    end
    env.printed = {}
    return ns, env
end

local function Row(row)
    local cells = {}
    for i, cell in ipairs(row.cells) do cells[i] = tostring(cell:GetText()) end
    return table.concat(cells, " | ")
end

local function Click(button) button.scripts.OnClick(button) end

H.test("the tab: the period, the queue's switch, the order, the last games", function()
    local games = Games({ { WSG, "win", 400, 15, 600, 3, { queue = 300 } }, { WSG, "loss", 30, 15, 300, 1, { queue = 300 } },
        { WSG, "loss", 20, 30, 300, 1, { queue = 300 } }, { AB, "win", 10, 30, 100 } })
    local _, env = Opened(games)
    local tab = env.tab
    H.eq(tab:IsShown(), true, "shown")
    H.eq(env.ForeverPvPGearingFrame.selectedTab, 2, "the second tab")
    H.eq(Row(tab.rows[5]), "All battlegrounds | 3 | 1 | 2 | 33% | 25 min | 233 | 467 | 100 | 0.7", "this week, with the queue")
    Click(tab.controls.periods.all)
    H.eq(Row(tab.rows[1]), "Warsong Gulch | 3 | 1 | 2 | 33% | 20 min | 400 | 960 | 100 | 1.7", "all time")
    H.eq(tab.controls.periods.all.checked, true, "its switch")
    H.eq(tab.controls.periods.week.checked, false, "the other one")
    tab.controls.queue.checked = false
    Click(tab.controls.queue)
    H.eq(env.ForeverPvPGearingSettings.queueTime, false, "saved")
    H.eq(Row(tab.rows[1]), "Warsong Gulch | 3 | 1 | 2 | 33% | 20 min | 400 | 1,200 | 100 | 1.7", "without the queue")
    H.eq(env.ForeverPvPGearingSettingsqueueTime.checked, false, "on the settings page too")
    Click(tab.header.buttons[2])
    Has(Row(tab.rows[1]), "Warsong Gulch | 3")
    Has(Row(tab.rows[5]), "All battlegrounds | 4")
    Click(tab.header.buttons[2])
    Has(Row(tab.rows[4]), "Warsong Gulch | 3")
    Has(Row(tab.rows[5]), "All battlegrounds | 4")
    Has(Row(tab.games[1]), "Arathi Basin | Won | 30 min |  | 100 | 0 | 100 |  |  |  |  |  |  | ")
    Click(tab.gamesHeader.buttons[1])
    Has(Row(tab.games[1]), "Warsong Gulch | Won | 15 min | 5 min | 600 | 3")
    H.eq(tab.empty:IsShown(), false, "not empty")
    H.eq(tab.pace:GetText(), "The game does not tell your rank now", "no rank")
    tab.rows[4].scripts.OnEnter(tab.rows[4])
    H.same(env.tip, { "Draws: 0, left early: 0. The Honor comes from 3 of 3 games" }, "a row's tooltip")
    -- the results' colors, set again when a row is used for another game; the totals above have none
    for i = 1, 4 do Watch(tab.games[i].cells[3]) end
    for _, row in ipairs(tab.rows) do
        for _, cell in ipairs(row.cells) do Watch(cell) end
    end
    local function Results()
        local list = {}
        for i = 1, 4 do list[i] = tab.games[i].cells[3]:GetText() .. " " .. tab.games[i].cells[3].color end
        return table.concat(list, ", ")
    end
    local WON, LOST, OTHER = "Won 0.1 1 0.1", "Lost 1 0.1 0.1", " 1 1 1"
    Click(tab.gamesHeader.buttons[1])
    H.eq(Results(), table.concat({ WON, LOST, LOST, WON }, ", "), "the newest first")
    for _, row in ipairs(tab.rows) do
        for i, cell in ipairs(row.cells) do
            -- the period is all time: three games of Warsong Gulch, four of all, one of Arathi Basin, none of the others
            local color = row.entry.total and "1 0.82 0" or row.entry.games >= 3 and "1 1 1" or "0.6 0.6 0.6"
            H.eq(cell.color, i > 1 and color or nil, "grey under three games, the name never")
        end
    end
    Click(tab.gamesHeader.buttons[4])
    Click(tab.gamesHeader.buttons[4])
    H.eq(Results(), table.concat({ LOST, WON, WON, LOST }, ", "), "another order")
    local saved = env.ForeverPvPGearingDB.characters[ME].games
    saved[1].result, saved[2].result, saved[3].result = "draw", "left", "unknown"
    Click(tab.gamesHeader.buttons[4])
    local results = Results()
    for _, text in ipairs({ "Draw" .. OTHER, "Left" .. OTHER, "?" .. OTHER, WON }) do Has(results, text) end
end)

H.test("FRV-1162: the tab marks the estimate, and the tooltips say what stands in for the wait", function()
    local _, env = Opened(Games(UnreadQueue()))
    local tab = env.tab
    local function Tip(frame)
        env.tip = {}
        frame.scripts.OnEnter(frame)
        return table.concat(env.tip, "\n")
    end
    local plain = "Draws: 0, left early: 0. The Honor comes from 9 of 9 games"
    local counts = "Honor an hour counts the time you waited in the queue. ~ marks a number that counts the average wait of "
        .. "your other battlegrounds"
    Has(Row(tab.rows[2]), "Arathi Basin | 9 | 0 | 9 | 0% | 15 min | 275 | ~746 |")
    H.eq(Tip(tab.rows[2]), plain .. ". Its queue was not read yet, so the average wait of your other battlegrounds counts "
        .. "(7 min)", "the row")
    H.eq(Tip(tab.rows[1]), "Draws: 0, left early: 0. The Honor comes from 3 of 3 games", "one with its queue")
    H.eq(Tip(tab.controls.queue), counts, "the switch")
    tab.controls.queue.checked = false
    Click(tab.controls.queue)
    Has(Row(tab.rows[2]), "| 275 | 1,071 |")
    H.eq(Tip(tab.rows[2]), plain, "no wait counts, none is told")
    local list = UnreadQueue()
    for _, game in ipairs(list) do game[7] = nil end
    _, env = Opened(Games(list))
    H.eq(Tip(env.tab.controls.queue), counts .. ". No queue was read in these games yet, so the numbers have none", "none read")
end)

H.test("Reset statistics asks in the window, and deletes only on Delete", function()
    local ns, env = Opened(Games({ { WSG, "win", 3, 15, 600, 3 }, { WSG, "win", 2, 15, 600, 3 } }))
    local tab = env.tab
    local me = env.ForeverPvPGearingDB.characters[ME]
    Click(tab.controls.reset)
    H.eq(tab.confirm:IsShown(), true, "it asks")
    H.eq(tab.controls:IsShown(), false, "in place of the controls")
    H.eq(tab.confirm.text:GetText(), "Delete the 2 battlegrounds recorded for this character? This cannot be undone")
    Click(tab.confirm.keep)
    H.eq(#me.games, 2, "kept")
    H.eq(tab.controls:IsShown(), true, "the controls again")
    -- closed while it asks: it does not ask when it is opened again
    Click(tab.controls.reset)
    env.ForeverPvPGearingFrameTab1.scripts.OnClick()
    env.ForeverPvPGearingFrameTab2.scripts.OnClick()
    H.eq(tab.confirm:IsShown(), false, "another tab ends it")
    Click(tab.controls.reset)
    Click(tab.confirm.delete)
    H.eq(#me.games, 0, "deleted")
    H.eq(#env.ForeverPvPGearingDB.characters["6842-Other"].games, 1, "the other character's stay")
    Has(P.Plain(env), "[FPG] Battlegrounds deleted for this character: 2")
    H.eq(tab.empty:IsShown(), true, "no game left")
    Has(tab.advice:GetText(), "Which battleground pays you best is not known yet")
    H.eq(#ns.Games(), 0, "and /fpg games has none")
end)

H.test("FRV-1163: the places have their columns after Damage and Healing, sorted from 1 on, with a tooltip", function()
    local games = Games({ { WSG, "win", 5, 15, 600, 3, { damage = 900, damagePlace = 3, healing = 5, healingPlace = 12, team = 15 } },
        { WSG, "win", 4, 15, 600, 3 }, { WSG, "win", 3, 15, 600, 3, { damage = 950, damagePlace = 1, healing = 0, team = 10 } } })
    local ns, env = Opened(games)
    local tab, names = env.tab, {}
    for i, column in ipairs(ns.GAME_COLUMNS) do names[i] = ns.L.GAMES_COLUMNS[column.key] end
    H.eq(table.concat(names, " | ", 11), "Deaths | Damage | # | Healing | #", "the headers")
    local function Places()
        local list = {}
        for i = 1, 3 do list[i] = tab.games[i].cells[13]:GetText() .. "/" .. tab.games[i].cells[15]:GetText() end
        return table.concat(list, " ")
    end
    H.eq(Places(), "1/ / 3/12", "the newest first, one without places empty")
    Click(tab.gamesHeader.buttons[13])
    H.eq(Places(), "1/ 3/12 /", "from the best on, none last")
    Click(tab.gamesHeader.buttons[13])
    H.eq(Places(), "3/12 1/ /", "the other way round, none last")
    local function Tip(cell)
        env.tip = {}
        cell.hover.scripts.OnEnter(cell.hover)
        return table.concat(env.tip)
    end
    H.eq(Tip(tab.games[1].cells[13]), "3rd of 15 in your team by damage", "damage")
    H.eq(Tip(tab.games[1].cells[15]), "12th of 15 in your team by healing", "healing")
    H.eq(Tip(tab.games[3].cells[13]), "", "no place, no tooltip")
    local places = {}
    for i, number in ipairs({ 1, 2, 3, 4, 10, 11, 12, 13, 21, 40 }) do places[i] = ns.Ordinal(number) end
    H.eq(table.concat(places, " "), "1st 2nd 3rd 4th 10th 11th 12th 13th 21st 40th", "the places as words")
end)

--------------------------------------------------------------------------------
-- FRV-1255: numbers from the first game on, and a battleground without Rank Points
--------------------------------------------------------------------------------

-- The maintainer's Alterac Valley of 29 December 2026: 1,976 s inside after 59 s in the queue
local function OwnValley(more)
    local game = { battleground = AV, result = "win", entered = NOW - 9 * HOUR, left = NOW - 9 * HOUR + 1976, honor = 359,
        rank = 0, queue = 59, marks = { [20560] = 3 } }
    for key, value in pairs(more or {}) do game[key] = value end
    return game
end

H.test("FRV-1255: one won Alterac Valley shows every number, in grey, and the tooltip says why", function()
    local ns, env = Opened({ OwnValley() })
    local tab = env.tab
    H.eq(Row(tab.rows[3]), "Alterac Valley | 1 | 1 | 0 | 100% | 33 min | 359 | 635 | 0 | 3", "the row")
    H.eq(Row(tab.rows[1]), "Warsong Gulch | 0 | 0 | 0 | - | - | - | - | - | -", "not played")
    H.eq(Row(tab.rows[5]), "All battlegrounds | 1 | 1 | 0 | 100% | 33 min | 359 | 635 | 0 | 3", "all")
    for _, row in ipairs(tab.rows) do
        for _, cell in ipairs(row.cells) do Watch(cell) end
    end
    ns.RefreshWindow()
    for _, row in ipairs(tab.rows) do
        for c = 2, 10 do H.eq(row.cells[c].color, "0.6 0.6 0.6", "grey") end
        H.eq(row.cells[1].color, nil, "the name is not")
    end
    local function Tip(frame)
        env.tip = {}
        frame.scripts.OnEnter(frame)
        return table.concat(env.tip, "|")
    end
    H.eq(Tip(tab.rows[3]), "Only 1 game so far, this will still change a lot. Draws: 0, left early: 0. The Honor comes from 1 "
        .. "of 1 games. Alterac Valley gives no Rank Points", "its tooltip")
    H.eq(Tip(tab.rows[1]), "", "nothing to say of one not played")
    H.eq(Tip(tab.games[1].cells[8].hover), "Alterac Valley gives no Rank Points", "the 0 in the list of games")
    H.eq(ns.StatRowTip(ns.StatRows({}, 0)[3]), "Alterac Valley gives no Rank Points", "said before the first game too")
    H.eq(ns.FewGamesText(2), "Only 2 games so far, this will still change a lot", "two")
end)

H.test("FRV-1255: from the third game on a number is no longer grey, each by the games that tell it", function()
    local ns = Load()
    local function Grey(games)
        local row, keys = ns.StatRows(games, 0)[1], {}
        for _, column in ipairs(ns.STAT_COLUMNS) do
            if ns.IsFew(column, row) then keys[#keys + 1] = column.key end
        end
        return table.concat(keys, " ")
    end
    local list = { { WSG, "win", 9, 20, 600, 3 }, { WSG, "win", 8, 20, 600, 3 } }
    H.eq(Grey(Games(list)), "games wins losses winRate minutes honor hour rank marks", "two games")
    list[3] = { WSG, "win", 7, 20, 600, 3 }
    H.eq(Grey(Games(list)), "", "three")
    list[3][7] = { capped = true }
    H.eq(Grey(Games(list)), "honor hour", "one of them at the Honor cap")
    list[3] = { WSG, "left", 7, 20, 600, 3 }
    H.eq(Grey(Games(list)), "winRate", "one left early")
end)

H.test("FRV-1255: who waits for a rank is not sent where no Rank Points are", function()
    local ns = Load()
    local function Waiting(marks, over)
        local aim = Aim(marks)
        aim.rank, aim.wait = 9, 12
        for key, value in pairs(over or {}) do aim[key] = value end
        return aim
    end
    local list = { { AV, "win", 9, 20, 1000, 0, { rank = 0 } }, { AB, "loss", 8, 20, 400, 0 } }
    local function Advice(aim, rank) return ns.QueueAdvice(aim, ns.AllRates(Games(list)), rank) end
    local best = "Alterac Valley pays you best: 3,000 Honor an hour in one game, an estimate"
    H.eq(Advice(Aim()), best, "the aim needs no rank")
    H.eq(Advice(Waiting(nil, { wait = 0 })), best, "its rank is reached")
    H.eq(Advice(Waiting(), { total = 5, weekCap = 5 }), best
        .. ". You reached this week's cap of Rank Points: more games give Honor and marks only", "none can come this week")
    local other = "Arathi Basin pays you best of those with Rank Points: 1,200 Honor an hour in one game, an estimate"
    H.eq(Advice(Waiting()), other, "its rank is ahead")
    local far = Waiting()
    far.wait = nil
    H.eq(Advice(far), other, "its rank is not in sight")
    list[2] = nil
    H.eq(Advice(Waiting()), "Queue any battleground but Alterac Valley for your rank: it gives no Rank Points", "no other known")
    -- its marks come from nowhere else
    local marks = "Queue Alterac Valley: you need 5 of its marks (about 3 games, an estimate)"
    list[1][6], list[1][7] = 0, { rank = 0, marks = { [20560] = 3 } }
    H.eq(Advice(Waiting({ [20560] = 5 })), marks .. ". Alterac Valley gives no Rank Points", "its marks")
    H.eq(Advice(Aim({ [20560] = 5 })), marks, "without a rank to wait for")
    -- should it give some again, the first game that did tells
    list[1][7].rank = 100
    H.eq(Advice(Waiting()), "About 3,000 Honor an hour in Alterac Valley, the only one I know yet, an estimate", "it gave some")
    H.eq(ns.StatRowTip(ns.StatRows(Games(list), 0)[3]):find("no Rank Points"), nil, "nor does the table say so")
end)
