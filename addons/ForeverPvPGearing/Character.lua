local _, ns = ...

-- What the character has (FRV-678): Honor, Tarnished Undermine Reals, money, rank and Rank Points, the rewards, seals and
-- marks worn, in the bags and in the bank, what the picks Honor does not buy need (quests, standings), and the level and
-- the Field of Honor quests (FRV-690). Each is read from the game at login and on change, never counted by the AddOn,
-- and saved per character (ns.GetCharacter()). From two readings it notices a purchase and a seal used. A value the
-- client hides or does not tell leaves the last good reading in place.

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret

local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local tostring = tostring
local type = type
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local string_format = string.format
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- The worn slots: head to ranged, without the shirt
local FIRST_WORN, LAST_WORN, SHIRT = 1, 18, 4
local WEEK = 7 * 24 * 3600
-- Seconds: between two looks for the first finished quest, from it until "not done" counts, and until it counts without one
local QUEST_LOOK, QUEST_WAIT, QUEST_GIVE_UP = 0.5, 5, 30

-- What this session has read of the gear; before both, a reading may still be the last session's
local readBags, readWorn = false, false
-- The items held at the reading before (ns.HeldItems), nil before the first whole one
local lastHeld
local bankOpen = false
-- The watch for purchases while a merchant is open (ns.StartWatch), and for a moment after
local merchantOpen, watch = false, nil
local closings = 0
-- When this session entered the world and whether by a login (else a /reload), how many seconds later the client told the
-- first finished quest, and whether its "not done" counts by now
local entered, byLogin, firstFinished
local questsKnown = false

--------------------------------------------------------------------------------
-- Reading the game
--------------------------------------------------------------------------------

-- The player's class file and faction, nil while the client does not tell
function ns.ClassAndFaction()
    local ok, _, class = pcall(UnitClass, "player")
    if not ok or IsSecret(class) or not ns.CLASS_BITS[class or ""] then
        class = nil
    end
    local faction = ns.Ask(UnitFactionGroup, "player")
    if faction ~= "Alliance" and faction ~= "Horde" then
        faction = nil
    end
    return class, faction
end

-- A currency's { amount, cap }; the last one when its amount cannot be read
local function ReadCurrency(id, last)
    local info = ns.Ask(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, id)
    local amount = type(info) == "table" and ns.Number(info.quantity)
    if not amount then
        return last
    end
    return { amount = amount, cap = ns.Number(info.maxQuantity) or (last and last.cap) }
end

-- The rank as the Character window's PvP page reads it (PVPRankFrame.lua): { level, points and needed = the Rank Points
-- into it and the ones it takes, total, weekLevel and weekCap = the rank and the total this week's cap reaches, nil
-- while that rank is not loaded }; nil while ranks are unavailable
local function ReadRank()
    local api = C_MajorFactions
    local info = ns.Ask(api and api.GetMajorFactionProgressionInfo, ns.RANK_FACTION)
    if type(info) ~= "table" then
        return nil
    end
    local function Total(level)
        return level and ns.Number(ns.Ask(api.GetTotalReputationForRenownLevel, ns.RANK_FACTION, level))
    end
    local level, points = ns.Number(info.renownLevel), ns.Number(info.renownReputationEarned)
    local base = level == 0 and 0 or Total(level)
    -- a rank reached for 0 Rank Points is one the client has not loaded yet
    if not (level and points and base) or (level > 0 and base == 0) then
        return nil
    end
    local weekLevel = ns.Number(info.currentWeekProgressiveMaxLevel)
    local weekCap = Total(weekLevel)
    return { level = level, points = points, needed = ns.Number(info.renownLevelThreshold), total = base + points,
        weekLevel = weekLevel, weekCap = weekCap ~= 0 and weekCap or nil }
end

-- The items tracked (ns.IsTracked) in the containers first to last: { [item] = count }, whether they hold anything at all,
-- and how many slots they have; nil when something in them is hidden or not told
local function ReadContainers(first, last)
    local api = C_Container
    if not (api and api.GetContainerNumSlots and api.GetContainerItemID and api.GetContainerItemInfo) then
        return nil
    end
    local counts, any, total = {}, false, 0
    for bag = first, last do
        local slots = ns.Number(ns.Ask(api.GetContainerNumSlots, bag))
        if not slots then
            return nil
        end
        total = total + slots
        for slot = 1, slots do
            local ok, id = pcall(api.GetContainerItemID, bag, slot)
            if not ok or IsSecret(id) then
                return nil
            end
            if id then
                any = true
                if ns.IsTracked(id) then
                    local info = ns.Ask(api.GetContainerItemInfo, bag, slot)
                    local count = type(info) == "table" and ns.Number(info.stackCount)
                    if not count then
                        return nil
                    end
                    counts[id] = (counts[id] or 0) + count
                end
            end
        end
    end
    return counts, any, total
end

local function ReadBags(char)
    local index = Enum and Enum.BagIndex or {}
    local counts, any = ReadContainers(index.Backpack or 0, index.ReagentBag or 5)
    -- bags without a single item are bags not loaded yet (or gone already, at a logout)
    if counts and any then
        char.bags, readBags = counts, true
    end
end

-- The bank, only while it is open. An empty one counts only once its items had the time to load
local function ReadBank(char, emptyCounts)
    local index = Enum and Enum.BagIndex or {}
    local counts, any, slots = ReadContainers(index.CharacterBankTab_1 or 6, index.CharacterBankTab_9 or 14)
    if counts and slots > 0 and (any or emptyCounts) then
        char.bank, char.bankTime = counts, ns.Now()
    end
end

-- What is worn: { [slot] = link }; the enchant is the link's second field
local function ReadWorn(char)
    local worn, last = {}, char.worn or {}
    for slot = FIRST_WORN, LAST_WORN do
        if slot ~= SHIRT then
            local ok, id = pcall(GetInventoryItemID, "player", slot)
            if not ok or IsSecret(id) then
                return
            end
            if id then
                local link = ns.Ask(GetInventoryItemLink, "player", slot)
                if ns.LinkItem(link) ~= id then
                    link = ns.LinkItem(last[slot]) == id and last[slot] or "item:" .. id
                end
                worn[slot] = link
            end
        end
    end
    -- nothing worn at a session's first reading: the gear has not loaded yet
    if next(worn) ~= nil or readWorn then
        char.worn, readWorn = worn, true
    end
end

-- Whether the client tells the character's first finished quest: it is listed, and asked for by itself it is finished
-- too. nil: there is no list to ask
local function TellsFinished()
    local api = C_QuestLog or {}
    local list = ns.Ask(api.GetAllCompletedQuestIDs)
    if type(list) ~= "table" then
        return nil
    end
    return list[1] ~= nil and ns.Ask(api.IsQuestFlaggedCompleted, list[1]) == true
end

-- From entering the world on (FRV-1118): right after a login the client can answer "not done" for finished quests, so that
-- counts only a moment after it told the first finished one. A character without any gets there by waiting longer
local function WatchQuests()
    local tells, waited = TellsFinished(), GetTime() - entered
    if tells then
        firstFinished = waited
    elseif tells == false and waited < QUEST_GIVE_UP then
        C_Timer.After(QUEST_LOOK, WatchQuests)
        return
    end
    C_Timer.After(QUEST_WAIT, function()
        questsKnown = true
        ns.ReadCharacter()
    end)
end

-- Whether a quest that is saved as not done is known to be so in this session
function ns.QuestsKnown()
    return questsKnown
end

-- A quest's state into char.quests: "done", "on" (in the quest log) or "off"; returns it. All quests read here can be
-- done only once, so "done" stays; "off" waits for ns.QuestsKnown
local function ReadQuest(char, quest)
    local api = C_QuestLog or {}
    char.quests = type(char.quests) == "table" and char.quests or {}
    local done = ns.Ask(api.IsQuestFlaggedCompleted, quest)
    if done or char.quests[quest] == "done" then
        char.quests[quest] = "done"
    elseif done == false then
        local on = ns.Ask(api.IsOnQuest, quest)
        if on or on == false and questsKnown then
            char.quests[quest] = on and "on" or "off"
        end
    end
    return char.quests[quest]
end

-- The Field of Honor weeks (FRV-690), once the player's level gets them: also "ready", in the quest log to be handed in
local function ReadWeeks(char)
    char.level = ns.Number(ns.Ask(UnitLevel, "player")) or char.level
    if (char.level or 0) < ns.WEEKLY_LEVEL then
        return
    end
    for _, week in ipairs(ns.WEEKLY_QUESTS) do
        if ReadQuest(char, week.quest) == "on"
            and ns.Ask(C_QuestLog and C_QuestLog.ReadyForTurnIn, week.quest) == true then
            char.quests[week.quest] = "ready"
        end
    end
end

-- What the picks need (FRV-683): the states of their quests (ReadQuest) and char.standings
-- = { [faction] = the reputation with it, all of it counted }. What the game does not tell stays as it was read last
local function ReadPicks(char)
    char.standings = type(char.standings) == "table" and char.standings or {}
    local reputation = C_Reputation or {}
    for _, id in ipairs(char.class and char.faction and ns.PicksOf(char.class, char.faction) or {}) do
        local pick = ns.PICKS[id]
        if pick.source == "quest" then
            ReadQuest(char, pick.quest[char.faction])
        elseif pick.source == "reputation" then
            local faction = ns.REPUTATIONS[pick.reputation][char.faction].id
            local data = ns.Ask(reputation.GetFactionDataByID, faction)
            char.standings[faction] = type(data) == "table" and ns.Number(data.currentStanding)
                or char.standings[faction]
        end
    end
end

-- When the running PvP week ends (the weekly reset), epoch seconds; nil while the client does not tell
local function WeekEnd()
    local left = ns.Number(ns.Ask(C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset))
    return left and left > 0 and ns.Now() + left or nil
end

--------------------------------------------------------------------------------
-- Purchases and seals
--------------------------------------------------------------------------------

-- An item as its link, else its name, else its ID
function ns.ItemText(id)
    local ok, name, link = pcall(C_Item and C_Item.GetItemInfo, id)
    if ok and not IsSecret(link) and type(link) == "string" then
        return link
    elseif ok and not IsSecret(name) and type(name) == "string" then
        return name
    end
    return string_format(L.ITEM_UNNAMED, id)
end

-- An item's name in its quality's color, without the link's brackets
function ns.ItemName(id)
    local ok, name, _, quality = pcall(C_Item and C_Item.GetItemInfo, id)
    if not ok or IsSecret(name) or type(name) ~= "string" then
        return string_format(L.ITEM_UNNAMED, id)
    end
    local color = not IsSecret(quality) and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or -1]
    return color and color.hex and color.hex .. name .. "|r" or name
end

local function AddHistory(char, line)
    if type(char.history) ~= "table" then
        char.history = {}
    end
    line.time = ns.Now()
    char.history[#char.history + 1] = line
end

-- Compare this reading with the ones before: the seals used, and while a merchant is open the purchases
local function Notice(char)
    -- not before both are read in this session: what changed while the AddOn was off is owned, not noticed
    if not (readBags and readWorn) then
        return
    end
    local held = ns.HeldItems(char)
    for _, seal in ipairs(lastHeld and ns.SealsUsed(lastHeld, held) or {}) do
        AddHistory(char, { item = seal.item, from = seal.from })
        ns.Print(L.SEAL_USED, string_format(L.SEAL_USED_VALUE, ns.ItemText(seal.from) .. COLOR.WHITE,
            ns.ItemText(seal.item)))
    end
    lastHeld = held
    local reading = { honor = char.honor and char.honor.amount, held = held }
    if not watch then
        watch = merchantOpen and ns.StartWatch(reading) or nil
        return
    end
    for _, bought in ipairs(ns.StepWatch(watch, reading, ns.Now(), ns.GetStore().prices)) do
        local price = ns.PriceOf(ns.GetStore().prices, bought.item)
        AddHistory(char, { item = bought.item, count = bought.count, honor = price.honor, marks = price.marks,
            gold = price.gold })
        ns.Print(L.BOUGHT, string_format(bought.count > 1 and L.BOUGHT_SEVERAL or L.BOUGHT_VALUE,
            ns.ItemText(bought.item) .. COLOR.WHITE, ns.PriceText(price), bought.count))
    end
end

--------------------------------------------------------------------------------
-- When it reads
--------------------------------------------------------------------------------

local Queue
-- What the plan is made of at the last reading, as one text
local lastReading

-- The money as far as the plan asks for it: no more than all the character's rewards and seals cost together, so that
-- gold looted above that makes no new plan
local function MoneyForPlan(char)
    local prices, cost = ns.GetStore().prices, 0
    local function Add(id)
        local price = ns.PriceOf(prices, id)
        cost = cost + (price and price.gold or 0)
    end
    for id in pairs(ns.ITEMS) do
        if ns.IsForClass(id, char.class, char.faction) then
            Add(id)
        end
    end
    for _, seal in pairs(ns.SEALS) do
        Add(seal.item)
    end
    return char.money and math_min(char.money, cost) or ""
end

-- Whether a reading differs from the last one in what the plan is made of
local function IsNew(char)
    local rank, parts = char.rank or {}, {}
    for id, count in pairs(ns.HeldItems(char)) do
        parts[#parts + 1] = id .. "x" .. count
    end
    for slot, link in pairs(char.worn or {}) do
        parts[#parts + 1] = slot .. "=" .. link
    end
    for quest, state in pairs(char.quests or {}) do
        parts[#parts + 1] = quest .. ":" .. state
    end
    for faction, standing in pairs(char.standings or {}) do
        parts[#parts + 1] = faction .. "~" .. standing
    end
    table.sort(parts)
    -- the open week is told only once the quests are known, also when they are as they were saved
    parts[#parts + 1] = tostring(questsKnown)
    for _, value in ipairs({ char.class or "", char.faction or "", char.level or "", char.honor and char.honor.amount or "",
        char.honor and char.honor.cap or "", rank.total or "", rank.weekCap or "",
        char.real and char.real.amount or "", char.real and char.real.cap or "", MoneyForPlan(char) }) do
        parts[#parts + 1] = tostring(value)
    end
    local reading = table.concat(parts, " ")
    local new = reading ~= lastReading
    lastReading = reading
    return new
end

-- Read everything once (a hundred cheap calls) and compare it with the last reading
function ns.ReadCharacter()
    local char = ns.GetDB().enabled and ns.GetCharacter()
    if not char then
        return
    end
    local class, faction = ns.ClassAndFaction()
    char.class, char.faction = class or char.class, faction or char.faction
    -- for its plan while another character is played (FRV-692)
    local dual = ns.Ask(CanDualWield)
    if dual ~= nil then
        char.dual = dual == true
    end
    char.honor = ReadCurrency(ns.CURRENCIES.honor, char.honor)
    char.real = ReadCurrency(ns.CURRENCIES.real, char.real)
    char.money = ns.Number(ns.Ask(GetMoney)) or char.money
    local rank, weekEnd = ReadRank(), WeekEnd()
    if rank then
        char.rank = rank
        if weekEnd then
            char.weeks = type(char.weeks) == "table" and char.weeks or {}
            ns.NoteWeek(char.weeks, weekEnd, rank.total)
        end
    end
    ReadBags(char)
    ReadWorn(char)
    ReadPicks(char)
    ReadWeeks(char)
    char.time = ns.Now()
    Notice(char)
    ns.NoteGame(char)
    if IsNew(char) then
        ns.PlanChanged(true)
    end
    -- half a purchase: look again when its wait is over, even if nothing happens until then
    if watch and watch.since then
        Queue(ns.PURCHASE_WAIT + 1)
    end
end

ns.WeekEnd = WeekEnd

-- The Rank Points a week the saved weeks show (ns.RankPace). at: when the character was read last, for one that is not
-- played: the weeks since then say nothing about its pace
function ns.CharacterPace(char, at)
    local weekEnd = WeekEnd()
    if not weekEnd then
        return nil
    end
    local over = at and math_max(0, math_ceil((weekEnd - at) / WEEK) - 1) or 0
    return ns.RankPace(char.weeks, weekEnd - over * WEEK)
end

-- Read after a moment: the events of one change come together
local queued = {}
Queue = function(delay)
    if queued[delay] then
        return
    end
    queued[delay] = true
    C_Timer.After(delay, function()
        queued[delay] = nil
        ns.ReadCharacter()
    end)
end
local SOON = 0.5

-- The AddOn was switched on or off: what happens while it is off is not noticed later
function ns.RestartReadings()
    readBags, readWorn, lastHeld, watch, lastReading = false, false, nil, nil, nil
    ns.StopGame()
    Queue(SOON)
end

local function ReadOpenBank(emptyCounts)
    local char = bankOpen and ns.GetDB().enabled and ns.GetCharacter()
    if char then
        ReadBank(char, emptyCounts)
    end
end

local HANDLERS = {
    -- the bags and the gear load in the first moments; their events ask for a reading too
    PLAYER_ENTERING_WORLD = function(isLogin)
        Queue(3)
        if not entered then
            entered, byLogin = GetTime(), isLogin == true
            WatchQuests()
        end
    end,
    BANKFRAME_OPENED = function()
        bankOpen = true
        ReadOpenBank(false)
        C_Timer.After(1, function() ReadOpenBank(true) end)
    end,
    BANKFRAME_CLOSED = function() bankOpen = false end,
    -- the bank at once: a move just before it closes is not lost
    BAG_UPDATE_DELAYED = function()
        ReadOpenBank(true)
        Queue(SOON)
    end,
    PLAYERBANKSLOTS_CHANGED = function()
        ReadOpenBank(true)
        Queue(SOON)
    end,
    MERCHANT_SHOW = function()
        merchantOpen = true
        -- where a purchase starts from
        ns.ReadCharacter()
    end,
    MERCHANT_CLOSED = function()
        merchantOpen, closings = false, closings + 1
        local closing = closings
        -- the last purchase may still be on its way
        C_Timer.After(2, function()
            if not merchantOpen and closing == closings then
                ns.ReadCharacter()
                watch = nil
            end
        end)
    end
}
for _, event in ipairs({ "CURRENCY_DISPLAY_UPDATE", "MAJOR_FACTION_RENOWN_LEVEL_CHANGED", "UPDATE_FACTION",
    "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_MONEY", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do
    HANDLERS[event] = function() Queue(SOON) end
end

local events = CreateFrame("Frame")
for event in pairs(HANDLERS) do
    events:RegisterEvent(event)
end
-- a worn piece was enchanted
HANDLERS.UNIT_INVENTORY_CHANGED = function() Queue(SOON) end
events:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
-- a quest's objective went on: a Field of Honor week may be ready to hand in
HANDLERS.UNIT_QUEST_LOG_CHANGED = function() Queue(SOON) end
events:RegisterUnitEvent("UNIT_QUEST_LOG_CHANGED", "player")
events:SetScript("OnEvent", function(_, event, ...)
    HANDLERS[event](...)
end)

--------------------------------------------------------------------------------
-- /fpg debug
--------------------------------------------------------------------------------

-- What is saved of this character, as lines of plain text
function ns.CharacterDebugLines()
    ns.ReadCharacter()
    local char = ns.GetCharacter()
    if not char then
        return { "saved: the game does not tell who this character is" }
    end
    local lines = {}
    local function Add(text, ...)
        lines[#lines + 1] = string_format(text, ...)
    end
    if char.real then
        Add("Tarnished Undermine Reals: %s of %s", char.real.amount, char.real.cap or "?")
    end
    if char.money then
        Add("money: %s", char.money > 0 and ns.PriceText({ gold = char.money }) or "0")
    end
    local rank = char.rank
    if rank then
        Add("Rank Points in total: %s, this week's cap %s", ns.Thousands(rank.total),
            rank.weekCap and ns.Thousands(rank.weekCap) or "?")
    end
    local pace, weeks = ns.CharacterPace(char)
    if pace then
        Add("Rank Points a week: %s (%s)", ns.Thousands(pace),
            weeks > 0 and "whole weeks: " .. weeks or "so far, no whole week yet")
    end
    local marks = {}
    for _, mark in ipairs(ns.MARKS) do
        marks[#marks + 1] = string_format("%s %d + %d", L.BATTLEGROUNDS[mark.battleground],
            (char.bags or {})[mark.item] or 0, (char.bank or {})[mark.item] or 0)
    end
    Add("marks saved (bags + bank%s): %s", char.bank and "" or ", which was not open yet", table.concat(marks, ", "))
    local owned = {}
    for id in pairs(ns.HeldItems(char)) do
        if ns.ITEMS[id] or ns.SEAL_SLOT[id] then
            owned[#owned + 1] = ns.ItemText(id) .. COLOR.WHITE
        end
    end
    table.sort(owned)
    Add("rewards and seals owned: %s", #owned > 0 and table.concat(owned, ", ") or "none")
    Add("purchases and seals noticed: %d", #(char.history or {}))
    local needs = {}
    for quest, state in pairs(char.quests or {}) do
        needs[#needs + 1] = string_format("quest %s %s", quest, state)
    end
    for faction, standing in pairs(char.standings or {}) do
        needs[#needs + 1] = string_format("faction %s %s", faction, standing)
    end
    table.sort(needs)
    Add("read for the picks and Field of Honor: %s", #needs > 0 and table.concat(needs, ", ") or "nothing")
    Add("first finished quest told: %s; \"not done\" counts: %s", firstFinished
        and string_format("%.1f s after the %s", firstFinished, byLogin and "login" or "/reload") or "not yet, or never",
        questsKnown and "yes" or "not yet")
    return lines
end
