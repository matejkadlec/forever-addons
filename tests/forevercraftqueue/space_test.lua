local H = require("harness")

-- ForeverCraftQueue's bag space check (Space.lua, FRV-653) without the client: the queue played through craft by craft
-- (slots freed by used up materials, products topping up stacks, the Reagent Bag), what you can do about missing slots
-- (stack, move, both), which way is chosen, the words, and what Bags.lua takes a bag for. Random queues are checked
-- against a second, slot by slot play of the bags.

local FOLDER = "addons/ForeverCraftQueue"

local function Load()
    return H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua", "Space.lua" })
end

-- Items: cloth, thread, leather and herbs are reagents (20 a stack), a bolt too; boots do not stack; food is no reagent
local WOOL, SILK, THREAD, LEATHER, HERB, BOLT, BOOTS, FOOD = 1, 2, 3, 4, 5, 6, 7, 8
local NAMES = { "Wool Cloth", "Silk Cloth", "Thread", "Leather", "Herb", "Bolt", "Boots", "Bread" }
local MAX = { 20, 20, 20, 20, 20, 20, 1, 20 }
local REAGENT = { [WOOL] = true, [SILK] = true, [THREAD] = true, [LEATHER] = true, [HERB] = true, [BOLT] = true }

local function NameOf(itemID) return NAMES[itemID] end

-- A queue row: count crafts that take reagents ({ itemID, need }, ...) and make made units of product
local function Row(recipeID, count, reagents, product, made)
    local row = { recipeID = recipeID, name = "R" .. recipeID, count = count, skillLine = 197, reagents = {},
        product = product, made = made or 1 }
    for index, reagent in ipairs(reagents) do
        row.reagents[index] = { itemID = reagent[1], need = reagent[2] }
    end
    return row
end

-- The bags: free normal slots, normal stacks, and the Reagent Bag as { free, stacks } (nil: none)
local function Bags(free, stacks, reagentBag)
    local bags = { free = free, stacks = stacks, special = {} }
    if reagentBag then
        bags.special[1] = { free = reagentBag[1], stacks = reagentBag[2] or {}, reagent = true,
            accepts = function(itemID) return REAGENT[itemID] == true end }
    end
    return bags
end

-- The game's facts for a queue and bags (bank: units crafting can take that are not in the bags)
local function Game(queue, bags, options)
    options = options or {}
    local units = {}
    for itemID, count in pairs(options.bank or {}) do units[itemID] = count end
    local function Count(stacks)
        for _, stack in ipairs(stacks) do units[stack[1]] = (units[stack[1]] or 0) + stack[2] end
    end
    Count(bags.stacks)
    for _, bag in ipairs(bags.special) do Count(bag.stacks) end
    return {
        countOf = function(itemID) return units[itemID] or 0 end,
        maxStack = options.maxStack or function(itemID) return MAX[itemID] end,
        productOf = function(recipeID)
            for _, row in ipairs(queue) do
                if row.recipeID == recipeID then return row.product, row.product and row.made end
            end
        end,
        cooldownOf = options.cooldownOf,
        castsOf = options.castsOf
    }
end

local function Check(ns, queue, bags, options)
    return ns.CheckSpace(queue, bags, Game(queue, bags, options))
end

-- The line of a result ("" when the queue fits) and whether it is the orange one
local function Line(ns, result)
    if not result then return "" end
    local text, solvable = ns.SpaceText(result, NameOf)
    return (solvable and "orange: " or "red: ") .. text
end

--------------------------------------------------------------------------------
-- It fits
--------------------------------------------------------------------------------

H.test("the slots used up materials free make the queue fit: no line", function()
    local ns = Load()
    -- 6 boots into 4 free slots: every 2 crafts use up a stack of leather
    local queue = { Row(1, 6, { { LEATHER, 10 } }, BOOTS) }
    local leather = { { LEATHER, 20 }, { LEATHER, 20 }, { LEATHER, 20 } }
    H.eq(Check(ns, queue, Bags(4, leather)), nil, "crafting frees the room")
    H.same(Check(ns, queue, Bags(3, leather)), { missing = 1, stack = {}, move = {} },
        "the last boots need a slot while the last leather still holds its own")
end)

H.test("a slot a craft frees counts for the next craft, not for its own product", function()
    local ns = Load()
    local queue = { Row(1, 2, { { LEATHER, 20 } }, BOOTS) }
    H.eq(Check(ns, queue, Bags(1, { { LEATHER, 20 }, { LEATHER, 20 } })), nil, "one slot is enough for both")
    H.eq(Check(ns, queue, Bags(0, { { LEATHER, 20 }, { LEATHER, 20 } })).missing, 1, "none is not")
end)

H.test("products top up open stacks, reagent products go to the Reagent Bag", function()
    local ns = Load()
    local queue = { Row(1, 10, { { WOOL, 2 } }, BOLT) }
    H.eq(Check(ns, queue, Bags(0, { { WOOL, 20 }, { BOLT, 10 } })), nil, "onto the open stack")
    H.eq(Check(ns, queue, Bags(0, { { WOOL, 20 }, { BOLT, 20 } })).missing, 1, "a full stack takes none")
    H.eq(Check(ns, queue, Bags(0, { { WOOL, 20 }, { BOLT, 20 } }, { 1 })), nil, "a new stack in the Reagent Bag")
    local boots = { Row(1, 1, { { WOOL, 2 } }, BOOTS) }
    H.eq(Check(ns, boots, Bags(0, { { FOOD, 20 } }, { 3, { { WOOL, 20 } } })).missing, 1, "boots are no reagent")
end)

H.test("units in the Reagent Bag and the bank free no normal slot", function()
    local ns = Load()
    local queue = { Row(1, 2, { { LEATHER, 20 } }, BOOTS) }
    H.eq(Check(ns, queue, Bags(1, { { FOOD, 20 } }, { 0, { { LEATHER, 20 }, { LEATHER, 20 } } })).missing, 1,
        "the Reagent Bag's")
    H.eq(Check(ns, queue, Bags(1, { { FOOD, 20 } }), { bank = { [LEATHER] = 40 } }).missing, 1, "the bank's")
end)

H.test("only what the materials allow is counted, rows on cooldown are passed over, products feed later rows", function()
    local ns = Load()
    H.eq(Check(ns, { Row(1, 50, { { LEATHER, 10 } }, BOOTS) }, Bags(2, { { LEATHER, 20 } })), nil, "two of fifty")
    local queue = { Row(1, 3, { { LEATHER, 1 } }, BOOTS) }
    H.eq(Check(ns, queue, Bags(0, { { LEATHER, 20 } }), { cooldownOf = function() return 60 end }), nil, "on cooldown")
    H.eq(Check(ns, {}, Bags(0, {})), nil, "an empty queue")
    -- the bolts of the first row are used up by the second: 2 bolts in a slot, then 2 boots
    local chain = { Row(1, 4, { { WOOL, 5 } }, BOLT), Row(2, 2, { { BOLT, 2 } }, BOOTS) }
    H.eq(Check(ns, chain, Bags(1, { { WOOL, 20 } })).missing, 1, "the wool's slot and the last bolts'")
    H.eq(Check(ns, chain, Bags(2, { { WOOL, 20 } })), nil, "fits")
    -- an enchantment makes no item
    H.eq(Check(ns, { Row(3, 5, { { THREAD, 1 } }) }, Bags(0, { { THREAD, 20 } })), nil, "no product")
end)

H.test("a recipe known to have a cooldown needs the room of one craft (FRV-1002)", function()
    local ns = Load()
    local queue = { Row(1, 3, { { WOOL, 1 } }, BOOTS) }
    local bags = Bags(1, { { WOOL, 20 } })
    H.eq(Check(ns, queue, bags).missing, 2, "three boots")
    H.eq(Check(ns, queue, bags, { castsOf = function(id) return id == 1 and 1 or nil end }), nil, "one fits")
end)

H.test("an item the client does not know yet gives no answer", function()
    local ns = Load()
    local queue = { Row(1, 3, { { LEATHER, 1 } }, BOOTS) }
    local result, unknown = Check(ns, queue, Bags(0, { { LEATHER, 20 } }),
        { maxStack = function(itemID) return itemID ~= BOOTS and MAX[itemID] or nil end })
    H.eq(result, nil, "no answer")
    H.eq(unknown, true, "and it says so")
end)

--------------------------------------------------------------------------------
-- What to do
--------------------------------------------------------------------------------

H.test("stacking: open stacks of one item, also those a craft leaves, of two items, of more", function()
    local ns = Load()
    local one = { Row(1, 1, { { THREAD, 1 } }, BOOTS) }
    H.eq(Line(ns, Check(ns, one, Bags(0, { { THREAD, 20 }, { WOOL, 5 }, { WOOL, 8 } }))),
        "orange: Not enough bag space: stack Wool Cloth to make room.", "two open stacks")
    -- the ticket's case: 15 and 8 do not fit into one stack, the 5 the first craft leaves do
    local queue = { Row(1, 2, { { WOOL, 10 } }, BOOTS) }
    local result = Check(ns, queue, Bags(1, { { WOOL, 15 }, { WOOL, 8 } }))
    H.same(result, { missing = 1, stack = { WOOL }, move = {} }, "a stack that crafting leaves half used")
    local two = Check(ns, { Row(1, 2, { { THREAD, 1 } }, BOOTS) },
        Bags(0, { { THREAD, 20 }, { WOOL, 5 }, { WOOL, 8 }, { SILK, 9 }, { SILK, 8 } }))
    H.eq(Line(ns, two), "orange: Not enough bag space: stack Silk Cloth and Wool Cloth to make room.", "two items")
    local three = Check(ns, { Row(1, 3, { { THREAD, 1 } }, BOOTS) }, Bags(0, { { THREAD, 20 }, { WOOL, 5 }, { WOOL, 8 },
        { SILK, 9 }, { SILK, 8 }, { FOOD, 2 }, { FOOD, 2 } }))
    H.eq(Line(ns, three), "orange: Not enough bag space: stack Silk Cloth and 2 more items to make room.", "three items")
    local _, _, lines = ns.SpaceText(three, NameOf)
    H.same(lines, { "Stack Silk Cloth", "Stack Wool Cloth", "Stack Bread" }, "the tooltip names them all")
end)

H.test("stacking names only the items it needs: one is enough when it frees enough", function()
    local ns = Load()
    local result = Check(ns, { Row(1, 2, { { THREAD, 1 } }, BOOTS) }, Bags(0, { { THREAD, 20 }, { WOOL, 1 }, { WOOL, 1 },
        { WOOL, 1 }, { SILK, 9 }, { SILK, 9 } }))
    H.same(result.stack, { WOOL }, "wool frees two slots, silk with more units only one")
end)

H.test("moving: the item with the most units, as few stacks as it takes", function()
    local ns = Load()
    local one = Check(ns, { Row(1, 1, { { THREAD, 1 } }, BOOTS) },
        Bags(0, { { THREAD, 20 }, { WOOL, 20 }, { SILK, 20 }, { SILK, 12 } }, { 4 }))
    H.eq(Line(ns, one), "orange: Not enough bag space: move a stack of Silk Cloth to the Reagent Bag.", "a stack")
    local two = Check(ns, { Row(1, 2, { { THREAD, 1 } }, BOOTS) },
        Bags(0, { { THREAD, 20 }, { WOOL, 20 }, { SILK, 20 }, { SILK, 12 } }, { 4 }))
    H.eq(Line(ns, two), "orange: Not enough bag space: move 2 stacks of Silk Cloth to the Reagent Bag.", "2 stacks")
end)

H.test("moving: two items, then more, the stacks in the words", function()
    local ns = Load()
    local stacks = { { THREAD, 20 }, { WOOL, 20 }, { SILK, 20 } }
    local two = Check(ns, { Row(1, 2, { { THREAD, 1 } }, BOOTS) }, Bags(0, stacks, { 4 }))
    H.eq(Line(ns, two), "orange: Not enough bag space: move a stack of Wool Cloth and a stack of Silk Cloth to the "
        .. "Reagent Bag.", "a stack of each")
    local more = { { THREAD, 20 }, { WOOL, 20 }, { WOOL, 20 }, { WOOL, 19 }, { SILK, 20 }, { SILK, 20 } }
    local five = Check(ns, { Row(1, 5, { { THREAD, 1 } }, BOOTS) }, Bags(0, more, { 6 }))
    H.eq(Line(ns, five), "orange: Not enough bag space: move 3 stacks of Wool Cloth and 2 stacks of Silk Cloth to the "
        .. "Reagent Bag.", "stacks of both")
    local three = Check(ns, { Row(1, 4, { { THREAD, 1 } }, BOOTS) },
        Bags(0, { { THREAD, 20 }, { WOOL, 20 }, { SILK, 20 }, { HERB, 20 }, { HERB, 20 } }, { 5 }))
    H.eq(Line(ns, three), "orange: Not enough bag space: move 2 stacks of Herb and 2 more items to the Reagent Bag.",
        "three items")
end)

H.test("a stack goes onto an open one in a full Reagent Bag; what it does not take stays", function()
    local ns = Load()
    local queue = { Row(1, 1, { { THREAD, 1 } }, BOOTS) }
    H.same(Check(ns, queue, Bags(0, { { THREAD, 20 }, { WOOL, 8 }, { SILK, 20 } }, { 0, { { WOOL, 10 } } })).move,
        { { itemID = WOOL, stacks = 1 } }, "onto the open wool")
    H.eq(Line(ns, Check(ns, queue, Bags(0, { { THREAD, 20 }, { WOOL, 12 }, { FOOD, 20 } }, { 0, { { WOOL, 10 } } }))),
        "red: Not enough bag space for the queue: 1 slot missing.", "no room there")
end)

H.test("fewer items win, stacking wins a tie, both together only when neither is enough", function()
    local ns = Load()
    local queue = { Row(1, 2, { { THREAD, 1 } }, BOOTS) }
    local loose = { { THREAD, 20 }, { WOOL, 5 }, { WOOL, 8 }, { SILK, 9 }, { SILK, 8 }, { LEATHER, 20 }, { LEATHER, 20 } }
    H.same(Check(ns, queue, Bags(0, loose, { 2 })), { missing = 2, stack = {}, move = { { itemID = LEATHER, stacks = 2 } } },
        "two stacks of one item before stacking two items")
    H.same(Check(ns, { Row(1, 1, { { THREAD, 1 } }, BOOTS) }, Bags(0, loose, { 2 })).stack, { SILK }, "a tie: stacking")
    local both = Check(ns, queue, Bags(0, { { THREAD, 19 }, { WOOL, 12 }, { WOOL, 12 }, { WOOL, 12 },
        { LEATHER, 20 } }, { 1 }))
    H.eq(both.missing, 2, "two slots")
    H.eq(Line(ns, both), "orange: Not enough bag space: move a stack of Leather to the Reagent Bag and stack Wool Cloth.",
        "both")
end)

H.test("a nearly full Reagent Bag: its slots go to the stacks that make room, not to what crafting uses up", function()
    local ns = Load()
    local queue = { Row(1, 1, { { WOOL, 20 } }, BOOTS), Row(2, 3, { { THREAD, 1 } }, BOOTS) }
    local stacks = { { WOOL, 20 }, { SILK, 20 }, { THREAD, 20 }, { LEATHER, 20 } }
    local result = Check(ns, queue, Bags(0, stacks, { 3 }))
    H.eq(result.missing, 3, "three slots")
    H.same(result.move, { { itemID = SILK, stacks = 1 }, { itemID = THREAD, stacks = 1 }, { itemID = LEATHER, stacks = 1 } },
        "the wool stays, its slot comes back")
end)

H.test("neither is enough: red, with the slots missing", function()
    local ns = Load()
    local queue = { Row(1, 6, { { THREAD, 1 } }, BOOTS) }
    local result = Check(ns, queue, Bags(1, { { THREAD, 20 }, { WOOL, 5 }, { WOOL, 8 }, { LEATHER, 20 } }, { 1 }))
    H.same(result, { missing = 5, stack = {}, move = {} }, "five of six")
    H.eq(Line(ns, result), "red: Not enough bag space for the queue: 5 slots missing.", "the line")
end)

--------------------------------------------------------------------------------
-- Random queues against a play of the bags slot by slot
--------------------------------------------------------------------------------

-- Play a queue with real slots: normal and reagent are lists of { itemID, count } or false for a free slot. keep: the
-- items merged before and after every craft. Returns the slots missing at the tightest moment; try: nil instead of an
-- error when a stack to move does not fit
local function SlotPlay(queue, bags, game, result, try)
    local normal, reagent = {}, {}
    for _, stack in ipairs(bags.stacks) do normal[#normal + 1] = { stack[1], stack[2] } end
    for _ = 1, bags.free do normal[#normal + 1] = false end
    local special = bags.special[1]
    for _, stack in ipairs(special and special.stacks or {}) do reagent[#reagent + 1] = { stack[1], stack[2] } end
    for _ = 1, special and special.free or 0 do reagent[#reagent + 1] = false end
    local extra, missing = 0, 0

    -- put units onto open stacks, then into free slots, of one list; returns the rest
    local function TopUp(slots, itemID, count)
        for _, slot in ipairs(slots) do
            if slot and slot[1] == itemID and slot[2] < MAX[itemID] and count > 0 then
                local add = math.min(count, MAX[itemID] - slot[2])
                slot[2], count = slot[2] + add, count - add
            end
        end
        return count
    end
    local function NewStacks(slots, itemID, count)
        for index, slot in ipairs(slots) do
            if not slot and count > 0 then
                local add = math.min(count, MAX[itemID])
                slots[index], count = { itemID, add }, count - add
            end
        end
        return count
    end
    local function Merge(itemID)
        local units = 0
        for index, slot in ipairs(normal) do
            if slot and slot[1] == itemID then units, normal[index] = units + slot[2], false end
        end
        NewStacks(normal, itemID, units)
    end
    local function MergeKept()
        for _, itemID in ipairs(result and result.stack or {}) do Merge(itemID) end
    end
    for _, entry in ipairs(result and result.move or {}) do
        for _ = 1, entry.stacks do
            -- the largest stack that goes in whole
            local free = 0
            for _, slot in ipairs(reagent) do
                if not slot then free = free + MAX[entry.itemID]
                elseif slot[1] == entry.itemID then free = free + MAX[entry.itemID] - slot[2] end
            end
            local best
            for index, slot in ipairs(normal) do
                if slot and slot[1] == entry.itemID and slot[2] <= free and (not best or slot[2] >= normal[best][2]) then
                    best = index
                end
            end
            if not best and try then return nil end
            assert(best, "a stack to move does not fit into the Reagent Bag")
            local count = normal[best][2]
            normal[best] = false
            H.eq(NewStacks(reagent, entry.itemID, TopUp(reagent, entry.itemID, count)), 0, "moved whole")
        end
    end
    MergeKept()

    local units, left = {}, {}
    local function Units(itemID)
        units[itemID] = units[itemID] or game.countOf(itemID)
        return units[itemID]
    end
    for index, row in ipairs(queue) do left[index] = row.count end
    local function Craft(row)
        -- the product's slot before the materials go
        if row.product then
            local need = row.made
            for _, slots in ipairs({ reagent, normal }) do
                for _, slot in ipairs(slots) do
                    if slot and slot[1] == row.product then need = need - (MAX[row.product] - slot[2]) end
                    if not slot and (slots == normal or REAGENT[row.product]) then need = need - MAX[row.product] end
                end
            end
            if need > 0 then missing = math.max(missing, math.ceil(need / MAX[row.product]) + extra) end
        end
        for _, part in ipairs(row.reagents) do
            local need = part.need
            units[part.itemID] = Units(part.itemID) - need
            for _, slots in ipairs({ normal, reagent }) do
                for index, slot in ipairs(slots) do
                    if slot and slot[1] == part.itemID and need > 0 then
                        local take = math.min(need, slot[2])
                        slot[2], need = slot[2] - take, need - take
                        if slot[2] == 0 then slots[index] = false end
                    end
                end
            end
        end
        if row.product then
            units[row.product] = Units(row.product) + row.made
            local count = TopUp(normal, row.product, TopUp(reagent, row.product, row.made))
            if REAGENT[row.product] then count = NewStacks(reagent, row.product, count) end
            if NewStacks(normal, row.product, count) > 0 then return false end
        end
        MergeKept()
        return true
    end
    while true do
        local crafted = false
        for index, row in ipairs(queue) do
            local casts = left[index]
            for _, part in ipairs(row.reagents) do
                casts = math.min(casts, math.floor(Units(part.itemID) / part.need))
            end
            if casts > 0 then
                left[index], crafted = left[index] - casts, true
                for _ = 1, casts do
                    -- a product without a slot ends this play: only whether it fits is compared then
                    if not Craft(row) then return math.max(missing, 1) end
                end
                break
            end
        end
        if not crafted then return missing end
    end
end

H.test("a stacked item is merged between two crafts, not in the middle of one", function()
    local ns = Load()
    local queue = { Row(1, 3, { { WOOL, 2 }, { HERB, 6 } }, HERB, 3), Row(2, 2, { { SILK, 2 } }, BOOTS, 3) }
    local bags = Bags(0, { { HERB, 14 }, { THREAD, 11 }, { LEATHER, 6 }, { LEATHER, 15 }, { FOOD, 2 }, { HERB, 18 },
        { FOOD, 10 }, { WOOL, 5 }, { FOOD, 15 }, { LEATHER, 1 }, { FOOD, 15 } }, { 3, { { WOOL, 17 }, { SILK, 4 }, { BOLT, 3 } } })
    -- 20 herbs are left when the third craft has taken its 6, but its 3 new ones come before you can stack them
    local game = Game(queue, bags)
    local result = ns.CheckSpace(queue, bags, game)
    H.eq(#result.move > 0, true, "a way is found")
    H.eq(SlotPlay(queue, bags, game, result), 0, "and it works")
end)

-- The first way that makes a queue fit, out of every set of items to stack with every number of stacks to move: what it
-- names in words, nil when there is none
local function AnyWay(queue, bags, game)
    local held, loose, items = {}, {}, {}
    for _, stack in ipairs(bags.stacks) do
        held[stack[1]] = (held[stack[1]] or 0) + 1
    end
    for itemID = 1, #NAMES do
        -- (a product can become loose on the way)
        if MAX[itemID] > 1 then loose[#loose + 1] = itemID end
        if held[itemID] and REAGENT[itemID] and bags.special[1] then items[#items + 1] = itemID end
    end
    -- keeping every item stacked never takes more slots than stacking a few
    for _, stack in ipairs({ {}, loose }) do
        local function Try(index, move)
            if index > #items then
                return SlotPlay(queue, bags, game, { stack = stack, move = move }, true) == 0
                    and (#stack > 0 and "stack and move " or "move ") .. #move .. " items" or nil
            end
            for stacks = 0, held[items[index]] do
                local more = { unpack(move) }
                if stacks > 0 then more[#more + 1] = { itemID = items[index], stacks = stacks } end
                local way = Try(index + 1, more)
                if way then return way end
            end
        end
        local way = Try(1, {})
        if way then return way end
    end
end

H.test("random queues: the check agrees with a play slot by slot, and what it says to do makes the queue fit", function()
    local ns = Load()
    math.randomseed(653)
    local seen, missed = { fits = 0, stack = 0, move = 0, both = 0, red = 0 }, {}
    for case = 1, 3000 do
        local stacks, inside = {}, {}
        for _ = 1, math.random(2, 12) do
            local itemID = math.random(1, 8)
            stacks[#stacks + 1] = { itemID, math.random(1, MAX[itemID]) }
        end
        for _ = 1, math.random(0, 3) do
            local itemID = math.random(1, 6)
            inside[#inside + 1] = { itemID, math.random(1, MAX[itemID]) }
        end
        local bags = Bags(math.random(0, 3), stacks, math.random(3) > 1 and { math.random(0, 4), inside } or nil)
        local queue = {}
        for recipeID = 1, math.random(1, 3) do
            local reagents = { { math.random(1, 3), math.random(1, 8) } }
            if math.random(2) == 1 then reagents[2] = { math.random(4, 6), math.random(1, 8) } end
            local product = ({ BOOTS, BOOTS, BOLT, FOOD, HERB })[math.random(5)]
            queue[recipeID] = Row(recipeID, math.random(1, 8), reagents, product, math.random(1, 3))
        end
        local game = Game(queue, bags)
        local result = ns.CheckSpace(queue, bags, game)
        local what = "case " .. case
        H.eq(SlotPlay(queue, bags, game) == 0, result == nil, what .. ": whether it fits")
        if not result then
            seen.fits = seen.fits + 1
        elseif #result.stack + #result.move == 0 then
            seen.red = seen.red + 1
            local way = AnyWay(queue, bags, game)
            if way then missed[#missed + 1] = what .. " (" .. way .. ")" end
        else
            H.eq(SlotPlay(queue, bags, game, result), 0, what .. ": the way works")
            local kind = #result.stack > 0 and (#result.move > 0 and "both" or "stack") or "move"
            seen[kind] = seen[kind] + 1
            -- every item named is needed
            for index = 1, #result.stack do
                local less = { move = result.move, stack = {} }
                for other, itemID in ipairs(result.stack) do
                    if other ~= index then less.stack[#less.stack + 1] = itemID end
                end
                H.eq(SlotPlay(queue, bags, game, less) > 0, true, what .. ": no item too many")
            end
            for index in ipairs(result.move) do
                local less = { move = {}, stack = result.stack }
                for other, entry in ipairs(result.move) do
                    local stacks = entry.stacks - (other == index and 1 or 0)
                    if stacks > 0 then less.move[#less.move + 1] = { itemID = entry.itemID, stacks = stacks } end
                end
                H.eq(SlotPlay(queue, bags, game, less) > 0, true, what .. ": no stack too many")
            end
        end
    end
    H.eq(table.concat(missed, ", "), "", "red only when there is no way")
    for kind, count in pairs(seen) do
        H.eq(count > 5, true, "cases of " .. kind .. " (" .. count .. ")")
    end
end)

--------------------------------------------------------------------------------
-- The client's bags (Bags.lua)
--------------------------------------------------------------------------------

H.test("what a bag is: family, the bag's own item, its slot", function()
    local ns = H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua", "Space.lua", "Bags.lua" })
    H.eq(ns.BagKind(0, 0), "normal", "the backpack")
    H.eq(ns.BagKind(2, 0, 1, 0), "normal", "a normal bag")
    H.eq(ns.BagKind(2, 0), "normal", "a bag whose item cannot be read")
    H.eq(ns.BagKind(3, 32, 1, 2), "special", "a herb bag")
    H.eq(ns.BagKind(4, 1, 11, 2), "special", "a quiver")
    H.eq(ns.BagKind(4, 0, 11, 2), "special", "a quiver without its family")
    H.eq(ns.BagKind(5, 0, 1, 11), "reagent", "the Reagent Bag reports family 0")
    H.eq(ns.BagKind(5, 0), "reagent", "its slot, the item not read")
    H.eq(ns.BagKind(5, 32, 1, 2), "special", "a herb bag in the Reagent Bag's slot")
end)

H.test("a long queue in full bags is answered in a moment", function()
    local ns = Load()
    local stacks = {}
    for index = 1, 90 do stacks[index] = { index % 6 + 1, 3 + index % 17 } end
    local queue = { Row(1, 200, { { WOOL, 1 } }, BOOTS), Row(2, 60, { { SILK, 1 }, { THREAD, 1 } }, BOLT),
        Row(3, 60, { { LEATHER, 2 } }, FOOD, 2) }
    local start = os.clock()
    local result = Check(ns, queue, Bags(2, stacks, { 30 }))
    H.eq(result ~= nil, true, "slots are missing")
    H.eq(os.clock() - start < 1, true, "took " .. (os.clock() - start) .. " s")
end)
