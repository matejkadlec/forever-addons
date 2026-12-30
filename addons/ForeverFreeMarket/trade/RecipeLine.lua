local _, FM = ...

-- What Forever Free Market says about the recipe selected in Blizzard's profession window (FRV-499; ui/RecipeLine.lua
-- draws it): the numbers of the recipe's row on the Craft tab, else the ones that row would have (FRV-1258: a recipe just
-- learned, an enchant, the marketplace not opened yet), worked out for this one recipe by the steps of the pass that makes
-- the rows (trade/calc/). No pass starts for it (FRV-721). Plain Lua: no frame, no event.

local TC = FM.TradeCalc
local type = type
local pairs = pairs
local ipairs = ipairs

-- The Craft tab's row of a recipe (its spell, the ID the profession window names it by) as this character makes it, and the
-- tab's ID; the Learn tab's for one not learned yet (FRV-939: the window lists those too). nil when Forever Free Market does
-- not know the recipe or has no numbers yet
function FM.RecipeRow(spell)
    local trade = FM.trade
    if type(spell) ~= "number" or type(trade) ~= "table" then return nil end
    for _, tab in ipairs({ "latest", "learn" }) do
        for _, row in ipairs(trade[tab == "latest" and "crafts" or tab] or {}) do
            for _, v in ipairs(type(row.variants) == "table" and row.variants or { row }) do
                local craft = v.craft
                if type(craft) == "table" and craft.spell == spell and not FM.CraftOtherChar(craft) then return v, tab end
            end
        end
    end
    return nil
end

---------------------------------------------------------------- a recipe without a row

-- This character's crafts of the sources by their spell. The lists of rows hold one character's craft of each product, the
-- variants everybody's
local function BySpell(sources)
    local out = {}
    local function Add(list)
        for _, craft in ipairs(list or {}) do
            if craft.spell and not FM.CraftOtherChar(craft) then out[craft.spell] = out[craft.spell] or craft end
        end
    end
    Add(sources.crafts)
    Add(sources.later)
    for _, list in pairs(sources.variants or {}) do Add(list) end
    return out
end

-- What was worked out, by spell, until the prices, the recipes, the settings or the budget change: { sig, budget, sources,
-- own (the recipes that craft the materials), crafts (BySpell), numbers }
local kept

local function Kept(now)
    local sources = FM.Sources()
    local budget = FM.PlanFunds(now).budget
    -- (your posts and sales are left out: a row reads only its pace from them)
    if not (kept and kept.budget == budget and kept.sources == sources and TC.Unchanged(kept.sig, now, false)) then
        kept = { sig = FM.RowsSignature(now), budget = budget, sources = sources, crafts = BySpell(sources), numbers = {},
            own = sources.byChar and (sources.byChar[sources.me] or {}) or sources.byKey or {} }
    end
    return kept
end

-- A recipe as a craft of the rows: the sources' own, else made of the window's data (an enchant, which makes no item and has
-- no key; a second recipe of one product). nil: the client has not told its reagents
local function CraftOf(spell, crafts)
    local craft = crafts[spell]
    if craft then return craft end
    local s = FM.RecipeSchematic(spell, true)
    return s and { key = s.key, reagents = s.reagents, makes = s.least, spell = spell, learned = true } or nil
end

-- The numbers of a recipe as the pass works out its row: { key (nil: it makes no item), cost, missing, sell, profit }
local function WorkOut(spell, now)
    local k = Kept(now)
    local numbers = k.numbers[spell]
    if numbers then return numbers end
    local craft = CraftOf(spell, k.crafts)
    if not craft then return nil end
    local view = TC.PlanView(FM.R().last)
    local row
    if craft.key then
        row = TC.CraftRow(craft, view, k.budget, k.own)
        TC.JudgeSell(row, nil, now)
    else
        row = { craft = craft }
        TC.PriceBatch(row, view, k.budget, k.own)
    end
    numbers = { key = craft.key, cost = row.cost, sell = row.sell, profit = row.profit }
    if not row.cost then
        -- the row stops at the first material without a price: here all of them are named
        numbers.missing = {}
        for _, g in ipairs(craft.reagents) do
            if not FM.MaterialUnit(g.key, g.n * TC.BATCH, view, nil, k.own) then
                numbers.missing[#numbers.missing + 1] = g.key
            end
        end
    end
    k.numbers[spell] = numbers
    return numbers
end

---------------------------------------------------------------- what the window says

-- What the AH can say of a recipe's product (key; nil: an enchant): "none" for what it never takes (soulbound, a quest
-- item), "profit" with a sell price, "never" for one nobody lists and no sale is known of, "wait" while the client has not
-- told whether it can be sold
local function SaleOf(key, sell)
    if not key or FM.NeverSellable(key) then return "none" end
    if sell then return "profit" end
    local id = FM.ItemIDFromKey(key)
    local known = C_Item and C_Item.IsItemDataCachedByID
    if id and known and not known(id) then return "wait" end
    return "never"
end

-- The numbers of a recipe: { row and tab (its row, when they are that row's), key, cost of one craft's materials, missing (the
-- keys of the materials without a price, when there is no cost), sale (SaleOf), profit of one craft after the AH's cut }.
-- { unscanned = true } without any prices; nil while the client has not told the recipe's reagents
function FM.RecipeNumbers(spell)
    local row, tab = FM.RecipeRow(spell)
    if row and row.cost then
        return { row = row, tab = tab, key = row.key, cost = row.cost, profit = row.profit, sale = SaleOf(row.key, row.sell) }
    end
    if type(spell) ~= "number" then return nil end
    if not TC.HasSnapshot() then return { unscanned = true } end
    local n = WorkOut(spell, FM.Now())
    if not n then return nil end
    return { key = n.key, cost = n.cost, missing = n.missing, profit = n.profit, sale = SaleOf(n.key, n.sell) }
end
