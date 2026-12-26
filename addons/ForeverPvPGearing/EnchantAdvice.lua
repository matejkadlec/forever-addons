local _, ns = ...

-- What the window says about enchants (FRV-685), no game calls: what an enchant's materials cost, which of the player's
-- characters can make it, and the texts of all that. The ranking and whether a worn piece has the best one are
-- Core.lua's; the prices and the recipes come from Recipes.lua.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local math_floor = math.floor
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

--------------------------------------------------------------------------------
-- The slots
--------------------------------------------------------------------------------

-- [slot] = true where at least one enchant goes
local enchantable = {}
for _, enchant in pairs(ns.ENCHANTS) do
    for _, slot in ipairs(enchant.slots) do
        enchantable[slot] = true
    end
end

function ns.IsEnchantSlot(slot)
    return enchantable[ns.EnchantSlot(slot)] == true
end

-- The spell of an enchantment as it goes on this slot (several recipes share one enchantment), nil when nobody knows it
function ns.SpellOfEnchantment(enchantment, slot)
    local found
    for spell, enchant in pairs(ns.ENCHANTS) do
        if enchant.enchant == enchantment then
            for _, place in ipairs(enchant.slots) do
                if place == ns.EnchantSlot(slot) and spell < (found or spell + 1) then
                    found = spell
                end
            end
        end
    end
    return found or ns.ENCHANT_SPELL[enchantment]
end

-- The best enchants of a slot whose worth is known, at most ns.TOP_ENCHANTS (kind and allowed: ns.RankEnchants)
function ns.TopEnchants(slot, by, kind, allowed)
    local top = {}
    for _, entry in ipairs(ns.RankEnchants(slot, by, kind, allowed)) do
        if entry.value and #top < ns.TOP_ENCHANTS then
            top[#top + 1] = entry
        end
    end
    return top
end

-- Whether a slot has nothing to offer now only because what is worth something there is from content that is not open
function ns.NothingOpen(slot, by, kind)
    if #ns.TopEnchants(slot, by, kind) > 0 then
        return false
    end
    local first = ns.RankEnchants(slot, by, kind, nil, true)[1]
    return first ~= nil and first.value ~= nil
end

-- Why a slot has no enchant to show. by: nil while the game does not tell the class; mine: only those the player's
-- characters can make were asked for
function ns.NoEnchantText(slot, by, kind, mine)
    if by and ns.NothingOpen(slot, by, kind) then
        return L.ENCHANTS_NOT_OPEN
    end
    return mine and L.ENCHANTS_NONE_MINE or L.ENCHANTS_NONE
end

-- Whether a blue piece's seal is in the plan: its epic piece is the aim or a step
function ns.SealInPlan(plan, id)
    local epic = ns.ITEMS[id] and ns.ITEMS[id].epic
    if not (epic and plan) then
        return false
    end
    local function Has(step)
        for _, item in ipairs(step.items) do
            if item == epic then
                return true
            end
        end
        return false
    end
    for _, step in ipairs(plan.steps) do
        if Has(step) then
            return true
        end
    end
    return plan.aim ~= nil and Has(plan.aim)
end

--------------------------------------------------------------------------------
-- What it costs
--------------------------------------------------------------------------------

-- What an enchant's materials cost: { copper, missing = { the materials without a price } }, nil for one nobody makes.
-- priceOf(item) gives copper or nil
function ns.EnchantCost(spell, priceOf)
    local reagents = ns.ENCHANTS[spell].reagents
    if not reagents then
        return nil
    end
    local cost = { copper = 0, missing = {} }
    for _, reagent in ipairs(reagents) do
        local price = priceOf(reagent[1])
        if price then
            cost.copper = cost.copper + price * reagent[2]
        else
            cost.missing[#cost.missing + 1] = reagent[1]
        end
    end
    return cost
end

-- That cost as text: "12g 30s", "at least 12g 30s (no price for Nexus Crystal)", "price unknown". From one gold on without
-- copper. name(item) gives a material's name; without it the missing ones are not named
function ns.CostText(cost, name)
    local copper = math_floor(cost.copper + 0.5)
    if copper <= 0 then
        return L.COST_UNKNOWN
    elseif copper >= 10000 then
        copper = math_floor(copper / 100 + 0.5) * 100
    end
    local text = ns.PriceText({ gold = copper })
    if #cost.missing == 0 then
        return text
    end
    text = string_format(L.COST_AT_LEAST, text)
    if not name then
        return text
    end
    local names = {}
    for i, item in ipairs(cost.missing) do
        names[i] = name(item)
    end
    return text .. " " .. string_format(L.COST_MISSING, table_concat(names, ", "))
end

-- "2x Large Radiant Shard, 8x Dream Dust", "" for one nobody makes
function ns.MaterialsText(spell, name)
    local parts = {}
    for i, reagent in ipairs(ns.ENCHANTS[spell].reagents or {}) do
        parts[i] = string_format(L.ENCHANT_MATERIAL, reagent[2], name(reagent[1]))
    end
    return table_concat(parts, ", ")
end

--------------------------------------------------------------------------------
-- Who can make it
--------------------------------------------------------------------------------

-- The recipe a character has to know for an enchant, nil for one from a quest or a drop. A kit's or scope's is the spell
-- that makes it, not its Use
function ns.EnchantRecipe(spell)
    local enchant = ns.ENCHANTS[spell]
    return enchant.profession and (enchant.recipe or spell) or nil
end

-- [recipe] = true for every recipe of the data: the ones worth saving of a character
ns.ENCHANT_RECIPES = {}
for spell in pairs(ns.ENCHANTS) do
    local recipe = ns.EnchantRecipe(spell)
    if recipe then
        ns.ENCHANT_RECIPES[recipe] = true
    end
end

-- Who of the saved characters can make an enchant for this one, by first name: the character itself as "You" first.
-- Only those of its realm and faction: the others cannot trade with it
function ns.EnchantMakers(spell, characters, char)
    local recipe, names, realm = ns.EnchantRecipe(spell), {}, nil
    if not recipe then
        return names
    end
    for key, other in pairs(characters) do
        if other == char then
            realm = key:match("^(.-)%-")
        end
    end
    local you = false
    for key, other in pairs(characters) do
        if type(other) == "table" and type(other.recipes) == "table" and other.recipes[recipe] then
            local place, name = key:match("^(.-)%-(%S+)")
            if other == char then
                you = true
            elseif name and place == realm and (not other.faction or not char.faction or other.faction == char.faction) then
                names[#names + 1] = name
            end
        end
    end
    table_sort(names)
    if you then
        table.insert(names, 1, L.ENCHANT_YOU)
    end
    return names
end

-- Where an enchant comes from: "Enchanting 280, from a formula", "Leatherworking about 90, from a trainer", "from a quest
-- or a drop"
function ns.EnchantSource(spell)
    local enchant = ns.ENCHANTS[spell]
    if not enchant.profession then
        return L.ENCHANT_FOUND
    end
    return string_format(enchant.yellow and L.ENCHANT_SKILL_ABOUT or L.ENCHANT_SKILL, enchant.profession, enchant.skill,
        enchant.yellow and L.ENCHANT_TRAINER or L.ENCHANT_TAUGHT[enchant.profession])
end

-- "Elfiehu can make it (Enchanting 280, from a formula)", else "needs Enchanting 280, from a formula"
function ns.MakersText(spell, makers)
    local source = ns.EnchantSource(spell)
    if #makers > 0 then
        return string_format(L.ENCHANT_MAKERS, table_concat(makers, ", "), source)
    end
    return ns.ENCHANTS[spell].profession and string_format(L.ENCHANT_NEEDS, source) or source
end

-- "Greater Agility" of "Enchant Boots - Greater Agility": where the slot is shown beside it
function ns.EnchantShortName(spell)
    return (ns.ENCHANTS[spell].name:gsub("^Enchant [^%-]+ %- ", ""))
end
