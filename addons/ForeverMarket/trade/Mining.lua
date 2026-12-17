local _, FM = ...

-- Mining as a profession (FRV-537). ForeverArtisan's Mining module saves veins, a skill log and each character's skill,
-- but no recipes, so a miner's recipes are built here from the client's own data (trade/MiningData.lua, made by
-- tools/build_mining.py: the smelts and Mining's three camp features), in the shape of ForeverArtisan's recipes, and
-- FM.BuildSources (trade/Sources.lua) takes them as it takes any other profession's: a known smelt is a Craft row and
-- can be a pick, one still to learn a Learn row, and a bar a character can smelt is a crafted material of its other
-- crafts (trade/Calc.lua, one level deep). What each smelt needs besides its ore is in trade/RequirementData.lua by ID:
-- the Forge stands in every city (nothing to own), the Black Forge only in Blackrock Depths, the Molten Foundry is
-- Mining's camp feature.
--   * Which recipes a character knows: the logged-in one's from the client (C_SpellBook.IsSpellKnown of the recipe's
--     spell; SpellBookDocumentation.lua, no secret return), what it learned this session (NEW_RECIPE_LEARNED) and what
--     its profession window listed as learned (R.windowRecipes); another character's as it saved them at its last
--     login or logout (R.charInfo[key].mining, scan/Characters.lua)
--   * Its skill: the logged-in character's from the client (GetProfessions / GetProfessionInfo, skill line 186),
--     another's the higher of what it saved and what ForeverArtisan's Mining data holds for it
--   * Its ways to learn: a trainer ForeverArtisan's contacts saw (a Mining trainer names a smelt by its bar: "Tin Bar"),
--     else the skill of the generator's hand-written list at "any Mining trainer", without a price

local type = type
local pairs = pairs
local ipairs = ipairs
local select = select
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local math_max = math.max

local MINING = 186 -- Mining's skill line
FM.MINING_ANY_TRAINER = "any Mining trainer" -- where a smelt is learned when no trainer of it was seen

-- Everything a call returned, nil ones included: n = how many
local function Pack(...)
    return { n = select("#", ...), ... }
end

-- The logged-in character's Mining rank and cap from the client (GetProfessions, every index it returns, FRV-619;
-- GetProfessionInfo: rank third, cap fourth, skill line seventh); 0 when its professions were read and none is Mining;
-- nil when the client did not answer
local function ClientRank()
    if not (GetProfessions and GetProfessionInfo) then return nil end
    local list = Pack(pcall(GetProfessions)) -- whether it went through, then the indexes
    if not list[1] then return nil end
    for i = 2, list.n do
        local index = list[i]
        if type(index) == "number" and not FM.IsSecret(index) then
            local okInfo, _, _, rank, cap, _, _, line = pcall(GetProfessionInfo, index)
            if okInfo and not FM.IsSecret(line) and line == MINING and type(rank) == "number" and not FM.IsSecret(rank) then
                if type(cap) ~= "number" or FM.IsSecret(cap) then cap = rank end
                return rank, cap
            end
        end
    end
    return 0
end

-- Whether the logged-in character knows a spell (C_SpellBook.IsSpellKnown); nil when the client does not say
local function KnownNow(spell)
    local api = C_SpellBook and C_SpellBook.IsSpellKnown
    if not api then return nil end
    local ok, known = pcall(api, spell)
    if not ok or FM.IsSecret(known) then return nil end
    return known == true
end

-- The logged-in character's Mining for its record (scan/Characters.lua): { skill, max, known = { spell, ... } }; false
-- when the client says it has no Mining; nil when the client did not answer
function FM.MiningRead()
    local skill, cap = ClientRank()
    if skill == nil then return nil end
    if skill <= 0 then return false end
    local known = {}
    for spell in pairs(FM.MINING_RECIPES or {}) do
        if KnownNow(spell) then known[#known + 1] = spell end
    end
    table.sort(known)
    return { skill = skill, max = math_max(cap, skill), known = known, t = FM.Now() }
end

-- A recipe spell's name in the client's language (C_Spell.GetSpellName, as the profession window names a recipe), else
-- the English one of the data
local names = {}
local function SpellName(spell, english)
    if names[spell] then return names[spell] end
    local api = C_Spell and C_Spell.GetSpellName
    local ok, name = false, nil
    if api then ok, name = pcall(api, spell) end
    if ok and type(name) == "string" and name ~= "" and not FM.IsSecret(name) then
        names[spell] = name
        return name
    end
    return english
end

-- An item's name as the client or the AddOn's own records know it, nil while neither does
local function ItemName(key)
    local r = FM.R and FM.R()
    local name = r and type(r.names) == "table" and r.names[key]
    if type(name) == "string" then return name end
    local api = C_Item and C_Item.GetItemNameByID
    if not api then return nil end
    local ok, read = pcall(api, tonumber(key))
    if ok and type(read) == "string" and read ~= "" and not FM.IsSecret(read) then return read end
    return nil
end

-- A character's Mining in the shape of ForeverArtisan's profession data (trade/Sources.lua CharData): { recipes =
-- { [name] = recipe }, skill, skillMax, scanned, log }, nil when it has no Mining or its smelts were never read (another
-- character that has not logged in since 1.150). c: the character (FM.CraftCharacters: current, mining = its saved
-- record), fa: ForeverArtisan's Mining entry of it, window: the recipes its profession window listed as learned
-- ([name] = recipe ID), now: those learned this session (the logged-in character's)
function FM.MiningData(c, fa, window, now)
    local data = FM.MINING_RECIPES
    if type(data) ~= "table" or type(c) ~= "table" then return nil end
    local saved = type(c.mining) == "table" and c.mining or nil
    local rec = saved
    if c.current then
        local live = FM.MiningRead()
        if live == false then return nil end -- the client says: no Mining
        rec = live or saved
    end
    if not rec then return nil end
    local faSkill = type(fa) == "table" and tonumber(fa.skill) or 0
    local skill = math_max(tonumber(rec.skill) or 0, c.current and rec ~= saved and 0 or faSkill)
    if skill <= 0 then return nil end
    local cap = math_max(tonumber(rec.max) or 0, type(fa) == "table" and tonumber(fa.skillMax) or 0, skill)
    local known = {}
    for _, spell in ipairs(type(rec.known) == "table" and rec.known or {}) do
        if type(spell) == "number" then known[spell] = true end
    end
    local recipes = {}
    for spell, d in pairs(data) do
        if type(d) == "table" and d[1] and d[3] then
            local name = SpellName(spell, d.name)
            local reagents = {}
            for i = 3, #d - 1, 2 do reagents[#reagents + 1] = { id = tostring(d[i]), n = d[i + 1] } end
            local learned = known[spell] or (type(window) == "table" and window[name] ~= nil)
                or (type(now) == "table" and now[name] ~= nil)
            recipes[name] = { id = spell, name = name, itemId = tostring(d[1]), makes = d[2] or 1, reagents = reagents,
                learned = learned and true or false,
                -- the object it is cast near, named as a tool (FM.CraftRequirements says by ID what it is)
                tools = d.focus and { { name = d.focus } } or nil,
                -- a camp feature's recipe (FRV-454): its station for the other recipes, its Blueprint teaches it
                group = d.camp and "Camping" or nil }
        end
    end
    return { recipes = recipes, skill = skill, skillMax = cap, scanned = not c.current and tonumber(rec.t) or nil, log = {} }
end

-- The ways to learn as a miner has them: those of the character (routes, by recipe name) and, for each of Mining's
-- recipes (data: FM.MiningData's), the trainers that teach it by its bar's name (a Mining trainer offers "Tin Bar", seen in
-- ForeverArtisan's contacts), else the skill of the generator's list at any Mining trainer, without a price
function FM.MiningRoutes(routes, data)
    local out = {}
    for name, list in pairs(routes or {}) do out[name] = list end
    for name, r in pairs(type(data) == "table" and type(data.recipes) == "table" and data.recipes or {}) do
        if not out[name] then
            local product = ItemName(r.itemId)
            local trainers = {}
            for _, route in ipairs(product and routes and routes[product] or {}) do
                if route.kind == "trainer" then trainers[#trainers + 1] = route end
            end
            local d = FM.MINING_RECIPES and FM.MINING_RECIPES[r.id]
            if trainers[1] then
                out[name] = trainers
            elseif type(d) == "table" and type(d.learn) == "number" then
                out[name] = { { kind = "trainer", req = d.learn, where = FM.MINING_ANY_TRAINER, level = 0 } }
            end
        end
    end
    return out
end
