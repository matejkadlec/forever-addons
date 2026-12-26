local _, ns = ...

-- The marks of honor the plan does not need (FRV-690, FRV-1167), pure logic without game calls (tested in
-- tests/foreverpvpgearing/marks_test.lua): which quest takes them for a character, what can be handed in now and for how
-- much Honor, and the texts of it. The Plan tab, the Battlegrounds tab, the alert and the marks' tooltip all ask
-- ns.MarkOffers, so they never say different things. The quests are in Data/Quests.lua.

local ipairs = ipairs
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort

-- The quest that takes a mark (a key of ns.MARK_QUESTS, "all" = the one that takes each) from a character next: { quest,
-- name, reward = as ns.QuestReward gives it, after = the reputation of the turn-ins after it (nil: the same), low = the
-- level it is offered from, when the character is below it }. Done: whether a quest is done (nil: not known): the one
-- that can be done once comes first
function ns.MarkTurnIn(mark, faction, level, rewards, Done)
    local entry = ns.MARK_QUESTS[mark]
    local side, index = entry[faction], 1
    if not side then
        return nil
    end
    for i, bracket in ipairs(entry.brackets) do
        if (level or 0) >= bracket.level then
            index = i
        end
    end
    local first = false
    if Done then
        -- once done in one bracket, it is done in all of them
        first = true
        for _, quest in ipairs(side.first) do
            first = first and Done(quest) == false
        end
    end
    local bracket = entry.brackets[index]
    local function Reputation(amounts)
        local list = {}
        for i, key in ipairs(entry.reputation) do
            list[i] = { key, amounts[i] }
        end
        return list
    end
    local reputation = Reputation(first and entry.firstReputation or entry.againReputation)
    local quest = (first and side.first or side.again)[index]
    return { quest = quest, name = side.name, low = (level or 0) < bracket.level and bracket.level or nil,
        after = first and Reputation(entry.againReputation) or nil,
        reward = ns.QuestReward({ honor = bracket.honor, reputation = reputation }, rewards and rewards[quest]) }
end

-- What there is of a mark (an entry of ns.StatusOf's marks) above what the plan's purchases take
function ns.SpareMark(plan, mark)
    return math_max(0, mark.held - (plan.total.marks[mark.item] or 0))
end

-- What the character can hand in now of the marks no step of the plan needs, the most Honor first and the quest that
-- takes marks of every battleground before the others: { { all = true or nil, item, battleground (of one kind), turnIns,
-- marks = how many of the kind, or of each, honor = what they pay together (nil: not known), quest, name, reward = of the
-- next turn-in, after = the reputation of those after it (nil: the same) }, ... }. All of them together stay under the
-- Honor cap. status: ns.StatusOf, rewards: what was measured
function ns.MarkOffers(plan, status, char, rewards, Done)
    local offers, spare, every = {}, {}, math_huge
    for _, mark in ipairs(status.marks) do
        spare[mark.item] = ns.SpareMark(plan, mark)
        every = math_min(every, math_floor(spare[mark.item] / ns.TURN_IN_MARKS))
    end
    local room = status.honor and (status.honorCap or 0) > 0 and math_max(0, status.honorCap - status.honor) or math_huge
    local function Honor(turnIn)
        return type(turnIn.reward.honor) == "number" and turnIn.reward.honor or nil
    end
    -- as many as the Honor cap leaves room for
    local function Offer(turnIn, turnIns, item, battleground)
        local each = Honor(turnIn)
        turnIns = each and math_min(turnIns, math_floor(room / each)) or turnIns
        if turnIns <= 0 then
            return 0
        end
        room = room - (each or 0) * turnIns
        offers[#offers + 1] = { all = item == nil or nil, item = item, battleground = battleground, turnIns = turnIns,
            marks = turnIns * ns.TURN_IN_MARKS, honor = each and each * turnIns, quest = turnIn.quest,
            name = turnIn.name, reward = turnIn.reward, after = turnIn.after }
        return turnIns * ns.TURN_IN_MARKS
    end
    local both = every > 0 and every < math_huge and ns.MarkTurnIn("all", char.faction, char.level, rewards, Done)
    if both and not both.low then
        local used = Offer(both, every)
        for _, mark in ipairs(status.marks) do
            spare[mark.item] = spare[mark.item] - used
        end
    end
    local kinds = {}
    for place, mark in ipairs(status.marks) do
        local turnIn = ns.MarkTurnIn(mark.item, char.faction, char.level, rewards, Done)
        local turnIns = math_floor(spare[mark.item] / ns.TURN_IN_MARKS)
        if turnIn and not turnIn.low and turnIns > 0 then
            kinds[#kinds + 1] = { place = place, mark = mark, turnIn = turnIn, turnIns = turnIns,
                honor = (Honor(turnIn) or 0) * turnIns }
        end
    end
    table_sort(kinds, function(a, b)
        if a.honor ~= b.honor then
            return a.honor > b.honor
        end
        return a.place < b.place
    end)
    for _, kind in ipairs(kinds) do
        Offer(kind.turnIn, kind.turnIns, kind.mark.item, kind.mark.battleground)
    end
    return offers
end

--------------------------------------------------------------------------------
-- Its texts
--------------------------------------------------------------------------------

-- "Alliance Brigadier General (Stormwind)"
local function Taker(faction)
    local giver = ns.QUEST_GIVERS[ns.TURN_IN_GIVERS[faction]]
    return giver and string_format(ns.L.OFFER_TAKER, giver.name, ns.L.PLACES[giver.place]) or "?"
end

-- "Exchange 6 Arathi Basin marks for 200 Honor Points at Alliance Brigadier General (Stormwind)"
function ns.OfferText(offer, faction)
    local L = ns.L
    local marks = string_format(offer.all and L.OFFER_ALL or L.OFFER_MARKS, offer.marks,
        L.BATTLEGROUNDS[offer.battleground])
    return string_format(L.OFFER, marks, offer.honor and string_format(L.CHAT_HONOR, ns.Thousands(offer.honor))
        or L.HONOR, Taker(faction))
end

-- What an offer saves of battlegrounds, by the player's own Honor an hour (play: ns.PlayRates): "about 9 min", nil
-- before it has three games of its own to go by
local function SavedText(offer, play)
    local best = play and play[play.best]
    if not (offer.honor and best) or best.estimate or best.honor <= 0 then
        return nil
    end
    local hours = offer.honor / best.honor * best.hours
    return string_format(ns.L.OFFER_SAVES, hours < 1 and string_format(ns.L.MINUTES, math_max(1, math_ceil(hours * 60)))
        or ns.TimeText(hours))
end

-- What an offer's turn-ins pay, as lines: one for all of them, or the first one's and that of those after it
local function RewardLines(offer, faction, name)
    local L, reward = ns.L, offer.reward
    local text = ns.RewardText(reward, faction, name)
    if offer.turnIns == 1 then
        return { string_format(L.REWARD, text) }
    elseif not offer.after then
        return { string_format(L.OFFER_REWARD, text) }
    end
    return { string_format(L.OFFER_REWARD_FIRST, text), string_format(L.OFFER_REWARD_AFTER,
        ns.RewardText({ honor = reward.honor, rank = reward.rank, reputation = offer.after }, faction, name)) }
end

-- The lines of an offer's tooltip: the quest, how often, what the turn-ins pay, the time it saves, whether some of the
-- marks are in the bank. title: the client's name of the quest, nil: ours. others: offers without a line of their own
function ns.OfferTip(offer, char, play, name, title, others)
    local L = ns.L
    local lines = { title or offer.name,
        string_format(offer.turnIns == 1 and L.OFFER_TURN_IN or L.OFFER_TURN_INS, offer.turnIns, string_format(offer.all
            and L.OFFER_EACH_ALL or L.OFFER_EACH, ns.TURN_IN_MARKS)) }
    for _, line in ipairs(RewardLines(offer, char.faction, name)) do
        lines[#lines + 1] = line
    end
    lines[#lines + 1] = SavedText(offer, play)
    for _, mark in ipairs(ns.MARKS) do
        if (offer.all or offer.item == mark.item) and ((char.bags or {})[mark.item] or 0) < offer.marks then
            lines[#lines + 1] = L.OFFER_BANK
            break
        end
    end
    for _, other in ipairs(others or {}) do
        lines[#lines + 1] = string_format(L.OFFER_ALSO, ns.OfferText(other, char.faction))
    end
    lines[#lines + 1] = L.CLICK_WAY
    return lines
end

-- What to do about a mark that is nearly full (an entry of ns.StatusOf's marks): its offer, or why there is none: the
-- plan needs them, the character's level, no room for their Honor
function ns.FullMarkText(plan, mark, offers, char)
    local L = ns.L
    for _, offer in ipairs(offers) do
        if offer.all or offer.item == mark.item then
            return ns.OfferText(offer, char.faction)
        end
    end
    if ns.SpareMark(plan, mark) < ns.TURN_IN_MARKS then
        return string_format(L.MARKS_NEEDED, ns.TURN_IN_MARKS, Taker(char.faction))
    end
    local turnIn = ns.MarkTurnIn(mark.item, char.faction, char.level)
    if turnIn and turnIn.low then
        return string_format(L.MARKS_LEVEL, turnIn.low)
    end
    return L.MARKS_NO_ROOM
end

-- The Plan tab's lines about marks: { { text, full = the marks are nearly full, offer = nil when nothing can be handed
-- in }, ... }: the offers, then the full marks without one
function ns.MarkTasks(plan, status, offers, char)
    local L, lines, told = ns.L, {}, {}
    for _, offer in ipairs(offers) do
        local full = false
        for _, mark in ipairs(status.marks) do
            if offer.all or offer.item == mark.item then
                told[mark.item] = true
                full = full or mark.full
            end
        end
        local text = ns.OfferText(offer, char.faction)
        lines[#lines + 1] = { text = full and text .. L.MARKS_BEFORE_LOST or text, full = full, offer = offer }
    end
    for _, mark in ipairs(status.marks) do
        if mark.full and not told[mark.item] then
            lines[#lines + 1] = { full = true, text = string_format(L.MARKS_FULL, L.BATTLEGROUNDS[mark.battleground],
                mark.held, ns.MAX_MARKS, ns.FullMarkText(plan, mark, offers, char)) }
        end
    end
    return lines
end
