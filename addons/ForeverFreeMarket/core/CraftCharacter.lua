local _, FM = ...

-- What the tabs ask of a craft: its profession, whose recipe it is and what it makes on average

local type = type
local ipairs = ipairs

---------------------------------------------------------------- the character of a craft (FRV-12, trade/sources/Build.lua)

-- Whether a craft is of a profession (its short name, "LW"; nil: any profession). Whose it is decides the character
-- dropdown (FRV-622, trade/Crafters.lua)
function FM.CraftInProf(craft, value)
    return value == nil or (type(craft) == "table" and craft.prof == value)
end

-- fn(row) for every row of a list and every other character's row of the same products (FRV-622: row.variants,
-- trade/Crafters.lua)
function FM.EachCrafterRow(rows, fn)
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        for _, v in ipairs(type(row.variants) == "table" and row.variants or { row }) do fn(v) end
    end
end

-- The profession chosen in the dropdown (settings.tableProf): its short name, nil for any (which of its two "any" entries
-- shows then: FM.ProfessionEntry, trade/Crafters.lua). Until 1.163 another
-- character's profession was an entry of its own ("LW@Bankalt", FRV-12): read as the profession (FRV-622)
function FM.TableProf(settings)
    local value = type(settings) == "table" and settings.tableProf or nil
    if type(value) ~= "string" then return nil end
    return value:match("^([^@]+)")
end

-- The name of the character whose recipe a craft is when that is not the logged-in one (FRV-12), else nil
function FM.CraftOtherChar(craft)
    if type(craft) ~= "table" or not craft.other then return nil end
    return craft.charName or craft.char
end

-- What one craft makes on average (FRV-412): craft.yield where a Legacy perk adds to it (Master Chef on a Cooking
-- recipe, trade/Legacy.lua, set by FM.BuildSources), else craft.makes, the sure whole number; 1 without either. Values
-- per unit (cost, profit, Min. price, gold per hour) and the crafts a material is priced for take it; what must hold
-- for sure keeps craft.makes, and so do a Picks plan's units, crafts and materials (FRV-477)
function FM.CraftYield(craft)
    if type(craft) ~= "table" then return 1 end
    return craft.yield or craft.makes or 1
end

-- The crafts n units take at a craft's average yield (FRV-412): ceil(n / yield), a hair under a whole number counted
-- as that number (1.3 x 10 is not exactly 13 in floating point)
function FM.CraftRunsFor(craft, n)
    return math.ceil(n / FM.CraftYield(craft) - 1e-9)
end

-- Whether a craft makes a different number on average than for sure (a Legacy perk's extra results, FRV-412): a Picks
-- plan then names the extra units in percent, "make 200 (+20%)" (FRV-477)
function FM.CraftYieldAverage(craft)
    return type(craft) == "table" and craft.yield ~= nil and craft.yield ~= (craft.makes or 1)
end

-- The level of a craft's character (FRV-12): yours now, another character's as last saved (nil: not known)
function FM.CraftLevel(craft)
    if type(craft) == "table" and craft.other then return craft.charLevel end
    return FM.PlayerLevel()
end

-- A craft's character in its class color ("Bankalt"): another character's, nil for the logged-in one
function FM.CraftCharLabel(craft)
    if type(craft) ~= "table" or not craft.other then return nil end
    local name = craft.charName or craft.char
    if not name then return nil end
    return FM.CharacterLabel and FM.CharacterLabel({ name = name, class = craft.charClass }) or name
end
