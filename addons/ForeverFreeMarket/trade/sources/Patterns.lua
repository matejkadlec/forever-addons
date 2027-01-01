local _, FM = ...

-- What the market table tracks, read live from the ForeverArtisan AddOns (nothing to update by hand):
--   * crafts: every recipe of the current character's professions, learned ones plus recipes that can be
--     learned now (trainer, vendor pattern or a pattern on the AH, up to the current skill cap); since 1.99 (FRV-12)
--     those of your other characters too, one row per product (FM.BuildSources)
--   * vendor offers: what vendors sell for gold (ForeverArtisan_Contacts), for reagent costs and resell
-- Missing AddOns or changed formats just leave a list empty.

-- Split by responsibility into trade/sources/*.lua (FRV-1070; one trade/Sources.lua until 1.229.3), loaded in the .toc's
-- order: Patterns (this file: the professions, a pattern's recipe by its item ID, what a recipe asks of your level),
-- Specs, Reputation, Vendors, CraftStations, Merchant, Build, Changes, Items, Owned; the head of each says what it holds.
-- The files share their top-level locals as fields of FM.TradeSources (TS): each file takes what it needs from the files
-- before it at its top and hands on what the files after it use at its end. What functions assign to stays within one file

FM.TradeSources = {} -- the files of trade/sources/ share their top-level locals here
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local string_find = string.find
local string_match = string.match

-- line: the profession's skill line (the IDs of ui/OpenRecipe.lua's SKILL_LINES and FM.PATTERN_SKILL_LINES); smelts:
-- Mining (FRV-537), whose recipes come from the client's data (trade/Mining.lua: ForeverArtisan saves none); icon: its
-- icon while the client names none (FM.ProfessionIcon)
local PROFESSIONS = {
    { db = "ForeverArtisanLeatherworkingDB", name = "Leatherworking", short = "LW", line = 165, icon = "INV_Misc_ArmorKit_17" },
    { db = "ForeverArtisanCookingDB", name = "Cooking", short = "Cook", line = 185, icon = "INV_Misc_Food_15" },
    { db = "ForeverArtisanFirstAidDB", name = "First Aid", short = "FA", line = 129, icon = "Spell_Holy_SealOfSacrifice" },
    { db = "ForeverArtisanTailoringDB", name = "Tailoring", short = "Tail", line = 197, icon = "Trade_Tailoring" },
    { db = "ForeverArtisanBlacksmithingDB", name = "Blacksmithing", short = "BS", line = 164, icon = "Trade_BlackSmithing" },
    { db = "ForeverArtisanAlchemyDB", name = "Alchemy", short = "Alch", line = 171, icon = "Trade_Alchemy" },
    { db = "ForeverArtisanEngineeringDB", name = "Engineering", short = "Eng", line = 202, icon = "Trade_Engineering" },
    { db = "ForeverArtisanMiningDB", name = "Mining", short = "Mine", line = 186, icon = "Trade_Mining", smelts = true },
}
FM.PROFESSIONS = PROFESSIONS

-- A profession's own icon (FRV-1340), by its English name as FM.PROFESSIONS has it: the client's for its skill line, which
-- needs neither the profession nor the client's language; nil for a name that is no profession here
function FM.ProfessionIcon(name)
    for _, prof in ipairs(PROFESSIONS) do
        if prof.name == name then
            local api = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillTexture
            local ok, icon = false, nil
            if api then ok, icon = pcall(api, prof.line) end
            if ok and not FM.IsSecret(icon) and (type(icon) == "number" and icon > 0 or type(icon) == "string" and icon ~= "") then return icon end
            return "Interface\\Icons\\" .. prof.icon
        end
    end
    return nil
end

-- The professions' names in the client's language (FRV-433: Forever's realms have French, German, Spanish, Russian and
-- Portuguese players), which a trainer's skill requirement (ForeverArtisan Contacts' skillReq, the client's
-- GetTrainerServiceSkillReq) and a pattern's "Requires Leatherworking (200)" line use: English name -> the client's,
-- from C_TradeSkillUI.GetTradeSkillDisplayName(skill line); kept once all of them answered
local localNames
local function LocalNames()
    if localNames then return localNames end
    local api = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName
    local out, n = {}, 0
    for _, prof in ipairs(PROFESSIONS) do
        local ok, name = false, nil
        if api then ok, name = pcall(api, prof.line) end
        if ok and type(name) == "string" and name ~= "" and not FM.IsSecret(name) then
            out[prof.name] = name
            n = n + 1
        end
    end
    if n == #PROFESSIONS then localNames = out end
    return out
end

-- ForeverFreeMarket's (English) name of a profession, named in the client's language or in English; nil for any other
-- (Enchanting, a class trainer's skills)
local function ProfessionOf(name)
    if type(name) ~= "string" or name == "" then return nil end
    local names = LocalNames()
    for _, prof in ipairs(PROFESSIONS) do
        if prof.name == name or names[prof.name] == name then return prof.name end
    end
    return nil
end
FM.ProfessionOf = ProfessionOf -- for the tests

-- The skill a requirement line asks for in a profession: "Requires Leatherworking (200)", or the same in the client's
-- language ("Benötigt Lederverarbeitung (200)"), found by the profession's name in either; nil without one
local function EscapePattern(text)
    return (string.gsub(text, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end
local function SkillInText(text, profName)
    local own = LocalNames()[profName]
    local req = own and own ~= profName and tonumber(string_match(text, EscapePattern(own) .. " %((%d+)%)"))
    return req or tonumber(string_match(text, EscapePattern(profName) .. " %((%d+)%)"))
end

-- "Already known" in the client's language (ITEM_SPELL_KNOWN): what a pattern's tooltip says once you know its recipe
local function Known()
    return type(ITEM_SPELL_KNOWN) == "string" and ITEM_SPELL_KNOWN ~= "" and ITEM_SPELL_KNOWN or "Already known"
end

-- Whether a vendor's item is a recipe item (pattern, plans, recipe, ...), in any client language (FRV-433): the client's
-- data of patterns (FM.PATTERN_SKILL, by item ID), the item type ForeverArtisan saved ("Recipe" on an English client),
-- else its item class (Enum.ItemClass.Recipe, 9: C_Item.GetItemInfoInstant)
local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
local function IsPattern(itemType, id)
    id = tonumber(id)
    if id and FM.PATTERN_SKILL and FM.PATTERN_SKILL[id] then return true end
    if itemType == "Recipe" then return true end
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not (id and instant) then return false end
    local ok, _, _, _, _, _, classID = pcall(instant, id)
    return ok and classID == RECIPE_CLASS or false
end

-- recipe items: "Pattern: Tanning Rack", "Recipe: Smoked Sagefish", ...; "Blueprint: Sewing Machine" teaches the
-- Camping recipe of a crafting station (FRV-454)
local RECIPE_PREFIXES = { "Pattern", "Recipe", "Manual", "Plans", "Formula", "Schematic", "Blueprint" }

-- ForeverArtisan stores arrays both as Lua arrays and as {"1"=..., "2"=...} after some saves
local function List(t)
    if type(t) ~= "table" then return {} end
    if #t > 0 then return t end
    local out, keys = {}, {}
    for k in pairs(t) do
        local n = tonumber(k)
        if n then keys[#keys + 1] = n end
    end
    table.sort(keys)
    for i, n in ipairs(keys) do out[i] = t[n] or t[tostring(n)] end
    return out
end
FM.List = List

local function RecipeCount(data)
    local n = 0
    for _ in pairs(type(data.recipes) == "table" and data.recipes or {}) do n = n + 1 end
    return n
end

-- The character's entry of a ForeverArtisan profession DB: of its entries (FM.ArtisanEntries, core/Player.lua) the
-- recipes of the one read last (scanned; then the one with more recipes), the highest skill and skill cap of any
-- (they only grow). who: another character of yours (FRV-12, FM.CraftCharacters), nil for the logged-in one
local function CharData(db, who)
    local entries = FM.ArtisanEntries(db, who)
    if #entries <= 1 then return entries[1] end
    local best
    for _, data in ipairs(entries) do
        local scanned, bestScanned = tonumber(data.scanned) or -1, best and (tonumber(best.scanned) or -1)
        if not best or scanned > bestScanned or (scanned == bestScanned and RecipeCount(data) > RecipeCount(best)) then
            best = data
        end
    end
    local merged = { recipes = best.recipes, skill = best.skill, skillMax = best.skillMax, scanned = best.scanned, log = {} }
    for _, data in ipairs(entries) do
        if (tonumber(data.skill) or 0) > (tonumber(merged.skill) or 0) then merged.skill = data.skill end
        if (tonumber(data.skillMax) or 0) > (tonumber(merged.skillMax) or 0) then merged.skillMax = data.skillMax end
        -- the crafts each entry counted add up (FRV-106)
        for name, e in pairs(type(data.log) == "table" and data.log or {}) do
            local n = type(e) == "table" and tonumber(e.n) or 0
            merged.log[name] = { n = (merged.log[name] and merged.log[name].n or 0) + n }
        end
    end
    return merged
end

-- How often ForeverArtisan saw you craft a recipe (its per-recipe log, { n = crafts }); 0 when it says nothing
local function CraftsSeen(data, recipeName)
    local e = type(data.log) == "table" and data.log[recipeName]
    return type(e) == "table" and tonumber(e.n) or 0
end

local function RecipeName(itemName)
    if type(itemName) ~= "string" then return nil end
    for _, prefix in ipairs(RECIPE_PREFIXES) do
        local rest = string_match(itemName, "^" .. prefix .. ": (.+)$")
        if rest then return rest end
    end
    return nil
end
FM.RecipeNameOf = RecipeName -- the recipe a pattern item's name teaches (trade/QuestieVendors.lua, FRV-199)

---------------------------------------------------------------- a pattern's recipe by item ID (FRV-458)
-- A pattern is matched to its recipe by the spell it teaches, from the client's own data (trade/PatternData.lua, made by
-- tools/build_patterns.py: FM.PATTERN_SPELL by item ID, FM.PATTERN_RECIPE and FM.PATTERN_REP), and the recipe's spell
-- is ForeverArtisan's recipe id: no item name or tooltip text is read, so it works in every client language. Only an
-- item the data does not have (a later client patch before the data is made again) is still found by its English name
-- ("Pattern: ...", RecipeName). The caches share one table: the one file's main chunk was near Lua 5.1's 200
-- locals until FRV-1070
local patternCache = {
    artisan = {},  -- [spell] = ForeverArtisan's recipe name (the profession window's), set by FM.BuildSources
    spells = {},   -- [spell] = the client's name of it (C_Spell.GetSpellName)
    factions = {}, -- [faction ID] = the client's name of it
}

-- The recipe spell a pattern item teaches, nil for an item the data does not have
local function PatternSpell(id)
    local spells = FM.PATTERN_SPELL
    return spells and spells[tonumber(id) or -1] or nil
end
FM.PatternSpell = PatternSpell -- trade/QuestieVendors.lua

-- A recipe spell's name in the client's language: ForeverArtisan's, else the client's (C_Spell.GetSpellName: the
-- profession window names a recipe by its spell, as NEW_RECIPE_LEARNED's is named); nil when neither has one
local function RecipeOfSpell(spell)
    if not spell then return nil end
    local name = patternCache.artisan[spell] or patternCache.spells[spell]
    if name then return name end
    local api = C_Spell and C_Spell.GetSpellName
    local ok, read = false, nil
    if api then ok, read = pcall(api, spell) end
    if ok and type(read) == "string" and read ~= "" and not FM.IsSecret(read) then
        patternCache.spells[spell] = read
        return read
    end
    return nil
end

-- The recipe a pattern item teaches: its name as ForeverArtisan keys it and its spell; for an item the data does not
-- have (or a spell the client does not name), the recipe its English name says ("Pattern: Tanning Rack")
local function RecipeOfPattern(id, itemName)
    local spell = PatternSpell(id)
    return (spell and RecipeOfSpell(spell)) or RecipeName(itemName), spell
end

-- Whether a way to learn that teaches spell `taught` is one for recipe r (its spell r.id): a spell not known on either
-- side leaves it to the name, two known ones must be equal (the client has two recipes named Turtle Scale Gloves: 10509,
-- taught by pattern 8385, and 439118, taught by 217271)
local function SameRecipe(r, taught)
    local spell = type(r) == "table" and type(r.id) == "number" and r.id or nil
    return not (spell and taught) or spell == taught
end

-- One entry of a table of patterns by recipe ({ bySpell, byName }: PatternKeys, the QuestieDB patterns): the one of the
-- recipe's spell, else the one of its name that teaches no other spell (spellOf(entry): the spell an entry teaches)
local function ByRecipe(t, recipeName, r, spellOf)
    local hit = type(r) == "table" and type(r.id) == "number" and t.bySpell[r.id]
    if hit then return hit end
    hit = t.byName[recipeName]
    if hit and SameRecipe(r, spellOf(hit)) then return hit end
    return nil
end

-- A recipe from the client's data of the spell its pattern teaches, shaped like ForeverArtisan's (the same loop takes
-- both): its made item and count and its materials by item ID; nil when the data does not have it
local function DataRecipe(spell)
    local d = FM.PATTERN_RECIPE and FM.PATTERN_RECIPE[spell]
    if type(d) ~= "table" or not d[3] then return nil end
    local reagents = {}
    for i = 3, #d - 1, 2 do reagents[#reagents + 1] = { id = tostring(d[i]), n = d[i + 1] } end
    return { id = spell, itemId = tostring(d[1]), learned = false, reagents = reagents, makes = d[2] or 1, fromPattern = true }
end

-- An item's name as the AddOn's own records or the client's cache know it, nil while neither does
local function KnownName(id)
    local name = FM.R().names[tostring(id)]
    if name then return name end
    if not (C_Item and C_Item.GetItemNameByID) then return nil end
    local ok, cached = pcall(C_Item.GetItemNameByID, tonumber(id))
    if ok and type(cached) == "string" and cached ~= "" and not FM.IsSecret(cached) then return cached end
    return nil
end

-- A craft made by using an item (FRV-544; id, d: an entry of FM.USE_CRAFTS, trade/CooldownData.lua): "Refined Deeprock
-- Salt (Salt Shaker)", shaped like ForeverArtisan's recipe (the same loop takes both). Every character whose skill lets it
-- use the item knows it, and its one tool is the item (useItem), found by its ID
local function UseRecipe(id, d)
    local tool = KnownName(id) or d.name
    return { id = d.spell, itemId = d.product, name = string.format("%s (%s)", KnownName(d.product) or d.productName, tool),
        learned = true, makes = d.makes, reagents = d.reagents, tools = { { name = tool } }, useItem = id }
end

-- Whether the client holds an item's data (C_Item.IsItemDataCachedByID): its tooltip is complete then, in any language
local function ItemCached(id)
    local api = C_Item and C_Item.IsItemDataCachedByID
    id = tonumber(id)
    if not (api and id) then return false end
    local ok, cached = pcall(api, id)
    return ok and not FM.IsSecret(cached) and cached == true
end

local function Joined(lines)
    local out = {}
    for i, line in ipairs(List(lines)) do out[i] = tostring(line) end
    return table.concat(out, "\n")
end

local function Place(entry)
    local zone = entry.zone or entry.mapName or "?"
    local sub = entry.subzone
    local where = (sub and sub ~= "" and sub ~= zone) and (sub .. ", " .. zone) or zone
    if entry.x and entry.y then
        where = where .. string.format(" (%.1f, %.1f)", entry.x, entry.y)
    end
    return (entry.name or "?") .. ", " .. where
end

-- The level needed to learn a recipe (FRV-91; the maintainer, 2026-11-20: "the level that's needed to learn the
-- recipe") is the recipe item's own required level: GetItemInfo's itemMinLevel, 0 for none; nil while the client
-- does not have the item (it is requested then, and its answer kept for the session: FM.AwaitAnswer)
local levelCache = {}
local function LevelCame(id)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, name, _, _, _, minLevel = pcall(getInfo, id)
    if not ok or not name then return nil end
    if FM.IsSecret(minLevel) or type(minLevel) ~= "number" then return false end
    levelCache[id] = minLevel > 1 and minLevel or 0
    return true
end
local function ItemLevelReq(id)
    id = tonumber(id)
    if not id then return nil end
    if levelCache[id] then return levelCache[id] end
    if not ((C_Item and C_Item.GetItemInfo) or GetItemInfo) or FM.Answered(id, LevelCame) then return nil end
    if LevelCame(id) then return levelCache[id] end
    FM.AwaitAnswer(id, LevelCame)
    FM.LoadItemData(id)
    return nil
end

-- "Requires Level 45" (the client's own ITEM_MIN_LEVEL wording when it has one)
local LEVEL_PATTERN = (type(ITEM_MIN_LEVEL) == "string" and ITEM_MIN_LEVEL:find("%d", 1, true))
    and ITEM_MIN_LEVEL:gsub("%%d", "(%%d+)") or "Requires Level (%d+)"

-- The recipe item's own required level from its tooltip lines. The tooltip also shows the item the recipe makes,
-- with that item's own "Requires Level" (Pattern: Green Whelp Bracers shows the bracers' level 33, the pattern itself
-- needs none): never that one. The recipe's own lines come after its "Use: Teaches you how to ..." line. Returns the
-- level found there, 0 for none, nil when the lines have no such line
local function RecipeOwnLevel(lines)
    local own = false
    for _, text in ipairs(lines) do
        if type(text) == "string" and not FM.IsSecret(text) then
            if own then
                local level = tonumber(string_match(text, LEVEL_PATTERN))
                if level then return level end
            elseif string_find(text, "^Use: Teaches") then
                own = true
            end
        end
    end
    return own and 0 or nil
end

-- Handed on to the files after this one
TS.PROFESSIONS, TS.ProfessionOf, TS.EscapePattern = PROFESSIONS, ProfessionOf, EscapePattern
TS.SkillInText, TS.Known, TS.IsPattern, TS.List, TS.CharData = SkillInText, Known, IsPattern, List, CharData
TS.CraftsSeen, TS.patternCache, TS.PatternSpell = CraftsSeen, patternCache, PatternSpell
TS.RecipeOfSpell, TS.RecipeOfPattern, TS.SameRecipe, TS.ByRecipe = RecipeOfSpell, RecipeOfPattern, SameRecipe, ByRecipe
TS.DataRecipe, TS.KnownName, TS.UseRecipe, TS.ItemCached = DataRecipe, KnownName, UseRecipe, ItemCached
TS.Joined, TS.Place, TS.ItemLevelReq, TS.RecipeOwnLevel = Joined, Place, ItemLevelReq, RecipeOwnLevel
