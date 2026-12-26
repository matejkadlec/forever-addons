local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's Call to Arms (FRV-1164, CallToArms.lua): the battleground of the week from the game's calendar or,
-- while the player's calendar hides battlegrounds, from the turn; what the advice says of it, its mark in the table, and
-- the change of the week while the window is open.

local Load, Has = P.Load, P.Has
local WSG, AB, DI = 2, 3, 1157
local DAY = 24 * 60

local function At(year, month, day, hour, minute)
    return { year = year, month = month, monthDay = day, hour = hour or 0, minute = minute or 0 }
end

H.test("a calendar time as minutes: month ends, leap years, the turn of the year", function()
    local ns = Load()
    H.eq(ns.CalendarMinutes(At(1970, 1, 1)), 0, "the first")
    H.eq(ns.CalendarMinutes(At(2026, 12, 26, 13, 5)) * 60, 1798290300, "a day of 2026")
    H.eq(ns.CalendarMinutes(At(2028, 3, 1)) - ns.CalendarMinutes(At(2028, 2, 28)), 2 * DAY, "a leap year")
    H.eq(ns.CalendarMinutes(At(2027, 1, 1)) - ns.CalendarMinutes(At(2026, 12, 31, 23, 59)), 1, "the new year")
end)

H.test("the turn of three weeks, as the client's table and the calendar have it", function()
    local ns = Load()
    local function Turn(...)
        local call = ns.CallToArmsByTurn(ns.CalendarMinutes(At(...)))
        return call and call.battleground, call and ns.CallToArmsTip(call)
    end
    H.eq(Turn(2026, 12, 15, 8), AB, "15 Dec")
    H.eq(Turn(2026, 12, 22, 7, 59), AB, "until the change")
    local battleground, tip = Turn(2026, 12, 22, 8)
    H.eq(battleground, WSG, "22 Dec")
    H.eq(tip, "Call to Arms until 29 Dec: more Honor and Rank Points. No quest is needed", "the tooltip")
    battleground, tip = Turn(2026, 12, 29, 8)
    H.eq(battleground, DI, "29 Dec")
    Has(tip, "until 05 Jan")
    H.eq(Turn(2026, 4, 21, 7, 59), nil, "before the first")
end)

H.test("what the advice says of it", function()
    local ns = Load()
    local aim, rates = { missing = { honor = 100, marks = { [20559] = 6 } } }, ns.AllRates({})
    local queue = "Queue Arathi Basin: you need 6 of its marks (about 3 games, an estimate)"
    local function Advice(battleground, week, rank)
        return ns.QueueAdvice(aim, rates, rank, week, battleground and { battleground = battleground, ends = 0 })
    end
    H.eq(Advice(nil), queue, "not told")
    H.eq(Advice(AB), queue .. ", and it is this week's Call to Arms", "the advised one")
    H.eq(Advice(DI), queue .. ". This week's Call to Arms: Darkspear Islands (more Honor and Rank Points)", "another one")
    local week = { number = 4, battleground = AB, state = "on" }
    H.eq(Advice(AB, week), queue .. ", and it counts for Field of Honor week 4. Arathi Basin is also this week's Call to Arms",
        "the advised one, with a Field of Honor week")
    local capped = { total = 10, weekCap = 10 }
    H.eq(Advice(DI, nil, capped), queue .. ". This week's Call to Arms: Darkspear Islands (more Honor). You reached this "
        .. "week's cap of Rank Points: more games give Honor and marks only", "at the week's cap")
    aim = nil
    Has(Advice(WSG), "is not known yet: play one to the end, below the Honor cap. This week's Call to Arms: Warsong Gulch")
end)

-- The window on its Battlegrounds tab, on 26 Dec 2026, 13:00 realm time. env.month = the month the calendar shows,
-- env.days = { [day of December] = events }, env.filter = whether the calendar shows battlegrounds. closed: the window is not opened
local function Opened(days, filter, month, closed)
    local ns, env = Load(nil, nil, function(env)
        env.days, env.filter, env.month, env.pages = days, filter, month or At(2026, 12, 1), {}
        local start = env.clock
        env.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 2 * 86400 end,
            GetCurrentCalendarTime = function()
                if env.today then return env.today end
                local passed = math.floor((env.clock - start) / 60) + 13 * 60
                return At(2026, 12, 26 + math.floor(passed / DAY), math.floor(passed / 60) % 24, passed % 60)
            end }
        env.C_CVar = { GetCVarBool = function(name)
            return name == "calendarShowBattlegrounds" and env.filter
        end }
        env.opened = 0
        env.C_Calendar = {
            OpenCalendar = function() env.opened = env.opened + 1 end,
            GetMonthInfo = function() return { year = env.month.year, month = env.month.month } end,
            GetNumDayEvents = function(offset, day)
                local shown = (env.month.year - 2026) * 12 + env.month.month + offset
                return shown == 12 and env.days[day] and #env.days[day] or 0
            end,
            GetDayEvent = function(_, day, index) return env.days[day][index] end
        }
        local create = env.CreateFrame
        env.CreateFrame = function(...)
            local frame = create(...)
            env.pages[#env.pages + 1] = frame
            return frame
        end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(12)
    if closed then return ns, env end
    ns.ShowWindow()
    env.ForeverPvPGearingFrameTab2.scripts.OnClick()
    for _, frame in ipairs(env.pages) do
        if frame.advice then env.tab = frame end
    end
    return ns, env
end

local WINTER = { eventID = 141, startTime = At(2026, 12, 15, 6), endTime = At(2027, 1, 2, 6) }
local WARSONG = { eventID = 1842, startTime = At(2026, 12, 22, 8), endTime = At(2026, 12, 29, 8) }
local ISLANDS = { eventID = 1840, startTime = At(2026, 12, 29, 8), endTime = At(2027, 1, 5, 8) }

-- The battlegrounds with a mark in the table
local function Marked(env)
    local marked = {}
    for _, row in ipairs(env.tab.rows) do
        if row.call:IsShown() then marked[#marked + 1] = row.cells[1]:GetText() end
    end
    return table.concat(marked, ", ")
end

H.test("the calendar tells it by the event's ID, whatever month the player has open there", function()
    for _, month in ipairs({ At(2026, 12, 1), At(2027, 2, 1), At(2025, 11, 1) }) do
        local _, env = Opened({ [26] = { WINTER, WARSONG } }, true, month)
        Has(env.tab.advice:GetText(), "This week's Call to Arms: Warsong Gulch (more Honor and Rank Points)")
        H.eq(Marked(env), "Warsong Gulch", "its row")
        H.eq(env.opened, 1, "the events asked for once")
        local mark = env.tab.rows[1].call
        mark.scripts.OnEnter(mark)
        H.eq(env.tip[1], "Call to Arms until 29 Dec: more Honor and Rank Points. No quest is needed", "its tooltip")
    end
end)

H.test("nothing is shown when the calendar names none; the turn counts only while its filter hides them", function()
    local _, env = Opened({ [26] = { WINTER } }, true)
    H.eq(env.tab.advice:GetText():find("Call to Arms", 1, true), nil, "none named")
    H.eq(Marked(env), "", "no mark")
    _, env = Opened({ [26] = { WINTER } }, false)
    Has(env.tab.advice:GetText(), "This week's Call to Arms: Warsong Gulch")
    H.eq(Marked(env), "Warsong Gulch", "by the turn")
    _, env = Opened({ [26] = { P.SECRET, WARSONG } }, true)
    H.eq(Marked(env), "", "an event is hidden")
end)

H.test("the events come later, and stay while they are hidden in a battleground", function()
    local ns, env = Opened({}, true)
    H.eq(Marked(env), "", "not there yet")
    env.days = { [26] = { WARSONG } }
    env.FireEvent("CALENDAR_UPDATE_EVENT_LIST")
    env.Advance(2)
    H.eq(Marked(env), "Warsong Gulch", "drawn again")
    env.days = { [26] = { P.SECRET } }
    ns.RefreshWindow()
    H.eq(Marked(env), "Warsong Gulch", "as told before")
    env.today = At(2026, 12, 29, 8)
    env.days = { [29] = { P.SECRET } }
    ns.RefreshWindow()
    H.eq(Marked(env), "", "not after its end")
end)

H.test("/fpg debug asks for the events itself, and says so the first time (FRV-1177)", function()
    -- a session that has not opened the window: the client has no events until they are asked for
    local ns, env = Opened({}, true, nil, true)
    H.eq(ns.CallToArmsDebugLines()[1], "Call to Arms: calendar not asked for before, run it again, its filter hides "
        .. "battlegrounds: no, by the turn 2", "the first time")
    env.days = { [26] = { WARSONG } }
    H.eq(ns.CallToArmsDebugLines()[1], "Call to Arms: calendar 2, its filter hides battlegrounds: no, by the turn 2",
        "the next one")
    H.eq(env.opened, 1, "asked once")
    env.days = { [26] = { WINTER } }
    Has(ns.CallToArmsDebugLines()[1], "calendar names none")
end)

H.test("the change of the week while the window is open", function()
    local _, env = Opened({ [26] = { WARSONG }, [29] = { WARSONG, ISLANDS } }, true)
    H.eq(Marked(env), "Warsong Gulch", "before")
    -- to 29 Dec, 7:59
    env.Advance(66 * 3600 + 59 * 60 - 60)
    H.eq(Marked(env), "Warsong Gulch", "a minute before")
    env.Advance(180)
    H.eq(Marked(env), "Darkspear Islands", "after")
    Has(env.tab.advice:GetText(), "This week's Call to Arms: Darkspear Islands")
end)
