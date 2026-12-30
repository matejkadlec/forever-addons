local _, ns = ...

-- Marks of honor handed in for Honor (FRV-690, FRV-1167, FRV-1254), pure logic without game calls (tested in
-- tests/foreverpvpgearing/marks_test.lua): which quest takes them for a character and what it pays, which of the marks
-- held make no step of the plan later when they are handed in now, and the texts of it. The Plan tab, the Battlegrounds
-- tab, /fpg plan, the alert and the marks' tooltip all ask ns.MarkOffers, so they never say different things. The quests
-- are in Data/Quests.lua, the ways to play for Honor in Plan.lua (ns.PlayRates).

local ipairs = ipairs
local pairs = pairs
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
-- that can be done once comes first. perk: the character's (char.honorPerk, ns.QuestReward)
function ns.MarkTurnIn(mark, faction, level, rewards, Done, perk)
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
        reward = ns.QuestReward({ honor = bracket.honor, reputation = reputation }, rewards and rewards[quest], perk) }
end

-- The Honor of the next turn-in of a mark, or of "all", nil when it is not known or the character cannot take the quest
local function TurnInHonor(turnIn)
    local honor = turnIn and not turnIn.low and turnIn.reward.honor
    return type(honor) == "number" and honor or nil
end

-- What the character's turn-ins of 3 marks pay, for ns.PlayRates: { [mark item] = Honor, all = Honor }
function ns.MarkWorth(char, rewards, Done)
    local worth = {}
    for mark in pairs(ns.MARK_QUESTS) do
        worth[mark] = TurnInHonor(ns.MarkTurnIn(mark, char.faction, char.level, rewards, Done, char.honorPerk))
    end
    return worth
end

-- From this many marks of a kind on the next game's can be lost
ns.MARKS_NEAR_FULL = ns.MAX_MARKS - 3

-- The marks that are never handed in: { [item] = how many the step to work for and the aim take }, and with them those
-- of the steps nobody knows the time of
local function KeptMarks(plan)
    local aim, all, counted = {}, {}, {}
    for _, step in pairs({ aim = plan.aim, todo = ns.StepToDo(plan) }) do
        -- the aim can be a table of its own beside its later step in plan.steps
        counted[ns.StepKey(step)] = true
        for item, count in pairs(step.price.marks) do
            aim[item] = math_max(aim[item] or 0, count)
        end
    end
    for item, count in pairs(aim) do
        all[item] = count
    end
    for _, step in ipairs(plan.steps) do
        if not step.at and not counted[ns.StepKey(step)] then
            for item, count in pairs(step.price.marks) do
                all[item] = (all[item] or 0) + count
            end
        end
    end
    return aim, all
end

-- What the character can hand in now, the most Honor first and the quest that takes marks of every battleground before
-- the others: { { all = true or nil, item, battleground (of one kind), turnIns, marks = how many of the kind, or of each,
-- honor = what they pay together (nil: not known), quest, name, reward = of the next turn-in, after = the reputation of
-- those after it (nil: the same) }, ..., kept = { [item] = "aim" or "plan" (a later step), why no more of that kind }}.
-- Never the aim's marks, and of the others as many as leave no step of the plan later than it is with all marks kept:
-- the games until then bring them back, or it waits for its rank anyway (plan.Times, FRV-1254). All of them together stay
-- under the Honor cap. status: ns.StatusOf, rewards: what was measured
function ns.MarkOffers(plan, status, char, rewards, Done)
    local offers, held = { kept = {} }, {}
    for _, mark in ipairs(status.marks) do
        held[mark.item] = mark.held
    end
    local honor = status.honor or 0
    local room = status.honor and (status.honorCap or 0) > 0 and math_max(0, status.honorCap - honor) or math_huge
    local aim, reserved = KeptMarks(plan)
    local keeping = plan.Times(honor, held)
    -- What is left after these turn-ins of these marks, nil when a step would come later by them
    local function After(items, turnIns, each)
        local left = {}
        for item, count in pairs(held) do
            left[item] = count
        end
        for _, item in ipairs(items) do
            left[item] = left[item] - turnIns * ns.TURN_IN_MARKS
            if left[item] < (reserved[item] or 0) then
                return nil
            end
        end
        return ns.NoneLater(plan.Times(honor + turnIns * (each or 0), left), keeping) and left or nil
    end
    -- as many as the marks, the Honor cap and the plan allow
    local function Offer(turnIn, items, battleground)
        local each, most = TurnInHonor(turnIn), math_huge
        for _, item in ipairs(items) do
            most = math_min(most, math_floor(held[item] / ns.TURN_IN_MARKS))
        end
        local fits = each and math_min(most, math_floor(room / each)) or most
        for turnIns = fits, 1, -1 do
            local left = After(items, turnIns, each)
            if left then
                held, honor, room = left, honor + (each or 0) * turnIns, room - (each or 0) * turnIns
                offers[#offers + 1] = { all = #items > 1 or nil, item = #items == 1 and items[1] or nil,
                    battleground = battleground, turnIns = turnIns, marks = turnIns * ns.TURN_IN_MARKS,
                    honor = each and each * turnIns, quest = turnIn.quest, name = turnIn.name, reward = turnIn.reward,
                    after = turnIn.after }
                return
            end
        end
    end
    local every = {}
    for i, mark in ipairs(status.marks) do
        every[i] = mark.item
    end
    local function TurnIn(mark)
        return ns.MarkTurnIn(mark, char.faction, char.level, rewards, Done, char.honorPerk)
    end
    local both = #every > 1 and TurnIn("all")
    if both and not both.low then
        Offer(both, every)
    end
    local kinds = {}
    for place, mark in ipairs(status.marks) do
        local turnIn = TurnIn(mark.item)
        if turnIn and not turnIn.low then
            kinds[#kinds + 1] = { place = place, mark = mark, turnIn = turnIn,
                honor = (TurnInHonor(turnIn) or 0) * math_floor(math_max(0, held[mark.item] - (reserved[mark.item] or 0))
                    / ns.TURN_IN_MARKS) }
        end
    end
    table_sort(kinds, function(a, b)
        if a.honor ~= b.honor then
            return a.honor > b.honor
        end
        return a.place < b.place
    end)
    for _, kind in ipairs(kinds) do
        Offer(kind.turnIn, { kind.mark.item }, kind.mark.battleground)
    end
    for _, kind in ipairs(kinds) do
        if (TurnInHonor(kind.turnIn) or 0) <= room then
            offers.kept[kind.mark.item] = "plan"
        end
    end
    for item, count in pairs(held) do
        if count < (aim[item] or 0) + ns.TURN_IN_MARKS then
            offers.kept[item] = (aim[item] or 0) > 0 and "aim" or nil
        end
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

-- "Now: hand in 6 Arathi Basin marks for 200 Honor at Alliance Brigadier General (Stormwind)"
function ns.OfferText(offer, faction)
    local L = ns.L
    local marks = string_format(offer.all and L.OFFER_ALL or L.OFFER_MARKS, offer.marks,
        L.BATTLEGROUNDS[offer.battleground])
    return string_format(L.OFFER, marks, offer.honor and string_format(L.PRICE_HONOR, ns.Thousands(offer.honor))
        or L.HONOR, Taker(faction))
end

-- What an offer saves of battlegrounds, by what the player's best way pays an hour (play: ns.PlayRates): "about 9 min",
-- nil before it has three games of its own to go by
local function SavedText(offer, play)
    local best = play and play[play.best]
    if not (offer.honor and best) or best.estimate or best.honor <= 0 then
        return nil
    end
    local hours = offer.honor / ns.WayPays(best)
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
-- marks are in the bank, the ways to play for Honor (ns.WaysTip). title: the client's name of the quest, nil: ours.
-- others: offers without a line of their own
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
    for _, line in ipairs(ns.WaysTip(play)) do
        lines[#lines + 1] = line
    end
    lines[#lines + 1] = L.CLICK_WAY
    return lines
end

-- What to do about a mark that is nearly full (an entry of ns.StatusOf's marks): its offer, or why there is none: the
-- aim or a later step needs them, the character's level, no room for their Honor. offers: ns.MarkOffers
function ns.FullMarkText(mark, offers, char)
    local L = ns.L
    for _, offer in ipairs(offers) do
        if offer.all or offer.item == mark.item then
            return ns.OfferText(offer, char.faction)
        end
    end
    local kept = offers.kept and offers.kept[mark.item]
    if kept then
        return kept == "aim" and L.MARKS_AIM or string_format(L.MARKS_NEEDED, ns.TURN_IN_MARKS, Taker(char.faction))
    end
    local turnIn = ns.MarkTurnIn(mark.item, char.faction, char.level)
    if turnIn and turnIn.low then
        return string_format(L.MARKS_LEVEL, turnIn.low)
    end
    return L.MARKS_NO_ROOM
end

-- The Plan tab's lines about marks: { { text, full = the marks are nearly full, offer = nil when nothing can be handed
-- in }, ... }: the offers, then the marks without one that are nearly full, or that a later step needs while the next game
-- can lose some
function ns.MarkTasks(status, offers, char)
    local L, lines, told = ns.L, {}, {}
    for _, offer in ipairs(offers) do
        local full = false
        for _, mark in ipairs(status.marks) do
            if offer.all or offer.item == mark.item then
                told[mark.item] = true
                full = full or mark.full or mark.held >= ns.MARKS_NEAR_FULL
            end
        end
        local text = ns.OfferText(offer, char.faction)
        lines[#lines + 1] = { text = full and text .. L.MARKS_BEFORE_LOST or text, full = full, offer = offer }
    end
    for _, mark in ipairs(status.marks) do
        local near = mark.held >= ns.MARKS_NEAR_FULL and offers.kept and offers.kept[mark.item] == "plan"
        if (mark.full or near) and not told[mark.item] then
            lines[#lines + 1] = { full = true, text = string_format(L.MARKS_FULL, L.BATTLEGROUNDS[mark.battleground],
                mark.held, ns.MAX_MARKS, ns.FullMarkText(mark, offers, char)) }
        end
    end
    return lines
end
