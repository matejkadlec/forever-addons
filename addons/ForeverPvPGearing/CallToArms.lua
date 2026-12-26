local _, ns = ...

-- This week's Call to Arms battleground (FRV-1164): which one pays more Honor and Rank Points now, and until when. The
-- game's calendar tells it by the holiday's ID (its title is translated). While the player's calendar hides battleground
-- events (its filter "Battlegrounds"), the turn of three weeks counts that the client's own table gives those holidays;
-- when the calendar shows them and names none, nothing is shown. The calls: docs/forever-api-notes.md, PvP.

local ipairs = ipairs
local tonumber = tonumber
local type = type
local date = date
local math_floor = math.floor
local pcall = pcall
local string_format = string.format
local CreateFrame = CreateFrame
local C_Timer = C_Timer

local DAY = 24 * 60
local WEEK = 7 * DAY

--------------------------------------------------------------------------------
-- Without game calls (tested in tests/foreverpvpgearing/calltoarms_test.lua)
--------------------------------------------------------------------------------

-- [holiday] = its battleground (BattlemasterList ID)
ns.CALL_TO_ARMS = { [1840] = 1157, [1841] = 3, [1842] = 2 }
-- The turn as the client's table Holidays has it (build 1.60.1.71619): a week each, from this Tuesday 8:00 realm time on
local TURN = { 1157, 3, 2 }
local TURN_START = { year = 2026, month = 4, monthDay = 21, hour = 8, minute = 0 }

-- A calendar time ({ year, month, monthDay, hour, minute }) as minutes since 1970, so that two can be compared: both are
-- the realm's, so no time zone counts
function ns.CalendarMinutes(at)
    -- the days of the civil calendar, its year beginning in March
    local year = at.month > 2 and at.year or at.year - 1
    local month = (at.month + 9) % 12
    local days = year * 365 + math_floor(year / 4) - math_floor(year / 100) + math_floor(year / 400)
        + math_floor((month * 306 + 5) / 10) + at.monthDay - 1 - 719468
    return days * DAY + at.hour * 60 + at.minute
end

-- Which of the calendar's events ({ id, from, to }, minutes) is the Call to Arms that runs now: { battleground, ends }.
-- On the day of the change both weeks' events are there
function ns.RunningCallToArms(events, now)
    for _, event in ipairs(events) do
        local battleground = ns.CALL_TO_ARMS[event.id]
        if battleground and event.from <= now and now < event.to then
            return { battleground = battleground, ends = event.to }
        end
    end
    return nil
end

-- The same by the turn
function ns.CallToArmsByTurn(now)
    local weeks = math_floor((now - ns.CalendarMinutes(TURN_START)) / WEEK)
    if weeks < 0 then
        return nil
    end
    return { battleground = TURN[weeks % #TURN + 1], ends = ns.CalendarMinutes(TURN_START) + (weeks + 1) * WEEK }
end

-- "Call to Arms until 29 Dec: more Honor and Rank Points. No quest is needed"
function ns.CallToArmsTip(call)
    return string_format(ns.L.CALL_TIP, date(ns.L.CALL_DATE, call.ends * 60))
end

--------------------------------------------------------------------------------
-- What the game tells
--------------------------------------------------------------------------------

-- What was told last, for the time the calendar tells nothing (its events are hidden in a battleground)
local known
-- Whether the calendar's events were asked for in this session, and the end a refresh waits for
local asked, waiting = false, nil

-- A calendar time whose fields can all be read, as minutes; nil otherwise
local function Minutes(at)
    if ns.IsSecret(at) or type(at) ~= "table" then
        return nil
    end
    local plain = {}
    for _, field in ipairs({ "year", "month", "monthDay", "hour", "minute" }) do
        plain[field] = ns.Number(at[field])
        if not plain[field] then
            return nil
        end
    end
    return ns.CalendarMinutes(plain), plain
end

-- Today's events of the calendar that are a Call to Arms, nil when not all of today's can be read. The calendar counts
-- days from the month it shows, so the month the player has open there is not moved
local function TodaysEvents(today)
    local month = ns.Ask(C_Calendar and C_Calendar.GetMonthInfo)
    local shownYear, shownMonth = ns.Number(month and month.year), ns.Number(month and month.month)
    if not (shownYear and shownMonth) then
        return nil
    end
    local offset = (today.year - shownYear) * 12 + today.month - shownMonth
    local count = ns.Number(ns.Ask(C_Calendar.GetNumDayEvents, offset, today.monthDay))
    if not count then
        return nil
    end
    local events = {}
    for index = 1, count do
        -- an index can have no event; a hidden one may be the one looked for
        local ok, event = pcall(C_Calendar.GetDayEvent, offset, today.monthDay, index)
        if not ok or ns.IsSecret(event) or (type(event) == "table" and ns.IsSecret(event.eventID)) then
            return nil
        end
        local id = type(event) == "table" and tonumber(event.eventID)
        if ns.CALL_TO_ARMS[id or 0] then
            local from, to = Minutes(event.startTime), Minutes(event.endTime)
            if not (from and to) then
                return nil
            end
            events[#events + 1] = { id = id, from = from, to = to }
        end
    end
    return events
end

-- Whether the player's calendar leaves battleground events out
local function IsFiltered()
    return ns.Ask(C_CVar and C_CVar.GetCVarBool, "calendarShowBattlegrounds") == false
end

-- The window is drawn again once this one is over
local function WaitForEnd(call, now)
    if waiting == call.ends then
        return
    end
    waiting = call.ends
    C_Timer.After((call.ends - now) * 60 + 1, function()
        if waiting == call.ends then
            waiting = nil
            ns.RefreshWindow()
        end
    end)
end

-- Ask the calendar for its events, once a session; returns whether this was the first time. They may come only after it:
-- CALENDAR_UPDATE_EVENT_LIST then draws the window again
local function AskForEvents()
    if asked then
        return false
    end
    asked = true
    ns.Ask(C_Calendar and C_Calendar.OpenCalendar)
    return true
end

-- The Call to Arms now: { battleground, ends = minutes as ns.CalendarMinutes }, nil when the game does not tell
function ns.CallToArms()
    local now, today = Minutes(ns.Ask(C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime))
    if not now then
        return nil
    end
    AskForEvents()
    local events = TodaysEvents(today)
    if events then
        known = ns.RunningCallToArms(events, now)
    elseif known and now >= known.ends then
        known = nil
    end
    local call = known or IsFiltered() and ns.CallToArmsByTurn(now) or nil
    if call then
        WaitForEnd(call, now)
    end
    return call
end

local events = CreateFrame("Frame")
events:RegisterEvent("CALENDAR_UPDATE_EVENT_LIST")
events:SetScript("OnEvent", function(self)
    -- it comes in bursts, also from the calendar's own window
    if asked and not self.pending then
        self.pending = true
        C_Timer.After(1, function()
            self.pending = false
            ns.RefreshWindow()
        end)
    end
end)

-- For /fpg debug, as lines of plain text. It asks for the calendar's events too: before they were asked for it names none
function ns.CallToArmsDebugLines()
    local first = AskForEvents()
    local now, today = Minutes(ns.Ask(C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime))
    local told = now and TodaysEvents(today)
    local running = told and ns.RunningCallToArms(told, now)
    local turn = now and ns.CallToArmsByTurn(now)
    return { string_format("Call to Arms: calendar %s, its filter hides battlegrounds: %s, by the turn %s",
        not told and "not readable" or running and running.battleground
        or first and "not asked for before, run it again" or "names none", IsFiltered() and "yes" or "no",
        turn and turn.battleground or "none") }
end
