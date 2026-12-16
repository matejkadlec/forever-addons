local _, ns = ...

local L = ns.L

-- Whether the queue's products fit into your bags (FRV-653), without game calls (Bags.lua reads the client,
-- tests/forevercraftqueue/space_test.lua runs it outside): the queue is played through craft by craft, with the slots
-- each craft frees and takes, up to the tightest moment. When that moment lacks room, it looks for what you can do
-- about it: stack items, move stacks of reagents to the Reagent Bag, or both.
--
-- What the play assumes of the game (docs/forever-api-notes.md says what is seen in game):
--   * a craft takes its materials from the first stack in bag order: the backpack, your bags, the Reagent Bag, the bank
--   * a product tops up its open stacks first; a new stack goes to a special bag that takes it (a reagent to the
--     Reagent Bag), else to a normal bag
--   * a product's slot must be free before the craft takes its materials, so a slot a craft frees counts from the next one
--
-- The bags come in as
--   { free = free slots of the normal bags, stacks = { { itemID, count }, ... } their stacks in bag order,
--     special = { { free, reagent (true for the Reagent Bag), accepts(itemID), stacks }, ... } }
-- and the game's facts as functions: countOf(itemID) (units crafting can use, the bank's too where the game takes them),
-- maxStack(itemID) (nil: not known yet), productOf(recipeID) -> itemID, count (nil: makes no item),
-- cooldownOf(recipeID, skillLine) (nil: ready).

local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local next = next
local pairs = pairs
local string_format = string.format
local table_remove = table.remove
local table_sort = table.sort

-- Crafts played in one check before the search for a pair of items ends, and again for the moves by room: a check stays
-- short with full bags and a long queue, for which it may name more items than needed or miss a way
local MAX_WORK = 6000
-- What a play costs besides its crafts
local PLAY_WORK = 5
-- Free slots of a Reagent Bag without end
local NO_LIMIT = 10000
-- What a move that takes no slot of the Reagent Bag counts as
local SMALL = 0.01

--------------------------------------------------------------------------------
-- The crafts ahead
--------------------------------------------------------------------------------

-- The batches the queue makes with the materials at hand, in the order Process queue crafts them: { row, casts }. Products
-- count as materials of the rows after them; a row on cooldown or out of materials is passed over
local function Batches(queue, game)
    local units, left, batches = {}, {}, {}
    local function CountOf(itemID)
        if not units[itemID] then
            units[itemID] = game.countOf(itemID) or 0
        end
        return units[itemID]
    end
    for index, row in ipairs(queue) do
        left[index] = not (game.cooldownOf and game.cooldownOf(row.recipeID, row.skillLine)) and row.count or 0
    end
    while true do
        local batch
        for index, row in ipairs(queue) do
            local casts = left[index] > 0 and math_min(left[index], ns.Craftable(row, CountOf)) or 0
            if casts >= 1 then
                left[index] = left[index] - casts
                batch = { row = row, casts = casts }
                break
            end
        end
        if not batch then
            return batches
        end
        for _, reagent in ipairs(batch.row.reagents) do
            units[reagent.itemID] = CountOf(reagent.itemID) - reagent.need * batch.casts
        end
        local product, count = game.productOf(batch.row.recipeID)
        if product then
            batch.product, batch.count = product, count
            units[product] = CountOf(product) + count * batch.casts
        end
        batches[#batches + 1] = batch
    end
end

--------------------------------------------------------------------------------
-- Playing the crafts through
--------------------------------------------------------------------------------

-- Units of a list of stacks
local function Sum(stacks)
    local sum = 0
    for _, count in ipairs(stacks) do
        sum = sum + count
    end
    return sum
end

-- Top up open stacks; returns the units left over
local function Fill(stacks, max, count)
    if max > 1 then
        for index = 1, #stacks do
            if count <= 0 then
                break
            end
            local add = math_min(max - stacks[index], count)
            if add > 0 then
                stacks[index] = stacks[index] + add
                count = count - add
            end
        end
    end
    return count
end

-- A copy of a list of counts
local function Copy(stacks)
    local copy = {}
    if stacks then
        for index = 1, #stacks do
            copy[index] = stacks[index]
        end
    end
    return copy
end

-- An item's stacks in this play (copied from the bags when it first comes up)
local function ItemOf(ctx, state, itemID)
    local item = state.items[itemID]
    if not item then
        item = { max = ctx.max[itemID], normal = Copy(ctx.normal[itemID]), special = {} }
        for index, bag in ipairs(ctx.special) do
            item.special[index] = Copy(bag.items[itemID])
        end
        state.items[itemID] = item
    end
    return item
end

-- The units open stacks still take
local function RoomIn(stacks, max)
    return max > 1 and #stacks * max - Sum(stacks) or 0
end

-- The new slots of the normal bags that count units of an item need now
local function NeedSlots(ctx, state, itemID, count)
    local item = ItemOf(ctx, state, itemID)
    local max = item.max
    count = count - RoomIn(item.normal, max)
    for index, bag in ipairs(ctx.special) do
        count = count - RoomIn(item.special[index], max)
        if bag.accepts(itemID) then
            count = count - state.special[index] * max
        end
    end
    return count > 0 and math_ceil(count / max) or 0
end

-- Put units into special bag index: its open stacks, then new ones while it has free slots; returns the units left over
local function PutSpecial(state, item, index, count)
    while count > 0 and state.special[index] > 0 do
        local add = math_min(item.max, count)
        local stacks = item.special[index]
        stacks[#stacks + 1] = add
        state.special[index] = state.special[index] - 1
        count = count - add
    end
    return count
end

-- Put a product into the bags as the game does
local function Put(ctx, state, itemID, count)
    local item = ItemOf(ctx, state, itemID)
    for index in ipairs(ctx.special) do
        count = Fill(item.special[index], item.max, count)
    end
    count = Fill(item.normal, item.max, count)
    for index, bag in ipairs(ctx.special) do
        if bag.accepts(itemID) then
            count = PutSpecial(state, item, index, count)
        end
    end
    while count > 0 do
        local add = math_min(item.max, count)
        item.normal[#item.normal + 1] = add
        state.free = state.free - 1
        count = count - add
    end
end

-- Take units from the first stacks of a list; returns the units still to take and the slots freed
local function TakeFrom(stacks, count)
    local freed = 0
    while count > 0 and stacks[1] do
        if stacks[1] > count then
            stacks[1] = stacks[1] - count
            return 0, freed
        end
        count = count - stacks[1]
        table_remove(stacks, 1)
        freed = freed + 1
    end
    return count, freed
end

-- Take a material out of the bags (what they lack comes from the bank)
local function Take(ctx, state, itemID, count)
    local item = ItemOf(ctx, state, itemID)
    local freed
    count, freed = TakeFrom(item.normal, count)
    state.free = state.free + freed
    for index in ipairs(ctx.special) do
        if count <= 0 then
            return
        end
        count, freed = TakeFrom(item.special[index], count)
        state.special[index] = state.special[index] + freed
    end
end

-- Merge an item's stacks in the normal bags into as few as they fit
local function Stack(ctx, state, itemID)
    local item = ItemOf(ctx, state, itemID)
    local units = Sum(item.normal)
    local slots = math_ceil(units / item.max)
    if slots < #item.normal then
        state.free = state.free + #item.normal - slots
        item.normal = {}
        for index = 1, slots do
            item.normal[index] = math_min(item.max, units)
            units = units - item.normal[index]
        end
    end
end

-- Move stacks of an item from the normal bags to the Reagent Bag, the largest that fits first; false when they do not
-- all fit
local function Move(ctx, state, itemID, stacks)
    local item, index = ItemOf(ctx, state, itemID), ctx.reagentBag
    for _ = 1, stacks do
        local room = RoomIn(item.special[index], item.max) + state.special[index] * item.max
        local best
        for slot, count in ipairs(item.normal) do
            -- of equal stacks the one crafting takes last
            if count <= room and (not best or count >= item.normal[best]) then
                best = slot
            end
        end
        if not best then
            return false
        end
        local count = table_remove(item.normal, best)
        state.free = state.free + 1
        PutSpecial(state, item, index, Fill(item.special[index], item.max, count))
    end
    return true
end

-- Note an item whose units would fit into fewer slots of the normal bags than they hold
local function NoteLoose(ctx, state, itemID)
    local item = ItemOf(ctx, state, itemID)
    if not ctx.loose[itemID] and item.max > 1 and math_ceil(Sum(item.normal) / item.max) < #item.normal then
        ctx.loose[itemID] = true
    end
end

-- Play the crafts through with a plan: plan.move[itemID] = stacks moved to the Reagent Bag before, plan.stack[itemID] =
-- true for an item you keep stacked. Returns the slots missing at the tightest moment (0: it fits) and the sum of what
-- every craft misses; nil when the moves do not fit. early: the first miss ends it.
local function Play(ctx, plan, early)
    local state = { free = ctx.free, special = {}, items = {} }
    ctx.work = ctx.work + PLAY_WORK
    for index, bag in ipairs(ctx.special) do
        state.special[index] = bag.free
    end
    for _, itemID in ipairs(ctx.reagents) do
        if plan.move[itemID] and not Move(ctx, state, itemID, plan.move[itemID]) then
            return nil
        end
    end
    ctx.room = state.special[ctx.reagentBag]
    for itemID in pairs(plan.stack) do
        Stack(ctx, state, itemID)
    end
    local missing, sum = 0, 0
    for _, batch in ipairs(ctx.batches) do
        for _ = 1, batch.casts do
            ctx.work = ctx.work + 1
            if batch.product then
                local short = NeedSlots(ctx, state, batch.product, batch.count) - state.free
                if short > 0 then
                    if short > missing then
                        missing = short
                    end
                    sum = sum + short
                    if early then
                        return missing, sum
                    end
                end
            end
            for _, reagent in ipairs(batch.row.reagents) do
                Take(ctx, state, reagent.itemID, reagent.need)
                if plan.note then
                    NoteLoose(ctx, state, reagent.itemID)
                end
            end
            if batch.product then
                Put(ctx, state, batch.product, batch.count)
            end
            -- you can stack only between two crafts
            for _, reagent in ipairs(batch.row.reagents) do
                if plan.stack[reagent.itemID] then
                    Stack(ctx, state, reagent.itemID)
                end
            end
        end
    end
    return missing, sum
end

-- Whether the queue fits with a plan
local function Fits(ctx, plan)
    return Play(ctx, plan, true) == 0
end

--------------------------------------------------------------------------------
-- What you can do about it
--------------------------------------------------------------------------------

-- The items of a plan's stack or move table, in the order of a list
local function InOrder(list, chosen)
    local items = {}
    for _, itemID in ipairs(list) do
        if chosen[itemID] then
            items[#items + 1] = itemID
        end
    end
    return items
end

-- The fewest items to keep stacked so that the queue fits with plan.move: one (the one you hold the most units of), two,
-- or as many as it takes; nil when stacking is not enough
local function FindStack(ctx, move)
    local all = { move = move, stack = {} }
    for _, itemID in ipairs(ctx.stackable) do
        all.stack[itemID] = true
    end
    if not Fits(ctx, all) then
        return nil
    end
    local items = ctx.stackable
    if next(move) and Fits(ctx, { move = move, stack = {} }) then
        return {}
    end
    for _, itemID in ipairs(items) do
        if Fits(ctx, { move = move, stack = { [itemID] = true } }) then
            return { [itemID] = true }
        end
    end
    for first = 1, #items - 1 do
        for second = first + 1, #items do
            local pair = { [items[first]] = true, [items[second]] = true }
            if ctx.work < MAX_WORK and Fits(ctx, { move = move, stack = pair }) then
                return pair
            end
        end
    end
    -- leave out what is not needed, the item with the fewest units first, until every item left is needed
    local trimmed
    repeat
        trimmed = false
        for index = #items, 1, -1 do
            if all.stack[items[index]] then
                all.stack[items[index]] = nil
                if Fits(ctx, all) then
                    trimmed = true
                else
                    all.stack[items[index]] = true
                end
            end
        end
    until not trimmed
    return all.stack
end

-- Leave out the stacks to move that the queue fits without, the last items of a list first; returns the plan's moves
local function TrimMoves(ctx, plan, items)
    for index = #items, 1, -1 do
        local itemID = items[index]
        while plan.move[itemID] do
            local count = plan.move[itemID]
            plan.move[itemID] = count > 1 and count - 1 or nil
            if not Fits(ctx, plan) then
                plan.move[itemID] = count
                break
            end
        end
    end
    return plan.move
end

-- Whether the queue would fit with every stack of these items in a Reagent Bag without end: when not, no number of
-- their stacks is worth a try
local function MovesHelp(ctx, stack, items)
    local bag = ctx.special[ctx.reagentBag]
    if not bag then
        return false
    end
    local free, all = bag.free, {}
    for _, itemID in ipairs(items) do
        all[itemID] = #ctx.normal[itemID]
    end
    bag.free = NO_LIMIT
    local fits = Fits(ctx, { move = all, stack = stack })
    bag.free = free
    return fits
end

-- Moves of as many items as it takes, the items in an order, stack by stack while each one helps; nil when the queue
-- still lacks room
local function MovesInOrder(ctx, stack, order)
    local plan = { move = {}, stack = stack }
    local missing, sum = Play(ctx, plan)
    for _, itemID in ipairs(order) do
        for count = 1, #ctx.normal[itemID] do
            local before = plan.move[itemID]
            plan.move[itemID] = count
            local nowMissing, nowSum = Play(ctx, plan)
            if not nowMissing or nowSum >= sum then
                plan.move[itemID] = before
                break
            end
            missing, sum = nowMissing, nowSum
            if missing == 0 then
                return TrimMoves(ctx, plan, order)
            end
        end
    end
    return nil
end

-- The same for a Reagent Bag with little room: each step takes the item and the number of its stacks that help the most
-- for each slot of the Reagent Bag they take, so none goes to what crafting uses up anyway
local function MovesByRoom(ctx, stack, order)
    local plan = { move = {}, stack = stack }
    local missing, sum = Play(ctx, plan)
    local room, limit = ctx.room, ctx.work + MAX_WORK
    while missing > 0 do
        local pick
        for _, itemID in ipairs(order) do
            local before = plan.move[itemID]
            for count = (before or 0) + 1, #ctx.normal[itemID] do
                plan.move[itemID] = count
                local nowMissing, nowSum
                if ctx.work < limit then
                    nowMissing, nowSum = Play(ctx, plan)
                end
                if not nowMissing then
                    break
                end
                local worth = (sum - nowSum) / math_max(room - ctx.room, SMALL)
                if nowSum < sum and (not pick or worth > pick.worth) then
                    pick = { itemID = itemID, count = count, missing = nowMissing, sum = nowSum, room = ctx.room,
                        worth = worth }
                end
            end
            plan.move[itemID] = before
        end
        if not pick then
            return nil
        end
        plan.move[pick.itemID] = pick.count
        missing, sum, room = pick.missing, pick.sum, pick.room
    end
    return TrimMoves(ctx, plan, order)
end

-- The stacks to move to the Reagent Bag so that the queue fits with plan.stack: of one item (the fewest stacks, then the
-- item you hold the most units of), of two, or of as many as it takes; nil when moving is not enough
local function FindMove(ctx, stack)
    local items, normal = ctx.reagents, ctx.normal
    if not MovesHelp(ctx, stack, items) then
        return nil
    end
    local best, fewest
    for _, itemID in ipairs(items) do
        for count = 1, math_min(#normal[itemID], (fewest or #normal[itemID] + 1) - 1) do
            local missing = Play(ctx, { move = { [itemID] = count }, stack = stack }, true)
            if missing == 0 then
                best, fewest = { [itemID] = count }, count
            end
            if not missing or missing == 0 then
                break
            end
        end
    end
    if best then
        return best
    end
    local pairsLeft = {}
    for first = 1, #items - 1 do
        for second = first + 1, #items do
            if ctx.work < MAX_WORK and MovesHelp(ctx, stack, { items[first], items[second] }) then
                pairsLeft[#pairsLeft + 1] = { items[first], items[second] }
            end
        end
    end
    -- (a moved stack can free a second slot later: what is left of the item is used up sooner)
    for stacks = math_max(2, math_ceil(ctx.missing / 2)), ctx.missing + 2 do
        for _, pair in ipairs(pairsLeft) do
            -- as many as possible of the item you hold more of
            local first, second = pair[1], pair[2]
            for count = math_min(#normal[first], stacks - 1), math_max(1, stacks - #normal[second]), -1 do
                local move = { [first] = count, [second] = stacks - count }
                if ctx.work < MAX_WORK and Fits(ctx, { move = move, stack = stack }) then
                    return TrimMoves(ctx, { move = move, stack = stack }, items)
                end
            end
        end
    end
    -- more items: those with the most stacks first
    local order = Copy(items)
    table_sort(order, function(a, b)
        if #normal[a] ~= #normal[b] then
            return #normal[a] > #normal[b]
        end
        return ctx.rank[a] < ctx.rank[b]
    end)
    return MovesInOrder(ctx, stack, order) or MovesByRoom(ctx, stack, order)
end

-- Number of keys of a table
local function Size(entries)
    local size = 0
    for _ in pairs(entries) do
        size = size + 1
    end
    return size
end

-- The bags as the play reads them, with the facts of every item it can touch; nil when the client does not know one of
-- them yet (game.maxStack asked for it)
local function NewContext(bags, batches, game)
    local ctx = { free = bags.free, normal = {}, special = {}, batches = batches, max = {}, loose = {}, reagents = {},
        stackable = {}, rank = {}, work = 0 }
    local held = {}
    for _, stack in ipairs(bags.stacks) do
        local itemID = stack[1]
        if not ctx.normal[itemID] then
            ctx.normal[itemID] = {}
            held[#held + 1] = itemID
        end
        local counts = ctx.normal[itemID]
        counts[#counts + 1] = stack[2]
    end
    for index, bag in ipairs(bags.special) do
        local items = {}
        for _, stack in ipairs(bag.stacks) do
            items[stack[1]] = items[stack[1]] or {}
            items[stack[1]][#items[stack[1]] + 1] = stack[2]
        end
        ctx.special[index] = { free = bag.free, accepts = bag.accepts, items = items }
        if bag.reagent then
            ctx.reagentBag = index
        end
    end
    local known = true
    local function Know(itemID, needed)
        if not ctx.max[itemID] then
            local max = game.maxStack(itemID)
            ctx.max[itemID] = max and math_floor(max) >= 1 and math_floor(max) or nil
            if needed and not ctx.max[itemID] then
                known = false
            end
        end
    end
    for _, batch in ipairs(batches) do
        if batch.product then
            Know(batch.product, true)
        end
        for _, reagent in ipairs(batch.row.reagents) do
            Know(reagent.itemID, true)
        end
    end
    for _, itemID in ipairs(held) do
        Know(itemID, false)
    end
    ctx.held = held
    return known and ctx or nil
end

-- Order every item by the units in the normal bags, the most first, and list what can be stacked (it was loose at some
-- moment of the play) and moved
local function ListItems(ctx)
    local items, units = Copy(ctx.held), {}
    for _, itemID in ipairs(items) do
        units[itemID] = Sum(ctx.normal[itemID])
    end
    for itemID in pairs(ctx.loose) do
        if not units[itemID] then
            units[itemID] = 0
            items[#items + 1] = itemID
        end
    end
    table_sort(items, function(a, b)
        if units[a] ~= units[b] then
            return units[a] > units[b]
        end
        return a < b
    end)
    local bag = ctx.reagentBag and ctx.special[ctx.reagentBag]
    for rank, itemID in ipairs(items) do
        ctx.rank[itemID] = rank
        if ctx.loose[itemID] then
            ctx.stackable[#ctx.stackable + 1] = itemID
        end
        if bag and ctx.max[itemID] and ctx.normal[itemID] and bag.accepts(itemID) then
            ctx.reagents[#ctx.reagents + 1] = itemID
        end
    end
end

-- Check whether the queue's products fit. Returns nil when they do (or there is nothing to craft), else
-- { missing = slots missing at the tightest moment, stack = { itemID, ... }, move = { { itemID, stacks }, ... } }: what
-- makes the queue fit, both lists empty when nothing you can do is enough. A second value true: the client does not
-- know an item yet, so there is no answer.
-- Of several ways the one with the fewest items wins, then stacking (it takes no room of the Reagent Bag); both together
-- only when neither is enough alone.
function ns.CheckSpace(queue, bags, game)
    local batches = Batches(queue, game)
    if #batches == 0 then
        return nil
    end
    local ctx = NewContext(bags, batches, game)
    if not ctx then
        return nil, true
    end
    ctx.missing = Play(ctx, { move = {}, stack = {}, note = true })
    if ctx.missing == 0 then
        return nil
    end
    local start = { items = {}, special = {} }
    for _, itemID in ipairs(ctx.held) do
        if ctx.max[itemID] then
            NoteLoose(ctx, start, itemID)
        end
    end
    ListItems(ctx)
    local stack, move = FindStack(ctx, {}), FindMove(ctx, {})
    if stack and move then
        if Size(move) < Size(stack) then
            stack = nil
        else
            move = nil
        end
    elseif not stack and not move and #ctx.stackable > 0 then
        local all = {}
        for _, itemID in ipairs(ctx.stackable) do
            all[itemID] = true
        end
        move = FindMove(ctx, all)
        stack = move and FindStack(ctx, move)
    end
    local result = { missing = ctx.missing, stack = InOrder(ctx.stackable, stack or {}), move = {} }
    for _, itemID in ipairs(InOrder(ctx.reagents, move or {})) do
        result.move[#result.move + 1] = { itemID = itemID, stacks = move[itemID] }
    end
    return result
end

--------------------------------------------------------------------------------
-- Words
--------------------------------------------------------------------------------

-- "a stack of Wool Cloth" / "3 stacks of Wool Cloth"
local function StacksOf(entry, nameOf)
    if entry.stacks == 1 then
        return string_format(L.SPACE_STACKS_ONE, nameOf(entry.itemID))
    end
    return string_format(L.SPACE_STACKS, entry.stacks, nameOf(entry.itemID))
end

-- "A", "A and B" or "A and 3 more items"
local function Join(parts)
    if #parts <= 1 then
        return parts[1]
    elseif #parts == 2 then
        return string_format(L.SPACE_AND, parts[1], parts[2])
    end
    return string_format(L.SPACE_AND_MORE, parts[1], #parts - 1)
end

-- The words of a result of ns.CheckSpace: the line under the list, true when you can make the room yourself (orange, else
-- red), and what to do item by item (the line's tooltip)
function ns.SpaceText(result, nameOf)
    local stacked, moved, lines = {}, {}, {}
    for index, entry in ipairs(result.move) do
        moved[index] = StacksOf(entry, nameOf)
        lines[#lines + 1] = string_format(L.SPACE_TIP_MOVE, moved[index])
    end
    for index, itemID in ipairs(result.stack) do
        stacked[index] = nameOf(itemID)
        lines[#lines + 1] = string_format(L.SPACE_TIP_STACK, stacked[index])
    end
    if #moved > 0 and #stacked > 0 then
        return string_format(L.SPACE_BOTH, Join(moved), Join(stacked)), true, lines
    elseif #moved > 0 then
        return string_format(L.SPACE_MOVE, Join(moved)), true, lines
    elseif #stacked > 0 then
        return string_format(L.SPACE_STACK, Join(stacked)), true, lines
    end
    return string_format(result.missing == 1 and L.SPACE_MISSING_ONE or L.SPACE_MISSING, result.missing), false, lines
end
