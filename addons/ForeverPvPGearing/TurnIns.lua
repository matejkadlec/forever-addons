local _, ns = ...

-- The quests that pay Honor and Rank Points beside the battlegrounds (FRV-690): when the player hands in a Field of Honor
-- week, marks or a battleground's quest that pays Honor, what it gave is read from the Honor and Rank Points before and
-- after it, saved as what the quest pays, and told in the chat for a week. It only watches: the player hands them in. The way to a quest giver ends here too.
-- What counts is decided in Weekly.lua; the events are in docs/forever-api-notes.md, PvP.

local L = ns.L

local pairs = pairs
local type = type
local string_format = string.format
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- Seconds after a turn-in until what it gave is read, and how often it is read while a part of it is missing
local READ_AFTER, TRIES = 3, 3

-- The turn-in being measured (ns.StartTurnIn)
local watch

local function Measure(mine, try)
    if watch ~= mine then
        return
    end
    ns.ReadCharacter()
    local char = ns.GetDB().enabled and ns.GetCharacter()
    if not char then
        watch = nil
        return
    end
    local reading = ns.GameReading(char)
    local gain, whole = ns.TurnInGain(mine, reading)
    if not whole and try < TRIES then
        C_Timer.After(READ_AFTER, function() Measure(mine, try + 1) end)
        return
    end
    watch = nil
    local store = ns.GetStore()
    store.rewards = type(store.rewards) == "table" and store.rewards or {}
    ns.EndTurnIn(char, store.rewards, mine, gain, reading, ns.Now())
    if mine.week then
        ns.Print(string_format(L.TURN_IN, mine.week), (gain.honor or gain.rank or gain.capped) and ns.GainsText(gain)
            or L.TURN_IN_UNKNOWN)
    end
    -- its Rank Points are part of the plan's pace
    ns.PlanChanged(true)
end

local function TurnedIn(quest)
    local char = ns.GetDB().enabled and ns.GetCharacter()
    quest = ns.Number(quest)
    if not (char and quest) then
        return
    end
    -- what a quest pays is not the battleground's just left
    ns.StopLateGame(ns.PaysRankPoints(quest))
    local running = watch
    -- the last reading is from before it: the next one comes a moment after this event
    watch = ns.StartTurnIn(running, quest, ns.GameReading(char))
    if watch and watch ~= running then
        local mine = watch
        C_Timer.After(READ_AFTER, function() Measure(mine, 1) end)
    end
end

local HANDLERS = {
    QUEST_TURNED_IN = TurnedIn,
    QUEST_COMPLETE = function()
        ns.EndWayHere()
        -- the reward is offered: what the player has before it
        ns.ReadCharacter()
    end,
    GOSSIP_SHOW = ns.EndWayHere,
    QUEST_GREETING = ns.EndWayHere,
    QUEST_DETAIL = ns.EndWayHere,
    QUEST_PROGRESS = ns.EndWayHere
}
local events = CreateFrame("Frame")
for event in pairs(HANDLERS) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, ...)
    HANDLERS[event](...)
end)

-- For /fpg debug: the open week and what was measured, as lines of plain text
function ns.TurnInDebugLines()
    local char = ns.GetCharacter()
    if not char then
        return {}
    end
    local season = ns.SeasonWeek(ns.WeekEnd())
    local week, rewards = ns.OpenWeek(char, season), {}
    for quest, reward in pairs(type(ns.GetStore().rewards) == "table" and ns.GetStore().rewards or {}) do
        rewards[#rewards + 1] = string_format("quest %s: Honor %s, Rank Points %s", quest, reward.honor or "?",
            reward.rank or "?")
    end
    table.sort(rewards)
    return {
        string_format("Field of Honor: level %s, the season's week %s, %s", char.level or "?", season or "?",
            week and string_format("week %d (quest %d) %s", week.number, week.quest, week.state) or "no week open or not known"),
        string_format("Rank Points a week from turn-ins: %s", ns.Thousands(ns.TurnInPace(char, ns.Now()))),
        "turn-ins measured: " .. (#rewards > 0 and table.concat(rewards, "; ") or "none")
    }
end
