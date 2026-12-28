local _, FM = ...

-- What Forever Free Market says about the recipe selected in Blizzard's profession window (FRV-499; ui/RecipeLine.lua
-- draws it): the numbers of the recipe's row on the Craft tab. Plain Lua: no frame, no event.

local type = type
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

-- A row's two numbers: what one craft's materials cost and one craft's profit after the AH's cut; nil for one that has no
-- price yet
function FM.RecipeNumbers(row)
    return row.cost, row.profit
end
