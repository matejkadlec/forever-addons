local _, ns = ...

-- The plan (FRV-680): which PvP reward to buy next, and after it. Pure logic, no game calls: what items are worth, the
-- prices, the player's rates and what the character has come in as one table (ns.MakePlan; Planner.lua fills it), so
-- tests/foreverpvpgearing/plan_test.lua runs it. The rule was designed and simulated in FRV-663:
--   * a purchase is worth what it adds to the gear: its value against the best item of its slot, and the set bonuses
--   * it costs the hours until it can be paid and its rank is reached; the best is the most worth an hour
--   * pieces of one set (up to three) are also weighed together, a blue piece with the seal that makes it epic, and a
--     weapon with what the other hand holds
--   * nothing that costs more Honor than the cap lets the player hold is one purchase
--   * the marks of the games played for Honor are handed in for Honor too, where no step comes later by it (FRV-1254)
-- The hours are hours of battlegrounds with their queues, at the player's own rates.

local ipairs = ipairs
local pairs = pairs
local setmetatable = setmetatable
local math_ceil = math.ceil
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local table_insert = table.insert
local table_remove = table.remove
local table_sort = table.sort

-- A purchase that can be made at once counts as this many hours, so it does not win by a division
local LEAST_HOURS = 0.25
-- Less than this is no gain
local LEAST_GAIN = 0.05
-- From this share of the Honor cap on the plan spends before Honor is lost
ns.CAP_WARNING = 0.9
local HONOR_CAP = 25000
-- The plan ends after this many purchases
local MAX_STEPS = 40
-- Slots that hold two items: a new one takes the place of the weaker
local TWO_OF = { finger = true, trinket = true }
local HANDS = { onehand = true, mainhand = true, offhand = true, twohand = true, shield = true, held = true }
-- What is held with a weapon for one hand: by everyone, and by those who can hold two weapons
local ONE_HAND = { onehand = true, mainhand = true }
local OTHER_HAND, SECOND_WEAPON = { shield = true, held = true }, { onehand = true, offhand = true }

--------------------------------------------------------------------------------
-- What an item is worth
--------------------------------------------------------------------------------

-- The worth of stats (as C_Item.GetItemStats gives them) by a profile's weights. ranged: they are a ranged weapon's
function ns.StatsValue(stats, weights, ranged)
    local total = 0
    for name, amount in pairs(stats) do
        local stat = name:match("^ITEM_MOD_(.+)_SHORT$") or name
        if stat == "DAMAGE_PER_SECOND" then
            stat = ranged and "RANGED_DPS" or "MELEE_DPS"
        elseif stat == "RESISTANCE0_NAME" or stat == "EXTRA_ARMOR" then
            stat = "ARMOR"
        end
        stat = ns.RATING_OF[stat] or stat
        total = total + amount / (ns.RATINGS[stat] or 1) * (weights[stat] or 0)
    end
    return total
end

-- The best and the second of what is in a slot: what is worn there (base) and the rewards owned. third: the reward
-- that is the best one, nil when another item is
local function BestOf(plan, owned, slot)
    local best, second, reward = 0, 0, nil
    for _, value in ipairs(plan.base[slot] or {}) do
        if value > best then
            best, second = value, best
        else
            second = math_max(second, value)
        end
    end
    for _, id in ipairs(plan.slots[slot] or {}) do
        if owned[id] then
            local value = plan.values[id]
            if value >= best then
                best, second, reward = value, best, id
            else
                second = math_max(second, value)
            end
        end
    end
    return best, second, reward
end

-- What the hands hold at best: a two-hander, or one weapon with a shield, an item held or a second weapon
local function HandsValue(plan, owned)
    local one, other = BestOf(plan, owned, "onehand")
    local main = BestOf(plan, owned, "mainhand")
    local off = math_max((BestOf(plan, owned, "shield")), (BestOf(plan, owned, "held")))
    if plan.dual then
        off = math_max(off, (BestOf(plan, owned, "offhand")))
        one, main = one + math_max(off, other), main + math_max(off, one)
    else
        one, main = one + off, main + off
    end
    return math_max(one, main, (BestOf(plan, owned, "twohand")))
end

-- What a slot of the gear is worth, and the reward that is worn there. HELD stands for what both hands hold
local HELD = {}
local function SlotValue(plan, owned, slot)
    if slot == HELD then
        return HandsValue(plan, owned)
    end
    local best, second, reward = BestOf(plan, owned, slot)
    return best + (TWO_OF[slot] and second or 0), reward
end

-- The gear with these rewards owned: { parts = { [slot] = worth }, worn = { [slot] = the reward worn }, counts =
-- { [set] = its pieces worn } }
local function GearOf(plan, owned)
    local gear = { parts = {}, worn = {}, counts = {} }
    for _, slot in ipairs(plan.slotList) do
        local reward
        gear.parts[slot], reward = SlotValue(plan, owned, slot)
        gear.worn[slot] = reward
        local set = reward and ns.ITEMS[reward].set
        if set then
            gear.counts[set] = (gear.counts[set] or 0) + 1
        end
    end
    return gear
end

-- What the gear gains when these rewards are owned: the slots that change, and the set bonuses won and lost with them.
-- gear is the one without them, slots = { [slot] = true } the ones that can change
local function GainOf(plan, owned, gear, slots)
    local gain, change = 0, {}
    for slot in pairs(slots) do
        local value, reward = SlotValue(plan, owned, slot)
        -- a pinned reward the game has not loaded can be the only one of its slot
        gain = gain + value - (gear.parts[slot] or 0)
        local old = gear.worn[slot]
        if reward ~= old then
            local lost, won = old and ns.ITEMS[old].set, reward and ns.ITEMS[reward].set
            if lost then
                change[lost] = (change[lost] or 0) - 1
            end
            if won then
                change[won] = (change[won] or 0) + 1
            end
        end
    end
    for set, more in pairs(change) do
        local count = gear.counts[set] or 0
        for _, bonus in ipairs(ns.SETS[set].bonuses) do
            local worth = plan.bonus[bonus.spell] or 0
            if count >= bonus.pieces then
                gain = gain - worth
            end
            if count + more >= bonus.pieces then
                gain = gain + worth
            end
        end
    end
    return gain
end

--------------------------------------------------------------------------------
-- What a purchase takes
--------------------------------------------------------------------------------

-- A game before the first one is recorded, the same in every battleground: the size of the maintainer's first two, lost in
-- Arathi Basin (384 and 419 Honor in 19 and 22 minutes)
local BUILT_IN_HOURS, BUILT_IN_HONOR = 20 / 60, 400

-- An average game of these rates: its hours with the queue (ns.GameRates: the average wait of all where none was read),
-- and its Honor
local function AverageGame(rates)
    local hours = (rates.minutes + (rates.wait or 0)) / 60
    return hours, rates.honor.queued * hours
end

-- A battleground's own average after count games played to their end, filled up to three games (ns.RATE_KNOWN) with the
-- average of all: one lucky game moves the plan and does not decide it alone. From three on it is its own alone
local function Mix(own, average, count)
    if count >= ns.RATE_KNOWN then
        return own
    end
    return (count * own + (ns.RATE_KNOWN - count) * average) / ns.RATE_KNOWN
end

-- Whether a battleground gives no Rank Points (one: its rates, ns.GameRates). One listed as such does once a game of the
-- player's own gave some
function ns.GivesNoRank(battleground, one)
    return ns.NO_RANK_POINTS[battleground] and not (one and one.rank and one.rank.game > 0) or false
end

-- Whether no more Rank Points can come this week (rank: the character's, nil: not told)
function ns.AtWeekCap(rank)
    return rank ~= nil and (rank.weekCap or 0) > 0 and rank.total >= rank.weekCap
end

-- Whether a step (nil: none) waits for a rank the player has not reached, its own or that of the aim it is bought before
function ns.WaitsForRank(step)
    return step ~= nil and (step.forRank or (step.rank or 0) > 0 and step.wait ~= 0) or false
end

-- The way to play for a step's Honor (play: ns.PlayRates), a battleground or "all": the one that pays best, or for a step
-- that waits for its rank the one that pays best of those with Rank Points (FRV-1255)
function ns.PlayFor(play, step)
    return ns.WaitsForRank(step) and play.rankBest or play.best
end

-- The Honor of a game (of a round, for "all") with that of its marks where they are handed in (one: an entry of play)
local function Gain(one)
    return one.gain or one.honor
end

-- What a way pays an hour by the player's own games, its marks handed in where they are worth something
function ns.WayPays(one)
    return one.pays or Gain(one) / one.hours
end

-- "All four for Concerted Efforts" as a way beside the battlegrounds: a round has as many games of each as its 3 marks
-- take, and the turn-in that takes them all (worth: its Honor). games = { [battleground] = how many }
local function AllFour(play, worth)
    local all = { hours = 0, honor = 0, gain = worth, games = {}, estimate = nil }
    local hours, honor = 0, worth
    for _, mark in ipairs(ns.MARKS) do
        local one = play[mark.battleground]
        local games, own = ns.TURN_IN_MARKS / one.marks, one.own
        all.games[mark.battleground] = games
        all.hours, all.honor = all.hours + games * one.hours, all.honor + games * one.honor
        all.estimate = all.estimate or one.estimate
        hours, honor = hours + ns.TURN_IN_MARKS / own.marks * own.hours, honor + ns.TURN_IN_MARKS / own.marks * own.honor
    end
    all.gain, all.pays = all.gain + all.honor, honor / hours
    return all
end

-- How the player's battlegrounds pay, queues counted, from ns.AllRates: { [battleground] = { hours, honor, marks = a
-- game's, estimate = true with fewer than three games of its own }, best = the one of those with games of their own that
-- pays the most Honor an hour, own = how many of them there are }. Without any of its own best is "any", an entry with the
-- average of all, or before the first game the built-in one: no battleground is favored then. rankBest: only when best gives
-- no Rank Points and some can still come this week (rank: the character's), the best of the others, "any" without one.
-- worth (ns.MarkWorth, nil: marks are kept): what the turn-ins of 3 marks pay. A battleground pays its Honor and that of its
-- marks then: gain = a game's Honor with them, pays = that an hour by its own games alone, and best goes by it. all = the
-- four of them for the turn-in that takes marks of each (AllFour), one of the ways once two battlegrounds are known, and
-- keep = the same without worth (FRV-1254)
function ns.PlayRates(rates, rank, worth)
    local all = rates.all
    local hours, honor = BUILT_IN_HOURS, BUILT_IN_HONOR
    if all.games > all.left and all.honor and all.honor.queued > 0 then
        hours, honor = AverageGame(all)
    end
    local play, most = { best = "any", own = 0, any = { hours = hours, honor = honor, estimate = true } }, 0
    local rankBest, rankMost = "any", 0
    for _, mark in ipairs(ns.MARKS) do
        local one = rates[mark.battleground]
        local count = one.games - one.left
        -- games that all ended at the Honor cap tell nothing of it
        local own = count > 0 and one.honor ~= nil
        local entry = { hours = hours, honor = honor, marks = one.estimate, estimate = not (own and one.known) or nil }
        if count > 0 and one.marks and (one.marks.game > 0 or not one.known) then
            entry.marks = Mix(one.marks.game, one.estimate, count)
        end
        -- its own games alone, for the numbers shown
        entry.own = { hours = hours, honor = honor, marks = one.estimate, games = own and one.honor.count or 0 }
        if own then
            local ownHours, ownHonor = AverageGame(one)
            entry.hours, entry.honor = Mix(ownHours, hours, count), Mix(ownHonor, honor, count)
            entry.own.hours, entry.own.honor = ownHours, ownHonor
            play.own = play.own + 1
        end
        if count > 0 and one.marks and one.marks.game > 0 then
            entry.own.marks = one.marks.game
        end
        local each = worth and (worth[mark.item] or 0) / ns.TURN_IN_MARKS or 0
        entry.gain = each > 0 and entry.honor + entry.marks * each or nil
        entry.pays = (entry.own.honor + entry.own.marks * each) / entry.own.hours
        if own then
            local pays = Gain(entry) / entry.hours
            if pays > most then
                most, play.best = pays, mark.battleground
            end
            if pays > rankMost and not ns.GivesNoRank(mark.battleground, one) then
                rankMost, rankBest = pays, mark.battleground
            end
        end
        play[mark.battleground] = entry
    end
    local noRank = ns.GivesNoRank(play.best, rates[play.best])
    if play.own > 1 and worth and (worth.all or 0) > 0 then
        play.all = AllFour(play, worth.all)
        if Gain(play.all) / play.all.hours > most then
            play.best, noRank = "all", false
            for _, mark in ipairs(ns.MARKS) do
                noRank = noRank or ns.GivesNoRank(mark.battleground, rates[mark.battleground])
            end
        end
    end
    if noRank and not ns.AtWeekCap(rank) then
        play.rankBest = rankBest
    end
    play.keep = worth and ns.PlayRates(rates, rank) or nil
    return play
end

-- The Rank Points a week the plan counts on, and whether they are the built-in estimate; nil: the player is at this
-- week's cap (rank: total and weekCap) and keeps up with it. A new week's cap has to be reached first, so a game that
-- ended at the last one's tells nothing. Known are the games' Rank Points over the hours of a week with those of the
-- turn-ins (turnIns a week, ns.TurnInPace), a source of their own, and what the last whole weeks showed (pace over weeks
-- of them, ns.RankPace), which has both in it: the higher counts. The estimate: the Rank Points other players report for
-- a win and a loss, and the turn-ins
local GAMES_AN_HOUR, RANK_WIN, RANK_LOSS = 2.5, 150, 35
function ns.PlanPace(rates, rank, weekHours, pace, weeks, turnIns)
    local all = rates.all
    turnIns = turnIns or 0
    if rank and rank.total and rank.weekCap and rank.total >= rank.weekCap then
        return nil, false
    end
    local measured = all.known and all.rank and all.rank.queued * weekHours or 0
    if measured > 0 then
        measured = measured + turnIns
    end
    if pace and weeks > 0 then
        measured = math_max(measured, pace)
    end
    if measured > 0 then
        return measured, false
    end
    local share = all.known and all.winRate or 0.5
    return weekHours * GAMES_AN_HOUR * (RANK_WIN * share + RANK_LOSS * (1 - share)) + turnIns, true
end

-- When each rank is reached, in hours of battlegrounds from now: { [rank] = hours, 0 for one held; nil for one the
-- season's weeks or the pace do not reach }. rank: { level, total, weekLevel }, weekLeft: the share of the PvP week
-- still to come, pace: Rank Points a week (nil: the player is at this week's cap and keeps up with the next ones)
function ns.RankHours(rank, totals, pace, weekHours, weekLeft)
    local hours, at, total = {}, 0, rank.total
    local level = rank.weekLevel or rank.level
    local week = #ns.RANK_WEEKS
    for i = #ns.RANK_WEEKS, 1, -1 do
        if ns.RANK_WEEKS[i] >= level then
            week = i
        end
    end
    for ahead = 0, 60 do
        local reach = ahead == 0 and level or math_max(level, ns.RANK_WEEKS[math_min(week + ahead, #ns.RANK_WEEKS)])
        local left = ahead == 0 and weekLeft or 1
        local most = math_min(totals[reach] or total, total + (pace and pace * left or ahead > 0 and math_huge or 0))
        for i = 1, #totals do
            if not hours[i] and (totals[i] <= most or i <= rank.level) then
                hours[i] = (at + (pace and pace > 0 and math_max(0, totals[i] - total) / pace or 0)) * weekHours
            end
        end
        if hours[#totals] then
            break
        end
        total, at = math_max(total, most), at + left
    end
    return hours
end

-- The hours until a price can be paid from what the player has then (have: honor, marks), and what those hours bring:
-- the games each missing mark needs, their Honor counted, and the rest of the Honor by the way named (ns.PlayFor), whose
-- marks are handed in for it where they are worth something. The last is the games themselves, { [battleground] = how
-- many }, any = those that may be of every battleground: whose marks they bring is not known, so none count
local function Earn(plan, have, price, way)
    local hours, honor, marks, played = 0, 0, {}, {}
    for _, mark in ipairs(ns.MARKS) do
        local missing = (price.marks[mark.item] or 0) - (have.marks[mark.item] or 0)
        if missing > 0 then
            local one = plan.play[mark.battleground]
            local games = missing / one.marks
            games = plan.exact and games or math_ceil(games - 0.0001)
            hours, honor = hours + games * one.hours, honor + games * one.honor
            marks[mark.item] = games * one.marks
            played[mark.battleground] = games
        end
    end
    local rest = price.honor - have.honor - honor
    if rest > 0 then
        local best = plan.play[way]
        local games, mark = rest / Gain(best), ns.BATTLEGROUND_MARK[way]
        hours, honor = hours + games * best.hours, honor + rest
        if mark and not best.gain then
            marks[mark] = (marks[mark] or 0) + games * best.marks
        end
        for battleground, count in pairs(best.games or { [way] = 1 }) do
            played[battleground] = (played[battleground] or 0) + games * count
        end
    end
    return hours, honor, marks, played
end

-- Take an option's rewards into owned: an epic armor piece is made of its blue one, which is gone then
local function Take(owned, items)
    for _, id in ipairs(items) do
        owned[id] = true
        if ns.BLUE_OF[id] then
            owned[ns.BLUE_OF[id]] = nil
        end
    end
end

-- What these rewards cost together and when they can be bought, from what the player has then (have: honor, marks, money,
-- owned, seals, at). Missing money costs no hours: battlegrounds do not bring it. nil for a reward without a price.
-- forRank: the aim waits for its rank, so the Honor for this comes from battlegrounds with Rank Points too
local function CostOf(plan, have, items, forRank)
    local price, rank, each = { honor = 0, gold = 0, marks = {} }, 0, {}
    local function Pay(cost, needed)
        each[#each + 1], rank = { price = cost, rank = needed }, math_max(rank, needed)
        price.honor, price.gold = price.honor + (cost.honor or 0), price.gold + (cost.gold or 0)
        for mark, count in pairs(cost.marks or {}) do
            price.marks[mark] = (price.marks[mark] or 0) + count
        end
    end
    for _, id in ipairs(items) do
        local slot = ns.ITEMS[id].slot
        if not ns.BLUE_OF[id] then
            local cost = ns.PriceOf(plan.prices, id)
            if not cost then
                return nil
            end
            Pay(cost, ns.RANKS[slot] or 0)
        elseif have.seals[slot] then
            Pay({}, 0)
        else
            Pay(ns.PriceOf(plan.prices, ns.SEALS[slot].item), ns.SEALS[slot].rank)
        end
    end
    -- what is missing now, and whether nothing is
    local missing = { honor = math_max(0, price.honor - have.honor), marks = {} }
    local option = { items = items, price = price, each = each, rank = rank, missing = missing, now = missing.honor == 0,
        forRank = forRank }
    for mark, count in pairs(price.marks) do
        local lack = count - (have.marks[mark] or 0)
        if lack > 0.0001 then
            missing.marks[mark], option.now = math_ceil(lack - 0.0001), false
        end
    end
    if price.gold > have.money then
        missing.gold, option.now = price.gold - have.money, false
    end
    local reached = rank == 0 and 0 or plan.rankHours[rank]
    option.wait = reached and math_max(0, reached - have.at)
    option.now = option.now and option.wait == 0
    option.earn, option.earned, option.marks, option.games = Earn(plan, have, price,
        ns.PlayFor(plan.play, option))
    option.hours = option.wait and math_max(option.earn, option.wait)
    return option
end

-- One option: these rewards bought together, with what they add to the gear the player has then (GearOf) and how much
-- that is for its time
local function Option(plan, have, items, gear)
    local option = CostOf(plan, have, items)
    if not option then
        return nil
    end
    if items[1] == plan.trinket then
        option.gain = plan.trinketValue
    else
        local owned, slots = setmetatable({}, { __index = have.owned }), {}
        for _, id in ipairs(items) do
            owned[id] = true
            if ns.BLUE_OF[id] then
                owned[ns.BLUE_OF[id]] = false
            end
            local slot = ns.ITEMS[id].slot
            slots[HANDS[slot] and HELD or slot] = true
        end
        option.gain = GainOf(plan, owned, gear, slots)
    end
    if option.hours then
        option.score, option.tier = option.gain / math_max(option.hours, LEAST_HOURS), 0
    else
        -- its rank is not in sight, or the game does not tell the player's: after all others, the lowest rank first
        option.score, option.tier = option.gain / math_max(option.price.honor, 1), option.rank
    end
    return option
end

-- What the player has after an option: the time until it is bought, what it brought, and the price paid
local function After(plan, have, option)
    local after = { at = have.at + (option.hours or 0), honor = have.honor, marks = {}, owned = {}, seals = {},
        money = math_max(0, have.money - option.price.gold) }
    for id in pairs(have.owned) do
        after.owned[id] = true
    end
    Take(after.owned, option.items)
    for mark, count in pairs(have.marks) do
        after.marks[mark] = count
    end
    for slot in pairs(have.seals) do
        after.seals[slot] = true
    end
    if option.hours then
        -- idle: the games while it waits for its rank. Their marks are kept
        local way = ns.PlayFor(plan.play, option)
        local best = plan.play[way]
        local games = math_max(0, option.hours - option.earn) / best.hours
        -- Honor above the cap is lost, whichever games bring it
        after.honor = math_min(math_max(plan.cap, option.price.honor), after.honor + option.earned + games * best.honor)
        for battleground, count in pairs(best.games or { [way] = 1 }) do
            local mark = ns.BATTLEGROUND_MARK[battleground]
            if mark then
                after.marks[mark] = (after.marks[mark] or 0) + games * count * plan.play[battleground].marks
            end
        end
        for item, count in pairs(option.marks) do
            after.marks[item] = (after.marks[item] or 0) + count
        end
    end
    after.honor = math_max(0, after.honor - option.price.honor)
    for mark, count in pairs(after.marks) do
        after.marks[mark] = math_max(0, math_min(ns.MAX_MARKS, count) - (option.price.marks[mark] or 0))
    end
    for _, id in ipairs(option.items) do
        if ns.BLUE_OF[id] then
            after.seals[ns.ITEMS[id].slot] = nil
        end
    end
    return after
end

--------------------------------------------------------------------------------
-- The options and the choice
--------------------------------------------------------------------------------

-- The pieces one purchase of a reward takes: itself, or its blue piece and itself. nil when it cannot be bought
local function PiecesOf(plan, have, id)
    local blue = ns.BLUE_OF[id]
    if have.owned[id] or (ns.ITEMS[id].epic and have.owned[ns.ITEMS[id].epic]) then
        return nil
    elseif not blue or have.owned[blue] then
        return { id }
    elseif plan.values[blue] and not plan.skip[blue] then
        return { blue, id }
    end
    return nil
end

-- Whether a reward of the slot one is held in the main hand while the other hand holds one of the slot other
local function HeldWith(plan, one, other)
    return ONE_HAND[one] and (OTHER_HAND[other] or (plan.dual and SECOND_WEAPON[other])) or false
end

-- Every option that is a gain and that the Honor cap lets the player pay at once, the best first
local function Options(plan, have)
    local gear, options, bySet, hands = GearOf(plan, have.owned), {}, {}, {}
    -- Returns the gain of an option that was taken, else 0
    local function Try(items)
        local option = Option(plan, have, items, gear)
        if option and option.gain >= LEAST_GAIN and option.price.honor <= plan.cap then
            options[#options + 1] = option
            return option.gain
        end
        return 0
    end
    for _, id in ipairs(plan.rewards) do
        local items = not plan.skip[id] and PiecesOf(plan, have, id)
        if items then
            local gain, item = Try(items), ns.ITEMS[id]
            if item.set and #items == 1 then
                bySet[item.set] = bySet[item.set] or {}
                bySet[item.set][#bySet[item.set] + 1] = id
            elseif HANDS[item.slot] then
                hands[#hands + 1] = { id = id, slot = item.slot, gain = gain }
            end
        end
    end
    -- A weapon with what the other hand holds: against a two-hander each alone is less than both are. No weapon is of a
    -- set, so both gain their worth less that of the hands now. Where that is no more than what each gains by itself, the
    -- single ones do
    for i, one in ipairs(hands) do
        for j = i + 1, #hands do
            local other = hands[j]
            if plan.values[one.id] + plan.values[other.id] - gear.parts[HELD] - one.gain - other.gain >= LEAST_GAIN then
                if HeldWith(plan, one.slot, other.slot) then
                    Try({ one.id, other.id })
                elseif HeldWith(plan, other.slot, one.slot) then
                    Try({ other.id, one.id })
                end
            end
        end
    end
    for _, set in ipairs(plan.sets) do
        local pieces = bySet[set] or {}
        for i = 1, #pieces do
            for j = i + 1, #pieces do
                -- two pieces of one slot are never worn together (a class has one per slot and set)
                Try({ pieces[i], pieces[j] })
                for k = j + 1, #pieces do
                    Try({ pieces[i], pieces[j], pieces[k] })
                end
            end
        end
    end
    table_sort(options, function(a, b)
        if a.tier ~= b.tier then
            return a.tier < b.tier
        elseif a.score ~= b.score then
            return a.score > b.score
        elseif #a.items ~= #b.items then
            return #a.items < #b.items
        end
        return a.items[1] < b.items[1]
    end)
    return options, gear
end

local function Overlap(a, b)
    for _, id in ipairs(a.items) do
        for _, other in ipairs(b.items) do
            if id == other then
                return true
            end
        end
    end
    return false
end

-- Whether a purchase takes nothing this price needs: its Honor is left, and of the marks the purchase takes as many as it
-- asks for. Marks the purchase does not take do not count, whether or not the player has enough of them (FRV-1140)
local function Leaves(have, option, price)
    if have.honor - option.price.honor < price.honor then
        return false
    end
    for mark, count in pairs(option.price.marks) do
        if count > 0 and (have.marks[mark] or 0) - count < (price.marks[mark] or 0) - 0.0001 then
            return false
        end
    end
    return true
end

-- An epic piece with its blue one as the aim, waiting for the seal's rank: the blue piece needs no rank and is a part of
-- the aim, so paying it early costs the aim nothing. Returns the option of the blue piece alone, when it is a gain that
-- can be paid before that rank, and the epic piece alone as it stands with the blue one owned; nil for any other aim
local function BlueFirst(plan, have, options, aim)
    local blue, epic = aim.items[1], aim.items[2]
    if not epic or ns.BLUE_OF[epic] ~= blue or aim.wait == 0 then
        return nil
    end
    for _, option in ipairs(options) do
        if #option.items == 1 and option.items[1] == blue then
            if not option.hours or (aim.wait and option.hours >= aim.wait) then
                return nil
            end
            local owned = setmetatable({ [blue] = true }, { __index = have.owned })
            local after = { at = have.at, honor = have.honor, marks = have.marks, money = have.money, owned = owned,
                seals = have.seals }
            return option, Option(plan, after, { epic }, GearOf(plan, owned))
        end
    end
    return nil
end

-- The next purchase and the aim, most often the same. Returns option, aim and why the option goes before the aim
-- ("cap" or "before"); nil when nothing is left to gain
local function Pick(plan, have)
    local options, gear = Options(plan, have)
    local aim, why
    local pinned = plan.pin and PiecesOf(plan, have, plan.pin)
    local trinket = plan.trinketFirst and plan.trinket and not plan.skip[plan.trinket]
        and PiecesOf(plan, have, plan.trinket)
    if pinned then
        aim, why = Option(plan, have, pinned, gear), "pinned"
    end
    if not aim and trinket then
        aim, why = Option(plan, have, trinket, gear), "trinket"
    end
    aim = aim or options[1]
    if not aim then
        return nil
    end
    aim.why = why
    if aim.now then
        return aim, aim
    end
    if why == "pinned" and trinket then
        -- it is no reward of the options: ahead of them, so it goes before a pinned aim when it costs that nothing
        local option = Option(plan, have, trinket, gear)
        if option then
            table_insert(options, 1, option)
        end
    end
    -- What is bought before an aim that waits for its rank is paid where Rank Points come too, or that rank would come later
    if plan.play.rankBest and ns.WaitsForRank(aim) then
        for _, option in ipairs(options) do
            for key, value in pairs(CostOf(plan, have, option.items, true)) do
                option[key] = value
            end
        end
    end
    local best, full = plan.play[ns.PlayFor(plan.play, aim)], have.honor >= ns.CAP_WARNING * plan.cap
    -- The aim's own blue piece goes before all others, and the epic piece alone is the aim then. Only with the Honor nearly
    -- full while the blue piece lacks marks may the rules below find something else first: the aim stays the pair, so that
    -- what the blue piece lacks is told
    local blue, epic = BlueFirst(plan, have, options, aim)
    if blue then
        epic.why = why
        if blue.now or not full then
            return blue, epic, "before"
        end
    end
    -- The cap rule: with the Honor nearly full, what can be bought now goes first when waiting for the aim loses Honor;
    -- so may an aim that lacks gold, since nobody knows how long that takes.
    -- It never spends the Honor of a pinned aim (the next rule)
    if full and why ~= "pinned"
        and (not aim.hours or aim.missing.gold or have.honor + aim.hours / best.hours * best.honor > plan.cap) then
        for _, option in ipairs(options) do
            if option.now then
                return option, aim, "cap"
            end
        end
    end
    -- An aim whose rank is not in sight or not told, and a pinned one while the Honor is nearly full: what can be bought
    -- now goes first when it takes none of the Honor and marks the aim needs, so it costs the aim nothing
    if not aim.hours or (full and why == "pinned") then
        for _, option in ipairs(options) do
            if option.now and Leaves(have, option, aim.price) then
                return option, aim, full and "cap" or "before"
            end
        end
    end
    -- The saving rule: while the aim waits for its rank, another purchase goes first when what it adds over the hours it
    -- comes earlier is more than the aim loses by coming later. What the cap would eat costs the aim nothing
    if aim.hours and aim.wait > 0 then
        for _, option in ipairs(options) do
            if option.hours and option.wait == 0 and option.hours < aim.hours and not Overlap(option, aim) then
                local after = After(plan, have, option)
                local later = CostOf(plan, after, aim.items)
                local delay = math_max(0, option.hours + later.hours - aim.hours)
                if delay < 0.001 or (why ~= "pinned"
                    and option.gain * (aim.hours - option.hours) > aim.gain * delay) then
                    return option, aim, "before"
                end
            end
        end
    end
    if blue then
        return blue, epic, "before"
    end
    return aim, aim
end

--------------------------------------------------------------------------------
-- The plan
--------------------------------------------------------------------------------

-- Make a slot one of the plan's, the hands apart (HELD)
local function AddSlot(plan, slot)
    if not plan.isSlot[slot] and not HANDS[slot] then
        plan.isSlot[slot], plan.slotList[#plan.slotList + 1] = true, slot
    end
end

-- What ns.MakePlan works with, from its state
local function Prepare(state)
    local plan = { values = state.values, bonus = state.bonus, prices = state.prices, play = state.play,
        -- a cap of 0 is one the game did not tell
        cap = (state.honorCap or 0) > 0 and state.honorCap or HONOR_CAP,
        pin = state.pin, skip = state.skip or {}, dual = state.dual,
        trinketFirst = state.trinketFirst, trinketValue = state.trinketValue or ns.TRINKET_VALUE,
        rewards = {}, slots = {}, base = {}, slotList = { HELD }, isSlot = {}, sets = {} }
    for id, item in pairs(ns.ITEMS) do
        if ns.IsForClass(id, state.class, state.faction) then
            if item.essential then
                plan.trinket = id
            elseif state.values[id] and not (state.noEpics and ns.BLUE_OF[id] and not state.owned[id]
                    and id ~= state.pin) then
                plan.rewards[#plan.rewards + 1] = id
                plan.slots[item.slot] = plan.slots[item.slot] or {}
                AddSlot(plan, item.slot)
            end
        end
    end
    table_sort(plan.rewards)
    for _, id in ipairs(plan.rewards) do
        local slot = plan.slots[ns.ITEMS[id].slot]
        slot[#slot + 1] = id
    end
    for _, worn in ipairs(state.worn or {}) do
        -- a reward that is worn is one of those owned
        if not (ns.ITEMS[worn.item] and state.owned[worn.item] and state.values[worn.item]) then
            plan.base[worn.slot] = plan.base[worn.slot] or {}
            plan.base[worn.slot][#plan.base[worn.slot] + 1] = worn.value or 0
            AddSlot(plan, worn.slot)
        end
    end
    for set, data in pairs(ns.SETS) do
        if ns.IsForClass(data.pieces[1], state.class, state.faction) then
            plan.sets[#plan.sets + 1] = set
        end
    end
    table_sort(plan.sets)
    plan.rankHours = state.rank and ns.RankHours(state.rank, state.rankTotals or ns.RANK_TOTALS, state.pace,
        state.weekHours, state.weekLeft) or {}
    return plan
end

--------------------------------------------------------------------------------
-- The picks Honor does not buy (FRV-683)
--------------------------------------------------------------------------------

-- Of the picks that are not better than the rewards, this many are listed for a slot
local LISTED = 2
-- What the PvP trinket counts in its slot when picks are weighed: nothing takes its place
local KEPT = 100000

-- What all the gear is worth with these rewards owned, the set bonuses counted, and the gear (GearOf)
local function GearValue(plan, owned)
    local gear, total = GearOf(plan, owned), 0
    for _, value in pairs(gear.parts) do
        total = total + value
    end
    for set, count in pairs(gear.counts) do
        for _, bonus in ipairs(ns.SETS[set].bonuses) do
            total = total + (count >= bonus.pieces and plan.bonus[bonus.spell] or 0)
        end
    end
    return total, gear
end

-- Count a pick as worn in its slot, from now on. One that cannot be worn together with one held (plan.only = { [unique]
-- = the worth of that one }) takes its place
local function AddPick(plan, pick)
    local base = plan.base[pick.slot] or {}
    plan.base[pick.slot] = base
    local old = pick.unique and plan.only[pick.unique]
    if old then
        for i, value in ipairs(base) do
            if value == old then
                table_remove(base, i)
                break
            end
        end
        plan.only[pick.unique] = pick.value
    end
    base[#base + 1] = pick.value
end

-- What the gear with these rewards gains from a pick (before: GearValue without it)
local function PickGain(plan, owned, pick, before)
    local base, old = {}, pick.unique and plan.only[pick.unique]
    for i, value in ipairs(plan.base[pick.slot] or {}) do
        base[i] = value
    end
    AddPick(plan, pick)
    local after = GearValue(plan, owned)
    plan.base[pick.slot] = base
    if old then
        plan.only[pick.unique] = old
    end
    return after - before
end

-- Take the picks that are better than what these rewards leave in their slots, the best first; Fits(pick) = whether one
-- may be taken. Done(pick, gear) is called for each, with the gear before it
local function TakePicks(plan, owned, picks, Fits, Done)
    local taken = {}
    while true do
        local before, gear = GearValue(plan, owned)
        local best, most = nil, LEAST_GAIN
        for _, pick in ipairs(picks) do
            local gain = not taken[pick] and Fits(pick) and PickGain(plan, owned, pick, before) or 0
            if gain > most then
                best, most = pick, gain
            end
        end
        if not best then
            return
        end
        taken[best] = true
        AddPick(plan, best)
        Done(best, gear)
    end
end

-- The reward that would be worn in a pick's slot without it, nil for none; gear: the one with every reward. What the
-- hands hold is not told apart there: the best reward of the pick's own slot, else of the hands
local function BeatenBy(plan, gear, rewards, pick)
    if not HANDS[pick.slot] then
        return gear.worn[pick.slot]
    end
    local best, most, same = nil, 0, false
    for _, id in ipairs(plan.rewards) do
        local slot, value = ns.ITEMS[id].slot, plan.values[id]
        local own = slot == pick.slot
        if rewards[id] and HANDS[slot] and (own or not same) and (value > most or (own and not same)) then
            best, most, same = id, value, own
        end
    end
    return best
end

-- Let the picks compete with the rewards for their slots. One that is better than all that Honor can buy for its slot
-- counts as worn from now on, so what it beats is no gain any more and leaves the plan; not in the slot of the pinned
-- reward, and not one that makes the gear there is now worse, since it breaks a set's bonus (FRV-1105). Returns the list
-- for ns.MakePlan's picks, and beaten = { { id = a reward, pick = the entry that beats it } }
local function AddPicks(plan, state)
    -- have = { [unique] = the pick of those that exclude each other that the character has }
    local entries, beaten, unique, worn, have = {}, {}, {}, {}, {}
    if not state.picks then
        return entries, beaten
    end
    for _, item in ipairs(state.worn or {}) do
        worn[item.item] = item.value or 0
    end
    plan.only = {}
    if plan.trinket and (state.owned[plan.trinket] or (plan.trinketFirst and not plan.skip[plan.trinket])) then
        plan.keeps = true
        AddPick(plan, { slot = "trinket", value = KEPT })
    end
    for _, pick in ipairs(state.picks) do
        -- one that no weights value competes for no slot
        if not pick.effect then
            AddSlot(plan, pick.slot)
        end
        local entry = { id = pick.id, slot = pick.slot, value = pick.value, unique = pick.unique,
            progress = pick.progress, effect = pick.effect, unfit = pick.unfit }
        entry.state = pick.owned and "owned" or pick.progress.done and "done" or plan.skip[pick.id] and "skipped" or "get"
        entries[#entries + 1] = entry
        if worn[pick.id] and pick.unique then
            plan.only[pick.unique], have[pick.unique] = worn[pick.id], pick.id
        end
    end
    -- a pick in the bags is as good as one worn
    TakePicks(plan, state.owned, entries, function(entry)
        return entry.state == "owned" and not worn[entry.id] and not entry.effect
    end, function(entry)
        if entry.unique then
            plan.only[entry.unique], have[entry.unique] = entry.value, entry.id
        end
    end)
    local now = GearValue(plan, state.owned)
    for _, entry in ipairs(entries) do
        local weighed = entry.state == "get" and not entry.effect
        local gain = weighed and PickGain(plan, state.owned, entry, now) or 0
        entry.breaks, entry.gain = gain <= -LEAST_GAIN or nil, math_max(0, gain)
        entry.only = entry.unique and have[entry.unique] ~= entry.id and have[entry.unique] or nil
        if weighed and not HANDS[entry.slot] then
            local kept = entry.slot == "trinket" and plan.keeps
            entry.rivals = ns.PickRivals(state, entries, entry.slot, TWO_OF[entry.slot] and not kept and 2 or 1,
                kept and plan.trinket)
        end
    end
    local all = {}
    for _, id in ipairs(plan.rewards) do
        local blue = ns.BLUE_OF[id]
        all[id] = state.owned[id] or not (plan.skip[id] or (blue and plan.skip[blue] and not state.owned[blue])) or nil
    end
    local pinned = plan.pin and ns.ITEMS[plan.pin] and ns.ITEMS[plan.pin].slot
    pinned = HANDS[pinned] and HELD or pinned
    TakePicks(plan, all, entries, function(entry)
        return entry.state == "get" and not entry.effect and not entry.breaks and not (entry.unique and unique[entry.unique])
            and (HANDS[entry.slot] and HELD or entry.slot) ~= pinned
    end, function(entry, gear)
        if entry.unique then
            unique[entry.unique] = true
        end
        entry.wanted = true
        local reward = BeatenBy(plan, gear, all, entry)
        if reward and not state.owned[reward] then
            beaten[#beaten + 1] = { id = reward, pick = entry }
        end
    end)
    return entries, beaten
end

-- The picks in the order they are listed: the ones better than the rewards, then the others that are a gain (a few for
-- each slot, and the best of those that exclude each other), by their gain; the rest of the list are those owned, done and left out. Of those for Reals one is bought
-- at a time, the others come after it. Second: the picks to get that are not listed, each with why = ns.PickWhy
local function ListPicks(entries)
    table_sort(entries, function(a, b)
        if (a.wanted or false) ~= (b.wanted or false) then
            return a.wanted == true
        elseif a.gain ~= b.gain then
            return a.gain > b.gain
        end
        return a.id < b.id
    end)
    local list, others, count, unique, best, real = {}, {}, {}, {}, {}, nil
    for _, entry in ipairs(entries) do
        local get = entry.state == "get"
        local other = get and entry.unique and unique[entry.unique]
        if get and not entry.wanted and not other and not entry.effect then
            count[entry.slot] = (count[entry.slot] or 0) + 1
        end
        if not get or entry.wanted or (not other and entry.gain >= LEAST_GAIN and count[entry.slot] <= LISTED) then
            if get and entry.unique then
                unique[entry.unique] = entry.id
            end
            if get then
                best[entry.slot] = best[entry.slot] or entry.id
            end
            if get and entry.progress.source == "real" then
                entry.after, real = real, real or entry.id
            end
            list[#list + 1] = entry
        else
            entry.why = ns.PickWhy(entry, best[entry.slot], other)
            others[#others + 1] = entry
        end
    end
    return list, others
end

-- The bonus steps an option completes: { { set, pieces }, ... }, and whether one of them takes every piece of the option
local function NewBonuses(plan, have, option)
    local owned, steps, whole = {}, {}, nil
    for id in pairs(have.owned) do
        owned[id] = true
    end
    Take(owned, option.items)
    local old, new = GearOf(plan, have.owned).counts, GearOf(plan, owned).counts
    for _, set in ipairs(plan.sets) do
        for _, bonus in ipairs(ns.SETS[set].bonuses) do
            if (new[set] or 0) >= bonus.pieces and (old[set] or 0) < bonus.pieces then
                steps[#steps + 1] = { set = set, pieces = bonus.pieces }
                whole = whole or (new[set] == bonus.pieces and new[set] - (old[set] or 0) == #option.items) or nil
            end
        end
    end
    return steps, whole
end

-- The plan from a state:
--   class, faction; values = { [reward] = its worth, nil while not known }; bonus = { [spell] = a set bonus's worth }
--   worn = { { slot (as Data/Items.lua names it, "finger" for a ring), item, value }, ... }; owned = { [reward] = true }
--   seals = { [slot] = true } for a seal held; honor, honorCap, marks = { [mark item] = count }
--   money = in copper, nil while not known: enough for every price
--   rank = { level, total, weekLevel }, rankTotals, weekLeft, pace, weekHours (ns.RankHours); play (ns.PlayRates)
--   noEpics = the epic pieces made with a seal are no aim, but for one that is pinned;
--   prices; trinketFirst, trinketValue, pin = a reward, skip = { [reward or pick] = true }, dual = two weapons can be held
--   picks = { { id, slot, value, owned, unique = only one of these can be had, effect = as in Data/Picks.lua, unfit = it
--   is not for the ranged weapon worn, progress (ns.PickProgress) }, ... } (nil: the plan goes without them)
-- Returns { aim, steps, total = { hours, honor, gold, marks, gain }, picks, others, beaten }. picks = { {
-- id, slot, progress, state = "get", "owned", "done" (its quest is) or "skipped", gain = over the gear there is now,
-- wanted = it is better than the rewards of its slot, after = the pick that the Reals are saved for before it }, ... }
-- (ListPicks), rivals = what it is compared with (ns.PickRivals), others = the picks to get
-- that are not listed, the same with why (ns.PickWhy), beaten = { { id = a reward that left the plan, pick = the entry that is better }, ... }. The steps are in the order
-- to buy them. A step (the aim is one too): items = the rewards in the order to buy them (an epic one: its seal), gain,
-- price and missing = { honor, marks, gold = in copper (missing: nil for none) }, each = { { price, rank }, ... } = what
-- each item takes of them by itself (an epic one: its seal, an empty price for one held), rank = the one needed (0: none), wait
-- = hours until it, hours = until it is
-- bought from the step before (both nil: not in sight), earn = until it can be paid and games = { [battleground, or "any"]
-- = the games that takes }, forRank = the aim it is bought before waits for its rank (ns.WaitsForRank), at = from now, now = it can be bought then at once, aim = it is the aim, and why it
-- stands there: why = "pinned", "trinket", "cap", "before" (the aim waits) or nil, bonuses = { { set, pieces }, ... } that
-- it completes, whole = one of them takes every item of the step. play = what it goes by, state.play or its keep, and
-- Times(honor, marks, play) = the hours from now until each step is bought when the player has this much instead, false for
-- one that is not in sight
local function MakeOnce(state)
    local plan = Prepare(state)
    local picks, beaten = AddPicks(plan, state)
    local function Start(honor, marks)
        local have = { at = 0, honor = honor or 0, marks = {}, money = state.money or math_huge, owned = {}, seals = {} }
        for mark, count in pairs(marks or {}) do
            have.marks[mark] = count
        end
        for id in pairs(state.owned) do
            have.owned[id] = true
        end
        for slot in pairs(state.seals or {}) do
            have.seals[slot] = true
        end
        return have
    end
    local have = Start(state.honor, state.marks)
    local list, others = ListPicks(picks)
    local result = { play = plan.play, steps = {}, picks = list, others = others, beaten = {},
        total = { hours = 0, honor = 0, gold = 0, marks = {}, gain = 0 } }
    local total = result.total
    local function Step(option)
        local bonuses, whole = NewBonuses(plan, have, option)
        return { items = option.items, gain = option.gain, price = option.price, each = option.each, missing = option.missing,
            rank = option.rank, wait = option.wait, hours = option.hours, now = option.now, why = option.why,
            earn = option.earn, games = option.games, forRank = option.forRank,
            at = option.hours and have.at + option.hours, bonuses = bonuses, whole = whole }
    end
    while #result.steps < MAX_STEPS do
        local option, aim, before = Pick(plan, have)
        if not option then
            break
        end
        local step = Step(option)
        step.why = before or step.why
        step.aim = option == aim or nil
        if not result.aim then
            result.aim = option == aim and step or Step(aim)
        end
        result.steps[#result.steps + 1] = step
        total.hours = total.hours and option.hours and total.hours + option.hours
        total.honor, total.gold = total.honor + option.price.honor, total.gold + option.price.gold
        for mark, count in pairs(option.price.marks) do
            total.marks[mark] = (total.marks[mark] or 0) + count
        end
        total.gain = total.gain + option.gain
        have = After(plan, have, option)
    end
    for _, entry in ipairs(beaten) do
        -- one that is still a gain (the other hand's) has not left the plan
        if not have.owned[entry.id] then
            result.beaten[#result.beaten + 1] = entry
        end
    end
    function result.Times(honor, marks, play)
        -- exact: parts of games too, so that a mark more or less is not a whole game
        local exact, times = setmetatable({ exact = true, play = play or plan.play }, { __index = plan }), {}
        local now = Start(honor, marks)
        for i, step in ipairs(result.steps) do
            local option = CostOf(exact, now, step.items, step.forRank)
            times[i] = option.hours and now.at + option.hours or false
            now = After(exact, now, option)
        end
        return times
    end
    return result
end

-- Whether no step comes later by these times than by those (Times)
function ns.NoneLater(times, than)
    for i, at in ipairs(times) do
        if at and than[i] and at > than[i] + 0.001 then
            return false
        end
    end
    return true
end

-- The plan with the marks handed in for Honor (state.play, ns.PlayRates), unless a step came later by that than with
-- all marks kept: then the plan that keeps them
function ns.MakePlan(state)
    local plan, keep = MakeOnce(state), state.play.keep
    if keep and not ns.NoneLater(plan.Times(state.honor, state.marks), plan.Times(state.honor, state.marks, keep)) then
        state.play = keep
        plan = MakeOnce(state)
    end
    return plan
end
