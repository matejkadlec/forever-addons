local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's Quests tab (FRV-1166): the shipped quests, checked row by row for both factions and every bracket
-- of levels; the groups, states and rewards of the rows (Quests.lua); then the client's quest log (QuestLog.lua) and the
-- tab itself (QuestsTab.lua) on a faked client.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895
local WIZZIK = "Wizzik Dustfizz, Gadgetzan, Tanaris (about 51.9, 27.2)"
-- The end of the season's eighth week in Europe
local WEEK_END, WEEK = 1798603200, 7 * 24 * 3600

local function Quest(number) return 96911 + number end

-- What ns.QuestGroups asks for. over: { faction, level, weeks = how many are done, quests, season, states = { [quest] =
-- state }, held, needs, rewards, progress = { [quest] = ns.QuestProgress }, standing = with everyone }
local function Input(ns, over)
    over = over or {}
    local char = { faction = over.faction or "Alliance", level = over.level or 60, quests = over.quests or {} }
    if not over.quests then
        for number = 1, 10 do char.quests[Quest(number)] = number <= (over.weeks or 0) and "done" or "off" end
    end
    local states = over.states or {}
    local input = { char = char, weekEnd = WEEK_END, season = ns.SeasonWeek(WEEK_END), rewards = over.rewards or {},
        held = over.held or {}, needs = over.needs or {} }
    if over.season == false then input.season, input.weekEnd = nil, nil end
    function input.State(quest, again)
        local state = states[quest] or "off"
        return not (again and state == "done") and state or "off"
    end
    function input.Done(quest) return states[quest] == "done" end
    function input.Progress(quest) return (over.progress or {})[quest] end
    function input.Standing() return over.standing or 0 end
    return input
end

-- The group with this heading, and its row with this name
local function Group(ns, header, over)
    for _, group in ipairs(ns.QuestGroups(Input(ns, over))) do
        if group.header == header then return group end
    end
end
local function Row(ns, header, name, over)
    local group = Group(ns, header, over)
    for _, row in ipairs(group and group.rows or {}) do
        if row.name == name then return row end
    end
end

H.test("the shipped quests: each has a name, a task, its people and a reward, once", function()
    local ns = Load()
    local seen = {}
    local function Once(quest)
        H.eq(type(quest), "number")
        H.eq(seen[quest], nil, "quest " .. quest .. " twice")
        seen[quest] = true
    end
    for npc, giver in pairs(ns.QUEST_GIVERS) do
        H.eq(type(ns.L.PLACES[giver.place or giver.map]), "string", "the place of " .. npc)
        H.eq(giver.x > 0 and giver.x < 100 and giver.y > 0 and giver.y < 100, true, "the coordinates of " .. npc)
    end
    for _, week in ipairs(ns.WEEKLY_QUESTS) do Once(week.quest) end
    for key, entry in pairs(ns.MARK_QUESTS) do
        H.eq(#entry.reputation, #entry.firstReputation, key)
        H.eq(#entry.reputation, #entry.againReputation, key)
        for i, bracket in ipairs(entry.brackets) do
            local next = entry.brackets[i + 1]
            H.eq(bracket.to, next and next.level - 1 or nil, "no level left out")
        end
        for _, faction in ipairs({ "Alliance", "Horde" }) do
            H.eq(#entry[faction].first, #entry.brackets, key)
            H.eq(#entry[faction].again, #entry.brackets, key)
            for _, list in ipairs({ entry[faction].first, entry[faction].again }) do
                for _, quest in ipairs(list) do Once(quest) end
            end
        end
    end
    for _, faction in ipairs({ "Alliance", "Horde" }) do
        H.eq(#ns.BATTLE_QUESTS[faction], 32, faction)
        local before = {}
        for _, row in ipairs(ns.BATTLE_QUESTS[faction]) do
            H.eq(row.name ~= "" and row.todo ~= "" and not row.todo:find("%.$"), true, "the texts of " .. row.name)
            H.eq(ns.QUEST_GIVERS[row.giver] ~= nil and ns.QUEST_GIVERS[row.taker or row.giver] ~= nil, true, row.name)
            H.eq(type(ns.L.BATTLEGROUNDS[row.battleground]), "string", row.name)
            H.eq(row.after == nil or before[row.after] ~= nil, true, row.name .. " follows one before it")
            for _, one in ipairs(row.quests) do
                Once(one.quest)
                before[one.quest] = true
            end
            for _, entry in ipairs(row.reward.reputation) do
                H.eq(type(ns.REPUTATIONS[entry[1]][faction].name), "string", row.name)
            end
        end
    end
end)

H.test("every row can be read: both factions, every bracket of levels, before and after the quests are told", function()
    local ns = Load()
    local function Check(rows, faction, where)
        for _, row in ipairs(rows) do
            if row.closed then
                H.eq(row.text ~= "", true, where)
                Check(row.rows, faction, where)
            else
                local name = where .. ": " .. tostring(row.name)
                H.eq(type(row.quest), "number", name)
                H.eq(row.state ~= "" and type(row.state), "string", name)
                H.eq(row.line:find("?", 1, true), nil, name)
                H.eq(ns.QUEST_GIVERS[row.npc] ~= nil, true, name)
                H.eq(#ns.RewardText(row.reward, faction, tostring) > 0, true, name)
            end
        end
    end
    for _, faction in ipairs({ "Alliance", "Horde" }) do
        for _, level in ipairs({ 1, 10, 19, 20, 30, 45, 51, 58, 59, 60 }) do
            for _, known in ipairs({ true, false }) do
                local input = Input(ns, { faction = faction, level = level, quests = not known and {} or nil,
                    season = known })
                if not known then
                    input.State, input.Done = function() end, function() end
                end
                local groups = ns.QuestGroups(input)
                H.eq(#groups, 5, faction .. level)
                for _, group in ipairs(groups) do Check(group.rows, faction, faction .. level .. group.header) end
            end
        end
    end
    H.same(ns.QuestGroups(Input(ns, { faction = "Neutral" })), {}, "no faction yet")
end)

H.test("Field of Honor: weeks 1 to 8 done, week 9 with its day; and after the reset", function()
    local ns = Load()
    local rows = Group(ns, "Field of Honor", { weeks = 8 }).rows
    H.eq(#rows, 3)
    H.eq(rows[1].text, "Weeks 1 to 8 done")
    H.eq(#rows[1].rows, 8, "they open")
    H.eq(rows[2].name .. ": " .. rows[2].state, "Field of Honor week 9: opens on " .. os.date("%a %d %b", WEEK_END))
    H.eq(rows[3].state, "opens on " .. os.date("%a %d %b", WEEK_END + WEEK))
    H.eq(rows[2].line, "200 enemy players killed in Alterac Valley. " .. WIZZIK)
    H.eq(ns.RewardText(rows[2].reward), "300 Honor, 1,000 Rank Points")
    H.eq(rows[3].line, "What it asks for is not known yet. " .. WIZZIK)
    -- the week after it
    local input = Input(ns, { weeks = 8 })
    input.weekEnd, input.season = WEEK_END + WEEK, 9
    rows = ns.QuestGroups(input)[1].rows
    H.eq(rows[2].state, "to take")
    H.eq(rows[3].state, "opens on " .. os.date("%a %d %b", WEEK_END + WEEK), "the same day as before")
end)

H.test("Field of Honor: its states, one in the quest log, one behind, the week not told, too low", function()
    local ns = Load()
    local quests = {}
    for number = 1, 10 do quests[Quest(number)] = number <= 1 and "done" or "off" end
    quests[Quest(2)] = "on"
    local rows = Group(ns, "Field of Honor", { quests = quests, progress = { [Quest(2)] = { have = 1, need = 3 } } }).rows
    H.eq(rows[1].text, "Week 1 done")
    H.eq(rows[2].state, "in your quest log: 1 of 3")
    H.eq(rows[2].line, "3 Warsong Gulch battles. " .. WIZZIK)
    H.eq(ns.RewardText(rows[2].reward), "300 Honor, 500 Rank Points")
    H.eq(rows[3].state, "after week 2", "each needs the one before it")
    H.eq(rows[4].line, "3 Arathi Basin battles. " .. WIZZIK)
    quests[Quest(2)] = "ready"
    rows = Group(ns, "Field of Honor", { quests = quests }).rows
    H.eq(rows[2].state .. " / " .. rows[2].line, "to hand in / Hand it in. " .. WIZZIK)
    H.eq(Group(ns, "Field of Honor", { weeks = 0 }).rows[1].state, "to take", "none done: no closed line")
    H.eq(Group(ns, "Field of Honor", { weeks = 0 }).rows[1].line, "Win 10 duels. " .. WIZZIK)
    H.eq(Group(ns, "Field of Honor", { weeks = 3, season = false }).rows[2].state, "not known if it is open")
    H.eq(Group(ns, "Field of Honor", { level = 59 }).rows[1].state, "from level 60")
    H.eq(Group(ns, "Field of Honor", { quests = {} }).rows[1].state, "not read yet")
    H.eq(#Group(ns, "Field of Honor", { weeks = 10 }).rows, 1, "all done")
end)

H.test("marks for Honor: how often those held are enough, and that the plan needs some", function()
    local ns = Load()
    local over = { held = { [WARSONG] = 7, [ARATHI] = 3, [ALTERAC] = 1 }, needs = { [WARSONG] = 5 } }
    local rows = Group(ns, "Marks for Honor", over).rows
    H.eq(#rows, 5)
    H.eq(rows[1].name .. ": " .. rows[1].state, "Fight for Warsong Gulch: enough for 2 turn-ins")
    H.eq(rows[1].note, "Your plan needs some of these marks")
    H.eq(rows[1].line, "Bring 3 Warsong Gulch marks. Alliance Brigadier General, Stormwind (about 81.2, 38.3)")
    H.eq(rows[1].quest, 8403, "the first one while it is not done")
    H.eq(ns.RewardText(rows[1].reward, "Alliance"), "100 Honor, 150 reputation with the Silverwing Sentinels")
    H.eq(rows[2].state, "enough for 1 turn-in")
    H.eq(rows[2].note, nil)
    H.eq(rows[3].state, "you have 1 of 3")
    H.eq(rows[5].name .. ": " .. rows[5].state, "Concerted Efforts: not enough marks yet")
    over.states = { [8403] = "done" }
    rows = Group(ns, "Marks for Honor", over).rows
    H.eq(rows[1].quest, 8408, "the repeatable one after it, never done")
    H.eq(rows[1].kind, "take")
    H.eq(Row(ns, "Marks for Honor", "For Great Honor", { faction = "Horde", held = { [WARSONG] = 6, [ARATHI] = 6,
        [ALTERAC] = 9, [DARKSPEAR] = 7 } }).state, "enough for 2 turn-ins")
    H.eq(Row(ns, "Marks for Honor", "Remember Alterac Valley!", { level = 50, held = { [ALTERAC] = 9 } }).state,
        "from level 51")
end)

H.test("the battlegrounds' quests: brackets, standings, those that follow another one, those done", function()
    local ns = Load()
    local basin = "The Battle for Arathi Basin!"
    H.eq(Row(ns, "Arathi Basin", basin, { level = 35 }).quest, 8167, "by the level")
    H.eq(Row(ns, "Arathi Basin", basin, { level = 12 }).state, "from level 20")
    -- done in a lower bracket: done
    local done = Group(ns, "Done (1)", { states = { [8167] = "done" } })
    H.eq(done.closed .. ": " .. done.rows[1].name .. ", " .. done.rows[1].state, "done: " .. basin .. ", done")
    H.eq(Row(ns, "Arathi Basin", basin, { states = { [8167] = "done" } }), nil, "in one group only")
    -- a standing
    local isles = { states = {}, standing = 2999 }
    local row = Row(ns, "Darkspear Islands", "Conquering the Isles", isles)
    H.eq(row.state .. " / " .. row.note, "needs Friendly / Needs Friendly with the Theramore Expeditionary Force")
    isles.standing = 3000
    H.eq(Row(ns, "Darkspear Islands", "Conquering the Isles", isles).state, "to take")
    H.eq(Row(ns, "Darkspear Islands", "Darkspear Island Domination", isles).state, "needs Exalted")
    -- one that follows another
    H.eq(Row(ns, "Alterac Valley", "Rise and Be Recognized"), nil, "not before Proving Grounds")
    row = Row(ns, "Alterac Valley", "Rise and Be Recognized", { states = { [7162] = "done" }, standing = 5000 })
    H.eq(row.state, "to take")
    H.eq(ns.RewardText(row.reward, "Alliance", ns.ItemName):find("100 reputation with the Stormpike Guard and Ironforge", 1,
        true) ~= nil, true)
    H.eq(Row(ns, "Alterac Valley", "The Eye of Command", { states = { [7171] = "done" }, standing = 42500 }).state,
        "needs all of Exalted")
    -- the one before it done in a lower bracket: there, and it says what is not known (FRV-1179)
    local four = "Control Four Bases"
    H.eq(Row(ns, "Arathi Basin", four, { standing = 5000 }), nil, "none of the brackets done")
    for _, quest in ipairs({ 8166, 8167, 8168 }) do
        row = Row(ns, "Arathi Basin", four, { states = { [quest] = "done" }, standing = 5000 })
        H.eq(row.kind .. ": " .. row.state, "unknown: may need the level 50 quest")
        H.eq(row.note, 'It follows "The Battle for Arathi Basin!" of level 50. You did that quest at another level, and '
            .. "whether that counts is not known: ask the quest giver")
    end
    H.eq(Row(ns, "Arathi Basin", four, { states = { [8167] = "done" }, standing = 100 }).state, "needs Friendly")
    H.eq(Row(ns, "Arathi Basin", four, { states = { [8167] = "done" }, level = 45 }).state, "from level 60")
    H.eq(Row(ns, "Arathi Basin", four, { states = { [8167] = "done", [8114] = "on" } }).state, "in your quest log")
    row = Row(ns, "Arathi Basin", four, { states = { [8105] = "done" }, standing = 5000 })
    H.eq(row.state, "to take")
    H.eq(row.note, nil)
    H.eq(Row(ns, "Arathi Basin", "Take Four Bases", { faction = "Horde", standing = 5000 }).state, "to take", "none before it")
    -- one taken names who takes it
    row = Row(ns, "Alterac Valley", "The Sovereign Imperative", { states = { [7261] = "on" } })
    Has(row.line, "Talk to Lieutenant Haggerdin outside of Alterac Valley. Lieutenant Haggerdin, Alterac Mountains")
    H.eq(row.state, "in your quest log")
    -- a repeatable one is never done
    H.eq(Row(ns, "Alterac Valley", "Irondeep Supplies", { states = { [5892] = "done" } }).state, "to take")
end)

H.test("what a quest pays: shipped, measured, in part", function()
    local ns = Load()
    local function Text(reward, faction) return ns.RewardText(reward, faction or "Alliance", tostring) end
    H.eq(Text({ honor = 300, rank = 1000, legacy = 1 }), "300 Honor, 1,000 Rank Points, 1 Legacy Point")
    H.eq(Text(nil), "not known yet")
    H.eq(Text({ legacy = 1, more = true }), "1 Legacy Point, the rest is not known yet")
    H.eq(Text(ns.QuestReward({ legacy = 1, more = true }, { honor = 330, rank = 1000 })),
        "330 Honor, 1,000 Rank Points, 1 Legacy Point", "measured: nothing is missing")
    H.eq(Text({ honor = true }), "Honor (how much is not known yet)")
    H.eq(Text(ns.QuestReward({ honor = true, items = { 5 } }, { honor = 110 })), "110 Honor, 5")
    H.eq(Text({ choice = { 1, 2 } }), "one of these: 1, 2")
    H.eq(Text({ reputation = { { "valley", 100 }, { "city", 100 } } }), "100 reputation with the Stormpike Guard and Ironforge")
    H.eq(Text({ reputation = { { "valley", 100 }, { "city", 125 } } }, "Horde"),
        "100 reputation with the Frostwolf Clan, 125 with Orgrimmar")
    H.eq(Text(ns.QuestReward(nil, { honor = 330 })), "330 Honor", "only measured")
    local shipped = { honor = 300 }
    ns.QuestReward(shipped, { honor = 1 })
    H.eq(shipped.honor, 300, "the shipped one stays")
    -- Concerted Efforts: the reputations with the same amount are one
    H.eq(Text(ns.MarkTurnIn("all", "Alliance", 60).reward), "500 Honor, 150 reputation with the Stormpike Guard, 100 with "
        .. "the Silverwing Sentinels, the League of Arathor and the Theramore Expeditionary Force")
end)

--------------------------------------------------------------------------------
-- In the game
--------------------------------------------------------------------------------

-- A hunter of level 60 in the season's eighth week; env.done = { [quest] = true }, env.log = { [quest] = "on" or
-- "ready" }, env.goals and env.titles by the quest, env.links = what went into the chat
local function Opened(before)
    local ns, env = Load(nil, nil, function(env)
        env.done, env.log, env.goals, env.titles, env.asked, env.links = { [5261] = true }, {}, {}, {}, {}, {}
        for number = 1, 7 do env.done[Quest(number)] = true end
        env.clock = WEEK_END - 4 * 86400
        env.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return WEEK_END - env.clock end }
        env.UnitFactionGroup = function() return "Alliance" end
        env.UnitLevel = function() return 60 end
        env.GetInstanceInfo = function() return "", "", 0, "", 0, 0, false, 0 end
        env.GetInventoryItemID = function() return nil end
        env.C_Reputation = { GetFactionDataByID = function() return { currentStanding = env.standing or 0 } end }
        env.C_QuestLog = {
            IsQuestFlaggedCompleted = function(id) return env.done[id] or false end,
            GetAllCompletedQuestIDs = function()
                local list = {}
                for quest in pairs(env.done) do list[#list + 1] = quest end
                return list
            end,
            IsOnQuest = function(id) return env.log[id] ~= nil end,
            ReadyForTurnIn = function(id) return env.log[id] == "ready" or nil end,
            GetQuestObjectives = function(id) return env.goals[id] end,
            GetTitleForQuestID = function(id) return env.titles[id] end,
            RequestLoadQuestByID = function(id) env.asked[id] = (env.asked[id] or 0) + 1 end
        }
        env.GetQuestLink = function(id) return "[quest " .. id .. "]" end
        env.ChatFrameUtil = { InsertLink = function(link) env.links[#env.links + 1] = link end }
        env.IsModifiedClick = function(what) return what == "CHATLINK" and env.shift or false end
        env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
            return id == 1792 and { quantity = 1000, maxQuantity = 25000 } or nil
        end }
        env.C_Item = { GetItemInfo = function(id) return "Item " .. id, "[Item " .. id .. "]", 3 end,
            GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 5 } end }
        if before then before(env) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(12)
    env.SlashCmdList.FPG("")
    env.ForeverPvPGearingFrameTab3.scripts.OnClick()
    env.printed = {}
    return ns, env, env.ForeverPvPGearingFrame.pages[3]
end

-- The tab's row with this name (a quest's, a closed line's or a heading's) while it is shown
local function Shown(tab, name)
    for _, row in ipairs(tab.rows) do
        if row:IsShown() and ((row.header:GetText() or "") == name or row.entry and not row.entry.header
            and row.name:GetText() == name) then
            return row
        end
    end
end

H.test("the Legacy perk For Great Honor: more for what was not measured yet (FRV-1254)", function()
    local ns = Load()
    H.eq(ns.QuestReward({ honor = 500 }, nil, 10).honor, 550)
    H.eq(ns.QuestReward({ honor = 75 }, nil, 10).honor, 82, "rounded down, as he got it")
    H.eq(ns.QuestReward({ honor = 100 }, { honor = 104 }, 10).honor, 104, "a measured one has it already")
    H.eq(ns.QuestReward({ honor = true }, nil, 10).honor, true, "how much is not known")
    H.eq(ns.MarkWorth({ faction = "Alliance", level = 60, honorPerk = 10 }).all, 550)

    -- the perk's node, then another number for it, read from the client
    local function Perk(node, rank)
        local new, env = Load(nil, nil, function(env)
            env.UnitFactionGroup = function() return "Alliance" end
            env.perkRank = rank
            env.C_Traits = {
                GetConfigIDByTreeID = function(tree) return tree == 1189 and env.perkRank and 7 or nil end,
                GetTreeNodes = function() return { 5, node } end,
                GetNodeInfo = function(_, id)
                    return { entryIDs = { id }, activeRank = id == node and env.perkRank or 1 }
                end,
                GetEntryInfo = function(_, entry) return { definitionID = entry } end,
                GetDefinitionInfo = function(id) return { spellID = id == node and 1225501 or 1 } end
            }
        end)
        env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        env.Advance(3)
        return new.GetCharacter(), env
    end
    H.eq(Perk(110319, 5).honorPerk, 10, "all five ranks")
    H.eq(Perk(999, 2).honorPerk, 4, "its node numbered anew")
    H.eq(Perk(110319, P.SECRET).honorPerk, nil, "hidden")
    H.eq(Perk(110319, 0).honorPerk, nil, "without it")
    local char, env = Perk(110319, nil)
    H.eq(char.honorPerk, nil, "not told at the login")
    env.perkRank = 3
    env.Advance(5)
    H.eq(char.honorPerk, 6, "asked again 5 s later")
    env.perkRank = 0
    env.FireEvent("TRAIT_CONFIG_UPDATED", 7)
    env.Advance(1)
    H.eq(char.honorPerk, 0, "the tree was reset")
end)

H.test("the tab: rows to read, a click for the way or the link, lines that open", function()
    local _, env, tab = Opened(function(new) new.done[7081] = true end)
    local week = Shown(tab, "Field of Honor week 8")
    H.eq(week.reward:GetText(), "300 Honor, 1,000 Rank Points")
    H.eq(week.todo:GetText(), "25 players killed in the Battle Ring at Gurubashi Arena. " .. WIZZIK)
    H.eq(week.state:GetText(), "to take")
    week.scripts.OnEnter(week)
    H.same(env.tip, { "Field of Honor week 8", "Click: show the way. Shift+click: link in chat" })
    week.scripts.OnClick(week)
    H.eq(P.Plain(env), "[FPG] Your quest giver: " .. WIZZIK)
    env.shift = true
    week.scripts.OnClick(week)
    H.same(env.links, { "[quest " .. Quest(8) .. "]" })
    env.shift = false
    -- the closed lines
    H.eq(Shown(tab, "Field of Honor week 1"), nil)
    local line = Shown(tab, "+ Weeks 1 to 7 done")
    line.scripts.OnClick(line)
    H.eq(Shown(tab, "Field of Honor week 1").state:GetText(), "done")
    line = Shown(tab, "- Weeks 1 to 7 done")
    line.scripts.OnClick(line)
    H.eq(Shown(tab, "Field of Honor week 1"), nil, "closed again")
    H.eq(Shown(tab, "Alterac Valley Graveyards"), nil)
    line = Shown(tab, "+ Done (1)")
    line.scripts.OnClick(line)
    H.eq(Shown(tab, "Alterac Valley Graveyards").state:GetText(), "done")
    -- another tab leaves them open, closing the window does not (FRV-1179)
    env.ForeverPvPGearingFrameTab1.scripts.OnClick()
    env.ForeverPvPGearingFrameTab3.scripts.OnClick()
    H.eq(Shown(tab, "- Done (1)") ~= nil, true, "back from another tab")
    env.SlashCmdList.FPG("")
    H.eq(env.ForeverPvPGearingFrame:IsShown(), false)
    env.SlashCmdList.FPG("")
    H.eq(Shown(tab, "+ Done (1)") ~= nil, true, "closed with the window")
    H.eq(Shown(tab, "Alterac Valley Graveyards"), nil)
end)

H.test("a quest taken, counted, finished, given up and handed in changes its row at once", function()
    local _, env, tab = Opened()
    local name, quest = "Field of Honor week 8", Quest(8)
    local function Now(event, ...)
        env.FireEvent(event, ...)
        env.Advance(1)
        local row = Shown(tab, name)
        return row and row.state:GetText()
    end
    env.log[quest] = "on"
    env.goals[quest] = { { numFulfilled = 0, numRequired = 25 } }
    H.eq(Now("QUEST_ACCEPTED", quest), "in your quest log: 0 of 25")
    env.goals[quest][1].numFulfilled = 12
    H.eq(Now("UNIT_QUEST_LOG_CHANGED", "player"), "in your quest log: 12 of 25")
    env.log[quest] = "ready"
    H.eq(Now("UNIT_QUEST_LOG_CHANGED", "player"), "to hand in")
    env.log[quest] = nil
    H.eq(Now("QUEST_REMOVED", quest), "to take", "given up")
    env.done[quest] = true
    H.eq(Now("QUEST_TURNED_IN", quest, 0, 0), nil, "handed in")
    H.eq(Shown(tab, "+ Weeks 1 to 8 done") ~= nil, true, "in the closed line")
    -- a battleground's quest with several goals
    name, quest = "The Battle for Arathi Basin!", 8105
    env.log[quest] = "on"
    env.goals[quest] = { { finished = true }, { finished = false }, { finished = true }, { finished = false } }
    H.eq(Now("QUEST_ACCEPTED", quest), "in your quest log: 2 of 4 goals")
    env.goals[quest][2].finished = P.SECRET
    H.eq(Now("UNIT_QUEST_LOG_CHANGED", "player"), "in your quest log", "hidden")
end)

H.test("the client's own names: asked for once, shown when they are there", function()
    local _, env, tab = Opened()
    H.eq(env.asked[8105], 1)
    H.eq(Shown(tab, "The Battle for Arathi Basin!") ~= nil, true, "ours until then")
    env.titles[8105] = "Die Schlacht um das Arathibecken!"
    env.FireEvent("QUEST_DATA_LOAD_RESULT", 8105, true)
    env.Advance(1)
    H.eq(Shown(tab, "Die Schlacht um das Arathibecken!") ~= nil, true)
    H.eq(env.asked[8105], 1, "once")
end)

H.test("a client that tells nothing: rows without a state, no error", function()
    local _, _, tab = Opened(function(new)
        for name in pairs(new.C_QuestLog) do new.C_QuestLog[name] = function() return P.SECRET end end
        new.C_Reputation.GetFactionDataByID = function() return { currentStanding = P.SECRET } end
        new.C_DateAndTime = nil
    end)
    H.eq(Shown(tab, "Field of Honor week 1").state:GetText(), "not read yet")
    H.eq(Shown(tab, "Alterac Valley Graveyards").state:GetText(), "not read yet")
    H.eq(Shown(tab, "Conquering the Isles").state:GetText(), "needs Friendly")
end)
