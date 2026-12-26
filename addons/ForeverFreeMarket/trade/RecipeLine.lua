local _, FM = ...

-- What Forever Free Market says about the recipe selected in Blizzard's profession window (FRV-499; ui/RecipeLine.lua
-- draws it): the numbers of the recipe's row on the Craft tab, and the AH materials still to buy for a number of crafts.
-- Plain Lua: no frame, no event.

local type = type
local ipairs = ipairs
local tonumber = tonumber
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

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

-- A row's two numbers: what one craft's materials cost and one craft's profit after the AH's cut; nil for one that has no
-- price yet
function FM.RecipeNumbers(row)
    return row.cost, row.profit
end

-- The AH materials still to buy for a number of crafts: { { key, need }, ... } in the recipe's order, each item once. A
-- material the row crafts itself counts by its own materials, for the crafts that make what you lack of it; vendor
-- materials are none, and of one the AH has only a few units of under the vendor's price just those (FRV-887).
-- heldOf(key): the units you hold, each used once
function FM.RecipeNeeds(row, crafts, heldOf)
    local list, at, left = {}, {}, {}
    crafts = math_max(1, math_floor(tonumber(crafts) or 1))
    -- the units still missing once what you hold is used
    local function Missing(key, units)
        if left[key] == nil then left[key] = math_max(0, tonumber(heldOf and heldOf(key)) or 0) end
        local used = math_min(left[key], units)
        left[key] = left[key] - used
        return units - used
    end
    local most = {} -- the most to buy of an item at the AH, where a vendor has the rest
    local function Buy(key, units)
        if units <= 0 then return end
        if not at[key] then
            at[key] = #list + 1
            list[at[key]] = { key = key, need = 0 }
        end
        list[at[key]].need = math_min(list[at[key]].need + units, most[key] or math.huge)
    end
    local function Add(parts, runs)
        for _, m in ipairs(parts) do
            local units = m.src ~= "vendor" and Missing(m.key, (tonumber(m.n) or 0) * runs) or 0
            if m.src == "craft" and type(m.parts) == "table" then
                -- (sure: what one craft makes at least, as a plan counts it)
                if units > 0 then Add(m.parts, math_ceil(units / math_max(1, tonumber(m.sure or m.makes) or 1) - 1e-9)) end
            else
                if m.atVendor then most[m.key] = m.of - m.atVendor end
                Buy(m.key, units)
            end
        end
    end
    local parts = type(row.parts) == "table" and row.parts or {}
    Add(parts, crafts)
    -- a material without any price stops the pricing: it and the reagents after it, unless a vendor sells them
    if row.missing and type(row.craft) == "table" then
        local priced = {}
        for _, m in ipairs(parts) do priced[m.key] = true end
        for _, g in ipairs(row.craft.reagents or {}) do
            if not priced[g.key] and not FM.VendorUnit(g.key, false) then Buy(g.key, Missing(g.key, (tonumber(g.n) or 0) * crafts)) end
        end
    end
    return list
end
