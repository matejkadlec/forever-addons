local _, ns = ...

-- The quests that pay Honor and Rank Points beside the battlegrounds (FRV-690): when the player hands in a Field of Honor
-- week, marks or a battleground's quest that pays Honor, what it gave is read from the Honor and Rank Points before and
-- after it, saved as what the quest pays, and told in the chat for a week. It only watches: the player hands them in. The way to a quest giver ends here too.
-- What the Legacy perk For Great Honor adds to a quest not handed in yet is read here as well (FRV-1254).
-- What counts is decided in Weekly.lua; the events are in docs/forever-api-notes.md, PvP.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local math_max = math.max
local math_min = math.min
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

--------------------------------------------------------------------------------
-- The Legacy perk For Great Honor
--------------------------------------------------------------------------------

-- "Increases Honor Points gained by": its trait tree (Constants.LegacyConsts, Progression), its node in the client's tables,
-- its spell, the percent a rank gives and the highest rank (docs/forever-api-notes.md, Legacy perks)
local PERK = { tree = 1189, node = 110319, spell = 1225501, each = 2, ranks = 5 }
-- Seconds the events of one change are collected, and after a login until it is read again while it is not readable
local PERK_AFTER, PERK_AGAIN = 0.5, { 5, 30 }
local perkNode, perkRead

-- Whether a node of the tree gives the perk
local function IsPerk(config, node)
    local info = ns.Ask(C_Traits.GetNodeInfo, config, node)
    for _, entry in ipairs(info and ns.Ask(function() return info.entryIDs end) or {}) do
        local known = ns.Ask(C_Traits.GetEntryInfo, config, entry)
        local definition = known and ns.Number(known.definitionID)
        definition = definition and ns.Ask(C_Traits.GetDefinitionInfo, definition)
        if definition and ns.Number(definition.spellID) == PERK.spell then
            return true
        end
    end
    return false
end

-- The node that gives it: the known one, else any of the tree, since a patch can number them anew; nil without one
local function FindPerk(config)
    if IsPerk(config, PERK.node) then
        return PERK.node
    end
    for _, node in ipairs(ns.Ask(C_Traits.GetTreeNodes, PERK.tree) or {}) do
        if ns.Number(node) and IsPerk(config, node) then
            return node
        end
    end
    return nil
end

-- Keep the percent with the character (char.honorPerk), so that its plan knows it too while another one is played. What the
-- client does not tell leaves the last reading in place
local function ReadPerk()
    local char = ns.GetDB().enabled and ns.GetCharacter()
    local config = char and C_Traits and ns.Number(ns.Ask(C_Traits.GetConfigIDByTreeID, PERK.tree))
    if not config then
        return
    end
    perkNode = perkNode or FindPerk(config)
    local info = perkNode and ns.Ask(C_Traits.GetNodeInfo, config, perkNode)
    local rank = info and ns.Number(info.activeRank)
    if not rank then
        return
    end
    perkRead = true
    local perk = PERK.each * math_max(0, math_min(PERK.ranks, rank))
    if perk ~= (char.honorPerk or 0) then
        char.honorPerk = perk
        ns.PlanChanged(true)
    end
end

local perkQueued = false
local function ReadPerkSoon()
    if not perkQueued then
        perkQueued = true
        C_Timer.After(PERK_AFTER, function()
            perkQueued = false
            ReadPerk()
        end)
    end
end
for _, event in ipairs({ "TRAIT_CONFIG_UPDATED", "TRAIT_TREE_CHANGED", "TRAIT_NODE_CHANGED", "TRAIT_CONFIG_LIST_UPDATED" }) do
    HANDLERS[event] = ReadPerkSoon
    events:RegisterEvent(event)
end
local perkAsked = false
HANDLERS.PLAYER_ENTERING_WORLD = function()
    ReadPerkSoon()
    if perkAsked then
        return
    end
    perkAsked = true
    for _, wait in ipairs(PERK_AGAIN) do
        C_Timer.After(wait, function()
            if not perkRead then
                ReadPerkSoon()
            end
        end)
    end
end
events:RegisterEvent("PLAYER_ENTERING_WORLD")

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
        string_format("Legacy perk For Great Honor: %s", perkRead and (char.honorPerk or 0) .. "% more Honor" or "not read"),
        "turn-ins measured: " .. (#rewards > 0 and table.concat(rewards, "; ") or "none")
    }
end
