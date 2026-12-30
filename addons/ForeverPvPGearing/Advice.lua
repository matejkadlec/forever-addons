local _, ns = ...

-- What the plan means for the player (FRV-681, FRV-682, FRV-687), pure logic without game calls (tested in
-- tests/foreverpvpgearing/line_test.lua and core_test.lua): the status bar's numbers and warnings, a set's progress,
-- what a step's several pieces are together, the line that says what to do for a step ("3,350 Honor and 6 Arathi Basin
-- marks to go, ..."), where its offers are sold, what an item's tooltip says of its vendor (FRV-775) and of its place in the plan, what the tracker shows, and
-- which alerts are due. Window.lua, Tracker.lua, Alerts.lua, Vendor.lua, Tooltip.lua and /fpg plan show them.

local ipairs = ipairs
local next = next
local pairs = pairs
local tostring = tostring
local type = type
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

--------------------------------------------------------------------------------
-- The status bar
--------------------------------------------------------------------------------

-- What the status bar shows of a character: { honor, honorCap, honorFull = nearly at the cap (the setting
-- honorWarning), marks = { { item, battleground, count, held = with the bank, full = nearly at the most one can carry
-- (marksWarning) }, ... }, real = { amount, cap, full } of the Tarnished Undermine Reals (nil: not read yet), rank (as
-- saved; nil: the game does not tell) }. count leaves the bank out while the setting countBank is off; settings: nil for
-- the defaults
function ns.StatusOf(char, settings)
    settings = settings or ns.DEFAULTS
    local all, reading = ns.GameReading(char), ns.GameReading(char, not settings.countBank)
    local warning = settings.honorWarning / 100
    local status = { honor = reading.honor, honorCap = reading.honorCap, marks = {}, rank = char.rank }
    local real = char.real
    if real and real.amount then
        status.real = { amount = real.amount, cap = real.cap,
            full = (real.cap or 0) > 0 and real.amount >= warning * real.cap }
    end
    status.honorFull = reading.honor ~= nil and (reading.honorCap or 0) > 0
        and reading.honor >= warning * reading.honorCap
    for i, mark in ipairs(ns.MARKS) do
        local held = all.marks[mark.item]
        status.marks[i] = { item = mark.item, battleground = mark.battleground, count = reading.marks[mark.item],
            held = held, full = held >= settings.marksWarning }
    end
    return status
end

-- Which piece of its set an item is once it is bought, and how many the set has: the pieces held (ns.HeldItems) and
-- those of the steps before it count, a blue piece made epic no longer. nil for an item of no set
function ns.SetPiece(id, held, steps)
    local set = ns.ITEMS[id].set
    if not set then
        return nil
    end
    local have, count = {}, 0
    for item in pairs(held) do
        have[item] = true
    end
    for _, step in ipairs(steps) do
        for _, item in ipairs(step.items) do
            have[item] = true
            if ns.BLUE_OF[item] then
                have[ns.BLUE_OF[item]] = nil
            end
        end
    end
    have[id] = true
    for _, piece in ipairs(ns.SETS[set].pieces) do
        count = count + (have[piece] and 1 or 0)
    end
    return count, #ns.SETS[set].pieces
end

-- What the items of a step are together, a key of ns.L.GROUPS: "seal" for a blue piece with the seal that makes it epic,
-- "pair" or "three" for others; nil for a single one
function ns.GroupOf(step)
    local items = step.items
    if #items < 2 then
        return nil
    end
    return ns.BLUE_OF[items[2]] == items[1] and "seal" or #items == 2 and "pair" or "three"
end

-- The heading of the aim, with the reason for its several pieces: "Your aim (both for the set bonus)"
function ns.AimHeader(step)
    local L, group = ns.L, ns.GroupOf(step)
    if not group or group == "seal" then
        return L.WINDOW_AIM
    end
    return step.whole and L.WINDOW_AIM_BONUS[group] or L.WINDOW_AIM_BETTER
end

-- Whose numbers the bars of a step of several items are, "For both pieces", and that these need not be bought at once, nil
-- when there is something to pay for only one of them. nil for a single item
function ns.GroupTexts(step)
    local L, group, paid = ns.L, ns.GroupOf(step), 0
    if not group then
        return nil
    end
    for _, part in ipairs(step.each) do
        paid = paid + (ns.PriceText(part.price) ~= "" and 1 or 0)
    end
    return string_format(L.WINDOW_FOR, L.GROUPS[group]), paid > 1 and L.WINDOW_ONE_AT_A_TIME or nil
end

-- What a step needs against what is there now, for its bars: { { kind = "honor", "mark" or "rank" (ns.BAR_COLORS), name,
-- have, need }, ... }
function ns.StepNeeds(step, status)
    local L, needs = ns.L, {}
    if step.price.honor > 0 then
        needs[1] = { kind = "honor", name = L.WINDOW_NEEDS_HONOR, have = status.honor or 0, need = step.price.honor }
    end
    for _, mark in ipairs(status.marks) do
        local need = step.price.marks[mark.item]
        if need then
            needs[#needs + 1] = { kind = "mark", name = string_format(L.WINDOW_NEEDS_MARKS,
                L.BATTLEGROUNDS[mark.battleground]), have = mark.count, need = need }
        end
    end
    if step.rank > 0 then
        needs[#needs + 1] = { kind = "rank", name = L.WINDOW_NEEDS_RANK, have = status.rank and status.rank.level or 0,
            need = step.rank }
    end
    return needs
end

--------------------------------------------------------------------------------
-- What to do for a step
--------------------------------------------------------------------------------

-- The line's context (Planner.lua, ns.LineContext): play (ns.PlayRates), rank, rankTotals, weekHours, weekLeft, pace,
-- paceEstimate, faction, week (ns.OpenWeek), name = a function that gives an item's name or link, and todo = one that
-- colors what is still missing (ns.ToDo in the chat, nil in the frames)

-- "a", "a and b", "a, b and c"
local function Join(parts)
    if #parts < 2 then
        return parts[1] or ""
    end
    return string_format(ns.L.LINE_AND, table_concat(parts, ", ", 1, #parts - 1), parts[#parts])
end

-- "3,350 Honor and 6 Arathi Basin marks", "1g 50s", nil when nothing is missing
function ns.MissingText(missing)
    local L, parts = ns.L, {}
    if missing.honor > 0 then
        parts[1] = string_format(L.PRICE_HONOR, ns.Thousands(math_ceil(missing.honor)))
    end
    for _, mark in ipairs(ns.MARKS) do
        local count = missing.marks[mark.item]
        if count then
            parts[#parts + 1] = string_format(count == 1 and L.LINE_MARK or L.PRICE_MARKS, count,
                L.BATTLEGROUNDS[mark.battleground])
        end
    end
    if missing.gold then
        parts[#parts + 1] = ns.PriceText({ gold = missing.gold })
    end
    return #parts > 0 and Join(parts) or nil
end

-- The chat's words for Honor, marks ({ [item] = how many }) and Rank Points, those above 0, each a part of its own: "843
-- Honor Points", "10 Arathi Basin Marks", "25 Rank Points". The frames have the shorter ones of ns.MissingText
function ns.ChatParts(honor, marks, rank)
    local L, parts = ns.L, {}
    if (honor or 0) > 0 then
        parts[1] = string_format(L.CHAT_HONOR, ns.Thousands(honor))
    end
    for _, mark in ipairs(ns.MARKS) do
        local count = marks and marks[mark.item] or 0
        if count > 0 then
            parts[#parts + 1] = string_format(count == 1 and L.CHAT_MARK or L.CHAT_MARKS, count,
                L.BATTLEGROUNDS[mark.battleground])
        end
    end
    if (rank or 0) > 0 then
        parts[#parts + 1] = string_format(L.TO_GO_POINTS, ns.Thousands(rank))
    end
    return parts
end

-- "25 min", "1 h 10 min", "12 h": to five minutes, from ten hours on to the hour
function ns.TimeText(hours)
    local L, minutes = ns.L, math_max(5, math_floor(hours * 12 + 0.5) * 5)
    if minutes < 60 then
        return string_format(L.MINUTES, minutes)
    elseif hours >= 10 or minutes % 60 == 0 then
        return string_format(L.LINE_HOURS, math_floor(hours + 0.5))
    end
    return string_format(L.LINE_HOURS_MINUTES, math_floor(minutes / 60), minutes % 60)
end

-- "4 Arathi Basin games", "4 Arathi Basin and 1 Warsong Gulch games": whole games, each begun one counted. Those of any
-- battleground: "4 Arathi Basin and 9 other games", "9 games"
local function GamesText(games)
    local L, parts, total = ns.L, {}, 0
    for _, mark in ipairs(ns.MARKS) do
        local count = math_ceil((games[mark.battleground] or 0) - 0.0001)
        if count > 0 then
            total = total + count
            parts[#parts + 1] = string_format(L.LINE_GAMES_OF, count, L.BATTLEGROUNDS[mark.battleground])
        end
    end
    local any = math_ceil((games.any or 0) - 0.0001)
    if any > 0 then
        total = total + any
        parts[#parts + 1] = #parts > 0 and string_format(L.LINE_GAMES_OF, any, L.LINE_GAMES_OTHER) or tostring(any)
    end
    return string_format(total == 1 and L.LINE_GAME or L.LINE_GAMES, Join(parts))
end

-- Whether battlegrounds bring something a step still needs: its Honor or marks, not its gold
local function NeedsGames(step)
    return step.missing.honor > 0 or next(step.missing.marks) ~= nil
end

-- What a way (an entry of ns.PlayRates) pays an hour by the player's own games: "1,530", with the marks handed in or by
-- fewer than three games to five Honor, since those are no exact numbers: "1,585"
local function PaysText(one, pays)
    pays = pays or ns.WayPays(one)
    return ns.Thousands((one.gain or one.estimate) and math_floor(pays / 5 + 0.5) * 5 or pays)
end

-- Whether fewer than three games of its own tell what a way pays; those at the Honor cap do not
local function IsEstimate(one)
    return one.estimate or (one.own and one.own.games or ns.RATE_KNOWN) < ns.RATE_KNOWN
end

-- How to get Honor fastest for a step (nil: no aim is left), the sentence of the Plan tab, the Battlegrounds tab and /fpg
-- plan: "Fastest Honor for you: Warsong Gulch, and hand in every 3 marks (about 1,585 an hour)". For a step that waits for
-- its rank it is the best way with Rank Points. nil while no battleground is known, or none with Rank Points. Also given:
-- whether it says to hand in marks. play: ns.PlayRates
function ns.FastestText(play, step)
    local L, way = ns.L, ns.PlayFor(play, step)
    local one = play[way]
    if way == "any" or not one then
        return nil, false
    end
    local name = L.BATTLEGROUNDS[way]
    if way == "all" then
        name = string_format(L.FASTEST_ALL, ns.TURN_IN_MARKS)
    elseif one.gain then
        name = string_format(L.FASTEST_MARKS, name, ns.TURN_IN_MARKS)
    end
    return string_format(way ~= play.best and L.FASTEST_RANK or play.own > 1 and L.FASTEST or L.FASTEST_ONLY, name,
        PaysText(one)) .. (IsEstimate(one) and L.ADVICE_ESTIMATE or ""), one.gain ~= nil
end

-- "Handing in marks brings no Rank Points", for a step that waits for its rank beside a text that says to hand some in
-- (handing) or marks to hand in now (offers: ns.MarkOffers); nil otherwise
function ns.NoRankNote(step, offers, handing)
    return ns.WaitsForRank(step) and (handing or offers and #offers > 0) and ns.L.FASTEST_NO_RANK or nil
end

-- The line below what to do for the step to work for (nil: none): how to get its Honor fastest once it lacks no marks, and
-- the note above. offers: ns.MarkOffers. nil: nothing to say
function ns.FastestLine(play, step, offers)
    local text, handing
    if step and step.missing.honor > 0 and not next(step.missing.marks) then
        text, handing = ns.FastestText(play, step)
    end
    local note = ns.NoRankNote(step, offers, handing)
    return text and note and text .. ". " .. note or text or note
end

-- The ways to play for Honor compared, the best first, as lines of a tooltip; {} while fewer than two battlegrounds are
-- known. By the player's own games, so one with few of them can be above the one the plan goes by
function ns.WaysTip(play)
    local L, ways, lines, few = ns.L, {}, {}, false
    if not play or play.own < 2 then
        return lines
    end
    for place, mark in ipairs(ns.MARKS) do
        local one = play[mark.battleground]
        if one.own and one.own.games > 0 then
            ways[#ways + 1] = { place = place, one = one, pays = ns.WayPays(one), name = L.BATTLEGROUNDS[mark.battleground] }
        end
    end
    if play.all then
        ways[#ways + 1] = { place = 0, one = play.all, pays = ns.WayPays(play.all),
            name = string_format(L.WAYS_ALL, ns.TURN_IN_MARKS) }
    end
    table_sort(ways, function(a, b)
        if a.pays ~= b.pays then
            return a.pays > b.pays
        end
        return a.place < b.place
    end)
    lines[1] = L.WAYS_HEADER
    for _, way in ipairs(ways) do
        local one, estimate = way.one, IsEstimate(way.one)
        few = few or estimate
        local function About(pays)
            local text = PaysText(one, pays)
            return estimate and string_format(L.WAYS_ABOUT, text) or text
        end
        local own = one.own
        lines[#lines + 1] = own and one.gain and string_format(L.WAYS_KEPT, way.name, About(way.pays),
            About(own.honor / own.hours)) or string_format(L.WAYS_LINE, way.name, About(way.pays))
    end
    if few then
        lines[#lines + 1] = string_format(L.WAYS_FEW, ns.RATE_KNOWN)
    end
    return lines
end

-- What is missing to pay for a step and how long that takes, nil when nothing is. "Pays you best" only when more than one
-- battleground is known by its own games, and what it pays an hour only by at least three: the time counts more than those
local function PayText(step, context)
    local L, missing, play = ns.L, ns.MissingText(step.missing), context.play
    if not missing then
        return nil
    end
    missing = (context.todo or ns.Plain)(missing)
    if not NeedsGames(step) then
        return string_format(L.SHORT_TO_GO, missing)
    end
    if not next(step.missing.marks) then
        local way, time = ns.PlayFor(play, step), ns.TimeText(step.earn)
        -- the one that pays best gives no Rank Points, and the step waits for its rank
        local passed = way ~= play.best
        if way == "any" then
            return passed and string_format(L.LINE_HONOR_RANK_ANY, missing, L.BATTLEGROUNDS[play.best], time)
                or string_format(L.LINE_HONOR_ANY, missing, time)
        end
        local best = play[way]
        local pays, marks = PaysText(best), best.gain and L.LINE_WITH_MARKS or ""
        local text
        if way == "all" then
            text = string_format(L.LINE_HONOR_ALL, missing, ns.TURN_IN_MARKS, pays, time)
        elseif play.own > 1 then
            text = string_format(passed and L.LINE_HONOR_RANK or L.LINE_HONOR, missing, L.BATTLEGROUNDS[way], pays,
                marks, time)
        else
            text = string_format(L.LINE_HONOR_ONLY, missing, pays, L.BATTLEGROUNDS[way], marks, time)
        end
        return text .. (best.estimate and L.LINE_ESTIMATE or "")
            .. ns.WeekSuffix(context.week, best.games or { [way] = true }, way ~= "all")
    end
    local estimate = false
    for battleground in pairs(step.games) do
        estimate = estimate or play[battleground].estimate
    end
    return string_format(estimate and L.LINE_MARKS_ESTIMATE or L.LINE_MARKS, missing, GamesText(step.games),
        ns.TimeText(step.earn)) .. ns.WeekSuffix(context.week, step.games)
end

-- The whole weeks until something that many hours of battlegrounds ahead: 0 before the weekly reset, nil when never
function ns.WeeksAhead(hours, context)
    if not hours then
        return nil
    end
    local weeks = hours / context.weekHours
    return weeks < context.weekLeft - 0.001 and 0 or math_max(1, math_floor(weeks + 0.5))
end

-- When a rank is reached at the player's pace: "this week", "about 2 weeks", "not in sight"
local function WeeksText(step, context)
    local L, weeks = ns.L, ns.WeeksAhead(step.wait, context)
    if not weeks then
        return L.PLAN_RANK_NEVER
    end
    local text = weeks == 0 and L.LINE_THIS_WEEK or string_format(weeks == 1 and L.LINE_WEEK or L.LINE_WEEKS, weeks)
    return context.paceEstimate and text .. L.LINE_ESTIMATE or text
end

-- "needs Rank 9. You are Rank 7 with 1,240 Rank Points to go; ...", nil while the rank does not keep the step waiting
local function RankText(step, context)
    local L, rank, todo = ns.L, context.rank, context.todo or ns.Plain
    if step.rank == 0 or step.wait == 0 then
        return nil
    end
    local needed = todo(string_format(L.TO_GO_RANK, step.rank))
    if not rank then
        return string_format(L.LINE_RANK_UNKNOWN, needed)
    end
    local points = math_max(0, (context.rankTotals[step.rank] or rank.total) - rank.total)
    local cap = rank.weekLevel and string_format(L.LINE_RANK_CAP, rank.weekLevel) or ""
    return string_format(L.LINE_RANK, needed, rank.level, todo(string_format(L.TO_GO_POINTS, ns.Thousands(points))), cap,
        WeeksText(step, context))
end

-- The epic piece a step makes of a blue one the player already has, nil for any other step
local function SealStep(step)
    return #step.items == 1 and ns.BLUE_OF[step.items[1]] and step.items[1] or nil
end

-- "[boots] + [gauntlets]", an epic armor piece with its seal; name gives an item's name or link
function ns.ItemsText(step, name)
    local parts = {}
    for i, id in ipairs(step.items) do
        parts[i] = ns.BLUE_OF[id] and string_format(ns.L.PLAN_SEAL, name(id)) or name(id)
    end
    return table_concat(parts, " + ")
end

-- The step to work for now: the aim, or its own blue piece while the plan buys that first (the aim is then the seal, which
-- waits for its rank). nil without an aim
function ns.StepToDo(plan)
    local aim, first = plan.aim, plan.steps and plan.steps[1]
    local made = aim and SealStep(aim)
    if made and first and #first.items == 1 and first.items[1] == ns.BLUE_OF[made] then
        return first
    end
    return aim
end

-- The items a vendor sells for a step: an epic armor piece is its slot's seal, none for a seal already held (held: as
-- ns.HeldItems gives them)
function ns.OffersOf(step, held)
    local offers = {}
    for _, id in ipairs(step.items) do
        local seal = ns.BLUE_OF[id] and ns.SEALS[ns.ITEMS[id].slot].item
        if not seal then
            offers[#offers + 1] = id
        elseif (held[seal] or 0) == 0 then
            offers[#offers + 1] = seal
        end
    end
    return offers
end

-- Whether nothing is left to buy for a step: epic pieces whose blue ones and seals are held already
local function IsFree(step)
    for _, id in ipairs(step.items) do
        if not ns.BLUE_OF[id] then
            return false
        end
    end
    return step.price.honor == 0 and not next(step.price.marks) and step.price.gold == 0
end

-- The vendor that sells a step, and its NPC ID (one step's items are all one vendor's); nil when nothing of it is left to
-- buy
function ns.StepVendor(step, faction)
    if IsFree(step) then
        return nil
    end
    local id = step.items[1]
    return ns.VendorOf(ns.BLUE_OF[id] and "seal" or ns.KindOf(id), faction)
end

-- "Captain Dirgehammer, Champion's Hall, Stormwind (75.9, 66.9)", for a vendor or one of ns.QUEST_GIVERS
function ns.VendorPlace(vendor)
    local L = ns.L
    return string_format(vendor.unverified and L.PLACE_UNVERIFIED or L.PLACE, vendor.name,
        L.PLACES[vendor.place or vendor.map] or "?", vendor.x, vendor.y)
end

-- Where a PvP item is sold and for what, as the lines of its tooltip: "Sold by: Captain Dirgehammer", "Champion's Hall,
-- Stormwind", "10 WSG Marks + 7,500 Honor". nil for an item no vendor sells for Honor or marks, an epic armor piece (the
-- blue one and its seal) among them. faction: the player's, for a seal; a reward has the vendor of its own faction
function ns.SoldByLines(id, faction, prices)
    local L, item = ns.L, ns.ITEMS[id]
    local kind = ns.KindOf(id)
    if not kind then
        return nil
    end
    local vendor = ns.VendorOf(kind, item and item.faction or faction)
    if not vendor then
        return nil
    end
    return { string_format(L.TIP_SOLD_BY, vendor.name), L.PLACES[vendor.map] or "?",
        ns.ShortPriceText(ns.PriceOf(prices, id)) }
end

-- "Use your [seal] on your [boots]" for each piece of a step of which nothing is left to buy, nil for any other step; name
-- gives an item's name or link
function ns.UseSealText(step, name)
    if not IsFree(step) then
        return nil
    end
    local parts = {}
    for i, id in ipairs(step.items) do
        parts[i] = string_format(ns.L.LINE_SEAL_USE, name(ns.SEALS[ns.ITEMS[id].slot].item), name(ns.BLUE_OF[id]))
    end
    return table_concat(parts, ". ")
end

-- What to do for a step, one line
function ns.StepLine(step, context)
    local L, name = ns.L, context.name
    local use = ns.UseSealText(step, name)
    if use then
        return use
    end
    local vendor = ns.StepVendor(step, context.faction)
    local place = vendor and ": " .. ns.VendorPlace(vendor) or ""
    local made, subject = SealStep(step), nil
    if made then
        local seal, blue = name(ns.SEALS[ns.ITEMS[made].slot].item), name(ns.BLUE_OF[made])
        if step.now then
            return string_format(L.LINE_SEAL_BUY, seal, ns.PriceText(step.price), blue) .. place
        end
        subject = string_format(L.LINE_SEAL_FOR, seal, blue)
    else
        subject = ns.ItemsText(step, name)
        if step.now then
            return string_format(#step.items > 1 and L.LINE_NOW_SEVERAL or L.LINE_NOW, subject) .. place
        end
    end
    local pay, rank = PayText(step, context), RankText(step, context)
    if pay and rank then
        return string_format(L.LINE_BOTH, subject, pay, rank)
    elseif pay then
        return string_format(L.LINE_PAY, subject, pay)
    end
    return string_format(L.LINE_ONLY_RANK, subject, rank or "")
end

-- A step that waits for nothing: "you can buy it now"
local function NowText(step)
    local L = ns.L
    if IsFree(step) then
        return #step.items > 1 and L.SHORT_SEALS or L.SHORT_SEAL
    end
    return #step.items > 1 and L.SHORT_NOW_SEVERAL or L.SHORT_NOW
end

-- The line's short form, for the tracker: "you can buy it now", "about 4 Arathi Basin games", "needs Rank 9", or the
-- games and the rank; gold that is missing is named beside the games. Without context.play (the Characters tab) it is what
-- is missing, not the games that takes
function ns.ShortLine(step, context)
    local L, parts = ns.L, {}
    if step.now then
        return NowText(step)
    end
    local missing = ns.MissingText(step.missing)
    if missing and context.play and NeedsGames(step) then
        parts[1] = string_format(L.SHORT_GAMES, GamesText(step.games))
        missing = step.missing.gold and ns.PriceText({ gold = step.missing.gold })
    end
    if missing then
        parts[#parts + 1] = string_format(L.SHORT_TO_GO, missing)
    end
    if step.rank > 0 and step.wait ~= 0 then
        parts[#parts + 1] = string_format(L.SHORT_RANK, step.rank)
    end
    return table_concat(parts, ", ")
end

-- What the tracker shows of the step to work for (ns.StepToDo): { item, name, needs = the bars of ns.StepNeeds but the
-- rank's, line, state = "now" for one that can be bought, "full" for Honor nearly at its cap }. nil without an aim, or
-- while the game tells no rank
function ns.TrackerView(plan, status, context)
    local aim = ns.StepToDo(plan)
    if not aim or not status.rank then
        return nil
    end
    local view = { item = aim.items[1], name = ns.ItemsText(aim, context.name), needs = {},
        line = ns.ShortLine(aim, context), state = aim.now and "now" or status.honorFull and "full" or nil }
    for _, need in ipairs(ns.StepNeeds(aim, status)) do
        if need.kind ~= "rank" then
            view.needs[#view.needs + 1] = need
        end
    end
    return view
end

-- An item's place in the plan, the line of its tooltip: "PvP Gearing: step 3 of your plan, 3,350 Honor and 6 Arathi Basin
-- marks to go", or "your aim"; "... to go for both pieces" when the step has several. A later step's numbers are what is
-- to go once the steps before it are bought. nil for an item that is held or not in the plan; a seal stands for the epic
-- piece it makes. A reward in the bank is owned either way, a seal there only while the setting countBank is on, as in the plan; settings: nil for the defaults
function ns.PlanTipLine(id, plan, char, settings)
    settings = settings or ns.DEFAULTS
    local L, held = ns.L, ns.HeldItems(char, not settings.countBank)
    if (held[id] or 0) > 0 or ns.OwnedRewards(char)[id] then
        return nil
    end
    local function Has(step)
        for _, items in ipairs({ step.items, ns.OffersOf(step, held) }) do
            for _, item in ipairs(items) do
                if item == id then
                    return true
                end
            end
        end
        return false
    end
    local found, first = plan.aim and Has(plan.aim) and plan.aim or nil, true
    local parts = { L.TIP_AIM }
    if not found then
        for i, step in ipairs(plan.steps) do
            if Has(step) then
                found, first, parts[1] = step, i == 1, string_format(L.TIP_STEP, i)
                break
            end
        end
    end
    if not found then
        return nil
    end
    local missing = ns.MissingText(found.missing)
    if found.now and first then
        parts[2] = NowText(found)
    elseif missing then
        local group = ns.GroupOf(found)
        parts[2] = string_format(L.SHORT_TO_GO, missing)
        parts[2] = group and string_format(L.TIP_FOR, parts[2], L.GROUPS[group]) or parts[2]
    end
    if found.rank > (char.rank and char.rank.level or 0) then
        parts[#parts + 1] = string_format(L.SHORT_RANK, found.rank)
    end
    return string_format(L.TIP_PLAN, table_concat(parts, ", "))
end

-- What is left for a step after a battleground, for the chat: "2,912 Honor Points to go for Premier Chainmail Pauldrons",
-- what is missing in its color (ns.ToDo). A rank counts once nothing else is missing
function ns.ToGoText(step, context)
    local L, subject, rank = ns.L, ns.ItemsText(step, context.name), context.rank
    if step.now then
        return ns.UseSealText(step, context.name) or string_format(L.TO_GO_NOW, subject)
    end
    local parts = ns.ChatParts(math_ceil(step.missing.honor), step.missing.marks)
    if step.missing.gold then
        parts[#parts + 1] = ns.PriceText({ gold = step.missing.gold })
    end
    if #parts == 0 then
        parts[1] = rank and string_format(L.TO_GO_POINTS, ns.Thousands(math_max(0, (context.rankTotals[step.rank]
            or rank.total) - rank.total))) or string_format(L.TO_GO_RANK, step.rank)
    end
    for i, part in ipairs(parts) do
        parts[i] = ns.ToDo(part)
    end
    return string_format(L.TO_GO, Join(parts), subject)
end

--------------------------------------------------------------------------------
-- Alerts
--------------------------------------------------------------------------------

-- The alerts' names in /fpg alerts and on the settings page, with their saved setting. text and sound go with aim
ns.ALERTS = {
    { name = "aim", key = "alertAim" },
    { name = "text", key = "alertText", of = "alertAim" },
    { name = "sound", key = "alertSound", of = "alertAim" },
    { name = "game", key = "alertGame" },
    { name = "honor", key = "alertHonor" },
    { name = "marks", key = "alertMarks" },
    { name = "rank", key = "alertRank" },
    { name = "weekly", key = "alertWeekly" },
    { name = "vendor", key = "highlightAim" }
}

-- A step's name for what was told about it
function ns.StepKey(step)
    return table_concat(step.items, ",")
end

-- The alerts due now, in the order to tell them: { { kind = "aim", "honor", "real", "marks", "rank" or "weekly", step
-- (aim: the aim, or its blue piece bought first, ns.StepToDo; honor: what to buy now, nil for nothing), pick (real: what to buy for them), mark (marks: an entry of
-- status.marks), week (weekly: ns.OpenWeek) }, ... }. status: ns.StatusOf with week = ns.OpenWeek, plan: ns.MakePlan,
-- settings: an alert that is off is not due and not taken as told. told is saved per character ({ aims = { [step] = true }, weekCap = the week's
-- Rank Point cap told }), session is this login's: { honor = { [step] = true }, marks = { [mark] = true }, real = the
-- pick told for the Reals, week = an open week was told }. What is returned is told from then on
function ns.DueAlerts(status, plan, settings, told, session)
    local due = {}
    local aim, first = ns.StepToDo(plan), plan.steps[1]
    session.honor, session.marks = session.honor or {}, session.marks or {}
    told.aims = type(told.aims) == "table" and told.aims or {}
    if settings.alertAim and aim and aim.now and not told.aims[ns.StepKey(aim)] then
        told.aims[ns.StepKey(aim)] = true
        -- the Honor warning would name the same purchase once more
        session.honor[ns.StepKey(aim)] = true
        due[1] = { kind = "aim", step = aim }
    end
    if settings.alertHonor and status.honorFull then
        local buy = first and first.now and first or nil
        local key = buy and ns.StepKey(buy) or "nothing"
        if not session.honor[key] then
            session.honor[key] = true
            due[#due + 1] = { kind = "honor", step = buy }
        end
    end
    local pick = settings.alertHonor and status.real and status.real.full and ns.RealPick(plan.picks)
    if pick and session.real ~= pick.id then
        session.real = pick.id
        due[#due + 1] = { kind = "real", pick = pick }
    end
    for _, mark in ipairs(settings.alertMarks and status.marks or {}) do
        if mark.full and not session.marks[mark.item] then
            session.marks[mark.item] = true
            due[#due + 1] = { kind = "marks", mark = mark }
        end
    end
    local rank = status.rank
    if settings.alertRank and rank and (rank.weekCap or 0) > 0 and rank.total >= rank.weekCap and told.weekCap ~= rank.weekCap then
        told.weekCap = rank.weekCap
        due[#due + 1] = { kind = "rank" }
    end
    local week = settings.alertWeekly and status.week
    -- once a login
    if week and not session.week then
        session.week = true
        due[#due + 1] = { kind = "weekly", week = week }
    end
    return due
end
