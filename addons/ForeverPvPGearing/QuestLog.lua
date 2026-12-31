local _, ns = ...

-- What the client tells of the PvP quests (FRV-1166): their states, names, goals and links, and the reputation some of
-- them need. It only reads. The window is drawn again when a quest changes or its name arrives.

local ipairs = ipairs
local type = type
local table_concat = table.concat
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- Seconds after an event until the window is drawn again: after the character was read (Character.lua)
local REDRAW_AFTER = 0.7

-- "done", "ready" (to be handed in), "on" (in the quest log) or "off"; nil: the client does not tell, or not yet
-- (ns.QuestsKnown). again: it can be done again and again, so it is never done
function ns.QuestState(quest, again)
    local api = C_QuestLog or {}
    local done = not again and ns.Ask(api.IsQuestFlaggedCompleted, quest)
    if done == true then
        return "done"
    end
    local on = ns.Ask(api.IsOnQuest, quest)
    if on == true then
        return ns.Ask(api.ReadyForTurnIn, quest) == true and "ready" or "on"
    elseif on == false and (again or done == false) and ns.QuestsKnown() then
        return "off"
    end
    return nil
end

-- Whether a quest is done; nil: not known
function ns.IsQuestDone(quest)
    local done = ns.Ask(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, quest)
    if done or done == false and ns.QuestsKnown() then
        return done
    end
    return nil
end

-- How far a quest in the log is: { have, need }, with several goals { have, need, goals = true } of them; nil when there
-- is nothing to count
function ns.QuestProgress(quest)
    local list = ns.Ask(C_QuestLog and C_QuestLog.GetQuestObjectives, quest)
    if type(list) ~= "table" or not list[1] then
        return nil
    elseif not list[2] then
        local have, need = ns.Number(list[1].numFulfilled), ns.Number(list[1].numRequired)
        return have and need and need > 1 and { have = have, need = need } or nil
    end
    local have = 0
    for _, goal in ipairs(list) do
        if ns.IsSecret(goal.finished) then
            return nil
        end
        have = have + (goal.finished and 1 or 0)
    end
    return { have = have, need = #list, goals = true }
end

-- What a quest in the log asks for in the client's own words, as its quest log shows it ("0/200 Kill 200 players in
-- Alterac Valley"); nil while the client does not tell it
function ns.QuestGoal(quest)
    local list = ns.Ask(C_QuestLog and C_QuestLog.GetQuestObjectives, quest)
    local texts = {}
    for _, goal in ipairs(type(list) == "table" and list or {}) do
        if not ns.IsSecret(goal.text) and type(goal.text) == "string" and goal.text ~= "" then
            texts[#texts + 1] = goal.text
        end
    end
    return texts[1] and table_concat(texts, ", ") or nil
end

-- The reputation with a faction, all of it counted
function ns.StandingWith(faction)
    local data = ns.Ask(C_Reputation and C_Reputation.GetFactionDataByID, faction)
    return type(data) == "table" and ns.Number(data.currentStanding) or nil
end

-- The names asked for in this session
local asked = {}

-- A quest's name in the client's language, nil while it does not have it: it is asked for once then
function ns.QuestTitle(quest)
    local title = ns.Ask(C_QuestLog and C_QuestLog.GetTitleForQuestID, quest)
    if type(title) == "string" and title ~= "" then
        return title
    elseif not asked[quest] then
        asked[quest] = true
        ns.Ask(C_QuestLog and C_QuestLog.RequestLoadQuestByID, quest)
    end
    return nil
end

-- Put a quest's link into the chat line that is open
function ns.LinkQuest(quest)
    local link = ns.Ask(GetQuestLink, quest)
    if type(link) == "string" and ChatFrameUtil and ChatFrameUtil.InsertLink then
        ChatFrameUtil.InsertLink(link)
    end
end

local pending = false
local function Redraw()
    if pending then
        return
    end
    pending = true
    C_Timer.After(REDRAW_AFTER, function()
        pending = false
        ns.RefreshWindow()
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_DATA_LOAD_RESULT" }) do
    events:RegisterEvent(event)
end
events:RegisterUnitEvent("UNIT_QUEST_LOG_CHANGED", "player")
events:SetScript("OnEvent", function(_, event, quest)
    -- the client loads the names of other quests too
    if event ~= "QUEST_DATA_LOAD_RESULT" or not ns.IsSecret(quest) and asked[quest or 0] then
        Redraw()
    end
end)
