local _, ns = ...

-- Your bags as the bag space check reads them (FRV-653; the check itself is Space.lua, without game calls): the normal
-- bags, the Reagent Bag and other special bags (a herb bag, a quiver), each recipe's product, stack sizes, and the last
-- answer, worked out again only when your bags or the queue changed. The bank is never counted. Also what the rows'
-- materials need of the client (FRV-789; the count is Core.lua's): the recipes you know and each row's materials.

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local select = select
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

-- What one craft of a recipe makes: itemID, the most units and the least; nil for an enchantment or an unknown recipe
local function ProductOf(recipeID)
    local product = products[recipeID]
    if product then
        return product.itemID, product.count, product.least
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
    local count, least = Num(schematic.quantityMax) or 1, Num(schematic.quantityMin) or 1
    product = { itemID = itemID, count = count >= 1 and count or 1, least = least >= 1 and least or 1 }
    products[recipeID] = product
    return product.itemID, product.count, product.least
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
-- Recipes you know (FRV-789)
--------------------------------------------------------------------------------

-- The game lists recipes only for the profession window that is open (GetFilteredRecipeIDs, narrowed by the window's
-- search and filters), so the learned ones seen there are kept per character (ForeverCraftQueueDB.known). One leaves
-- again only when the game says, while its profession is open, that you do not know it (the profession given up and
-- learned again, FRV-999), never for missing from the list. What each makes and needs is read from its schematic when
-- a row asks for it.

-- Seconds after the window's events before its list is read (they come in bursts)
local WINDOW_SETTLE = 0.5

-- itemID -> the known recipes that make it ({ recipeID, skillLine, profession, count }), nil until a row asks or after
-- the known recipes changed
local makers

-- A recipe's name and icon: the profession window's, else its spell's
local function RecipeLook(recipeID)
    local api = C_TradeSkillUI
    local ok, info
    if api and api.GetRecipeInfo then
        ok, info = pcall(api.GetRecipeInfo, recipeID)
    end
    info = ok and type(info) == "table" and info or {}
    local name, icon = info.name, info.icon
    if ns.IsSecret(name) or type(name) ~= "string" or name == "" then
        name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(recipeID)
    end
    if not Num(icon) then
        icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(recipeID)
    end
    if ns.IsSecret(name) or type(name) ~= "string" then
        name = nil
    end
    return name, Num(icon)
end

-- The skill lines of the professions you have now, each with your skill (what raises it included; true when the client
-- hides it), nil when the client does not tell (a profession you gave up keeps its saved recipes, but they are not
-- offered)
local function YourSkillLines()
    if not (GetProfessions and GetProfessionInfo) then
        return nil
    end
    local lines
    local indexes = { GetProfessions() }
    for position = 1, 10 do
        local index = Num(indexes[position])
        if index then
            local _, _, rank, _, _, _, skillLine, modifier = GetProfessionInfo(index)
            skillLine, rank = Num(skillLine), Num(rank)
            if skillLine then
                lines = lines or {}
                lines[skillLine] = rank and rank + (Num(modifier) or 0) or true
            end
        end
    end
    return lines
end

-- Your skill in a profession, false when you do not have it, nil when the client does not tell
function ns.SkillOf(skillLine)
    local lines = YourSkillLines()
    if not lines then
        return nil
    end
    local rank = lines[skillLine]
    if rank == true then
        return nil
    end
    return rank or false
end

-- The recipes you know that make an item, with their materials (Core.lua's makersOf); one whose materials the client
-- does not tell is left out, and one of the open profession that the game says you do not know (what it says of a
-- closed profession's recipes is not known, so those are taken as saved)
local function MakersOf(itemID)
    if not makers then
        makers = {}
        for skillLine, profession in pairs(ns.KnownRecipes()) do
            for recipeID in pairs(profession.recipes) do
                local product, _, least = ProductOf(recipeID)
                if product then
                    local list = makers[product] or {}
                    makers[product] = list
                    list[#list + 1] = { recipeID = recipeID, skillLine = skillLine, profession = profession.name, count = least }
                end
            end
        end
        for _, list in pairs(makers) do
            table.sort(list, function(a, b) return a.recipeID < b.recipeID end)
        end
    end
    local yours
    local open = ns.OpenSkillLine()
    local found = {}
    for _, maker in ipairs(makers[itemID] or {}) do
        yours = yours or YourSkillLines() or false
        if (not yours or yours[maker.skillLine])
            and not (maker.skillLine == open and ns.IsUnlearned(maker.recipeID)) then
            if not maker.reagents or #maker.reagents == 0 then
                maker.reagents = ns.ReadReagents(maker.recipeID)
                maker.name, maker.icon = RecipeLook(maker.recipeID)
                maker.name = maker.name or ns.NameOf(itemID)
            end
            if #maker.reagents > 0 then
                found[#found + 1] = maker
            end
        end
    end
    return found
end

-- The game says you learned a recipe (NEW_RECIPE_LEARNED, or its open profession): a row that waited for it is a normal
-- one from now on (FRV-1306). Returns true for such a row; the window's reading keeps every other recipe
function ns.RecipeLearned(recipeID)
    if ns.IsSecret(recipeID) then
        return false
    end
    local index = ns.FindRow(ns.Queue(), recipeID)
    local row = index and ns.Queue()[index]
    if not (row and row.unlearned) then
        return false
    end
    row.unlearned = nil
    local known = ns.KnownRecipes()
    local profession = known[row.skillLine] or { name = row.profession, recipes = {} }
    known[row.skillLine] = profession
    profession.recipes[recipeID] = true
    makers = nil
    ns.RequestRefresh()
    return true
end

-- Keep the learned recipes the open profession window lists (your own window only) and those your rows wait for, which
-- the window's search can hide, and drop the saved ones of its profession that the game says you do not know
local function ReadWindow()
    local api = C_TradeSkillUI
    local skillLine = ns.OpenSkillLine()
    if not (skillLine and api.GetFilteredRecipeIDs and api.GetRecipeInfo)
        or (api.IsTradeSkillGuildMember and api.IsTradeSkillGuildMember() == true) then
        return
    end
    local ok, ids = pcall(api.GetFilteredRecipeIDs)
    if not ok or type(ids) ~= "table" then
        return
    end
    for _, row in ipairs(ns.Queue()) do
        if row.unlearned and row.skillLine == skillLine and ns.LearnedOf(row.recipeID) then
            ns.RecipeLearned(row.recipeID)
        end
    end
    local known = ns.KnownRecipes()
    local profession = known[skillLine]
    local changed = false
    for recipeID in pairs(profession and profession.recipes or {}) do
        if ns.IsUnlearned(recipeID) then
            -- a field set to nil in its own loop is allowed (next)
            profession.recipes[recipeID] = nil
            changed = true
        end
    end
    for _, recipeID in ipairs(ids) do
        if not ns.IsSecret(recipeID) and ns.IsPositiveInteger(recipeID)
            and not (profession and profession.recipes[recipeID]) then
            local okInfo, info = pcall(api.GetRecipeInfo, recipeID)
            if okInfo and type(info) == "table" and not ns.IsSecret(info.learned) and info.learned == true then
                if not profession then
                    local base = api.GetBaseProfessionInfo()
                    local name = type(base) == "table" and base.professionName
                    profession = { name = not ns.IsSecret(name) and type(name) == "string" and name or nil, recipes = {} }
                    known[skillLine] = profession
                end
                profession.recipes[recipeID] = true
                changed = true
            end
        end
    end
    if changed then
        makers = nil
        ns.RequestRefresh()
    end
end

local windowQueued = false

-- The profession window opened or its list changed: read it in a moment
function ns.WindowRecipesSoon()
    if windowQueued then
        return
    end
    windowQueued = true
    C_Timer.After(WINDOW_SETTLE, function()
        windowQueued = false
        ReadWindow()
    end)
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

-- The queue as one string: a new one asks for a new answer (u: not learned, c: on cooldown, o: one craft, then
-- its cooldown)
local function QueueKey(queue)
    local parts = {}
    for index, row in ipairs(queue) do
        parts[index] = string_format("%d:%d%s", row.recipeID, row.count,
            ns.NotLearned(row) and "u" or ns.CooldownOf(row.recipeID, row.skillLine) and "c"
                or ns.CastsOf(row.recipeID) and "o" or "")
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
                countOf = ns.CountOf, maxStack = MaxStack, productOf = ProductOf, cooldownOf = ns.CooldownOf,
                castsOf = ns.CastsOf, notLearned = ns.NotLearned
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

--------------------------------------------------------------------------------
-- Each row's materials (FRV-789)
--------------------------------------------------------------------------------

-- What the play of the materials asks the game: of a product only the units a craft makes for sure count
local MATERIALS_GAME = {
    countOf = ns.CountOf,
    cooldownOf = ns.CooldownOf,
    castsOf = ns.CastsOf,
    notLearned = ns.NotLearned,
    makersOf = MakersOf,
    productOf = function(recipeID)
        local itemID, _, least = ProductOf(recipeID)
        return itemID, least
    end
}

local materials

-- What every row of the queue has when Process queue comes to it (Core.lua: ns.QueueMaterials). For a moment after a
-- craft the last answer stays, as for the bag space: the craft has left the queue and its product is not in the bags
-- yet. fresh: of this very moment in any case
function ns.Materials(fresh)
    local queue = ns.Queue()
    if fresh then
        return ns.QueueMaterials(queue, MATERIALS_GAME)
    end
    local keep = materials ~= nil and GetTime() < holdUntil
    for _, row in ipairs(queue) do
        -- a row added in that moment is not in it
        keep = keep and materials.rows[row.recipeID] ~= nil
    end
    if not keep then
        materials = ns.QueueMaterials(queue, MATERIALS_GAME)
    end
    return materials
end
