local _, ns = ...

-- Your bags as the bag space check reads them (FRV-653; the check itself is Space.lua, without game calls): the normal
-- bags, the Reagent Bag and other special bags (a herb bag, a quiver), each recipe's product, stack sizes, and the last
-- answer, worked out again only when your bags or the queue changed. The bank is never counted.

local ipairs = ipairs
local pcall = pcall
local type = type
local string_format = string.format
local table_concat = table.concat

-- The Reagent Bag's slot, past the normal bag slots (Enum.BagIndex.ReagentBag)
local REAGENT_SLOT = 5
-- Item classes: containers (subclass 0 a normal bag, 11 a reagent bag) and quivers
local CLASS_CONTAINER, CLASS_QUIVER = 1, 11
local SUBCLASS_NORMAL, SUBCLASS_REAGENT = 0, 11
-- Seconds after a craft in which the last answer stays: the craft leaves the queue and its product reaches the bags in
-- two steps
local CRAFT_HOLD = 0.5

-- A number the client shows, else nil
local function Num(value)
    if type(value) ~= "number" or ns.IsSecret(value) then
        return nil
    end
    return value
end

--------------------------------------------------------------------------------
-- Items and recipes
--------------------------------------------------------------------------------

-- Items asked of the client whose data was not there yet
local waiting = {}

-- An item's stack size, nil while the client does not know the item (it is asked for)
local function MaxStack(itemID)
    local api = C_Item
    local max = api and api.GetItemMaxStackSizeByID and Num(api.GetItemMaxStackSizeByID(itemID))
    if max then
        return max
    end
    if not waiting[itemID] and api and api.RequestLoadItemDataByID then
        waiting[itemID] = true
        api.RequestLoadItemDataByID(itemID)
    end
    return nil
end

local products = {}

-- What one craft of a recipe makes: itemID, units (the most it can make); nil for an enchantment or an unknown recipe
local function ProductOf(recipeID)
    local product = products[recipeID]
    if product then
        return product.itemID, product.count
    end
    local api = C_TradeSkillUI
    if not (api and api.GetRecipeSchematic) then
        return nil
    end
    local ok, schematic = pcall(api.GetRecipeSchematic, recipeID, false)
    if not ok or type(schematic) ~= "table" then
        return nil
    end
    local enchant = Enum.TradeskillRecipeType and Enum.TradeskillRecipeType.Enchant
    local itemID = Num(schematic.outputItemID)
    if not itemID or itemID < 1 or (enchant and schematic.recipeType == enchant) then
        return nil
    end
    local count = Num(schematic.quantityMax) or 1
    product = { itemID = itemID, count = count >= 1 and count or 1 }
    products[recipeID] = product
    return product.itemID, product.count
end

-- True for an item the Reagent Bag takes: the client marks it as a crafting reagent
local function IsReagent(itemID)
    local info = C_Item and C_Item.GetItemInfo
    if not info then
        return false
    end
    local isReagent = select(17, info(itemID))
    return not ns.IsSecret(isReagent) and isReagent == true
end

-- True for an item a bag of a family takes (a herb bag's herbs). A bag's own family says what goes into it, so bags and
-- quivers themselves never fit
local function FitsFamily(itemID, family)
    local api = C_Item
    if not (api and api.GetItemFamily and api.GetItemInfoInstant and bit) then
        return false
    end
    local classID = Num((select(6, api.GetItemInfoInstant(itemID))))
    local itemFamily = Num(api.GetItemFamily(itemID))
    if not itemFamily or classID == CLASS_CONTAINER or classID == CLASS_QUIVER then
        return false
    end
    return bit.band(itemFamily, family) ~= 0
end

--------------------------------------------------------------------------------
-- Bags
--------------------------------------------------------------------------------

-- The item class and subclass of the bag in a bag slot, nil for the backpack and when the client does not tell
local function BagClass(bag)
    if bag == 0 or not (C_Container.ContainerIDToInventoryID and GetInventoryItemID and C_Item
        and C_Item.GetItemInfoInstant) then
        return nil
    end
    local slot = Num(C_Container.ContainerIDToInventoryID(bag))
    local itemID = slot and Num((GetInventoryItemID("player", slot)))
    if not itemID then
        return nil
    end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
    return Num(classID), Num(subclassID)
end

-- What a bag is: "normal" (holds any item), "reagent" (the Reagent Bag) or "special" (one family of items). A reagent
-- bag reports family 0 like a normal bag, so the bag's own item decides first, then its slot
-- (docs/forever-api-notes.md, FRV-656)
function ns.BagKind(bag, family, classID, subclassID)
    if family ~= 0 then
        return "special"
    end
    if classID == CLASS_CONTAINER and subclassID == SUBCLASS_REAGENT then
        return "reagent"
    end
    if bag == REAGENT_SLOT then
        return classID == nil and "reagent" or "special"
    end
    if classID == nil or (classID == CLASS_CONTAINER and (subclassID == nil or subclassID == SUBCLASS_NORMAL)) then
        return "normal"
    end
    return "special"
end

-- Every bag you carry, as Space.lua's ns.CheckSpace takes them; nil when the client does not answer
local function ReadBags()
    local api = C_Container
    if not (api and api.GetContainerNumSlots and api.GetContainerNumFreeSlots and api.GetContainerItemInfo) then
        return nil
    end
    local bags = { free = 0, stacks = {}, special = {} }
    for bag = 0, REAGENT_SLOT do
        local slots = Num(api.GetContainerNumSlots(bag)) or 0
        if slots > 0 then
            local free, family = api.GetContainerNumFreeSlots(bag)
            free, family = Num(free) or 0, Num(family) or 0
            local kind = ns.BagKind(bag, family, BagClass(bag))
            local stacks = bags.stacks
            if kind == "normal" then
                bags.free = bags.free + free
            else
                stacks = {}
                bags.special[#bags.special + 1] = {
                    bag = bag, free = free, stacks = stacks, reagent = kind == "reagent",
                    accepts = kind == "reagent" and IsReagent or function(itemID)
                        return FitsFamily(itemID, family)
                    end
                }
            end
            for slot = 1, slots do
                local info = api.GetContainerItemInfo(bag, slot)
                local itemID = type(info) == "table" and Num(info.itemID)
                if itemID then
                    stacks[#stacks + 1] = { itemID, Num(info.stackCount) or 1 }
                end
            end
        end
    end
    return bags
end

--------------------------------------------------------------------------------
-- The answer
--------------------------------------------------------------------------------

local answer, answerKey
-- Your bags changed since the last answer
local changed = true
-- GetTime() until which the last answer stays after a craft
local holdUntil = 0

-- The queue as one string: a new one asks for a new answer
local function QueueKey(queue)
    local parts = {}
    for index, row in ipairs(queue) do
        parts[index] = string_format("%d:%d%s", row.recipeID, row.count,
            ns.CooldownOf(row.recipeID, row.skillLine) and "c" or "")
    end
    return table_concat(parts, ",")
end

-- The bag space check's answer of now (ns.CheckSpace: nil when the queue fits), worked out only after a change
function ns.Space()
    local queue = ns.Queue()
    if #queue == 0 then
        answer, answerKey = nil, nil
        return nil
    end
    if GetTime() < holdUntil then
        return answer
    end
    local key = QueueKey(queue)
    if changed or key ~= answerKey then
        changed, answerKey = false, key
        local bags = ReadBags()
        if bags then
            answer = ns.CheckSpace(queue, bags, {
                countOf = ns.CountOf, maxStack = MaxStack, productOf = ProductOf, cooldownOf = ns.CooldownOf
            })
        else
            answer = nil
        end
    end
    return answer
end

-- Your bags changed: the next look works the answer out again
function ns.SpaceBagsChanged()
    changed = true
end

-- A queued craft succeeded: the last answer stays until its product is in the bags, then the panel looks again
function ns.SpaceCrafted()
    holdUntil = GetTime() + CRAFT_HOLD
    C_Timer.After(CRAFT_HOLD + 0.05, ns.RequestRefresh)
end

-- The client answered for an item's data (loaded: false when it has none, such an item is not asked for again); true
-- when the check waited for it: a recipe's item gives the answer, an item you only hold one more thing to stack or move
function ns.SpaceItemLoaded(itemID, loaded)
    if ns.IsSecret(itemID) or not waiting[itemID] or loaded == false then
        return false
    end
    waiting[itemID] = nil
    changed = true
    return true
end

-- An item's name for the line ("Item 123" while the client does not know it)
function ns.SpaceItemName(itemID)
    return ns.NameOf(itemID) or string_format(ns.L.UNKNOWN_ITEM, itemID)
end

-- The free slots and the last answer in short, for the run's trace and /fcq debug: "free slots 3, Reagent Bag 5"
function ns.SpaceDebug()
    local bags = ReadBags()
    if not bags then
        return "free slots unknown"
    end
    local parts = { string_format("free slots %d", bags.free) }
    for _, bag in ipairs(bags.special) do
        parts[#parts + 1] = string_format("%s %d", bag.reagent and "Reagent Bag" or ("special bag " .. bag.bag), bag.free)
    end
    if ns.Space() then
        parts[#parts + 1] = string_format("missing %d", answer.missing)
    end
    return table_concat(parts, ", ")
end
