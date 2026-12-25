local _, FM = ...

-- What the market table tracks, read live from the ForeverArtisan AddOns (nothing to update by hand):
--   * crafts: every recipe of the current character's professions, learned ones plus recipes that can be
--     learned now (trainer, vendor pattern or a pattern on the AH, up to the current skill cap); since 1.99 (FRV-12)
--     those of your other characters too, one row per product (FM.BuildSources)
--   * vendor offers: what vendors sell for gold (ForeverArtisan_Contacts), for reagent costs and resell
-- Missing AddOns or changed formats just leave a list empty.

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local string_find = string.find
local string_match = string.match

-- line: the profession's skill line (the IDs of ui/OpenRecipe.lua's SKILL_LINES and FM.PATTERN_SKILL_LINES); smelts:
-- Mining (FRV-537), whose recipes come from the client's data (trade/Mining.lua: ForeverArtisan saves none)
local PROFESSIONS = {
    { db = "ForeverArtisanLeatherworkingDB", name = "Leatherworking", short = "LW", line = 165 },
    { db = "ForeverArtisanCookingDB", name = "Cooking", short = "Cook", line = 185 },
    { db = "ForeverArtisanFirstAidDB", name = "First Aid", short = "FA", line = 129 },
    { db = "ForeverArtisanTailoringDB", name = "Tailoring", short = "Tail", line = 197 },
    { db = "ForeverArtisanBlacksmithingDB", name = "Blacksmithing", short = "BS", line = 164 },
    { db = "ForeverArtisanAlchemyDB", name = "Alchemy", short = "Alch", line = 171 },
    { db = "ForeverArtisanEngineeringDB", name = "Engineering", short = "Eng", line = 202 },
    { db = "ForeverArtisanMiningDB", name = "Mining", short = "Mine", line = 186, smelts = true },
}
FM.PROFESSIONS = PROFESSIONS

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

-- The character's entry of a ForeverArtisan profession DB: of its entries (FM.ArtisanEntries, core/Core.lua) the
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
-- ("Pattern: ...", RecipeName). The main chunk is near Lua 5.1's 200 locals: the caches share one table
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

-- Items whose data the rows needed and the client had not loaded (FM.AwaitItem: a recipe's level, a deposit, whether an
-- item stacks): once the data of one is there the rows are no longer what a pass makes, so a new plan computes them
-- again (FM.itemsVersion, FRV-565). An item the client does not have never counts
local lacking = {}
FM.itemsVersion = 0
function FM.AwaitItem(id)
    id = tonumber(id)
    if id then lacking[id] = true end
end
local function ItemThere(itemID, success)
    if type(itemID) ~= "number" or FM.IsSecret(itemID) or not lacking[itemID] then return end
    lacking[itemID] = nil
    if success ~= false then FM.itemsVersion = FM.itemsVersion + 1 end
end
FM.On("GET_ITEM_INFO_RECEIVED", ItemThere)
FM.On("ITEM_DATA_LOAD_RESULT", ItemThere)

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
-- does not have the item (it is requested then, the next pass knows it)
local levelCache = {}
local function ItemLevelReq(id)
    id = tonumber(id)
    if not id then return nil end
    local cached = levelCache[id]
    if cached then return cached end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return nil end
    local ok, name, _, _, _, minLevel = pcall(getInfo, id)
    if not ok or not name or FM.IsSecret(minLevel) or type(minLevel) ~= "number" then
        FM.AwaitItem(id)
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil
    end
    levelCache[id] = minLevel > 1 and minLevel or 0
    return levelCache[id]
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

---------------------------------------------------------------- specializations (FRV-110, FRV-536)
-- Leatherworking's Dragonscale, Elemental or Tribal, and Blacksmithing's Armorsmith or Weaponsmith with, on top of
-- Weaponsmith, one Master (after: the specialization it is chosen on). A recipe still to learn that needs one
-- (craft.spec) is gone for a character that chose another one, and marked while the choice is still open
-- (craft.specNeed, SpecState): Craft and Learn show it with "Requires X specialization", Picks never plans it.
-- Which recipe needs which, by its spell (ForeverArtisan's recipe id): what its pattern asks for in the client's own data
-- (FM.PATTERN_ABILITY, ItemSparse RequiredAbility), else TRAINER_SPECS; a pattern the data does not have by its own line
-- "Requires Tribal Leatherworking" (a vendor pattern's lines that ForeverArtisan saved, a pattern on the AH from its
-- tooltip). ForeverArtisan's recipe data holds no specialization. Which ones the character has: their spells
-- (C_SpellBook.IsSpellKnown, what IsPlayerSpell calls; Questie reads the same spells), read with every build of the
-- sources and on SPELLS_CHANGED. An ability that is none of these (Engineering's two, FRV-549) changes nothing.
-- name: in the texts; full: the spell's English name where it differs. byName, bySpell, profs, recipes (made by the first
-- FM.RecipeSpec) and names (SpecSpellName) share the table: the main chunk is near Lua 5.1's 200 locals
local SPECS = {
    { name = "Dragonscale", full = "Dragonscale Leatherworking", spell = 10656, prof = "Leatherworking" },
    { name = "Elemental", full = "Elemental Leatherworking", spell = 10658, prof = "Leatherworking" },
    { name = "Tribal", full = "Tribal Leatherworking", spell = 10660, prof = "Leatherworking" },
    { name = "Armorsmith", spell = 9788, prof = "Blacksmithing" },
    { name = "Weaponsmith", spell = 9787, prof = "Blacksmithing" },
    { name = "Master Swordsmith", spell = 17039, prof = "Blacksmithing", after = 9787 },
    { name = "Master Hammersmith", spell = 17040, prof = "Blacksmithing", after = 9787 },
    { name = "Master Axesmith", spell = 17041, prof = "Blacksmithing", after = 9787 },
}
SPECS.byName, SPECS.bySpell, SPECS.profs, SPECS.names = {}, {}, {}, {}
for _, spec in ipairs(SPECS) do
    SPECS.byName[spec.name], SPECS.bySpell[spec.spell], SPECS.profs[spec.prof] = spec, spec, true
end

-- The recipes a specialization's trainer teaches and no pattern does, by recipe spell ID: the client's tables hold no
-- trainer's list. Leatherworking's four (FRV-110)
local TRAINER_SPECS = {
    [10619] = "Dragonscale", -- Dragonscale Gauntlets
    [10650] = "Dragonscale", -- Dragonscale Breastplate
    [10632] = "Elemental",   -- Helm of Fire
    [10647] = "Tribal",      -- Feathered Breastplate
}

-- A specialization's name in full, as its spell is named in English ("Tribal Leatherworking", "Armorsmith"), by its
-- short name (craft.spec)
function FM.SpecFullName(name)
    local spec = SPECS.byName[name]
    return spec and spec.full or name
end

-- A specialization's spell name in the client's language ("Tribal Leatherworking"), read once
local function SpecSpellName(spec)
    local name = SPECS.names[spec.spell]
    if name then return name end
    local api = C_Spell and C_Spell.GetSpellName
    local ok, read = false, nil
    if api then ok, read = pcall(api, spec.spell) end
    if ok and type(read) == "string" and not FM.IsSecret(read) and read ~= "" then
        SPECS.names[spec.spell] = read
        return read
    end
    return FM.SpecFullName(spec.name)
end

-- The specialization one tooltip line of a pattern asks for ("Requires Tribal Leatherworking"; FRV-458: the client's
-- ITEM_REQ_SKILL, "Requires %s", when it has one plain %s, else the English form): its name, else nil
local function SpecOfLine(text)
    if type(text) ~= "string" or FM.IsSecret(text) then return nil end
    local need
    local fmt = ITEM_REQ_SKILL
    if type(fmt) == "string" and not FM.IsSecret(fmt) and select(2, fmt:gsub("%%s", "")) == 1 and not fmt:find("%%%d") then
        local before, after = string_match(fmt, "^(.-)%%s(.*)$")
        need = string_match(text, "^" .. EscapePattern(before) .. "(.+)" .. EscapePattern(after) .. "$")
    end
    need = need or string_match(text, "^Requires (.+)$")
    if not need then return nil end
    for _, spec in ipairs(SPECS) do
        if need == SpecSpellName(spec) then return spec.name end
    end
    return nil
end

-- The specialization any of these line lists asks for, nil for none
local function SpecOfLines(...)
    for i = 1, select("#", ...) do
        for _, text in ipairs(List((select(i, ...)))) do
            local spec = SpecOfLine(text)
            if spec then return spec end
        end
    end
    return nil
end

-- The character knows a spell (a secret or unreadable answer counts as no)
local function KnowsSpell(spell)
    local api = (C_SpellBook and C_SpellBook.IsSpellKnown) or IsPlayerSpell
    if not api then return false end
    local ok, known = pcall(api, spell)
    return ok and not FM.IsSecret(known) and known == true
end

-- The specializations the logged-in character has: the set of their spells ({} without one) and the same as a list in
-- the order of SPECS, which R.charInfo saves (specs, scan/Characters.lua). A Master has Weaponsmith too, whether or not
-- the client still names that spell as known
function FM.CharacterSpecs()
    local set, list = {}, {}
    for _, spec in ipairs(SPECS) do
        if KnowsSpell(spec.spell) then
            set[spec.spell] = true
            if spec.after then set[spec.after] = true end
        end
    end
    for _, spec in ipairs(SPECS) do
        if set[spec.spell] then list[#list + 1] = spec.spell end
    end
    return set, list
end

-- The specializations another character had at its last login or logout, from its R.charInfo: the same set; nil when
-- none were ever saved. Until 1.161 only Leatherworking's was saved, by its short name (lwSpec, "" for none): read as
-- the set while the character was not logged in since
function FM.SavedSpecs(info)
    if type(info) ~= "table" then return nil end
    local set = {}
    if type(info.specs) == "table" then
        for _, spell in ipairs(info.specs) do
            if SPECS.bySpell[spell] then set[spell] = true end
        end
        return set
    end
    if type(info.lwSpec) ~= "string" then return nil end
    local spec = SPECS.byName[info.lwSpec]
    if spec then set[spec.spell] = true end
    return set
end

-- The specialization a recipe needs by its spell ID, nil for none: what a pattern that teaches it asks for, else
-- TRAINER_SPECS
function FM.RecipeSpec(spell)
    local recipes = SPECS.recipes
    if not recipes then
        recipes = {}
        for taught, name in pairs(TRAINER_SPECS) do recipes[taught] = name end
        for id, ability in pairs(FM.PATTERN_ABILITY or {}) do
            local taught, spec = PatternSpell(id), SPECS.bySpell[ability]
            if taught and spec then recipes[taught] = spec.name end
        end
        SPECS.recipes = recipes
    end
    return recipes[tonumber(spell) or -1]
end

-- Where a character with the specializations `has` (a set of spells; nil: not known yet) stands with the one a recipe
-- needs (its short name): "own"; "lost": it chose another one of the same choice (Armorsmith against Weaponsmith, one
-- Master against another, and for a Master's recipe also Armorsmith against the Weaponsmith a Master is); "open": that
-- choice is not made yet
local function SpecState(has, name)
    local spec = SPECS.byName[name]
    if not (has and spec) then return "open" end
    if has[spec.spell] then return "own" end
    for _, other in ipairs(SPECS) do
        if other ~= spec and other.prof == spec.prof and other.after == spec.after and has[other.spell] then return "lost" end
    end
    local before = spec.after and SPECS.bySpell[spec.after]
    return before and SpecState(has, before.name) == "lost" and "lost" or "open"
end

---------------------------------------------------------------- reputation a pattern asks for (FRV-246)
-- A recipe still to learn whose pattern needs a standing with a faction (the Azure patterns Kirin Tor Friendly, the
-- Warbear ones Timbermaw Hold): the pattern's own tooltip line, the client's ITEM_REQ_REPUTATION ("Requires %s - %s",
-- the faction, then the standing), read like the specialization (FRV-110): a vendor pattern's lines that
-- ForeverArtisan_Contacts saved (route.repReq), else the client's tooltip of the pattern item
-- (C_TooltipInfo.GetItemByID), kept per pattern once read; nothing is guessed while the client has not loaded the item
-- (asked for then). At the merchant the client
-- writes "Requires Friendly with this faction." (the vendor's own faction, not named): route.rep marks it, and the
-- pattern's own tooltip names the faction. Only the lines after "Use: Teaches you how to ..." are the pattern's own
-- (before it are the made item's). The character's standing comes from its faction list (C_Reputation), read again
-- after every UPDATE_FACTION. The row tooltips show it (FM.CraftRep, ui/table/Tooltips.lua)
local STANDING_ENGLISH = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- A standing's name as the client writes it (FACTION_STANDING_LABEL1 to 8), the English one without it
function FM.StandingName(standing)
    local name = _G["FACTION_STANDING_LABEL" .. tostring(standing)]
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
    return STANDING_ENGLISH[standing] or tostring(standing)
end

-- A standing's number (1 Hated to 8 Exalted) from its name: the client's (and its female form), else the English one
local function StandingOf(text)
    for i = 1, 8 do
        local female = _G["FACTION_STANDING_LABEL" .. i .. "_FEMALE"]
        if text == FM.StandingName(i) or text == STANDING_ENGLISH[i] or (type(female) == "string" and text == female) then
            return i
        end
    end
    return nil
end

-- ITEM_REQ_REPUTATION as a Lua pattern with the faction and the standing as captures; the English "Requires %s - %s"
-- when the client's has no two plain %s (a format with positions)
local repPattern
local function RepPattern()
    if repPattern then return repPattern end
    local fmt = ITEM_REQ_REPUTATION
    if type(fmt) ~= "string" or FM.IsSecret(fmt) or select(2, fmt:gsub("%%s", "")) ~= 2 or fmt:find("%%%d") then
        fmt = "Requires %s - %s"
    end
    local parts = {}
    for piece in (fmt .. "%s"):gmatch("(.-)%%s") do
        parts[#parts + 1] = (piece:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
    end
    repPattern = "^" .. table.concat(parts, "(.+)") .. "$"
    return repPattern
end

-- The reputation one line asks for: the faction's name and the standing (1 to 8); false and the standing for the
-- merchant's "Requires Friendly with this faction."; nil for another line. A vendor's own condition names the faction in
-- a sentence, "You must be Honored with the Magram Clan Centaur." (Gorhak's recipes for Carved Centaur Totems, FRV-533):
-- true as the third value, another vendor of the same pattern may not ask for it
local function RepOfLine(text)
    if type(text) ~= "string" or FM.IsSecret(text) then return nil end
    local faction, standingText = string_match(text, RepPattern())
    local standing = standingText and StandingOf(standingText)
    if standing then return faction, standing end
    standingText = string_match(text, "^Requires (.+) with this faction%.?$")
    standing = standingText and StandingOf(standingText)
    if standing then return false, standing end
    standingText, faction = string_match(text, "^You must be (.+) with (.-)%.?$")
    standing = standingText and StandingOf(standingText)
    if standing and faction ~= "" then return (faction:gsub("^the ", "")), standing, true end
    return nil
end

-- The reputation a pattern's lines ask for, after its "Use: Teaches you how to ..." line when they have one:
-- { faction, standing }, with vendor = true for a vendor's own condition; or nil and the standing of a line that names
-- no faction
local function RepOfLines(lines)
    local from = 1
    for i, text in ipairs(lines) do
        if type(text) == "string" and not FM.IsSecret(text) and string_find(text, "^Use: Teaches you how to ") then
            from = i + 1
            break
        end
    end
    local unnamed
    for i = from, #lines do
        local faction, standing, vendor = RepOfLine(lines[i])
        if faction then return { faction = faction, standing = standing, vendor = vendor } end
        if faction == false then unnamed = unnamed or standing end
    end
    return nil, unnamed
end
FM.RepOfLines = RepOfLines -- for the tests

-- The reputation a pattern item asks for by the client's data (FM.PATTERN_REP, FRV-458): { faction, standing } with the
-- faction's name in the client's language (C_Reputation.GetFactionDataByID, as your standings are named), and true when
-- the data has one; nil and true while the client does not name its faction; nil and false for none or an item the
-- data does not have
local function DataRep(id)
    local packed = FM.PATTERN_REP and FM.PATTERN_REP[tonumber(id) or -1]
    if type(packed) ~= "number" then return nil, false end
    local factionID, standing = math.floor(packed / 10), packed % 10
    local name = patternCache.factions[factionID]
    local api = C_Reputation and C_Reputation.GetFactionDataByID
    if not name and api then
        local ok, d = pcall(api, factionID)
        local read = ok and type(d) == "table" and d.name
        if type(read) == "string" and read ~= "" and not FM.IsSecret(read) then
            name = read
            patternCache.factions[factionID] = read
        end
    end
    if not name then return nil, true end
    return { faction = name, standing = standing }, true
end

-- The reputation a pattern item asks for: the client's data by item ID (DataRep, FRV-458; false for a pattern the data
-- has without one), else the client's tooltip of it: { faction, standing }, false for none (its tooltip is loaded: it
-- has its "Use: Teaches you how to" line, or the client holds the item's data), nil while the client has not loaded it
-- (asked for)
local patternReps = {}
local function PatternRep(key)
    local cached = patternReps[key]
    if cached ~= nil then return cached end
    local dataRep, hasRep = DataRep(key)
    if dataRep or (not hasRep and PatternSpell(key)) then
        patternReps[key] = dataRep or false
        return patternReps[key]
    end
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    local id = tonumber(key)
    if not (api and id) then return nil end
    local ok, data = pcall(api, id)
    local lines, loaded = {}, false
    if ok and type(data) == "table" and type(data.lines) == "table" then
        for i, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) ~= "string" or FM.IsSecret(text) then text = "" end
            lines[i] = text
            if string_find(text, "^Use: Teaches you how to ") then loaded = true end
        end
        if lines[1] and ItemCached(id) then loaded = true end
    end
    local rep = RepOfLines(lines)
    -- a loaded tooltip without the line is none, unless the data says the pattern asks for one (not known yet then)
    if rep or (loaded and not hasRep) then
        patternReps[key] = rep or false
        return patternReps[key]
    end
    if not loaded then
        FM.AwaitItem(id)
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    end
    return nil
end

-- The reputation a recipe still to learn asks for: { faction, standing } from a vendor pattern's saved lines, else from
-- the tooltip of any pattern item a way to learn it names (vendor, AH, a vendor not visited yet); nil for none or not
-- known yet, and true as the second value when a vendor's lines say it needs one without naming the faction. A vendor's
-- own condition (repReq.vendor) is the recipe's only when every way to learn it asks for one
function FM.CraftRep(craft)
    if type(craft) ~= "table" or craft.learned ~= false then return nil end
    local routes = craft.learnAll or craft.learn or {}
    local unnamed = false
    local ofVendors, free = nil, false
    for _, route in ipairs(routes) do
        local rep = route.repReq
        if rep and not rep.vendor then return rep end
        if rep then ofVendors = ofVendors or rep else free = true end
        if route.rep and not rep then unnamed = true end
    end
    if ofVendors and not free then return ofVendors end
    for _, route in ipairs(routes) do
        local key = route.pattern or (route.kind == "ah" and route.key) or nil
        local rep = key and PatternRep(key)
        if rep then return rep end
    end
    return nil, unnamed
end

-- The character's standing per faction name (1 Hated to 8 Exalted) from its faction list, nil until asked after an
-- UPDATE_FACTION. A faction under a header collapsed in the Reputation window is not in the list: one seen before this
-- session is asked by its ID (C_Reputation.GetFactionDataByID), else repHidden says a collapsed header may hold it
local standings, repHidden = nil, false
local factionIDs = {}
local function ReadStandings()
    standings, repHidden = {}, false
    local api = C_Reputation
    if not (api and api.GetNumFactions and api.GetFactionDataByIndex) then return end
    local ok, count = pcall(api.GetNumFactions)
    if not ok or FM.IsSecret(count) or type(count) ~= "number" then return end
    for i = 1, count do
        local okData, d = pcall(api.GetFactionDataByIndex, i)
        if okData and type(d) == "table" and not (FM.IsSecret(d.name) or FM.IsSecret(d.reaction) or FM.IsSecret(d.factionID)
            or FM.IsSecret(d.isHeader) or FM.IsSecret(d.isCollapsed) or FM.IsSecret(d.isHeaderWithRep)) then
            if d.isHeader and d.isCollapsed then repHidden = true end
            if type(d.name) == "string" and type(d.reaction) == "number" and (not d.isHeader or d.isHeaderWithRep) then
                standings[d.name] = d.reaction
                if type(d.factionID) == "number" then factionIDs[d.name] = d.factionID end
            end
        end
    end
    if not api.GetFactionDataByID then return end
    for name, factionID in pairs(factionIDs) do
        if not standings[name] then
            local okID, d = pcall(api.GetFactionDataByID, factionID)
            local reaction = okID and type(d) == "table" and d.reaction
            if type(reaction) == "number" and not FM.IsSecret(reaction) then standings[name] = reaction end
        end
    end
end
-- Your standings in one text ("Timbermaw Hold=5,..."), to tell a new standing from a gain inside the same one
local function StandingSignature()
    local names = {}
    for name in pairs(standings or {}) do names[#names + 1] = name end
    table.sort(names)
    for i, name in ipairs(names) do names[i] = name .. "=" .. tostring(standings[name]) end
    return table.concat(names, ",") .. (repHidden and ";hidden" or "")
end

---------------------------------------------------------------- the standing as numbers (FRV-509)
-- A reputation route (FM.RepRoute below, the turn-ins of trade/RepRouteData.lua) needs how much reputation is still
-- missing, not only the standing's name: C_Reputation.GetFactionDataByID gives the value (currentStanding) and the
-- current standing's thresholds, the three numbers Camelot's reputation frame draws a faction's bar from
-- (docs/forever-api-notes.md, Reputation). Read per faction for the logged-in character, kept for the session and
-- dropped on UPDATE_FACTION like the standings above, and saved per character (R.standings[char][factionID] = value,
-- written when a read differs) so another character's recipe (FRV-12) counts from that character's standing as last
-- seen; nothing saved for a character = no numbers for it. A missing table reads as empty
local progress = {} -- [factionID] = { standing, value } of the logged-in character, false when it cannot be read
local DIPLOMAT_PCT = 2 -- the Legacy perk Diplomat: +2% reputation per rank (trade/Legacy.lua)

-- A plain number from the API, nil for a secret or anything else
local function PlainNumber(value)
    if FM.IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

-- The standing (1 to 8) a reputation value is in, by FM.REP_START
local function StandingOfValue(value)
    local standing = 1
    for s = 1, 8 do
        if value >= FM.REP_START[s] then standing = s end
    end
    return standing
end

-- The logged-in character's standing and value with a faction from the client; nil when a field is missing or secret,
-- or when the client's thresholds of the standing are not FM.REP_START's (another scale: no numbers, never an error)
local function ReadProgress(factionID)
    local api = C_Reputation and C_Reputation.GetFactionDataByID
    if not (api and FM.REP_START) then return nil end
    local ok, d = pcall(api, factionID)
    if not ok or FM.IsSecret(d) or type(d) ~= "table" then return nil end
    local reaction, value = PlainNumber(d.reaction), PlainNumber(d.currentStanding)
    local low, high = PlainNumber(d.currentReactionThreshold), PlainNumber(d.nextReactionThreshold)
    if not (reaction and value and low and high) then return nil end
    local start, nextStart = FM.REP_START[reaction], FM.REP_START[reaction + 1]
    if not start or low ~= start or (nextStart and high ~= nextStart) then return nil end
    if value < low or (nextStart and value >= high) then return nil end
    return reaction, value
end

-- Keeps the logged-in character's value with a faction in the realm's data when it differs from the saved one
local function SaveStanding(factionID, value)
    local r = FM.R and FM.R()
    local me = FM.PlayerName and FM.PlayerName()
    if not r or type(me) ~= "string" or me == "" or me == "?" then return end
    if type(r.standings) ~= "table" then r.standings = {} end
    local mine = r.standings[me]
    if type(mine) ~= "table" then
        mine = {}
        r.standings[me] = mine
    end
    if mine[factionID] ~= value then mine[factionID] = value end
end

-- Whether a character key is the logged-in character's (nil: the logged-in one)
local function IsMe(char)
    return char == nil or char == (FM.PlayerName and FM.PlayerName())
end

-- A character's standing with a faction as numbers: { standing = 1 to 8, value = the reputation value, saved = true for
-- another character's saved reading }; the logged-in character's from the client (kept per session), another's from its
-- saved value. nil when there are no numbers. Read only: the table is shared
function FM.RepProgress(factionID, char)
    factionID = tonumber(factionID)
    if not (factionID and FM.REP_START) then return nil end
    if IsMe(char) then
        local cached = progress[factionID]
        if cached == nil then
            local standing, value = ReadProgress(factionID)
            cached = standing and { standing = standing, value = value } or false
            progress[factionID] = cached
            if cached then SaveStanding(factionID, value) end
        end
        return cached or nil
    end
    local r = FM.R and FM.R()
    local saved = r and type(r.standings) == "table" and r.standings[char]
    local value = type(saved) == "table" and saved[factionID]
    if type(value) ~= "number" then return nil end
    return { standing = StandingOfValue(value), value = value, saved = true }
end

-- The reputation missing from a standing's numbers (FM.RepProgress) to a standing: FM.REP_START[standing] - value, 0
-- when it is reached
function FM.RepMissing(now, standing)
    local target = FM.REP_START and FM.REP_START[standing]
    if type(now) ~= "table" or type(now.value) ~= "number" or not target then return nil end
    return math.max(0, target - now.value)
end

-- The reputation one turn-in gives a character: rep raised by its Legacy perk Diplomat (2% per rank; the logged-in
-- character's rank now, another's newest saved one), rounded down until the game shows otherwise. The client's tables
-- hold no racial reputation bonus on Forever
function FM.RepGain(rep, char)
    local rank
    if IsMe(char) then
        rank = FM.LegacyRankNow and FM.LegacyRankNow("diplomat") or 0
    else
        rank = FM.LegacyRankAt and FM.LegacyRankAt(char, "diplomat") or 0
    end
    -- in whole numbers: 100 x 106 / 100 is exactly 106
    return math.floor((rep or 0) * (100 + DIPLOMAT_PCT * (rank or 0)) / 100)
end

-- The factionID of FM.REP_ROUTES a faction's name (as a requirement names it) belongs to: the faction list's own IDs
-- first, else the client's name of each route faction (C_Reputation.GetFactionDataByID), else its English name
function FM.RepFactionID(name)
    if type(name) ~= "string" or name == "" or not FM.REP_ROUTES then return nil end
    local known = factionIDs[name]
    if known and FM.REP_ROUTES[known] then return known end
    local api = C_Reputation and C_Reputation.GetFactionDataByID
    for factionID, def in pairs(FM.REP_ROUTES) do
        local client = patternCache.factions[factionID]
        if not client and api then
            local ok, d = pcall(api, factionID)
            local read = ok and type(d) == "table" and d.name
            if type(read) == "string" and read ~= "" and not FM.IsSecret(read) then
                client = read
                patternCache.factions[factionID] = read
            end
        end
        if client == name or def.name == name then return factionID end
    end
    return nil
end

-- Units of an item a route's character holds: the logged-in one's bags, bank and mail (FM.Owned + FM.InMail), another
-- character's as last read (FM.OtherCharsStock)
local function UnitsHeld(key, char)
    if IsMe(char) then
        return (FM.Owned and FM.Owned(key) or 0) + (FM.InMail and FM.InMail(key) or 0)
    end
    for _, c in ipairs(FM.OtherCharsStock and FM.OtherCharsStock(key) or {}) do
        if c.char == char then return c.all or 0 end
    end
    return 0
end

-- What a pass's rows asked of your stock (FRV-767): the turn-ins of their reputation routes are all they read of it, so
-- only a change of one of those makes the rows anew. FM.AskHeld(into): from now on each question is written there,
-- into["<character>|<item key>"] = the units, false when two answers differed; nil: no pass asks any more
local asked
function FM.AskHeld(into)
    asked = into
end

local function HeldFor(key, char)
    local n = UnitsHeld(key, char)
    if asked then
        local id = (char or "") .. "|" .. tostring(key)
        if asked[id] == nil then asked[id] = n elseif asked[id] ~= n then asked[id] = false end
    end
    return n
end

-- Whether every one of those questions has the same answer now
function FM.HeldAsAsked(was)
    for id, n in pairs(was) do
        local char, key = string.match(id, "^(.-)|(.*)$")
        if UnitsHeld(key, char ~= "" and char or nil) ~= n then return false end
    end
    return true
end

-- Whether the logged-in character has still to do a row's one-time first turn-in (C_QuestLog.IsQuestFlaggedCompleted);
-- another character's is not known: no first turn-in counted for it
local function FirstOpen(row, char)
    if not (IsMe(char) and type(row.first) == "table" and row.first.quest) then return false end
    local api = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    if not api then return false end
    local ok, done = pcall(api, row.first.quest)
    if not ok or FM.IsSecret(done) then return false end
    return done == false
end

-- Buys n units up a ladder of others' auctions ({ { unit, qty }, ... }, cheapest first) after the first skip units:
-- what they cost, the price it reaches (top), the units the ladder does not hold (short, counted at top) and the units
-- listed in all
local function WalkLadder(ladder, n, skip)
    local cost, top, listed = 0, nil, 0
    for _, level in ipairs(ladder) do listed = listed + level[2] end
    for _, level in ipairs(ladder) do
        if n <= 0 then break end
        local q = level[2]
        if skip >= q then
            skip = skip - q
        else
            q = q - skip
            skip = 0
            local take = math.min(q, n)
            cost = cost + take * level[1]
            top = level[1]
            n = n - take
        end
    end
    -- more than the AH lists: the rest at the dearest price seen
    local short = 0
    if n > 0 then
        top = top or (ladder[#ladder] and ladder[#ladder][1])
        short = n
        cost = cost + n * (top or 0)
    end
    return cost, top, short, listed
end

-- The route that buys a standing (FRV-509): rep = { faction, standing } as FM.CraftRep gives it, char = the character
-- (nil: the logged-in one), view = the prices to walk (a Calc view, Get(key).ladder = others' auctions; nil: the newest
-- snapshot's). nil when the standing is met, the faction has no turn-ins, the character's standing has no numbers, or
-- no turn-in item is on the AH. Else { faction (ID), factionName, standing (the one bought), char, now (FM.RepProgress),
-- missing, reached (the value after the turn-ins), steps, cost, turnIns, buy, confirmed, level }. A step is one row of
-- the table: from the value where it starts, the row known to count there that is cheapest per reputation point (its
-- cheapest listing), up to its end or the standing; where no row is known to count, the cheapest row anyway (the step
-- is then not confirmed) up to where one starts. Per step: { row, item, per, gain, turnIns (a first turn-in not done
-- yet, for the logged-in character, is one of them: first), units, held, buy, cost, top, short, listed, cheapest (buy
-- at the cheapest price), inRange, confirmed, from, to }; two steps of the same row one after the other are one
function FM.RepRoute(rep, char, view)
    if type(rep) ~= "table" or not FM.REP_ROUTES or not FM.REP_START then return nil end
    local target = FM.REP_START[rep.standing]
    local factionID = FM.RepFactionID(rep.faction)
    local def = factionID and FM.REP_ROUTES[factionID]
    if not (target and def and def[1]) then return nil end
    local now = FM.RepProgress(factionID, char)
    if not now or now.value >= target then return nil end
    if not view then
        local r = FM.R and FM.R()
        view = r and FM.FpView and FM.FpView(r.last)
    end
    if not view then return nil end
    -- the rows whose item others list now, each with its cheapest price per reputation point
    local usable = {}
    for _, row in ipairs(def) do
        local p = view.Get(row.item)
        local ladder = p and p.ladder
        local gain = FM.RepGain(row.rep, char)
        if type(ladder) == "table" and ladder[1] and gain > 0 then
            usable[#usable + 1] = { row = row, ladder = ladder, gain = gain, perPoint = ladder[1][1] * row.per / gain }
        end
    end
    if not usable[1] then return nil end
    local steps, cur, firstDone = {}, now.value, {}
    for _ = 1, 20 do
        if cur >= target then break end
        local best, inRange, stop = nil, false, target
        for _, u in ipairs(usable) do
            local r = u.row
            if (not r.from or cur >= r.from) and (not r.to or cur < r.to) and (not best or u.perPoint < best.perPoint) then
                best = u
            end
        end
        if best then
            inRange = true
            if best.row.to and best.row.to < stop then stop = best.row.to end
        else
            -- no row known to count here: the cheapest one, up to where a row starts to count
            for _, u in ipairs(usable) do
                if not best or u.perPoint < best.perPoint then best = u end
                if u.row.from and u.row.from > cur and u.row.from < stop then stop = u.row.from end
            end
        end
        local turnIns, reached, first = 0, cur, false
        if not firstDone[best.row] and FirstOpen(best.row, char) then
            firstDone[best.row], first = true, true
            turnIns, reached = 1, reached + FM.RepGain(best.row.first.rep, char)
        end
        if reached < stop then
            local n = math.ceil((stop - reached) / best.gain)
            turnIns, reached = turnIns + n, reached + n * best.gain
        end
        local last = steps[#steps]
        if last and last.row == best.row then
            last.turnIns, last.to = last.turnIns + turnIns, reached
            last.inRange = last.inRange and inRange
            last.first = last.first or first
        else
            steps[#steps + 1] = { row = best.row, item = best.row.item, per = best.row.per, gain = best.gain,
                ladder = best.ladder, turnIns = turnIns, inRange = inRange, first = first, from = cur, to = reached }
        end
        cur = reached
    end
    if cur < target then return nil end
    -- what each step buys: its units less what the character holds, up the ladder after what a step before it took
    local route = { faction = factionID, factionName = rep.faction, standing = rep.standing, now = now, char = char,
        missing = target - now.value, reached = cur, steps = steps, cost = 0, turnIns = 0, buy = 0, confirmed = true,
        level = 0 }
    local heldLeft, taken = {}, {}
    for _, s in ipairs(steps) do
        s.units = s.turnIns * s.per
        if heldLeft[s.item] == nil then heldLeft[s.item] = HeldFor(s.item, char) end
        s.held = math.min(heldLeft[s.item], s.units)
        heldLeft[s.item] = heldLeft[s.item] - s.held
        s.buy = s.units - s.held
        s.cost, s.top, s.short, s.listed = WalkLadder(s.ladder, s.buy, taken[s.item] or 0)
        taken[s.item] = (taken[s.item] or 0) + s.buy
        s.cheapest = s.buy * s.ladder[1][1]
        s.ladder = nil
        s.confirmed = s.row.confirmed == true and s.inRange
        route.cost = route.cost + s.cost
        route.turnIns = route.turnIns + s.turnIns
        route.buy = route.buy + s.buy
        if not s.confirmed then route.confirmed = false end
        if (s.row.level or 0) > route.level then route.level = s.row.level end
    end
    return route
end

-- A new standing (FRV-325): the recipes "Over reputation level" leaves out come back, or go, without a /reload. A
-- moment after UPDATE_FACTION the list is read again, and when a standing differs from the one the last check saw (not a
-- gain inside the same standing: that fires on every kill), an automatic pass like a skill-up's (SkillChanged): the
-- rows, the plan and the tooltips follow, a held plan stays held. At most one check every REP_GAP seconds. The numbers
-- of the route factions (FRV-509) are read again then too, so the saved ones follow every gain
local REP_SETTLE, REP_GAP = 1, 10
local repPending, repCheckedAt, repSig = false, nil, nil
FM.reputationVersion = 0 -- every gain: how far a route's standing is (the Learn rows, FRV-565)
FM.On("UPDATE_FACTION", function()
    standings = nil
    progress = {}
    FM.reputationVersion = FM.reputationVersion + 1
    if repPending then return end
    repPending = true
    local wait, now = REP_SETTLE, GetTime()
    if repCheckedAt and now - repCheckedAt < REP_GAP then wait = math.max(wait, REP_GAP - (now - repCheckedAt)) end
    C_Timer.After(wait, function()
        repPending = false
        repCheckedAt = GetTime()
        standings = nil
        progress = {}
        ReadStandings()
        for factionID in pairs(FM.REP_ROUTES or {}) do FM.RepProgress(factionID) end
        local sig, before = StandingSignature(), repSig
        repSig = sig
        if before == nil or sig == before then return end
        if FM.DataMoved then FM.DataMoved("reputation") end
    end)
end)

-- Your standing with a faction (1 to 8), nil when your list does not have it; and true when a collapsed header of your
-- Reputation window may hide it
function FM.FactionStanding(name)
    if not standings then
        ReadStandings()
        -- the first reading is what the passes until the next change used
        if repSig == nil then repSig = StandingSignature() end
    end
    return standings[name], repHidden
end

-- Where you stand against a reputation asked for ({ faction, standing }): met, your standing (nil when your list does
-- not have it) and true when a collapsed header may hide it. The one rule of the FRV-246 tooltip line and of "Over
-- reputation level" (FRV-325): met only when your list holds the faction at the standing asked or above
function FM.RepMet(rep)
    -- another character's requirement (FRV-12, rep.who): its standings are not read, so never met
    if rep.who then return false, nil, false end
    local have, hidden = FM.FactionStanding(rep.faction)
    return (have and have >= rep.standing) and true or false, have, hidden
end

-- A reputation asked for, as the filter's texts name it: "Honored with Timbermaw Hold (you are Friendly)"
function FM.RepNeedText(rep)
    local _, have, hidden = FM.RepMet(rep)
    local you
    if rep.who then
        you = tostring(rep.who) .. "'s standing is not known"
    elseif have then
        you = "you are " .. FM.StandingName(have)
    elseif hidden then
        you = "your standing is not known: expand every header of your Reputation window"
    else
        you = "you have no standing yet"
    end
    return FM.StandingName(rep.standing) .. " with " .. tostring(rep.faction) .. " (" .. you .. ")"
end

-- The reputation one way to learn a recipe asks for (FRV-325): its own saved lines (a vendor pattern's route.repReq),
-- else the tooltip of the pattern item it names (a vendor's, the AH's); a pattern on the AH that is the same item as a
-- vendor's whose lines named one asks the same (the requirement is the item's own line). nil for none or not known yet
-- (nothing guessed: the pattern item not loaded); a trainer asks for none
local function RouteRep(craft, route)
    if route.repReq then return route.repReq end
    local key = route.pattern or (route.kind == "ah" and route.key) or nil
    if not key then return nil end
    for _, other in ipairs(craft.learnAll or craft.learn or {}) do
        -- the same pattern item on the AH stays locked: the reputation is the item's own, learning it asks for it too
        -- (a vendor's own condition is only that vendor's, FRV-533)
        if other.repReq and not other.repReq.vendor and other.pattern == key then return other.repReq end
    end
    return PatternRep(key) or nil
end

-- The reputation a way to learn a recipe asks for when you do not have it, else nil. Another character's recipe
-- (FRV-12): that character's standings are not read, so any requirement counts as not had, a copy naming it (who)
function FM.RouteRepLocked(craft, route)
    if type(craft) ~= "table" or type(route) ~= "table" then return nil end
    local rep = RouteRep(craft, route)
    if rep and craft.other then return FM.RepFor(craft, rep) end
    if rep and not FM.RepMet(rep) then return rep end
    return nil
end

-- A reputation asked for, as another character's recipe asks it (FRV-12): a copy with who = that character, whose
-- standing ForeverFreeMarket does not know; the logged-in character's recipe returns it as it is
function FM.RepFor(craft, rep)
    local who = type(rep) == "table" and not rep.who and FM.CraftOtherChar(craft)
    if not who then return rep end
    return { faction = rep.faction, standing = rep.standing, who = who }
end

-- "Over reputation level" (FRV-325): a recipe still to learn whose every known way asks for a standing you do not have
-- returns the lowest of those requirements ({ faction, standing }); nil when no way is known, or one way asks for none,
-- for one you have or for one not known yet. A recipe with another way (another vendor, a pattern on the AH whose own
-- tooltip asks for none) is not over it: it is learned that way
function FM.RepLocked(craft)
    if type(craft) ~= "table" or craft.learned ~= false then return nil end
    local lowest
    for _, route in ipairs(craft.learnAll or craft.learn or {}) do
        local rep = FM.RouteRepLocked(craft, route)
        if not rep then return nil end
        if not lowest or rep.standing < lowest.standing then lowest = rep end
    end
    return lowest
end

---------------------------------------------------------------- vendor prices for you (FRV-409, FRV-411)
-- A vendor price is saved as one character saw it at one visit (ForeverArtisan's Trade Contacts, R.vendorSeen). Two
-- things made it cheaper for that character, maybe not for you (or the other way round):
--   * reputation (FRV-409): a vendor whose faction the visitor was Honored with or above (reaction 6+) sold 10% cheaper;
--     Friendly gives no discount on Forever (FRV-400 measured the saved prices against the items' base prices)
--   * the Legacy perk Bartering (FRV-411): 5% off per rank (trade/Legacy.lua)
-- The price for you = seen x yours / the visitor's, each side the product of its two factors in percent (90 or 100 for
-- the reputation, 100 - 5 x rank for Bartering), so a character's own visit at its own standing and rank reads as saved,
-- and both factors are multiplied (how the game stacks them is not verified). A factor counts only where the visitor's
-- side is known (the reaction saved with the visit, the visitor's rank at the visit: FM.LegacyRankAt, a visit before
-- its first entry at that entry's rank); else it is left out on both sides and the saved price stands, which is under
-- what you pay when that visitor had a discount you lack. Your reaction to a vendor: the one
-- recorded when you last opened it (R.vendorRep[char][npc], FM.ReadMerchant), else the visit's own when it was yours;
-- none known: no discount. Trainers are never converted
local HONORED = 6       -- the reaction from which a vendor sells cheaper
local REP_PCT = 90      -- what such a vendor asks, in percent
local BARTER_PCT = 5    -- Bartering's discount per rank, in percent

-- An NPC's name as the saved lines keep it (no separators)
local function CleanName(name)
    if FM.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return (name:gsub("[,;]", ""))
end

-- A reaction (1 Hated to 8 Exalted) as a plain number, nil for anything else
local function Reaction(value)
    if FM.IsSecret(value) or type(value) ~= "number" or value < 1 or value > 8 then return nil end
    return value
end

-- The logged-in character's reaction to a vendor, recorded when it last opened it (nil: not since 1.116)
local function MyVendorReaction(npc)
    local r = npc and FM.R and FM.R()
    local all = r and type(r.vendorRep) == "table" and r.vendorRep
    local mine = all and all[FM.PlayerName()]
    return type(mine) == "table" and Reaction(mine[npc]) or nil
end

-- The factor that turns a price seen at one visit into yours: mul, div (price for you = seen x mul / div) and what
-- changed it (nil for nothing): { rep = { who, theirs, mine } when the reputation discount differs, barter = your
-- Bartering rank when it was counted and is above 0 }. visitor: the visitor's key (nil: not known, nothing counts);
-- own: the visit was yours; reaction: the vendor's to the visitor at the visit; t: the visit's time (epoch seconds).
-- The fourth value: the reputation part on your side in percent (90 or 100), nil when the reputation was not counted
-- (FRV-510: FM.RoutePriceAt reads a pattern's price again for the standing a reputation route reaches)
local function VisitFactor(npc, visitor, own, reaction, t)
    if not visitor then return 1, 1, nil, nil end
    local mul, div, adj, yoursPct = 1, 1, nil, nil
    if reaction then
        local mine = MyVendorReaction(npc)
        if mine == nil and own then mine = reaction end
        local theirs = reaction >= HONORED and REP_PCT or 100
        local yours = (mine and mine >= HONORED) and REP_PCT or 100
        mul, div, yoursPct = mul * yours, div * theirs, yours
        if theirs ~= yours then adj = { rep = { who = visitor, theirs = reaction, mine = mine } } end
    end
    local theirRank = FM.LegacyRankAt and FM.LegacyRankAt(visitor, "bartering", t)
    if theirRank then
        local myRank = FM.LegacyRankNow and FM.LegacyRankNow("bartering") or 0
        mul, div = mul * (100 - BARTER_PCT * myRank), div * (100 - BARTER_PCT * theirRank)
        if myRank > 0 then
            adj = adj or {}
            adj.barter = myRank
        end
    end
    return mul, div, adj, yoursPct
end
FM.VendorVisitFactor = VisitFactor -- for the tests

-- The grey lines a tooltip shows under a vendor price (an offer of FM.VendorUnit, FM.Sources().vendors or a route to
-- learn): the reputation's when it changed the price (FRV-409: "seen by Elfiehu at Honored: 10% more for you"), and
-- your Bartering's when it lowered it (FRV-411: "With your Legacy perk Bartering (2/2): 10% off vendor prices"); nil
-- for each that does not apply
function FM.VendorPriceNotes(offer)
    if type(offer) ~= "table" then return nil, nil end
    local repText, barterText
    local rep = offer.repFrom
    if type(rep) == "table" then
        local theirsHonored = (rep.theirs or 0) >= HONORED
        repText = string.format("seen by %s at %s: %d%% %s for you", tostring(rep.who), FM.StandingName(rep.theirs),
            100 - REP_PCT, theirsHonored and "more" or "less")
        if not theirsHonored and rep.mine then repText = repText .. " (you are " .. FM.StandingName(rep.mine) .. ")" end
    end
    local rank = tonumber(offer.barter)
    if rank and rank > 0 then
        barterText = string.format("With your Legacy perk %s: %d%% off vendor prices",
            FM.LegacyPerkText and FM.LegacyPerkText("bartering", rank) or ("Bartering (" .. rank .. ")"), BARTER_PCT * rank)
    end
    return repText, barterText
end

-- The discount your Bartering gave a vendor price (an offer or a way to learn, as FM.VendorPriceNotes reads them), in
-- percent; nil where it gave none
function FM.BarterPct(offer)
    local rank = type(offer) == "table" and tonumber(offer.barter)
    if not rank or rank <= 0 then return nil end
    return BARTER_PCT * rank
end

-- The same as the plan's steps name it (FRV-477: "buy 20 Salt at Drac Roughcut (5c each, -5%)"): ", -5%"; "" for none
function FM.BarterSuffix(offer)
    local pct = FM.BarterPct(offer)
    return pct and string.format(", -%d%%", pct) or ""
end

-- What a way to learn a recipe costs once you stand at a reaction with its vendor (FRV-510: the standing a reputation
-- route reaches): a vendor pattern whose price counted your reaction (route.repPct, VisitFactor's fourth value) at the
-- vendor's 10% from Honored; any other way (a trainer, a pattern on the AH, a vendor price without a known reaction) at
-- its price as it is; nil without a price
function FM.RoutePriceAt(route, reaction)
    if type(route) ~= "table" or type(route.price) ~= "number" then return nil end
    if route.kind ~= "vendor" or not route.repPct then return route.price end
    local pct = (reaction or 0) >= HONORED and REP_PCT or 100
    return route.price * pct / route.repPct
end

-- What a vendor asks for an item besides gold (FRV-533), from ForeverArtisan_Contacts' cost list ({ { item = name,
-- amount = n } }): { { name, n, key } }, key through keyOf (nil for a name that is no known item); nil when the list
-- does not say it whole
function FM.VendorCosts(cost, keyOf)
    if type(cost) ~= "table" or not cost[1] then return nil end
    local out = {}
    for i, c in ipairs(cost) do
        local name, n = type(c) == "table" and c.item, type(c) == "table" and tonumber(c.amount)
        if type(name) ~= "string" or name == "" or not n or n <= 0 then return nil end
        out[i] = { name = name, n = n, key = keyOf and keyOf(name) or nil }
    end
    return out
end

-- What a way to learn is paid in (route.costs, FRV-533), for the texts: "30 Merchant's Favor", "15 Carved Centaur Totem
-- and 5s"; nil for one paid in gold alone
function FM.RouteCostsText(route)
    local costs = type(route) == "table" and route.costs
    if type(costs) ~= "table" then return nil end
    local parts = {}
    for i, c in ipairs(costs) do parts[i] = string.format("%d %s", c.n, c.name) end
    if (route.gold or 0) > 0 then parts[#parts + 1] = FM.FormatMoney(route.gold) end
    if not parts[2] then return parts[1] end
    return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- What a profession's recipe items are called
local RECIPE_WORD = { Blacksmithing = "plan", Mining = "plan", Leatherworking = "pattern", Tailoring = "pattern",
    Engineering = "schematic" }

-- Why Picks leaves a recipe out whose way to learn has no price: "its plan costs 30 Merchant's Favor at Stondry
-- Darkhammer" (FRV-533), "its plan only drops: Gilnid (The Deadmines)", "its recipe only comes from a quest: Costly
-- Menace (Alterac Mountains)" (FRV-535)
function FM.UnpricedRouteText(craft, route)
    local word = RECIPE_WORD[craft and craft.profName] or "recipe"
    if route.kind ~= "drop" then
        return string.format("its %s costs %s at %s", word, FM.RouteCostsText(route), route.npc or "a vendor")
    end
    local text = FM.DropText(route.sources, true)
    local quest = string_match(text, "^quest: (.+)$")
    if quest then return string.format("its %s only comes from a quest: %s", word, quest) end
    return string.format("its %s only drops: %s", word, text)
end

-- Whether a vendor offer was sold out when you opened the vendor (FRV-714): limited, with nothing in stock
function FM.SoldOut(offer)
    return type(offer) == "table" and offer.limited == 0
end

-- Contacts: vendor offers per item and the ways to learn a recipe (trainer / vendor pattern), at any
-- skill of your professions (BuildSources tells "learnable now" from "at a higher skill"). Each way to learn
-- carries the level needed to learn it (level, 0 = none, nil = not known yet): a trainer's from ForeverArtisan's
-- levelReq (GetTrainerServiceLevelReq), a vendor pattern's from its own levelReq (its item info at the merchant),
-- its item info now, else its own tooltip lines; a vendor pattern also the specialization its lines ask for (spec).
-- ForeverArtisan_Contacts saves a vendor's lines as the character that opened it saw them (seenBy, "Name-Realm"): a
-- pattern they call "Already known" is a way to learn for your other characters (FRV-354), knownTo names the one it
-- is not (RoutesFor); without seenBy it is no way for anyone, as before.
-- Every vendor price (an offer, a vendor pattern's price) is the logged-in character's (VisitFactor, FRV-409, FRV-411):
-- the visit is seenBy's at lastSeen, with the vendor's reaction to it; an entry without seenBy or reaction keeps its
-- saved price for that factor. offer.repFrom and offer.barter (route.barter) say what changed it
-- A vendor's pattern paid in items or in a currency (it.cost, FRV-533) is a way to learn without a price of its own
-- (price nil): costs = { { name, n, key } } (key: the item's, nil when the name is none the AddOn knows, as Merchant's
-- Favor is), gold = the gold asked on top. The pass prices it from the market where every cost has a price (row.learnPrices,
-- trade/Calc.lua). Vendor offers (the materials) stay the gold-only ones. keyOf(name): an item's key by its name
-- The third result, opened: [NPC ID] = true for every vendor whose whole list is saved, whatever it sells (an innkeeper,
-- an armor or weapon merchant is saved with its crafting goods alone, craftOnly; a window closed early with what was read,
-- partial: an item missing there says nothing), and an offer's id, sub, side, by
-- and reaction (its NPC ID, its subzone, the visitor's faction and first name, its reaction to it): for the nearest
-- vendor of an item (FRV-650, trade/Places.lua)
-- An offer with a stock limit that was sold out at your visit (limited 0, FRV-714) is in offers, never in unlimited, and
-- best only when the item has no other
local function ReadContacts(profSkill, keyOf)
    local vendors, routes, opened = {}, {}, {}
    local db = _G.ForeverArtisanContactsDB
    local entries = type(db) == "table" and db.entries
    if type(entries) ~= "table" then return vendors, routes, opened end
    for _, entry in pairs(entries) do
        if type(entry) == "table" and entry.kind == "trainer" then
            for _, skill in ipairs(List(entry.skills)) do
                -- the profession as the client names it (FRV-433: "Lederverarbeitung 150" on a German client)
                local prof, req = string_match(tostring(skill.skillReq or ""), "^(.-)%s+(%d+)$")
                prof = ProfessionOf(prof)
                req = tonumber(req)
                if prof and req and skill.status ~= "used" and type(skill.name) == "string" then
                    if profSkill[prof] then
                        local list = routes[skill.name] or {}
                        routes[skill.name] = list
                        list[#list + 1] = { kind = "trainer", req = req, price = skill.priceCopper or 0, where = Place(entry),
                            npc = entry.name or entry.n, mapID = entry.mapID or entry.m, x = entry.x, y = entry.y,
                            level = tonumber(skill.levelReq) or 0 }
                    end
                end
            end
        elseif type(entry) == "table" and entry.kind == "vendor" then
            local visitor = type(entry.seenBy) == "string" and string_match(entry.seenBy, "^([^%-]+)") or nil
            -- the visit's prices for you: the same factor for every item of the vendor (the visitor's own key for its
            -- history: the logged-in character's is FM.PlayerName(), another's its first name)
            local own = visitor ~= nil and visitor == FM.PlayerFirstName()
            local mul, div, adj, repPct = VisitFactor(CleanName(entry.name), own and FM.PlayerName() or visitor, own,
                Reaction(entry.reaction), tonumber(entry.lastSeen))
            local npcId, sub = tonumber(entry.npcId), entry.subzone
            if npcId and List(entry.items)[1] and not entry.craftOnly and not entry.partial then opened[npcId] = true end
            if type(sub) ~= "string" or sub == "" then sub = nil end
            for _, it in ipairs(List(entry.items)) do
                local id, price = it.itemId, it.priceCopper
                local hasCurrency = it.cost ~= nil and it.cost ~= "" and it.cost ~= 0
                local gold = type(price) == "number" and price > 0
                local paid = gold and not hasCurrency -- for gold alone
                local key = id and tostring(id) or nil
                -- the units left at the visit: 0 = sold out then, still a limited offer (FRV-714); only none saved or a
                -- negative number is no limit
                local limited = it.limited
                if type(limited) ~= "number" or limited < 0 then limited = nil end
                if gold then price = price * mul / div end
                if id and paid then
                    local stack = (type(it.stack) == "number" and it.stack > 0) and it.stack or 1
                    -- zone: the zone's name, for a vendor without a mapID (FM.OfferMap, trade/Places.lua)
                    local offer = { unit = price / stack, price = price, stack = stack, where = Place(entry), limited = limited,
                        npc = entry.name, mapID = entry.mapID or entry.m, x = entry.x, y = entry.y, zone = entry.zone or entry.mapName,
                        repFrom = adj and adj.rep, barter = adj and adj.barter,
                        id = npcId, sub = sub, side = entry.faction, by = visitor, reaction = Reaction(entry.reaction) }
                    local v = vendors[key]
                    if not v then
                        v = { offers = {} }
                        vendors[key] = v
                    end
                    v.offers[#v.offers + 1] = offer
                    -- the cheapest one; one that was sold out only while every other was too (FRV-714)
                    local best = v.best
                    if best and FM.SoldOut(best) ~= FM.SoldOut(offer) then
                        if FM.SoldOut(best) then v.best = offer end
                    elseif not best or offer.unit < best.unit or (best.limited and not limited and offer.unit <= best.unit) then
                        v.best = offer
                    end
                    if not limited and (not v.unlimited or offer.unit < v.unlimited.unit) then
                        v.unlimited = offer
                    end
                end
                if id and (paid or hasCurrency) then
                    -- a recipe to learn; one the visitor knew already, for your other characters (FRV-354). The item's
                    -- kind, "Already known" and the skill it asks for are read in any client language (FRV-433), the
                    -- recipe it teaches by its item ID (FRV-458: its spell, named as ForeverArtisan names it)
                    local recipe, spell = RecipeOfPattern(id, it.name)
                    if recipe and IsPattern(it.type, id) then
                        local text = Joined(it.requires) .. "\n" .. Joined(it.tooltip)
                        -- knownTo: the visitor's name, false when no visitor is saved (no way for anyone)
                        local knownTo
                        if string_find(text, Known(), 1, true) then knownTo = visitor or false end
                        if knownTo ~= false then
                            for prof in pairs(profSkill) do
                                -- the client's data by item ID first (FRV-359), else its requirement line
                                local req = (FM.PatternSkill and FM.PatternSkill(key, prof)) or SkillInText(text, prof)
                                -- paid in items or a currency (FRV-533): no price here, its gold part apart
                                local costs = req and hasCurrency and FM.VendorCosts(it.cost, keyOf) or nil
                                if req and (paid or costs) then
                                    local list = routes[recipe] or {}
                                    routes[recipe] = list
                                    -- prof, pattern and lines: a recipe ForeverArtisan does not list is built from its
                                    -- pattern's saved lines (FRV-199, PatternRecipe)
                                    -- rep: it needs a reputation; repReq: which (FRV-246), when the client's data or
                                    -- its lines name the faction (FRV-458: the data first)
                                    local lines = List(it.tooltip)
                                    local dataRep, hasRep = DataRep(id)
                                    local repReq, unnamed = RepOfLines(lines[1] and lines or List(it.requires))
                                    repReq = dataRep or repReq
                                    -- spec: by the recipe's spell when the data knows it (FM.RecipeSpec), else its lines
                                    local spec
                                    if spell then spec = FM.RecipeSpec(spell) else spec = SpecOfLines(it.requires, it.tooltip) end
                                    list[#list + 1] = { kind = "vendor", req = req, where = Place(entry),
                                        price = paid and price or nil, costs = costs, gold = costs and (gold and price or 0) or nil,
                                        limited = limited, repReq = repReq,
                                        rep = (repReq or unnamed or hasRep or string_find(text, "with this faction", 1, true)) and true or nil,
                                        npc = entry.name, mapID = entry.mapID or entry.m, x = entry.x, y = entry.y,
                                        level = tonumber(it.levelReq) or ItemLevelReq(id) or RecipeOwnLevel(List(it.tooltip)),
                                        spec = spec, prof = prof, pattern = key, spell = spell,
                                        lines = lines, knownTo = knownTo,
                                        -- what your standing and Bartering changed: the gold only
                                        repFrom = gold and adj and adj.rep or nil, barter = gold and adj and adj.barter or nil,
                                        repPct = paid and repPct or nil }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return vendors, routes, opened
end

-- The ways to learn as one character has them (first: its first name): without a vendor's pattern that the vendor
-- showed that character as "Already known" (route.knownTo, FRV-354); a recipe left without a way has none. A namesake
-- on another realm of the account counts as that character (seenBy's realm is not compared): it loses the route, as
-- every character did before 1.99.5
local function RoutesFor(routes, first)
    local out = {}
    for recipeName, list in pairs(routes) do
        local mine = list
        for i, route in ipairs(list) do
            if route.knownTo and route.knownTo == first then
                mine = {}
                for k = 1, i - 1 do mine[#mine + 1] = list[k] end
                for k = i + 1, #list do
                    if list[k].knownTo ~= first then mine[#mine + 1] = list[k] end
                end
                break
            end
        end
        if mine[1] then out[recipeName] = mine end
    end
    return out
end

-- Recipe items seen on the AH, so "learn" can point at a pattern to buy: { bySpell = { [recipe spell] = key }, byName =
-- { [recipe name] = key } } (FRV-458: by the spell its item ID teaches, named as ForeverArtisan names it; an item the
-- client's data does not have by its English name). Read with ByRecipe
local function PatternKeys()
    local out = { bySpell = {}, byName = {} }
    for key, name in pairs(FM.R().names or {}) do
        local recipe, spell = RecipeOfPattern(key, name)
        if spell then out.bySpell[spell] = key end
        if recipe then out.byName[recipe] = key end
    end
    return out
end

-- Skill a recipe item asks for: the client's own data (FM.PatternSkill, FRV-359: known for every pattern of the build
-- the data was made from, whether the client has loaded the item or not), else read from its tooltip ("Requires
-- Leatherworking (200)", or the profession's name in the client's language, FRV-433); nil until the client has the
-- item (it is requested then, the next pass knows it)
local reqCache = {}
local function PatternReq(key, profName)
    local cached = reqCache[key]
    if cached then return cached end
    local known = FM.PatternSkill and FM.PatternSkill(key, profName)
    if known then return known end
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    local id = tonumber(key)
    if not (api and id) then return nil end
    local ok, data = pcall(api, id)
    if ok and type(data) == "table" and type(data.lines) == "table" then
        for _, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) == "string" and not FM.IsSecret(text) then
                local req = SkillInText(text, profName)
                if req then
                    reqCache[key] = req
                    return req
                end
            end
        end
    end
    FM.AwaitItem(id)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil
end

-- The level needed to learn a pattern on the AH: its own item info, else its own tooltip lines (never the made
-- item's); nil while the client has neither
local function PatternLevel(key)
    local level = ItemLevelReq(key)
    if level then return level end
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    local id = tonumber(key)
    if not (api and id) then return nil end
    local ok, data = pcall(api, id)
    if not (ok and type(data) == "table" and type(data.lines) == "table") then return nil end
    local lines = {}
    for i, line in ipairs(data.lines) do lines[i] = type(line) == "table" and line.leftText or "" end
    return RecipeOwnLevel(lines)
end

-- The specialization a pattern on the AH asks for: by the spell its item ID teaches (FRV-458, FM.RecipeSpec), else from
-- its own tooltip lines (FRV-110): its name, false for none, nil while the client has not loaded the item (none is only
-- kept once its name is known, so its lines are complete)
local patternSpecs = {}
local function PatternSpec(key)
    local cached = patternSpecs[key]
    if cached ~= nil then return cached end
    local spell = PatternSpell(key)
    if spell then
        patternSpecs[key] = FM.RecipeSpec(spell) or false
        return patternSpecs[key]
    end
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    local id = tonumber(key)
    if not (api and id) then return nil end
    local ok, data = pcall(api, id)
    if not (ok and type(data) == "table" and type(data.lines) == "table") then return nil end
    for _, line in ipairs(data.lines) do
        local spec = SpecOfLine(type(line) == "table" and line.leftText)
        if spec then
            patternSpecs[key] = spec
            return spec
        end
    end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local named, name = false, nil
    if getInfo then named, name = pcall(getInfo, id) end
    if named and type(name) == "string" and not FM.IsSecret(name) then patternSpecs[key] = false end
    return false
end

-- The specialization a recipe still to learn needs (FRV-110), nil for none: what one of its vendor patterns (of its
-- spell, FRV-458) or its pattern on the AH ask for, else FM.RecipeSpec by its spell ID
local function RecipeSpecOf(r, recipeName, routes, patternKey)
    for _, route in ipairs(routes[recipeName] or {}) do
        if route.spec and SameRecipe(r, route.spell) then return route.spec end
    end
    local spec = patternKey and PatternSpec(patternKey)
    if spec then return spec end
    return FM.RecipeSpec(r.id)
end

---------------------------------------------------------------- crafting stations (FRV-362)
-- A crafting station is one of Forever's camp objects a recipe needs nearby (Sewing Machine, Tanning Rack, Iron Oven,
-- ...): an item you place, made by a recipe its Blueprint teaches, that asks for a skill to be placed ("Requires
-- Leatherworking (300)") and is sold on the AH too. ForeverArtisan names it among a recipe's tools and lists it as a
-- recipe of its profession (FM.IsCampRecipe; FM.BuildSources: craft.stations). A tool without such a recipe (an
-- Enchanting rod, the Black Forge) is no station: Picks keeps its plain check for it (trade/picks/Supply.lua Tools). A spell
-- focus that a camp feature of another name serves ("Alchemy Lab": the Alchemy Laboratory, FRV-522), or that
-- ForeverArtisan names no tool for (Cooking's Iron Oven, FRV-545), is found by the recipe's spell in the client's data
-- (trade/RequirementData.lua FM.CRAFT_STATION) and named as that station.

-- Whether a recipe makes a camp object (a crafting station, another camp feature, a campfire kit): its product's item ID
-- says so (trade/RequirementData.lua). Its group in ForeverArtisan is the client's own word for "Camping" (FRV-895)
FM.CAMPFIRE_KITS = { [279981] = true, [279961] = true, [279974] = true } -- Cooking's Basic, Journeyman and Expert one: not
-- among FM.CAMP_ITEMS, since they do not share the camp features' cooldown
function FM.IsCampRecipe(r)
    local id = tonumber(r.itemId)
    return id ~= nil and (FM.CAMPFIRE_KITS[id] or (FM.CAMP_ITEMS or {})[id]) == true
end

-- A recipe's tools (FM.BuildSources; FRV-362, FRV-522, FRV-532): spell, the recipe's; names, the tool names
-- ForeverArtisan read for it, in the client's order (the spell focus first, then the tools you carry: "Alchemy Lab,
-- Philosopher's Stone", "Anvil, Blacksmith Hammer"); camp, the character's stations by name (stationsOf). A tool with a
-- station's name is that station, unless it is a focus the world provides. Each role goes to one tool at most (review
-- round 1 of FRV-522: a flask that needs both):
--   * each tool the client's data names by its items (FM.CRAFT_TOOL: a Blacksmith Hammer, a Philosopher's Stone) is the
--     one whose name is one of those items' names (R.names, else the client's cache);
--   * the spell focus (the client lists it first) is the first one that is not such a tool, and only when the names
--     leave room for it next to the tools. One the world provides (FM.CRAFT_FOCUS, FRV-532): free (a city's Anvil or
--     Forge) it is no tool at all, also when a Camping recipe has its name; place-bound (the Black Anvil) a tool that
--     is no station, with its place. One a camp feature of another name serves (FM.CRAFT_STATION: "Alchemy Lab") is
--     named as that station when the character has its Camping recipe, else left as it is. A name that is that
--     station already (a Sewing Machine) takes no tool's place; when the names leave no room for the station (Cooking's
--     recipes name no tool, the Iron Oven's included, FRV-545), it is added;
--   * a tool whose items' names are not known (you never had one) takes a position left, from the last one back.
-- Returns the tools' names, their stations, { [name] = items } for the tools named by their items (nil for none) and
-- { [name] = place } for a place-bound focus ("" when its place is not named; nil for none)
function FM.CraftRequirements(spell, names, camp)
    local isSpell = type(spell) == "number"
    local tools = isSpell and FM.CRAFT_TOOL and FM.CRAFT_TOOL[spell] or nil
    if type(tools) ~= "table" then tools = {} end
    local alias = isSpell and FM.CRAFT_STATION and FM.CRAFT_STATION[spell] or nil
    local world = isSpell and FM.CRAFT_FOCUS and FM.CRAFT_FOCUS[spell] or nil
    -- the character's station that serves the focus, and whether one of the names is it already (FRV-545)
    local served, named
    if alias then
        for _, s in pairs(camp or {}) do
            if s.key == tostring(alias) then served = s break end
        end
        for _, name in ipairs(served and names or {}) do named = named or camp[name] == served end
    end
    -- the positions of the tools no station has the name of
    local rest = {}
    for i, name in ipairs(names) do
        if not (camp and camp[name]) then rest[#rest + 1] = i end
    end
    -- each tool named by its items: at the first position left with the name of one of them
    local at, placed = {}, {}
    for t, items in ipairs(tools) do
        local known = {}
        for _, id in ipairs(items) do
            local name = KnownName(id)
            if name then known[name] = true end
        end
        for _, i in ipairs(rest) do
            if not at[i] and known[names[i]] then
                at[i], placed[t] = items, true
                break
            end
        end
    end
    -- the spell focus: the first one left (a world's focus among all, a station's name too)
    local focusAt
    if (alias or world ~= nil) and #names - (named and 1 or 0) > #tools then
        for i = 1, #names do
            if not at[i] and (world ~= nil or not (camp and camp[names[i]])) then focusAt = i break end
        end
    end
    -- the tools whose names are not known: the positions left, from the last one back
    local left = {}
    for _, i in ipairs(rest) do
        if not at[i] and i ~= focusAt then left[#left + 1] = i end
    end
    for t = #tools, 1, -1 do
        if not placed[t] and left[1] then
            at[table.remove(left)] = tools[t]
        end
    end
    local list, stations, seen, toolItems, places = {}, {}, {}, nil, nil
    for i, name in ipairs(names) do
        if i == focusAt and world == true then
            -- free in the world (FRV-532): no station, no tool to hold
        elseif i == focusAt and world ~= nil then
            -- only in one place (FRV-532): a tool that is no station, named with its place
            if not seen[name] then
                seen[name] = true
                list[#list + 1] = name
                places = places or {}
                places[name] = type(world) == "string" and world or ""
            end
        else
            local s = camp and camp[name] or (i == focusAt and served) or nil
            local named = s and s.name or name
            -- a station named twice (its own name and the focus it serves) is one
            if not seen[named] then
                seen[named] = true
                list[#list + 1] = named
                if s then stations[#stations + 1] = s end
                if at[i] then
                    toolItems = toolItems or {}
                    toolItems[named] = at[i]
                end
            end
        end
    end
    -- the station no name stands for (FRV-545)
    if served and not named and not focusAt then
        list[#list + 1] = served.name
        stations[#stations + 1] = served
    end
    return list, stations, toolItems, places
end

-- A station's Blueprint (s: a craft's station, FM.BuildSources): the pattern item that teaches the spell of its recipe
-- (s.spell) in the client's data (FRV-458; of two, the lower item ID), else among the items the AddOn knows by name
-- (R.names) the one named "Blueprint: <the station's name>", read again for each new FM.sources
local blueprintKeys, blueprintsFor
-- The pattern item that teaches a recipe's spell in the client's data (FM.PATTERN_SPELL; of two, the lower item ID),
-- nil when no item teaches it (a trainer's recipe, FRV-534)
local function PatternTeacher(spell)
    if not (spell and FM.PATTERN_SPELL) then return nil end
    local teachers = patternCache.teachers
    if not teachers then
        teachers = {}
        for id, taught in pairs(FM.PATTERN_SPELL) do
            if not teachers[taught] or id < teachers[taught] then teachers[taught] = id end
        end
        patternCache.teachers = teachers
    end
    return teachers[spell]
end

local function BlueprintKey(s)
    local teacher = PatternTeacher(s.spell)
    if teacher then return tostring(teacher) end
    local name = s.name
    local built = FM.sources and FM.sources.built or true
    if blueprintsFor ~= built then
        blueprintKeys, blueprintsFor = {}, built
        for key, n in pairs(FM.R().names or {}) do
            local station = type(n) == "string" and string_match(n, "^Blueprint: (.+)$")
            if station then blueprintKeys[station] = key end
        end
    end
    return blueprintKeys[name]
end

-- The skill a station asks for to be placed: its own tooltip line ("Requires Leatherworking (300)", the client's
-- ITEM_MIN_SKILL, read as PatternReq reads a pattern's), else the skill its Blueprint asks for in the client's data
-- (FM.PatternSkill; the Sewing Machine and its Blueprint both ask for Leatherworking 300). ForeverArtisan's recipe of
-- the station names its item and profession, not this skill. nil while neither is known: the item is asked for, a
-- later pass knows it
function FM.StationSkill(s)
    local req = PatternReq(s.key, s.prof)
    if req then return req end
    local blueprint = BlueprintKey(s)
    return blueprint and FM.PatternSkill and FM.PatternSkill(blueprint, s.prof) or nil
end

-- "a Sewing Machine", "an Iron Oven"
function FM.StationName(name)
    name = tostring(name or "?")
    return (string_find(name, "^[AEIOUaeiou]") and "an " or "a ") .. name
end

-- Where you stand with each station a craft needs: { name, key, prof, learned, own, held, placed, req, skill, gap, have }.
-- own: its units in your bags, bank and mail, for another character's craft in that character's as last read (FRV-892; yours
-- too with allStock, "Stock of all characters" of Picks); held: one more when the plan buys one before (bought[name], Picks); placed:
-- until when one you placed stands (trade/Stations.lua, FRV-740; not for another character's craft); req: the skill it
-- asks for to be placed (nil: not known yet, no shortfall then); skill: yours in its profession (the craft's
-- character's); gap: the points you miss. have: you learned its Blueprint (its recipe is among your learned ones), or
-- you hold or placed one and your skill reaches what it asks for. Only own and placed need no purchase (FRV-740): one is
-- used up when it is placed, so with its Blueprint learned alone a plan still gets one
function FM.CraftStations(craft, bought, allStock)
    local out = {}
    local char = type(craft) == "table" and craft.other and craft.char or nil
    for _, s in ipairs(type(craft) == "table" and type(craft.stations) == "table" and craft.stations or {}) do
        local own = UnitsHeld(s.key, char) + (char and allStock and UnitsHeld(s.key) or 0)
        local held = own + (bought and bought[s.name] and 1 or 0)
        local placed = not craft.other and FM.StationPlaced and FM.StationPlaced(s.key) or nil
        local req = FM.StationSkill(s)
        local skill = tonumber(s.skill) or 0
        local gap = req and math.max(0, req - skill) or 0
        out[#out + 1] = { name = s.name, key = s.key, prof = s.prof, learned = s.learned, own = own, held = held,
            placed = placed, req = req, skill = skill, gap = gap,
            have = (s.learned or ((held > 0 or placed ~= nil) and gap == 0)) and true or false }
    end
    return out
end

-- The skill a station misses, after its line: " It needs Leatherworking 300 to be placed, you have 297." ("" for none)
function FM.StationShortText(s)
    if not (type(s) == "table" and s.req and (s.gap or 0) > 0) then return "" end
    return string.format(" It needs %s %d to be placed, you have %d.", s.prof or "?", s.req, s.skill or 0)
end

-- Whether a recipe's crafting stations let it count on Picks and Craft (FRV-362), by the tab's filters: "Include not
-- learned crafting stations" (stations) and under it "Over skill level" (stationOverSkill) with its cap. Every station
-- must pass: one you have does; one you lack only while Include not learned crafting stations is checked, and one that
-- asks for more skill than yours only within Over skill level's cap. Returns true, nil and the first station over your
-- skill that passed (Picks: information only, as "Level for"), or false and why: "needs a Sewing Machine you do not
-- have (Include not learned crafting stations)", "needs a Sewing Machine (Leatherworking 300, you have 297; Over skill
-- level for crafting stations is off)". Picks (FRV-407) passes onAH(s), true while one is on the AH: a station you lack
-- but your skill can place then passes whatever Include not learned crafting stations says (the plan buys it); with
-- none on the AH that filter decides: unchecked "needs a Sewing Machine: none on the AH (Include not learned crafting
-- stations)", checked it passes as information only (the fourth value: the first such station)
function FM.StationsPass(craft, filters, bought, onAH)
    filters = type(filters) == "table" and filters or {}
    local over, none
    for _, s in ipairs(FM.CraftStations(craft, bought, filters.allStock == true and filters.noStock ~= true)) do
        if not s.have then
            local name = FM.StationName(s.name)
            if s.gap > 0 then
                local cap = tonumber(filters.stationOverSkillCap) or 0
                local limit
                if not filters.stations then
                    limit = "Include not learned crafting stations is off"
                elseif not filters.stationOverSkill then
                    limit = "Over skill level for crafting stations is off"
                elseif s.gap > cap then
                    limit = string.format("Over skill level cap for crafting stations is %d", cap)
                end
                if limit then
                    return false, string.format("needs %s (%s %d, you have %d; %s)", name, s.prof or "?", s.req, s.skill, limit)
                end
                over = over or s
            elseif onAH then
                if not onAH(s) then
                    if not filters.stations then
                        return false, string.format("needs %s: none on the AH (Include not learned crafting stations)", name)
                    end
                    none = none or s
                end
            elseif not filters.stations then
                return false, string.format("needs %s you do not have (Include not learned crafting stations)", name)
            end
        end
    end
    return true, nil, over, none
end

-- Whether a crafting station is a camp feature: one of the shared cooldown (FM.CAMP_ITEMS), which its character places
function FM.IsCampStation(s)
    return type(s) == "table" and type(s.name) == "string"
        and (s.key == nil or not FM.CAMP_ITEMS or FM.CAMP_ITEMS[tonumber(s.key)]) and true or false
end

-- A pick's recipe with the camp stations its materials are crafted at beside its own (FRV-1003: the entries of
-- pick.stations with mat), but those it needs no more (FM.StationDone); the recipe itself without any
function FM.CampWith(craft, pick)
    local list
    for _, s in ipairs(type(pick) == "table" and type(pick.stations) == "table" and pick.stations or {}) do
        if s.mat and not (s.done or FM.StationDone and FM.StationDone(pick, s)) then
            if not list then
                list = {}
                for _, own in ipairs(type(craft.stations) == "table" and craft.stations or {}) do list[#list + 1] = own end
            end
            list[#list + 1] = s
        end
    end
    return list and { stations = list, other = craft.other, char = craft.char } or craft
end

-- The camp features a craft needs that its character has to place (FRV-952): its crafting stations of the shared cooldown
-- (FM.IsCampStation) less one you placed that still stands (FRV-740; not seen for another character). Returns that
-- character's key and the stations' names, each once
function FM.CampToPlace(craft)
    local names, seen = {}, {}
    if type(craft) ~= "table" then return FM.PlayerName(), names end
    for _, s in ipairs(type(craft.stations) == "table" and craft.stations or {}) do
        local name = type(s) == "table" and s.name
        if FM.IsCampStation(s) and not seen[name]
            and not (not craft.other and FM.StationPlaced and FM.StationPlaced(s.key)) then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    return craft.other and craft.char or FM.PlayerName(), names
end

-- Your camp features' cooldown as the client answers it for one you hold in your bags or bank (FM.ItemCooldownLeft in
-- trade/Cooldowns.lua, which also knows one that began before the computer's last start, FRV-1006). The first held one that
-- answers speaks for all. Returns the seconds left, nil for none, and whether that "none" is an answer (false: no camp
-- feature held, or an answer that says nothing: secret, missing, a cooldown on hold, the global cooldown)
do -- (a scope of its own: the file's main chunk is at Lua 5.1's 200 locals)
local function CampItemLeft()
    if type(FM.CAMP_ITEMS) ~= "table" or not FM.Owned or not FM.ItemCooldownLeft then return nil, false end
    for id in pairs(FM.CAMP_ITEMS) do
        if type(id) == "number" and (FM.Owned(tostring(id)) or 0) > 0 then
            local left = FM.ItemCooldownLeft(id)
            if left ~= nil then return left or nil, true end
        end
    end
    return nil, false
end

-- The camp features' shared cooldown left for a character (nil: yours), in seconds; nil: none, or not known (FRV-523): every
-- camp feature is in the client's spell category 97 with one cooldown of 1 hour (trade/RequirementData.lua FM.CAMP_ITEMS),
-- which starts when one is placed. Yours is the client's answer while one runs; else, and for another character, it is an
-- hour from the last one it placed with this AddOn loaded (FM.StationLast, FRV-952). The client answers "none" also
-- before it knows (right after a login, FRV-640), so that counts only once the shortest cooldown is over: a perk of the
-- Camping Field Guide takes up to a quarter off, and no API names it
function FM.CampCooldownLeft(char)
    local COOLDOWN, SHORTEST = 3600, 2700
    local left, none
    if char == nil or char == FM.PlayerName() then left, none = CampItemLeft() end
    if left then return left end
    local at = FM.StationLast and FM.StationLast(char)
    local since = at and FM.Now() - at
    if not since or since < 0 or since >= (none and SHORTEST or COOLDOWN) then return nil end
    return COOLDOWN - since
end
end

-- The notes of a plan's crafting stations about the camp features' shared cooldown (FRV-523): one placed, the next an
-- hour later, so a plan's picks of different stations cannot all have one of your own at once. list: per pick, in the
-- plan's order, the names of its stations ({} for none); left: the seconds the cooldown still runs (nil: none, or not
-- known). The first station is the one you place now; each further, different one is placed an hour after the one
-- before it. Returns per pick its lines (nil: none): the first station's picks only while the cooldown runs, "Your camp
-- features are on cooldown for 37 min: use a placed Tanning Rack, or wait."; a further station's picks "Camp features
-- share a 1 hour cooldown: place a Sewing Machine an hour after a Tanning Rack, or use one someone placed." who: the other
-- character whose picks these are (FRV-952), nil: yours
function FM.CampNotes(list, left, who)
    local order, before = {}, {}
    for _, names in ipairs(list) do
        for _, name in ipairs(names) do
            if before[name] == nil then
                before[name] = order[#order] or false
                order[#order + 1] = name
            end
        end
    end
    local first, out = order[1], {}
    for i, names in ipairs(list) do
        local lines, seen = {}, {}
        for _, name in ipairs(names) do
            if not seen[name] then
                seen[name] = true
                if name ~= first then
                    lines[#lines + 1] = string.format("Camp features share a 1 hour cooldown: place %s an hour after %s, or "
                        .. "use one someone placed.", FM.StationName(name), FM.StationName(before[name]))
                elseif type(left) == "number" and left > 0 then
                    lines[#lines + 1] = string.format("%s camp features are on cooldown for %d min: use a placed %s, or wait.",
                        who and who .. "'s" or "Your", math.ceil(left / 60), name)
                end
            end
        end
        out[i] = lines[1] and lines or nil
    end
    return out
end

-- The camp notes on a plan's picks (FM.ComputePicks, after each pick has its row back): the stations of the picks in the
-- plan that craft (Craft and sell, Craft and wait, a recipe to learn; not a Stock pick, a flip, a resell, a pick out of
-- scope or a completed one, FRV-1006), and of the materials they craft (FRV-1003, FM.CampWith), in the plan's order, each
-- character's on their own: the cooldown is the one's who places it (FRV-952). leftOf(char): the seconds its cooldown still
-- runs (FM.CampCooldownLeft; nil: not told). The lines are orange notes marked camp; a pick's earlier ones go first (a frozen pick keeps its lines, FRV-404). Since FRV-952 a plan's own picks need one station a
-- character, so two different ones are yours: picks you accepted, froze, added or set
function FM.AddCampNotes(picks, leftOf)
    local lists, order = {}, {}
    for i, p in ipairs(picks) do
        local reasons = type(p.reasons) == "table" and p.reasons or {}
        for k = #reasons, 1, -1 do
            if type(reasons[k]) == "table" and reasons[k].camp then table.remove(reasons, k) end
        end
        local craft = type(p.row) == "table" and p.row.craft
        if not p.extra and not p.done and (p.kind == "craft" or p.kind == "wait" or p.kind == "learn") and type(craft) == "table" then
            local who, names = FM.CampToPlace(FM.CampWith(craft, p))
            if names[1] then
                if not lists[who] then
                    lists[who] = {}
                    order[#order + 1] = who
                end
                lists[who][i] = names
            end
        end
    end
    for _, who in ipairs(order) do
        local list = {}
        for i = 1, #picks do list[i] = lists[who][i] or {} end
        for i, lines in pairs(FM.CampNotes(list, leftOf and leftOf(who), who ~= FM.PlayerName() and who or nil)) do
            local p = picks[i]
            p.reasons = type(p.reasons) == "table" and p.reasons or {}
            for _, text in ipairs(lines) do p.reasons[#p.reasons + 1] = { "n", text, "|cFFFF9933", camp = true } end
        end
    end
end

-- The character's specializations that count (FRV-633). The client sends the spells again at a loading screen and when the
-- layer or the zone changes, and for a moment knows none of them: a reading taken then looked like a specialization
-- unlearned and, a moment later, learned again, and each made a new plan. So a session starts with those saved for the
-- character (R.charInfo, scan/Characters.lua; never saved: the first reading), and another reading counts once
-- SPEC_LOOKS looks, SPEC_GAP seconds apart, all read the same
local SPEC_LOOKS, SPEC_GAP = 3, 2
local specSet, specText -- those that count and the same as text ("" none); nil before the first use
local specNew, specSeen -- the other reading looked at again, and how often it was seen

local function SpecText(set)
    local list = {}
    for _, spec in ipairs(SPECS) do
        if set[spec.spell] then list[#list + 1] = spec.spell end
    end
    return table.concat(list, "/"), list
end

-- Whether the reading now is another one than what counts; the look after the next gap decides
local function SpecLook()
    local set = FM.CharacterSpecs()
    local text = SpecText(set)
    if text == specText then
        specNew = nil
        return
    end
    specSeen = text == specNew and specSeen + 1 or 1
    specNew = text
    if specSeen >= SPEC_LOOKS then
        specSet, specText, specNew = set, text, nil
        FM.specVersion = (FM.specVersion or 0) + 1 -- (FM.RowsSignature)
        FM.sources = nil
        -- what the character can learn is an input of the rows and the plan
        if FM.PlanWait and not FM.AutoTrigger("spec") then FM.PlanWait("your specialization changed") end
        if FM.DataMoved then FM.DataMoved("spec") end
        return
    end
    C_Timer.After(SPEC_GAP, SpecLook)
end

-- The set that counts (FM.CharacterSpecs) and its list in the order of SPECS
function FM.SettledSpecs()
    if not specSet then
        local r, guid = FM.R(), FM.PlayerGUID()
        local info = type(r) == "table" and type(r.charInfo) == "table" and r.charInfo[FM.PlayerName()]
        specSet = guid and type(info) == "table" and info.guid == guid and FM.SavedSpecs(info) or (FM.CharacterSpecs())
        specText = SpecText(specSet)
        if not specNew then SpecLook() end
    end
    local _, list = SpecText(specSet)
    return specSet, list
end

-- Learning a specialization at its trainer: the tabs follow without a /reload, with a new Picks plan; SPELLS_CHANGED fires
-- often, only a change that lasts counts
FM.On("SPELLS_CHANGED", function()
    if not specSet then return end -- nothing read yet this session
    if not specNew then SpecLook() end
end)

---------------------------------------------------------------- vendor prices seen at merchants (FRV-48)
-- While a merchant window is open, what it sells for gold without limit is kept per realm and faction:
-- R.vendorSeen[key] = "<unit price>,<time>,<npc name>,<reader>,<reaction>": copper per unit (a plain number, decimals
-- for a stack of several), FM.Stamp(), the NPC's name (empty when it was secret), since 1.116 (FRV-409) the character
-- that read it (FM.PlayerName()) and the vendor's reaction to it (UnitReaction("npc", "player"), empty when not known):
-- the price is read for the logged-in character (VisitFactor); a line of three fields (saved before) at its saved price,
-- never rewritten but by the next visit. The character's reaction to each vendor it opens is kept too:
-- R.vendorRep[char][npc name] = reaction (FRV-409). A visit replaces what it saw. Limited stock (a
-- numAvailable of 0 or more: Blizzard shows a stock above 0 and greys an item at 0) and an extended cost (a price in
-- items or a currency) are not recorded: they cannot supply a batch of crafts; nor is a currency the merchant sells
-- (currencyID). Auctionator's own vendor cache was read until 1.32

-- "12.5", "45": a unit price without trailing zeros
local function UnitText(unit)
    local text = string.format("%.4f", unit):gsub("0+$", ""):gsub("%.$", "")
    return text
end

-- The merchant's name, without the separators of the line; "" when it is secret (UnitName of an NPC can be)
local function MerchantName()
    local name = UnitName and UnitName("npc")
    if FM.IsSecret(name) or type(name) ~= "string" then return "" end
    return (name:gsub("[,;]", ""))
end

-- The open merchant's reaction to you (UnitReaction: no secret returns in its documentation, nil when not known; guarded
-- anyway), nil when it cannot be read
local function MerchantReaction()
    if not UnitReaction then return nil end
    local ok, reaction = pcall(UnitReaction, "npc", "player")
    return ok and Reaction(reaction) or nil
end

-- Keeps your reaction to the open merchant (R.vendorRep[char][npc]); a changed one builds the sources again, so every
-- price of that vendor follows (FRV-409)
local function RecordReaction(r, npc, reaction)
    local me = FM.PlayerName()
    if npc == "" or not reaction or me == "?" then return end
    if type(r.vendorRep) ~= "table" then r.vendorRep = {} end
    local mine = r.vendorRep[me]
    if type(mine) ~= "table" then
        mine = {}
        r.vendorRep[me] = mine
    end
    if mine[npc] ~= reaction then
        mine[npc] = reaction
        FM.sources = nil
    end
end

-- Every read of a merchant and every trainer window: the rows' vendor prices and ways to learn may be others since
-- (this AddOn's own list and ForeverArtisan's Trade Contacts, saved while the window is open; FRV-565)
FM.visitsVersion = 0
for _, event in ipairs({ "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_UPDATE", "TRAINER_CLOSED" }) do
    FM.On(event, function() FM.visitsVersion = FM.visitsVersion + 1 end)
end

-- Reads the open merchant's offers into R.vendorSeen and your reaction to it into R.vendorRep (whatever it lists);
-- returns how many offers it recorded
function FM.ReadMerchant()
    local r = FM.R()
    if not r then return 0 end
    FM.visitsVersion = FM.visitsVersion + 1
    local npc, reaction = MerchantName(), MerchantReaction()
    RecordReaction(r, npc, reaction)
    local getInfo = C_MerchantFrame and C_MerchantFrame.GetItemInfo
    local count = GetMerchantNumItems and GetMerchantNumItems()
    if not getInfo or FM.IsSecret(count) or type(count) ~= "number" or count <= 0 then return 0 end
    if type(r.vendorSeen) ~= "table" then r.vendorSeen = {} end
    local seen, stamp, recorded = r.vendorSeen, FM.Stamp(), 0
    -- who read it and the vendor's reaction to them (FRV-409): the line's last two fields
    local reader = FM.PlayerName()
    reader = reader ~= "?" and CleanName(reader) or ""
    local tail = "," .. npc .. "," .. reader .. "," .. (reaction and tostring(reaction) or "")
    for index = 1, count do
        local ok, info = pcall(getInfo, index)
        if ok and type(info) == "table" then
            local price, stack, available = info.price, info.stackCount, info.numAvailable
            local plain = not (FM.IsSecret(price) or FM.IsSecret(stack) or FM.IsSecret(available)
                or FM.IsSecret(info.hasExtendedCost) or FM.IsSecret(info.currencyID))
            -- for gold alone and without limit: an offer to keep (a purchase enters your pool at what it cost, recorded
            -- by scan/Vendor.lua, FRV-492)
            if plain and type(price) == "number" and price > 0 and not info.hasExtendedCost and info.currencyID == nil then
                local link = GetMerchantItemLink and GetMerchantItemLink(index)
                local key = not FM.IsSecret(link) and FM.KeyFromLink(link)
                if key then
                    if type(stack) ~= "number" or stack < 1 then stack = 1 end
                    if type(available) == "number" and available < 0 then
                        seen[key] = UnitText(price / stack) .. "," .. stamp .. tail
                        recorded = recorded + 1
                    end
                end
            end
        end
    end
    return recorded
end

-- What a merchant was seen selling an item for, as the logged-in character pays it (VisitFactor):
-- { unit, where, npc, seen = epoch seconds, repFrom, barter } or nil. A line of three fields (saved before 1.116) has
-- no reader: its saved price
local function SeenOffer(key)
    local r = FM.R()
    local line = r and type(r.vendorSeen) == "table" and r.vendorSeen[key]
    if type(line) ~= "string" then return nil end
    local unit, stamp, rest = line:match("^([^,]*),([^,]*),(.*)$")
    unit = tonumber(unit)
    if not unit or unit <= 0 then return nil end
    local npc, reader, reaction = rest:match("^([^,]*),([^,]*),([^,]*)$")
    if not npc then npc = rest end
    npc = npc ~= "" and npc or nil
    reader = reader ~= "" and reader or nil
    local seenAt = FM.Unstamp(stamp)
    -- the stamp is the visit's minute, floored; the visitor's rank is read at that minute's end, so a Bartering rank
    -- learned in the same minute (its history entry a few seconds after the event) counts: you learn it, then you
    -- open the vendor (and a vendor opened again writes the line again)
    local rankAt = seenAt and seenAt + 59
    local mul, div, adj = VisitFactor(npc, reader, reader ~= nil and reader == FM.PlayerName(), Reaction(tonumber(reaction)), rankAt)
    unit = unit * mul / div
    return { unit = unit, price = unit, stack = 1, npc = npc, seen = seenAt, repFrom = adj and adj.rep, barter = adj and adj.barter,
        where = npc and ("a vendor (seen at " .. npc .. ")") or "a vendor" }
end
FM.SeenVendorOffer = SeenOffer

-- At the merchant: what it shows now, again a moment later (items whose data the client loads after the window
-- opened) and after every change of its list (a purchase, the filter)
local merchantOpen = false
FM.On("MERCHANT_SHOW", function()
    merchantOpen = true
    FM.ReadMerchant()
    C_Timer.After(2, function()
        if merchantOpen then FM.ReadMerchant() end
    end)
end)
FM.On("MERCHANT_UPDATE", function()
    if merchantOpen then FM.ReadMerchant() end
end)
FM.On("MERCHANT_CLOSED", function() merchantOpen = false end)

---------------------------------------------------------------- recipes only a pattern tells of (FRV-199)
-- ForeverArtisan lists the recipes its profession window showed; on Forever that window leaves out some recipes still
-- to learn (Turtle Scale Gloves, sold by Pratt McGrubben and Jangdor Swiftstrider, is in no list, learned or not), so
-- the vendor routes ReadContacts found for them had no craft. Such a recipe is built from its pattern's tooltip lines:
-- the ones ForeverArtisan_Contacts saved at a vendor you opened, else the client's tooltip of a pattern item QuestieDB
-- names (trade/QuestieVendors.lua). The lines name the made item ("Use: Teaches you how to craft X.") and, on the line
-- after it, the materials ("Thick Leather (6), Turtle Scale (8), Heavy Silken Thread"); items are found by name among
-- the market's names and ForeverArtisan's materials, and a name not found = no recipe. One made item per craft: the
-- lines do not say more. A recipe nothing teaches (no trainer, no vendor you opened, no pattern on the AH) gets the
-- vendors QuestieDB names for its pattern, friendly to your faction: "not visited yet", no price until you open them

-- item name -> key: the market's names (a plain item ID before a key with a suffix) and ForeverArtisan's materials
local function NameIndex(charRecipes)
    local index = {}
    for key, name in pairs(FM.R().names or {}) do
        if type(name) == "string" and type(key) == "string" then
            local old = index[name]
            if not old or (not string_find(old, "^%d+$") and string_find(key, "^%d+$")) then index[name] = key end
        end
    end
    for _, entry in ipairs(charRecipes) do
        for _, r in pairs(entry.data.recipes) do
            for _, g in ipairs(type(r) == "table" and List(r.reagents) or {}) do
                local name = g.name
                if g.id and type(name) == "string" and not name:find("^item:") and not index[name] then index[name] = tostring(g.id) end
            end
        end
    end
    return index
end

-- The made item's name and the materials ({ name, n }) of a pattern's lines; nil when they do not say
local function PatternLines(lines)
    for i, text in ipairs(lines) do
        local product = type(text) == "string" and not FM.IsSecret(text) and string_match(text, "^Use: Teaches you how to %a+ (.-)%.?$")
        if product then
            product = product:gsub("^an? ", "")
            local mats = lines[i + 1]
            if type(mats) ~= "string" or FM.IsSecret(mats) or mats == "" or string_find(mats, "^Requires ") then return nil end
            local list = {}
            for part in string.gmatch(mats .. ",", "%s*(.-)%s*,") do
                local name, n = string_match(part, "^(.-)%s*%((%d+)%)$")
                if not name then name, n = part, 1 end
                if name == "" then return nil end
                list[#list + 1] = { name = name, n = tonumber(n) }
            end
            return product, list
        end
    end
    return nil
end

-- A recipe from its pattern's lines, shaped like ForeverArtisan's (the same loop takes both); nil when a name is unknown
local function PatternRecipe(lines, index)
    local product, mats = PatternLines(lines)
    local itemKey = product and index[product]
    if not itemKey then return nil end
    local reagents = {}
    for i, m in ipairs(mats) do
        local key = index[m.name]
        if not key then return nil end
        reagents[i] = { id = key, n = m.n, name = m.name }
    end
    return { itemId = itemKey, learned = false, reagents = reagents, makes = 1, fromPattern = true }
end

-- The client's tooltip lines of a pattern item; nil while the client has not loaded it (asked for then, the next pass
-- reads it), and nil for good after three tries (an item QuestieDB has that this game does not: another game version's)
local tooltipTries, tooltipLines = {}, {}
local function TooltipLines(id)
    if tooltipLines[id] then return tooltipLines[id] end -- a pattern's lines do not change
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    if not api or (tooltipTries[id] or 0) >= 3 then return nil end
    local ok, data = pcall(api, id)
    if ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1] then
        local lines = {}
        for i, line in ipairs(data.lines) do lines[i] = type(line) == "table" and line.leftText or "" end
        -- a tooltip of an item still loading has no Teaches line yet: try again
        if PatternLines(lines) then
            tooltipLines[id] = lines
            return lines
        end
    end
    tooltipTries[id] = (tooltipTries[id] or 0) + 1
    FM.AwaitItem(id)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil
end

-- Whether the client's tooltip of a pattern item says you know its recipe now ("Already known", the client's
-- ITEM_SPELL_KNOWN), read live every time (review round 1 of PR 80): a recipe built from its pattern is never learned in
-- ForeverArtisan's sense, and the lines it was built from (Contacts', or the tooltip kept by TooltipLines) may be from
-- before you learned it, so until ForeverArtisan lists it the pattern's own tooltip tells. true: it says so; false:
-- the tooltip is loaded (it has its "Teaches you how to" line) and does not; nil: the client has not loaded the item
-- yet (FRV-208: then no line says either, and until 1.55 that read as "not known"): it is asked for, and the recipes
-- are built again when it arrives (awaitedItems, below); three requests at most per item (an item of another game
-- version never loads). Known(): above ReadContacts
local knownAsked, awaitedItems = {}, {}
local function KnownNow(id)
    local api = C_TooltipInfo and C_TooltipInfo.GetItemByID
    id = tonumber(id)
    if not (api and id) then return false end
    local ok, data = pcall(api, id)
    local lines = {}
    if ok and type(data) == "table" and type(data.lines) == "table" then
        for i, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) == "string" and not FM.IsSecret(text) then
                if string_find(text, Known(), 1, true) then return true end
                lines[i] = text
            else
                lines[i] = ""
            end
        end
    end
    -- loaded: its English "Teaches you how to" line, or in any language the client holds the item's data (FRV-458)
    if PatternLines(lines) or (lines[1] and ItemCached(id)) then return false end
    if (knownAsked[id] or 0) < 3 then
        knownAsked[id] = (knownAsked[id] or 0) + 1
        awaitedItems[id] = true
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    end
    return nil
end

-- Recipes learned this session (NEW_RECIPE_LEARNED: its spell's name -> its recipe ID): a recipe built from its pattern
-- of that name is known at once, whatever the pattern's tooltip says yet (FRV-208)
local learnedNow = {}

-- Recipes your profession window lists as learned that ForeverArtisan does not (FRV-208, after the first in-game test):
-- Forever's window shows only the recipes you know (Blizzard_ProfessionsTemplates, Camelot: SetShowUnlearned(false)),
-- so a recipe built from its pattern is known when the window lists its name, whichever item taught it (the client has
-- two recipes named Turtle Scale Gloves: 10509 from pattern 8385, the one vendors sell, and 439118 from 217271; the
-- tooltip of the one you did not use never says "Already known"). Per character, saved (R.windowRecipes[char] =
-- { [name] = recipeID }), so a /reload keeps them; nil while there is none (create: make the table). key: another
-- character's (FRV-12: its recipes while you are logged in on this one), never made
local function WindowRecipes(create, key)
    local r = FM.realm or (FM.R and FM.R())
    if type(r) ~= "table" then return nil end
    if key then
        local list = type(r.windowRecipes) == "table" and r.windowRecipes[key]
        return type(list) == "table" and list or nil
    end
    if type(r.windowRecipes) ~= "table" then
        if not create then return nil end
        r.windowRecipes = {}
    end
    local me = FM.PlayerName()
    if type(r.windowRecipes[me]) ~= "table" then
        if not create then return nil end
        r.windowRecipes[me] = {}
    end
    return r.windowRecipes[me]
end

-- The recipes of your profession windows that no list has (FRV-638: ForeverArtisan reads neither Skinning's Camp Chair
-- nor Fishing's Fish Bowl nor Herbalism's Incense Candle, and a recipe newer than the lists is in none of them either), per
-- character, saved: R.windowCrafts[char] = { [name] = { id = recipeID, item, makes, line (the profession's skill line),
-- prof (its name), reagents = { "key:n", ... } } }, from the window's schematic when it listed them as learned (ReadWindow).
-- They are learned crafts like any other; what only the client's tables know of a recipe (skill-up bands, its pattern)
-- they go without. key: the character's, nil: the logged-in one's
function FM.WindowCrafts(key)
    local r = FM.realm or (FM.R and FM.R())
    local all = type(r) == "table" and r.windowCrafts
    local list = type(all) == "table" and all[key or FM.PlayerName()]
    return type(list) == "table" and list or nil
end

-- The crafts of a profession the logged-in character has unlearned leave that list, for every character that reads it: the
-- client's profession list names the skill lines it has (GetProfessions, every index it returns; GetProfessionInfo: skill
-- line seventh, as FM.GatherSkill reads them). A craft whose line it once named (listed, saved) and names no longer goes.
-- Nothing goes while the list cannot be read: an error, a value that cannot be read, no profession in it before one was
-- seen this session (a login still loading)
do
    local seen = false
    local function Lines(ok, ...)
        if not ok then return nil end
        local lines, n = {}, 0
        for i = 1, select("#", ...) do
            local index = select(i, ...)
            if FM.IsSecret(index) then return nil end
            if type(index) == "number" then
                local okInfo, _, _, _, _, _, _, line = pcall(GetProfessionInfo, index)
                if not okInfo or FM.IsSecret(line) or type(line) ~= "number" then return nil end
                lines[line], n = true, n + 1
            end
        end
        return lines, n
    end

    function FM.DropWindowCrafts()
        local mine = FM.WindowCrafts()
        if not (mine and GetProfessions and GetProfessionInfo) then return end
        local lines, n = Lines(pcall(GetProfessions))
        if not lines or (n == 0 and not seen) then return end
        seen = true
        for name, w in pairs(mine) do
            if type(w) == "table" and lines[w.line] then
                w.listed = true
            elseif type(w) == "table" and w.listed then
                mine[name] = nil
            end
        end
    end
end

-- The professions Forever Free Market has no recipes of, by their skill line (GetBaseProfessionInfo's professionID):
-- their names as the crafts of their windows show them (another one: the name the window gave)
FM.WINDOW_PROFS = { [182] = { "Herbalism", "Herb" }, [393] = { "Skinning", "Skin" }, [356] = { "Fishing", "Fish" } }

-- Those crafts by skill line, each recipe shaped like ForeverArtisan's: { [line] = { prof = name, recipes = { [name] = r } } }
function FM.WindowCraftLists(key)
    local out = {}
    for name, w in pairs(FM.WindowCrafts(key) or {}) do
        if type(w) == "table" and type(w.item) == "string" and type(w.line) == "number" and type(w.reagents) == "table" then
            local reagents = {}
            for _, text in ipairs(w.reagents) do
                local id, n = string_match(tostring(text), "^(%d+):(%d+)$")
                if id then reagents[#reagents + 1] = { id = id, n = tonumber(n) } end
            end
            local list = out[w.line] or { prof = w.prof, recipes = {} }
            out[w.line] = list
            list.recipes[name] = { id = w.id, itemId = w.item, name = name, makes = w.makes, reagents = reagents, learned = true }
        end
    end
    return out
end

-- Where a pattern drops, in one line (FRV-535; drops: { list, more }, trade/QuestieVendors.lua): "drops from Gilnid (The
-- Deadmines)", "drops from A and B", "drops from A, B and 12 more"; "quest: Costly Menace (Alterac Mountains)" for a
-- quest's reward, both joined by "; or ". A mob with a chance (FRV-799) says it: "drops from Gilnid (The Deadmines, 1 in
-- 25 kills)", "drops from A (1 in 25 kills) and B". bare: the mobs and objects without "drops from" (Picks' reason)
function FM.DropText(drops, bare)
    local mobs, quests = {}, {}
    for _, s in ipairs(drops.list) do
        local into = s.kind == "quest" and quests or mobs
        into[#into + 1] = s
    end
    -- the sources that are only counted are more mobs and objects, unless only quests are listed
    local more = drops.more or 0
    local function Named(s, zone)
        local chance = s.chance and FM.DropChanceText(s.chance)
        local about = zone and chance and (zone .. ", " .. chance) or zone or chance
        return s.name .. (about and (" (" .. about .. ")") or "")
    end
    local function Names(list, others)
        local n = #list + others
        if n == 1 then return Named(list[1], list[1].zone) end
        if n == 2 and list[2] then return Named(list[1]) .. " and " .. Named(list[2]) end
        if not list[2] then return string.format("%s and %d more", Named(list[1]), n - 1) end
        return string.format("%s, %s and %d more", Named(list[1]), Named(list[2]), n - 2)
    end
    local parts = {}
    if mobs[1] then parts[1] = (bare and "" or "drops from ") .. Names(mobs, more) end
    if quests[1] then parts[#parts + 1] = "quest: " .. Names(quests, mobs[1] and 0 or more) end
    return table.concat(parts, "; or ")
end

-- Learn's text of where a way to learn is: its own, or for a pattern that only drops the sources with other players'
-- counts (FRV-799, FM.DropSources; read while the row is drawn, so the setting counts at once)
function FM.RouteWhere(route)
    local sources = route.kind == "drop" and FM.DropSources and FM.DropSources(route)
    if not sources or sources == route.sources then return route.where end
    return FM.DropText(sources)
end

-- A trainer's recipe of a trainer not opened yet (FRV-534) is one of vanilla's spells: under this ID
FM.TRAINER_SPELL_BELOW = 100000

-- The ways to learn a recipe that only QuestieDB knows (e: its entry of FM.QuestiePatterns), without a price: the
-- vendors friendly to your faction of its pattern ("not visited yet"), else the one way "drop" with the mobs, objects and
-- quests its pattern comes from (FRV-535: sources = { list, more }, where = their text; npc, mapID, x and y the first
-- one's, for Track; patterns = its pattern items, for FM.DropSources). The skill and level of the first pattern item the client's data or tooltip knows (else an
-- estimate, FM.EstimateLearnSkill, as for a pattern on the AH: no pick takes an estimate). spell, grayAt: the recipe's
-- spell ID and gray point, product the item it makes, for the estimate
local function UnvisitedRoutes(e, profName, spell, grayAt, product)
    local req, est, key
    for _, id in ipairs(e.ids) do
        req = PatternReq(tostring(id), profName)
        if req then
            key = tostring(id)
            break
        end
    end
    if not req and FM.EstimateLearnSkill then
        req = FM.EstimateLearnSkill(spell, grayAt, product)
        est = req and true or nil
    end
    if not req then return nil end
    local level = key and PatternLevel(key) or nil
    local spec = key and PatternSpec(key) or nil
    local list = {}
    for _, npcId in ipairs(e.vendors) do
        local v = FM.QuestieVendor and FM.QuestieVendor(npcId)
        if v then
            list[#list + 1] = { kind = "vendor", unvisited = true, req = req, est = est or nil, where = v.where, npc = v.npc,
                mapID = v.mapID, x = v.x, y = v.y, zone = v.zone, level = level, spec = spec or nil, pattern = key }
        end
    end
    if not list[1] and e.drops then
        local first = e.drops.list[1]
        list[1] = { kind = "drop", req = req, est = est or nil, sources = e.drops, where = FM.DropText(e.drops),
            npc = first.name, mapID = first.mapID, x = first.x, y = first.y, zone = first.zone, level = level,
            spec = spec or nil, pattern = key, patterns = e.ids }
    end
    return list[1] and list or nil
end

-- ForeverArtisan's own record of a character (FRV-12): ForeverArtisanSettings.account.chars under the same key as its
-- profession entries (name, class, level, faction, trades = { ["first aid"] = skill, ... }); not a documented format,
-- read as defensively as the profession databases. Of two entries (the old realm key and "Name--GUIDPART") the one
-- seen last; nil without one. who: another character (FM.CraftCharacters), nil for the logged-in one
local function AccountChar(who)
    local s = _G.ForeverArtisanSettings
    local chars = type(s) == "table" and type(s.account) == "table" and s.account.chars
    if type(chars) ~= "table" then return nil end
    who = who or { first = FM.PlayerFirstName(), guid = FM.PlayerGUID and FM.PlayerGUID() }
    local best
    for _, e in ipairs(FM.ArtisanEntries({ chars = chars }, who)) do
        if not best or (tonumber(e.seen) or 0) > (tonumber(best.seen) or 0) then best = e end
    end
    return best
end

-- Whether ForeverArtisan's record of a character says it has a profession (its skill in trades, by lower-case name)
local function HasTrade(account, profName)
    local trades = type(account) == "table" and account.trades
    local skill = type(trades) == "table" and tonumber(trades[string.lower(profName)]) or nil
    return skill ~= nil and skill > 0
end

-- The product's price to learn a recipe for the choice between characters (FRV-12): its cheapest way open at the
-- character's skill with a price (a trainer, a vendor); a pattern on the AH is priced later (trade/Calc.lua), so here
-- it counts as no price
local function LearnPrice(craft)
    local best = math.huge
    for _, route in ipairs(craft.learn or {}) do
        if type(route.price) == "number" and route.price < best then best = route.price end
    end
    return best
end

-- Builds FM.sources = { crafts = {...}, byKey, byChar, later, laterByChar, vendors = {key -> {best, offers}}, profs = {...}, multi,
-- unread }.
-- FRV-12: the recipes of every character FM.CraftCharacters names (the logged-in one, and your other characters of
-- this realm and faction while "Count my other characters" is on), each read on its own: its skill and skill cap, its
-- specializations, the recipes its window listed (R.windowRecipes); a craft carries its character (char, charName,
-- charClass, other, charLevel, scanned: when ForeverArtisan last read that character's recipes). One row per product:
-- the logged-in character when it knows the recipe, else another character that knows it (the latest seen first),
-- else the one that can learn it cheapest (the logged-in one at the same price). byChar[key] = that character's own crafts by product (its materials are crafted from its
-- own recipes, trade/Calc.lua). variants[key] = every character's own craft of a product that more than one of them
-- has, in the characters' order, the recipes for a higher skill too (FRV-622: trade/Calc.lua prices each, the character
-- dropdown and the filters choose, trade/Crafters.lua). profs: one entry per character and profession (value: the
-- profession dropdown's, its short name); unread: professions ForeverArtisan knows a character has but whose recipes it never read (the window never opened on it)
function FM.BuildSources()
    local me = FM.PlayerName()
    local chars = FM.CraftCharacters and FM.CraftCharacters() or { { key = me, name = me, current = true } }
    local mySpecs = FM.SettledSpecs()
    local charRecipes, profs, profNames, unread = {}, {}, {}, {}
    for _, c in ipairs(chars) do
        local account = AccountChar(c.who)
        if c.current then FM.DropWindowCrafts() end
        local window = FM.WindowCraftLists(not c.current and c.key or nil) -- the recipes only its windows list (FRV-638)
        -- another character's level as it last saved it, else ForeverArtisan's
        if not c.current and not c.level and account then c.level = tonumber(account.level) end
        for _, prof in ipairs(PROFESSIONS) do
            local data = CharData(_G[prof.db], c.who)
            local trade = HasTrade(account, prof.name)
            -- Mining's recipes from the client's data, with what the character knows (FRV-537, trade/Mining.lua);
            -- another character whose skill ForeverArtisan knows but whose smelts were never saved: not read yet
            if prof.smelts then
                trade = trade or (not c.current and data and (tonumber(data.skill) or 0) > 0) or false
                data = FM.MiningData and FM.MiningData(c, data, WindowRecipes(false, not c.current and c.key or nil),
                    c.current and learnedNow or nil) or nil
            end
            if data and type(data.recipes) == "table" and (data.skill or 0) > 0 then
                profNames[prof.name] = true
                charRecipes[#charRecipes + 1] = { c = c, prof = prof, data = data, window = window[prof.line] }
                window[prof.line] = nil
                profs[#profs + 1] = { name = prof.name, short = prof.short, skill = data.skill, max = data.skillMax,
                    char = c.key, class = c.class, current = c.current or nil, value = prof.short }
            elseif trade then
                unread[#unread + 1] = { char = c.key, class = c.class, current = c.current or nil, prof = prof.name }
            end
        end
        -- a profession no list has recipes of: its window's alone, under no entry of the profession dropdown (there is
        -- nothing to learn or to level there)
        for line, list in pairs(window) do
            local own = FM.WINDOW_PROFS[line]
            local name = own and own[1] or (type(list.prof) == "string" and list.prof) or "?"
            charRecipes[#charRecipes + 1] = { c = c, prof = { name = name, short = own and own[2] or name, line = line },
                data = { recipes = {} }, window = list }
        end
    end
    -- ForeverArtisan's names of the recipe spells (FRV-458): a pattern's recipe is named by them, so it is found under
    -- the name ForeverArtisan keys the recipe by (its recipes' key, in the client's language)
    local artisan = {}
    for _, entry in ipairs(charRecipes) do
        for recipeName, r in pairs(entry.data.recipes) do
            if type(r) == "table" and type(r.id) == "number" and type(recipeName) == "string" and not artisan[r.id] then
                artisan[r.id] = recipeName
            end
        end
    end
    patternCache.artisan = artisan
    local index -- item names to keys (NameIndex), made when a pattern's lines or a vendor's cost are read
    local function KeyOfName(name)
        index = index or NameIndex(charRecipes)
        return index[name]
    end
    local vendors, contactRoutes, opened = ReadContacts(profNames, KeyOfName)
    local routesByChar = {} -- each character's ways to learn (RoutesFor)
    local patterns = PatternKeys()
    -- the patterns vendors sell (FRV-199) or something drops (FRV-535), from QuestieDB: nil while it is read, false
    -- without it. By recipe (FRV-458):
    -- [profession] = { bySpell, byName }, an entry of a spell named as ForeverArtisan names it (read with ByRecipe)
    local qdb = FM.QuestiePatterns and FM.QuestiePatterns() or nil
    local sold = {}
    for profName, list in pairs(type(qdb) == "table" and qdb or {}) do
        local t = { bySpell = {}, byName = {} }
        for rkey, e in pairs(list) do
            local name = rkey
            if type(rkey) == "number" then
                t.bySpell[rkey] = e
                name = RecipeOfSpell(rkey) or e.name
            end
            if name then t.byName[name] = e end
        end
        sold[profName] = t
    end
    local function SoldSpell(e) return e.spell end

    -- the crafting stations of each character (FRV-362): ForeverArtisan lists a station as a recipe of its profession
    -- (FM.IsCampRecipe), learned or not: [char key][name] = { name, key, prof, learned, skill }, learned when its
    -- window or this session's NEW_RECIPE_LEARNED says so too (a learned one wins over another profession's)
    local stationsOf = {}
    for _, entry in ipairs(charRecipes) do
        local c, data = entry.c, entry.data
        local own = stationsOf[c.key] or {}
        stationsOf[c.key] = own
        local windowKnown = WindowRecipes(false, not c.current and c.key or nil) or {}
        for recipeName, r in pairs(data.recipes) do
            if type(r) == "table" and FM.IsCampRecipe(r) then
                local name = type(r.name) == "string" and r.name or recipeName
                local learned = (r.learned or windowKnown[name] or (c.current and learnedNow[name])) and true or false
                if not own[name] or (learned and not own[name].learned) then
                    -- spell: its recipe's, which its Blueprint teaches (FRV-458, BlueprintKey)
                    own[name] = { name = name, key = tostring(r.itemId), prof = entry.prof.name, learned = learned,
                        skill = tonumber(data.skill) or 0, spell = type(r.id) == "number" and r.id or nil }
                end
            end
        end
    end

    -- each character's crafts on their own: [key] = { crafts, byKey, laterList, laterByKey }
    local perChar = {}
    for _, entry in ipairs(charRecipes) do
        local c, prof, data = entry.c, entry.prof, entry.data
        local own = perChar[c.key]
        if not own then
            own = { crafts = {}, byKey = {}, laterList = {}, laterByKey = {} }
            perChar[c.key] = own
        end
        local crafts, byKey, laterList, laterByKey = own.crafts, own.byKey, own.laterList, own.laterByKey
        -- the ways to learn without the patterns a vendor showed this character as "Already known" (FRV-354)
        local first = c.current and FM.PlayerFirstName() or (c.who and c.who.first) or c.name
        routesByChar[c.key] = routesByChar[c.key] or RoutesFor(contactRoutes, first)
        local routes = routesByChar[c.key]
        -- a smelt's trainer names it by its bar, or only the skill is known (FRV-537, trade/Mining.lua)
        if prof.smelts and FM.MiningRoutes then routes = FM.MiningRoutes(routes, data) end
        -- its specializations: the logged-in character's read now, another's as it last saved them (nil: not known yet,
        -- every recipe of a specialization then waits for one, as for a character without one)
        local charSpecs = c.specs
        if c.current then charSpecs = mySpecs end
        -- learned by its profession window's list (another character's as saved while it was logged in)
        local windowKnown = WindowRecipes(false, not c.current and c.key or nil) or {}
        local cap = data.skillMax or data.skill or 0
        -- One row per product: the learned recipe wins over a second way to make it, then a recipe with a way to learn it
        -- over one whose pattern only drops (FRV-535: Essence of Earth has two transmutes), of two learned ones the one
        -- without a recipe cooldown (FRV-556: Smelt Gold over Transmute: Iron to Gold), else the first one stays
        local function Keep(list, by, craft)
            local old = by[craft.key]
            if old then
                if old.learned then
                    if not (craft.learned and FM.RecipeCooldownData and FM.RecipeCooldownData(old.spell)
                        and not FM.RecipeCooldownData(craft.spell)) then return end
                elseif not (craft.learned or (old.drop and not craft.drop)) then
                    return
                end
                for i, other in ipairs(list) do
                    if other == old then table.remove(list, i) break end
                end
            end
            list[#list + 1] = craft
            by[craft.key] = craft
        end
        -- One recipe of a profession: ForeverArtisan's, or one built from its pattern (FRV-199), shaped alike
        local function Consider(recipeName, r)
            local product = type(r) == "table" and r.itemId and tostring(r.itemId)
            -- learned: its list says so, or your profession window or this session's NEW_RECIPE_LEARNED names its spell
            -- (FRV-638: until 1.169 those two counted only for a recipe ForeverArtisan does not list at all)
            local isLearned = product and (r.learned or (type(r.id) == "number"
                and (windowKnown[recipeName] == r.id or (c.current and learnedNow[recipeName] == r.id)))) and true or false
            -- its ways to learn of its name that teach its spell (FRV-458), its pattern on the AH
            local mine = {}
            for _, route in ipairs(product and routes[recipeName] or {}) do
                if SameRecipe(r, route.spell) then mine[#mine + 1] = route end
            end
            local patternKey = product and ByRecipe(patterns, recipeName, r, PatternSpell) or nil
            -- nothing teaches it: the vendors of its pattern QuestieDB names, "not visited yet" (FRV-199), else what
            -- drops its pattern (FRV-535)
            local unvisited = product and not isLearned and not mine[1] and not patternKey and sold[prof.name]
                and ByRecipe(sold[prof.name], recipeName, r, SoldSpell)
            unvisited = unvisited and UnvisitedRoutes(unvisited, prof.name, r.id, r.grayAt, product) or nil
            -- nor a vendor: a trainer's recipe of a trainer you have not opened yet (FRV-534), a vanilla spell (under
            -- FM.TRAINER_SPELL_BELOW) that no pattern item teaches; its skill estimated, no price until you open one.
            -- Forever's own trainer recipes (spells from 1,200,000) cannot be told from leftovers of another game
            -- version: they show once their trainer was opened
            if product and not isLearned and not mine[1] and not patternKey and not unvisited and type(r.id) == "number"
                and r.id < FM.TRAINER_SPELL_BELOW and not PatternTeacher(r.id) then
                local req = FM.EstimateLearnSkill and FM.EstimateLearnSkill(r.id, r.grayAt, product)
                if req then
                    unvisited = { { kind = "trainer", unvisited = true, req = req, est = true, prof = prof.name,
                        where = (string_find(prof.name, "^[AEIOU]") and "an " or "a ") .. prof.name .. " trainer" } }
                end
            end
            -- a recipe of a specialization the character can no longer choose is gone (FRV-110, FRV-536); a learned one
            -- always stays
            local spec = product and not isLearned and SPECS.profs[prof.name]
                and (RecipeSpecOf(r, recipeName, routes, patternKey) or (unvisited and unvisited[1].spec)) or nil
            local specState = spec and SpecState(charSpecs, spec)
            if specState == "lost" then product = nil end
            if product then
                local learned = isLearned
                -- every known way to learn it (learnAll), and those open up to the character's skill cap (learn)
                local learn, learnAll
                if not learned then
                    learn, learnAll = {}, {}
                    for _, route in ipairs(mine) do learnAll[#learnAll + 1] = route end
                    if patternKey then
                        -- the client's data or the tooltip knows the skill; without them, an estimate from where the
                        -- recipe turns yellow and gray (FRV-359: never above the profession's 300)
                        local req = PatternReq(patternKey, prof.name)
                        local est = false
                        if not req and FM.EstimateLearnSkill then
                            req = FM.EstimateLearnSkill(r.id, r.grayAt, product)
                            est = req and true or false
                        end
                        if req then
                            learnAll[#learnAll + 1] = { kind = "ah", key = patternKey, req = req, est = est,
                                level = PatternLevel(patternKey) }
                        end
                    end
                    for _, route in ipairs(unvisited or {}) do learnAll[#learnAll + 1] = route end
                    for _, route in ipairs(learnAll) do
                        if (route.req or 0) <= cap then learn[#learn + 1] = route end
                    end
                end
                local later = not learned and #learn == 0 and #learnAll > 0 -- only at a higher skill
                local drop = learnAll and learnAll[1] and learnAll[1].kind == "drop" or nil -- its pattern only drops
                if learned or #learn > 0 or later then
                    local reagents = {}
                    for _, g in ipairs(List(r.reagents)) do
                        if g.id then
                            local name = g.name
                            if type(name) ~= "string" or name:find("^item:") then name = nil end
                            reagents[#reagents + 1] = { key = tostring(g.id), n = g.n or 1, name = name }
                        end
                    end
                    if #reagents > 0 then
                        -- its tools by name, of them the crafting stations of the character (FRV-362) and the tool
                        -- the client's data names by its items (FRV-522, FM.CraftRequirements)
                        local names = {}
                        for _, tool in ipairs(List(r.tools)) do
                            if type(tool) == "table" and type(tool.name) == "string" then names[#names + 1] = tool.name end
                        end
                        local tools, stations, toolItems, places = FM.CraftRequirements(r.id, names, stationsOf[c.key])
                        -- a use craft's tool is its item (FRV-544)
                        if r.useItem then toolItems = { [names[1]] = { r.useItem } } end
                        local craft = {
                            key = product, recipe = r.name or recipeName, prof = prof.short, profName = prof.name, tools = tools,
                            stations = stations[1] and stations or nil,
                            -- { [tool name] = items } of the tools the client's data names by their items (FRV-522,
                            -- FRV-532), { [tool name] = place } of a spell focus that stands in one place (FRV-532)
                            toolItems = toolItems, focusPlaces = places,
                            makes = (type(r.makes) == "number" and r.makes > 0) and r.makes or 1,
                            -- color and scanSkill: the color the profession window showed and at which skill (FRV-291)
                            learned = learned, color = r.color, scanSkill = r.scanSkill, grayAt = r.grayAt, learn = learn,
                            learnAll = learnAll,
                            spell = type(r.id) == "number" and r.id or nil, -- the recipe ID is its spell ID
                            reagents = reagents, skillNow = data.skill, later = later or nil,
                            made = CraftsSeen(data, recipeName), -- crafts ForeverArtisan counted (trade/Basis.lua)
                            -- the specialization it needs, and specNeed while that choice is open (FRV-110)
                            spec = spec, specNeed = specState == "open" and spec or nil,
                            fromPattern = r.fromPattern, -- built from its pattern's lines (FRV-199)
                            -- made by using this item (FRV-544: a Salt Shaker), never in the profession window; its name
                            useItem = r.useItem and tostring(r.useItem) or nil, useName = r.useItem and names[1] or nil,
                            drop = drop, -- its one way to learn is the kind "drop" (FRV-535)
                            -- a Camping recipe (FRV-454): it makes a crafting station, its Blueprint teaches it
                            camping = FM.IsCampRecipe(r) or nil,
                            -- whose recipe (FRV-12): the character's key, name, class; other = not the logged-in one,
                            -- its level as last saved and when ForeverArtisan read its recipes
                            char = c.key, charName = c.name, charClass = c.class, other = not c.current or nil,
                            charLevel = not c.current and c.level or nil,
                            scanned = not c.current and tonumber(data.scanned) or nil
                        }
                        -- Master Chef (FRV-412): a Cooking craft makes more on average by the rank of the recipe's
                        -- character (FM.CraftYield); makes stays the sure, whole number
                        if prof.name == "Cooking" and FM.MasterChefRank then
                            local chef = FM.MasterChefRank(c.key, c.current)
                            if type(chef) == "number" and chef > 0 then
                                craft.yield, craft.chefRank = FM.MasterChefYield(craft.makes, chef), chef
                            end
                        end
                        if later then
                            -- the Learn tab only: no craft row, no picks
                            Keep(laterList, laterByKey, craft)
                        else
                            Keep(crafts, byKey, craft)
                        end
                    end
                end
            end
        end
        for recipeName, r in pairs(data.recipes) do Consider(recipeName, r) end
        -- the recipes ForeverArtisan does not list (FRV-199): from a vendor you opened, else from a pattern QuestieDB
        -- names; by the client's data of the spell it teaches (FRV-458, DataRecipe), else from its lines (a vendor's
        -- saved ones, the client's tooltip of a QuestieDB one) in English
        local extra = {}
        for recipeName, list in pairs(routes) do
            if not data.recipes[recipeName] then
                for _, route in ipairs(list) do
                    if not extra[recipeName] and route.kind == "vendor" and route.prof == prof.name then
                        extra[recipeName] = route.spell and DataRecipe(route.spell) or nil
                        if not extra[recipeName] and route.lines then
                            KeyOfName("")
                            extra[recipeName] = PatternRecipe(route.lines, index)
                        end
                    end
                end
            end
        end
        for recipeName, e in pairs(sold[prof.name] and sold[prof.name].byName or {}) do
            if not data.recipes[recipeName] and not extra[recipeName] and not routes[recipeName] then
                extra[recipeName] = e.spell and DataRecipe(e.spell) or nil
                for _, id in ipairs(e.ids) do
                    local lines = not extra[recipeName] and TooltipLines(id)
                    if lines then
                        index = index or NameIndex(charRecipes)
                        extra[recipeName] = PatternRecipe(lines, index)
                    end
                end
            end
        end
        for recipeName, r in pairs(extra) do
            -- learned since its lines were read: learned this session, your profession window lists it as learned, or
            -- the live tooltip of any of its pattern items says so, the one a vendor you opened sells and every one
            -- QuestieDB names (review rounds 1 and 2 of PR 80: an item of another game version can teach another
            -- spell, its tooltip then never says it). Another character's: only what its window listed (FRV-12: this
            -- session and the client's tooltips are the logged-in character's)
            local recipeID = (c.current and learnedNow[recipeName]) or windowKnown[recipeName]
            local known = recipeID ~= nil
            if c.current then
                for _, route in ipairs(routes[recipeName] or {}) do
                    if not known and route.pattern and KnownNow(route.pattern) == true then known = true end
                end
                local e = sold[prof.name] and ByRecipe(sold[prof.name], recipeName, r, SoldSpell)
                for _, id in ipairs(not known and e and e.ids or {}) do
                    if not known and KnownNow(id) == true then known = true end
                end
            end
            -- a recipe you know is a learned craft, made from the same lines (FRV-208: until 1.55 it was left out, so
            -- it could never be crafted or picked); one you do not know yet stays a recipe to learn with its vendors
            if known then
                r.learned = true
                -- learned this session or listed by the window: its recipe ID (its spell, for Ctrl+click and the cast
                -- time) is the one you know
                if type(recipeID) == "number" then r.id = recipeID end
            end
            Consider(recipeName, r)
        end
        -- the learned recipes no list has, as their window showed them (FRV-638); one a list has by now stays the list's
        -- (Keep: the learned craft already there wins)
        for recipeName, r in pairs(entry.window and entry.window.recipes or {}) do Consider(recipeName, r) end
        -- the crafts made by using an item (FRV-544), for a character whose skill lets it use the item
        for id, d in pairs(FM.USE_CRAFTS or {}) do
            if d.line == prof.line and (tonumber(data.skill) or 0) >= d.skill then
                local r = UseRecipe(id, d)
                Consider(r.name, r)
            end
        end
    end

    -- one row per product (FRV-12): the characters in their order (the logged-in one first, then the latest seen), a
    -- learned recipe over one to learn, among recipes to learn the cheapest; the first one keeps a tie
    local byKey, byChar = {}, {}
    for _, c in ipairs(chars) do
        local own = perChar[c.key]
        if own then
            byChar[c.key] = own.byKey
            for _, craft in ipairs(own.crafts) do
                local old = byKey[craft.key]
                if not old or (craft.learned and not old.learned)
                    or (not craft.learned and not old.learned and LearnPrice(craft) < LearnPrice(old)) then
                    byKey[craft.key] = craft
                end
            end
        end
    end
    local crafts = {}
    for _, c in ipairs(chars) do
        for _, craft in ipairs(perChar[c.key] and perChar[c.key].crafts or {}) do
            if byKey[craft.key] == craft then crafts[#crafts + 1] = craft end
        end
    end
    -- every character's own craft of a product (FRV-622), where more than one has it
    local variants = {}
    for _, c in ipairs(chars) do
        local own = perChar[c.key]
        for _, list in ipairs(own and { own.crafts, own.laterList } or {}) do
            for _, craft in ipairs(list) do
                -- (a recipe for a higher skill of a product the same character has another recipe of: the first counts)
                if not (craft.later and own.byKey[craft.key]) then
                    local all = variants[craft.key] or {}
                    variants[craft.key] = all
                    all[#all + 1] = craft
                end
            end
        end
    end
    for key, all in pairs(variants) do
        if #all < 2 then variants[key] = nil end
    end
    -- a product one of your characters can already make (or learn now) needs no recipe for later; of the recipes for
    -- later the first character's
    local later, laterSeen, laterByChar = {}, {}, {}
    for _, c in ipairs(chars) do
        -- each character's own recipes for a higher skill, for its Level up route (FRV-539, trade/Leveling.lua)
        laterByChar[c.key] = perChar[c.key] and perChar[c.key].laterList or nil
        for _, craft in ipairs(perChar[c.key] and perChar[c.key].laterList or {}) do
            if not byKey[craft.key] and not laterSeen[craft.key] then
                laterSeen[craft.key] = true
                later[#later + 1] = craft
            end
        end
    end
    -- skillSig: the skills these sources were built with (FRV-291: a skill-up builds them again, below)
    FM.sources = { crafts = crafts, byKey = byKey, byChar = byChar, later = later, laterByChar = laterByChar,
        vendors = vendors, opened = opened, profs = profs, variants = variants,
        unread = unread, me = me, built = FM.Now(), specs = mySpecs, skillSig = FM.SkillSignature() }
    return FM.sources
end

function FM.Sources()
    return FM.sources or FM.BuildSources()
end

-- Why no recipe is known (the empty text of Craft and Learn, FRV-27; FRV-420): "artisan" while none of ForeverArtisan's
-- profession modules of the professions read (PROFESSIONS) is loaded (none of their saved tables exists); nil while one
-- of them has read recipes of this character, or it has Mining (FRV-537: its recipes come from the client's data);
-- "none" while this character has none of them (ForeverArtisan's entries of it and its account record name no skill in
-- them: its professions are ones Forever Free Market has no recipes of); else "window": a profession of them has a skill
-- and no recipe read (ForeverArtisan makes the entry at login, with an empty recipe list until the window is opened),
-- or ForeverArtisan holds no entry of this character yet. Neither of the two while its windows gave crafts of their own
-- (FM.WindowCrafts, FRV-638)
function FM.RecipesMissing()
    local any, entry, known = false, false, false
    local account = AccountChar()
    for _, prof in ipairs(PROFESSIONS) do
        local db = _G[prof.db]
        if type(db) == "table" then any = true end
        local data = CharData(db)
        -- Mining's recipes come from the client's data (FRV-537): a miner has them without any window
        if prof.smelts and FM.MiningData and FM.MiningData({ current = true }, data) then return nil end
        local skill = data and tonumber(data.skill) or 0
        if skill > 0 and type(data.recipes) == "table" and next(data.recipes) ~= nil then return nil end
        if data then entry = true end
        if skill > 0 or HasTrade(account, prof.name) then known = true end
    end
    if not any then return "artisan" end
    if next(FM.WindowCrafts() or {}) ~= nil then return nil end
    if entry and not known then return "none" end
    return "window"
end

-- What Craft, Learn and Picks (a plan without picks, FRV-417) say for each reason of FM.RecipesMissing; the professions
-- named from PROFESSIONS, A to Z (FRV-420)
do
    local names = {}
    for i, prof in ipairs(PROFESSIONS) do names[i] = prof.name end
    table.sort(names)
    local read = table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
    FM.RECIPES_MISSING_TEXT = {
        artisan = "No recipes: none of ForeverArtisan's profession modules is loaded. Install or enable the ForeverArtisan_<Profession> AddOn of each profession you have (for example ForeverArtisan_Tailoring). Forever Free Market reads "
            .. read .. ".",
        window = "No recipes known on this character yet. Forever Free Market reads " .. read
            .. ": open the window of each one you have once, so ForeverArtisan reads its recipes.",
        none = "No recipes: this character has none of the professions Forever Free Market reads (" .. read
            .. "). Open the window of each other profession it has once: what it can craft there counts too.",
    }
end

-- What ForeverArtisan's Trade Contacts and your own merchant readings know (FRV-424: the texts that tell a new player
-- to open trainers and vendors once): { contacts = ForeverArtisan_Contacts is loaded (its saved table exists),
-- trainers = a trainer of the professions read was seen (one of its skills needs one of them, read as ReadContacts
-- reads skillReq: Trade Contacts keep class trainers as kind "trainer" too, review round 1 of PR 174), vendors = a
-- vendor's goods were seen (Trade Contacts, or R.vendorSeen) }
function FM.VisitsKnown()
    local db = _G.ForeverArtisanContactsDB
    local entries = type(db) == "table" and db.entries
    local trainers, vendors = false, false
    for _, entry in pairs(type(entries) == "table" and entries or {}) do
        if type(entry) == "table" then
            if entry.kind == "trainer" and not trainers then
                for _, skill in ipairs(List(entry.skills)) do
                    -- in the client's language too (FRV-433)
                    local prof = type(skill) == "table" and string_match(tostring(skill.skillReq or ""), "^(.-)%s+%d+$")
                    if prof and ProfessionOf(prof) then
                        trainers = true
                        break
                    end
                end
            elseif entry.kind == "vendor" then
                vendors = true
            end
            if trainers and vendors then break end
        end
    end
    if not vendors then
        local r = FM.R()
        vendors = (r and type(r.vendorSeen) == "table" and next(r.vendorSeen) ~= nil) and true or false
    end
    return { contacts = type(db) == "table", trainers = trainers, vendors = vendors }
end

---------------------------------------------------------------- your skill changed (FRV-291)
-- The skill-up colors of Craft, Learn and Picks are at your skill now (trade/SkillUp.lua), and a craft carries the skill
-- ForeverArtisan held when the sources were built (craft.skillNow). ForeverArtisan keeps its skill live on the same
-- events, so after a skill-up (SKILL_LINES_CHANGED, CHAT_MSG_SKILL; SkillInfoDocumentation, ChatInfoDocumentation) and a
-- moment for it to write, a skill that differs from the one the sources were built with builds them again in an
-- automatic pass: the rows, their colors and tooltips follow, a held plan stays held (as after a recipe learned). While
-- you level by crafting, at most one such pass every SKILL_GAP seconds
local SKILL_SETTLE, SKILL_GAP = 1, 10
local skillPending, skillPassAt = false, nil

-- The skill ForeverArtisan holds in each profession, in one text; Mining's as the client tells it (FRV-537); last how many
-- crafts only your windows list, fewer once a profession of theirs is unlearned (FRV-638)
function FM.SkillSignature()
    local parts = {}
    for i, prof in ipairs(PROFESSIONS) do
        local data = CharData(_G[prof.db])
        if prof.smelts and FM.MiningRead then
            local live = FM.MiningRead()
            if type(live) == "table" then data = live elseif live == false then data = nil end
        end
        parts[i] = tostring(data and tonumber(data.skill) or 0)
    end
    FM.DropWindowCrafts()
    local own = 0
    for _ in pairs(FM.WindowCrafts() or {}) do own = own + 1 end
    parts[#parts + 1] = tostring(own)
    return table.concat(parts, ",")
end

local function SkillChanged()
    if skillPending then return end
    skillPending = true
    local wait, now = SKILL_SETTLE, GetTime()
    if skillPassAt and now - skillPassAt < SKILL_GAP then wait = math.max(wait, SKILL_GAP - (now - skillPassAt)) end
    C_Timer.After(wait, function()
        skillPending = false
        local built = FM.sources
        -- not built yet: the first pass reads the skill
        if not (built and built.skillSig) then return end
        local ok, sig = pcall(FM.SkillSignature)
        if not ok or sig == built.skillSig then return end
        skillPassAt = GetTime()
        FM.sources = nil
        if FM.DataMoved then FM.DataMoved("skill") end
    end)
end
FM.On("SKILL_LINES_CHANGED", SkillChanged)
FM.On("CHAT_MSG_SKILL", SkillChanged)

---------------------------------------------------------------- your recipes changed (FRV-208)
-- A pass that computes everything builds the sources again (trade/Calc.lua; one whose rows still stand only plans anew,
-- FRV-565), so learning a recipe needs such a pass, which FM.recipesVersion brings (FM.RowsSignature): a recipe
-- learned (NEW_RECIPE_LEARNED), a profession window after which ForeverArtisan lists more learned recipes than before
-- (it reads the window: its lists in memory are what FM.BuildSources reads) or that lists a learned recipe
-- ForeverArtisan does not (ReadWindow, kept in WindowRecipes), and a pattern item a "known" check waited for, when its
-- tooltip says you know it (KnownNow), are such a change of the data a second later (FM.DataMoved, FRV-673: a
-- plan follows with its trigger ticked; after such an item a pass that keeps the plan, since you learned nothing).
-- FM.recipesVersion counts them: Refresh's tooltip says a recipe changed since the plan (ui/table/PicksRow.lua), as for
-- your bags (FRV-63, FRV-98)
FM.recipesVersion = 0
local RECIPES_SETTLE = 1
local recipesPending = false
local learnedSig -- ForeverArtisan's learned recipes as counted at the last look

-- How many recipes ForeverArtisan holds as learned, per profession, in one text
local function LearnedSignature()
    local parts = {}
    for i, prof in ipairs(PROFESSIONS) do
        local data = CharData(_G[prof.db])
        local n = 0
        for _, r in pairs(data and type(data.recipes) == "table" and data.recipes or {}) do
            if type(r) == "table" and r.learned then n = n + 1 end
        end
        -- Mining: the smelts the client says you know (FRV-537)
        local live = prof.smelts and FM.MiningRead and FM.MiningRead()
        if type(live) == "table" then n = #live.known end
        parts[i] = n
    end
    return table.concat(parts, ",")
end

-- The open profession window's learned recipes that ForeverArtisan does not list as learned, kept in WindowRecipes;
-- true when one is new. A name keeps the first recipe ID seen (two learned recipes of one name must not swap it on
-- every read). Never someone else's list: a linked profession, a guild's, an NPC crafting for you (the window then
-- shows their recipes)
local NOT_YOURS = { "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }
local function ReadWindow()
    local T = C_TradeSkillUI
    if not (T and T.GetFilteredRecipeIDs and T.GetRecipeInfo) then return false end
    for _, f in ipairs(NOT_YOURS) do
        if T[f] then
            local ok, theirs = pcall(T[f])
            if not ok or FM.IsSecret(theirs) or theirs then return false end
        end
    end
    local ok, ids = pcall(T.GetFilteredRecipeIDs)
    if not ok or type(ids) ~= "table" then return false end
    local listed = {} -- learned in ForeverArtisan's lists: no second record
    local entries = {} -- every recipe of those lists, learned or not (FRV-638)
    for _, prof in ipairs(PROFESSIONS) do
        local data = CharData(_G[prof.db])
        for name, r in pairs(data and type(data.recipes) == "table" and data.recipes or {}) do
            if type(r) == "table" then entries[name] = r end
            if type(r) == "table" and r.learned then listed[name] = true end
        end
    end
    -- the profession of the window, for the recipes in none of the lists
    local line, profName
    if T.GetBaseProfessionInfo then
        local okProf, info = pcall(T.GetBaseProfessionInfo)
        info = okProf and type(info) == "table" and not FM.IsSecret(info.professionID) and info or {}
        line = type(info.professionID) == "number" and info.professionID > 0 and info.professionID or nil
        profName = type(info.professionName) == "string" and not FM.IsSecret(info.professionName) and info.professionName or nil
    end
    local kept, added = nil, false
    local cooled = {} -- the learned recipes with a cooldown (FRV-520): their cooldowns read below
    for _, id in ipairs(ids) do
        if type(id) == "number" and not FM.IsSecret(id) then
            local okInfo, info = pcall(T.GetRecipeInfo, id)
            local learned = okInfo and type(info) == "table" and not FM.IsSecret(info.learned) and info.learned == true
            if learned and FM.RecipeCooldownData and FM.RecipeCooldownData(id) then cooled[#cooled + 1] = id end
            local name = learned and info.name
            if type(name) == "string" and not FM.IsSecret(name) and name ~= "" and not listed[name] then
                kept = kept or WindowRecipes(true)
                if kept[name] == nil then
                    kept[name] = id
                    added = true
                end
                -- in no list of recipes at all (Mining's are the client's data): what it makes of what, as the window
                -- has it (FRV-638)
                local inList = entries[name] and SameRecipe(entries[name], id) or (FM.MINING_RECIPES and FM.MINING_RECIPES[id])
                local old = FM.WindowCrafts()
                local s = line and not inList and not (old and old[name]) and FM.RecipeSchematic and FM.RecipeSchematic(id)
                if s then
                    local reagents = {}
                    for i, g in ipairs(s.reagents) do reagents[i] = g.key .. ":" .. g.n end
                    local r, me = FM.R(), FM.PlayerName()
                    r.windowCrafts = type(r.windowCrafts) == "table" and r.windowCrafts or {}
                    r.windowCrafts[me] = type(r.windowCrafts[me]) == "table" and r.windowCrafts[me] or {}
                    r.windowCrafts[me][name] = { id = id, item = s.key, makes = s.least, line = line, prof = profName, reagents = reagents }
                    added = true
                end
            end
        end
    end
    -- when each cooldown of the character's ends (FRV-520, trade/Cooldowns.lua): the window answers for its own recipes
    if cooled[1] and FM.CooldownWindowRead then
        local okRead, err = pcall(FM.CooldownWindowRead, cooled)
        if not okRead and geterrorhandler then geterrorhandler()(err) end
    end
    return added
end

-- force: a change for sure (a recipe learned); else only when an awaited item says you know its recipe, when
-- ForeverArtisan's count moved or the profession window (window: one of its events came) lists a recipe learned that was
-- not kept yet
local recipesForce, recipesWindow = false, false
local arrivedItems = {} -- the awaited items that came since the last look
local function RecipesChangedSoon(force, window)
    if force then recipesForce = true end
    if window then recipesWindow = true end
    if recipesPending then return end
    recipesPending = true
    C_Timer.After(RECIPES_SETTLE, function()
        local forced, readWindow = recipesForce, recipesWindow
        recipesPending, recipesForce, recipesWindow = false, false, false
        local ok, sig = pcall(LearnedSignature)
        local changed = ok and learnedSig ~= nil and sig ~= learnedSig
        if ok then learnedSig = sig end
        if readWindow then
            local okWindow, added = pcall(ReadWindow)
            if okWindow and added then changed = true end
        end
        -- an item that says nothing new changes no row; before the session's first numbers none does: they read it
        local arrived = false
        for id in pairs(arrivedItems) do arrived = KnownNow(id) == true or arrived end
        arrivedItems = {}
        if arrived then FM.sources = nil end
        if arrived and type(FM.trade) ~= "table" then arrived = false end
        if not (forced or changed or arrived) then return end
        FM.recipesVersion = FM.recipesVersion + 1
        FM.sources = nil
        if FM.PicksLearned then FM.PicksLearned() end -- a pick to learn whose recipe you know now is completed (FRV-626)
        if FM.DataMoved then FM.DataMoved("recipes", not (forced or changed)) end
        -- no trigger ticked for it: no pass comes, the open table says what waits for Refresh (FM.TabWaits)
        if not FM.AutoTrigger("recipes") and FM.RefreshTable then FM.RefreshTable() end
    end)
end

-- the name of a recipe just learned is its spell's (C_Spell.GetSpellName, nil when the spell is not found)
FM.On("NEW_RECIPE_LEARNED", function(recipeID)
    if type(recipeID) == "number" and not FM.IsSecret(recipeID) and C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, recipeID)
        if ok and type(name) == "string" and not FM.IsSecret(name) then learnedNow[name] = recipeID end
    end
    RecipesChangedSoon(true)
end)
-- the window's list can fill a moment after it opens (its update event reads it again); read once more a little later
local WINDOW_AGAIN = 3
local function WindowShown()
    RecipesChangedSoon(false, true)
    C_Timer.After(WINDOW_AGAIN, function() RecipesChangedSoon(false, true) end)
end
FM.On("TRADE_SKILL_SHOW", WindowShown)
FM.On("TRADE_SKILL_LIST_UPDATE", function() RecipesChangedSoon(false, true) end)
-- Forever's profession window does not send the trade skill events every time (ForeverArtisan reads it as it shows for
-- the same reason): its OnShow too, hooked once Blizzard_Professions has loaded it
local windowHooked = false
local function HookWindow()
    local frame = not windowHooked and _G.ProfessionsFrame
    if type(frame) == "table" and frame.HookScript then
        windowHooked = true
        frame:HookScript("OnShow", WindowShown)
    end
end
FM.On("ADDON_LOADED", HookWindow)
-- an item the client does not have (success false: another game version's) is not asked for again
local function ItemArrived(itemID, success)
    if type(itemID) ~= "number" or FM.IsSecret(itemID) or not awaitedItems[itemID] then return end
    awaitedItems[itemID] = nil
    if success == false then
        knownAsked[itemID] = math.huge
        return
    end
    arrivedItems[itemID] = true
    RecipesChangedSoon(false)
end
FM.On("GET_ITEM_INFO_RECEIVED", ItemArrived)
FM.On("ITEM_DATA_LOAD_RESULT", ItemArrived)
FM.On("PLAYER_LOGIN", function()
    local ok, sig = pcall(LearnedSignature)
    if ok then learnedSig = sig end
    HookWindow()
end)

-- Cheapest vendor price per unit of an item: (unit, offer) or nil. Material costs leave out offers
-- with limited stock (allowLimited false): those cannot supply a batch of crafts. ForeverArtisan's Trade Contacts
-- first (they know the place); where they have no such offer, what a merchant was seen selling it for without limit
-- (FRV-48, R.vendorSeen). One that was sold out at your visit is no price (FRV-714)
function FM.VendorUnit(key, allowLimited)
    local v = FM.Sources().vendors[key]
    local offer = v and (allowLimited ~= false and not FM.SoldOut(v.best) and v.best or v.unlimited)
    if offer then return offer.unit, offer end
    local seen = SeenOffer(key)
    if seen then return seen.unit, seen end
    return nil
end

-- Whether vendors sell an item, for the flip rule (FRV-233: what a vendor supplies is a vendor flip, never an AH flip):
--   "unlimited", unit   a vendor sells it without a stock limit: ForeverArtisan's Trade Contacts, a merchant you saw
--                       selling it (R.vendorSeen), or a vendor QuestieDB names that nobody opened yet (no unit then:
--                       "not visited yet" has no price, and QuestieDB does not say whether its stock is limited)
--   "limited", unit     every offer known has limited stock: unit is the cheapest of them, sold out at your visit or not
--   nil                 no vendor is known to sell it
function FM.VendorSold(key)
    local v = FM.Sources().vendors[key]
    if v and v.unlimited then return "unlimited", v.unlimited.unit end
    local seen = SeenOffer(key)
    if seen then return "unlimited", seen.unit end
    if v and v.best then
        local unit = v.best.unit
        for _, offer in ipairs(v.offers or {}) do unit = math.min(unit, offer.unit) end
        return "limited", unit
    end
    if FM.QuestieSells and FM.QuestieSells(key) then return "unlimited" end
    return nil
end

-- Seconds one craft takes: the recipe spell's cast time plus a short gap before the next cast of "Create All";
-- nil while the spell isn't known
local CRAFT_GAP = 0.5
local castSeconds = {}
function FM.CraftSeconds(craft)
    local spell = craft and craft.spell
    if not spell then return nil end
    local seconds = castSeconds[spell]
    if seconds then return seconds end
    local api = C_Spell and C_Spell.GetSpellInfo
    if not api then return nil end
    local ok, info = pcall(api, spell)
    local ms = ok and type(info) == "table" and info.castTime
    if type(ms) ~= "number" or FM.IsSecret(ms) or ms < 0 then return nil end
    seconds = ms / 1000 + CRAFT_GAP
    castSeconds[spell] = seconds
    return seconds
end

-- Items you excluded from the market table and the picks (right-click a row, /ffm exclude): food you
-- eat yourself, things you keep. Account wide
function FM.IsExcluded(key)
    local excluded = FM.GetSettings().excluded
    return type(excluded) == "table" and excluded[key] and true or false
end

function FM.SetExcluded(key, on)
    local s = FM.GetSettings()
    if type(s.excluded) ~= "table" then s.excluded = {} end
    s.excluded[key] = on and true or nil
end

-- Favorite items (right-click a row): their own tab in the market table. Account wide.
function FM.IsFavorite(key)
    local favorites = FM.GetSettings().favorites
    return type(favorites) == "table" and favorites[key] and true or false
end

function FM.SetFavorite(key, on)
    local s = FM.GetSettings()
    if type(s.favorites) ~= "table" then s.favorites = {} end
    s.favorites[key] = on and true or nil
end

-- The vendor offer of an item that has a place on the map (the cheapest one; one sold out at your visit only when every
-- other is too, FRV-714), or nil
function FM.VendorWithPlace(key)
    local v = FM.Sources().vendors[key]
    if not v then return nil end
    local best
    for _, offer in ipairs(v.offers or {}) do
        if offer.mapID and offer.x and offer.y then
            local out, bestOut = FM.SoldOut(offer), FM.SoldOut(best)
            if not best or (bestOut and not out) or (bestOut == out and offer.unit < best.unit) then best = offer end
        end
    end
    return best
end

-- fn(row) for the rows of an item's recipe that a character can still learn (the Learn rows; a recipe one character
-- knows and another can learn is in none of them, FRV-622: the Craft rows' other characters too)
function FM.EachLearnRow(key, fn)
    for _, list in ipairs({ FM.trade and FM.trade.learn or {}, FM.trade and FM.trade.crafts or {} }) do
        FM.EachCrafterRow(list, function(row)
            if row.key == key and row.learned == false and row.craft then fn(row) end
        end)
    end
end

-- Where Track leads for an item: the vendor a step or tooltip names, the nearest one to you (FRV-650, FM.VendorFor), when
-- vendors you opened sell it (own: the row's own offer, a Vendor flip's or a vendor pick's: none dearer than it, and
-- itself with a limited stock); else the row's own or the cheapest one with a known place; else, for a recipe you can
-- still learn, the cheapest trainer or recipe vendor with a known place that teaches it, or the first mob or object that
-- drops its pattern (FRV-535; with other players' counts the likeliest, FRV-799).
-- Returns the place ({ npc, mapID, x, y, where }) and "buy", "learn" or "drop", or nil.
function FM.TrackTarget(key, own)
    if type(own) ~= "table" then own = nil end
    local v = FM.Sources().vendors[key]
    if own or v and v.unlimited then
        local near = FM.VendorFor(key, own, nil, own and own.unit)
        local place = near and near.place
        if place and place.mapID and place.x and place.y then return place, "buy" end
    end
    if own and own.mapID and own.x and own.y then return own, "buy" end
    local offer = FM.VendorWithPlace(key)
    if offer then return offer, "buy" end
    local best, bestPrice
    FM.EachLearnRow(key, function(row)
        for _, way in ipairs(row.craft.learnAll or row.craft.learn or {}) do
            local route = way.kind == "drop" and FM.DropSpot and FM.DropSpot(way) or way
            if route.mapID and route.x and route.y then
                -- a way without a price (one paid in Merchant's Favor, FRV-533) comes after the priced ones
                local price = FM.LearnRoutePrice and FM.LearnRoutePrice(row, route) or route.price or math.huge
                if not best or price < bestPrice then best, bestPrice = route, price end
            end
        end
    end)
    if best then return best, best.kind == "drop" and "drop" or "learn" end
    return nil
end

-- True when a recipe you can still learn is sold as a pattern on the AH. The row menu says so where
-- Track would be, because a pattern on the AH has no NPC to send a TomTom arrow to.
function FM.RecipeOnAH(key)
    local found = false
    FM.EachLearnRow(key, function(row)
        for _, route in ipairs(row.craft.learnAll or row.craft.learn or {}) do
            if route.kind == "ah" then found = true end
        end
    end)
    return found
end

-- Track: a TomTom arrow to that place (its place in chat without TomTom); own = the row's vendor offer
function FM.TrackVendor(key, own)
    local place, why = FM.TrackTarget(key, own)
    if not place then
        FM.PrintError("Failed to track " .. FM.GetName(key) .. ": no vendor or trainer with a known place sells or teaches it.")
        return
    end
    local who = place.npc or (why == "learn" and "the trainer" or "the vendor")
    local what = why == "learn" and ("learn " .. FM.GetName(key)) or why == "drop" and ("drops the recipe of " .. FM.GetName(key))
        or FM.GetName(key)
    -- a drop's own text names every source: the place of this one (FRV-535)
    local where = why == "drop" and string.format("%s (%.1f, %.1f)", place.zone or "?", place.x, place.y) or place.where
    local tomtom = _G.TomTom
    if tomtom and tomtom.AddWaypoint then
        local ok = pcall(tomtom.AddWaypoint, tomtom, place.mapID, place.x / 100, place.y / 100,
            { title = who .. ": " .. what, persistent = false })
        if ok then
            FM.Print("TomTom arrow to " .. who .. " (" .. what .. "):", where)
            return
        end
    end
    FM.Print(who .. " (" .. what .. "):", where)
end

function FM.ExcludedCount()
    local n = 0
    local excluded = FM.GetSettings().excluded
    if type(excluded) == "table" then
        for _ in pairs(excluded) do n = n + 1 end
    end
    return n
end

-- Weapons and armor (item classes 2 and 4): the items that can come with a random suffix
function FM.IsGear(key)
    local id = tonumber(key)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (id and instant) then return false end
    local ok, _, _, _, _, _, classID = pcall(instant, id)
    return ok and (classID == 2 or classID == 4) or false
end

-- Gear not checked for random suffixes yet (items[key].v: 1 = variants, 0 = checked, none)
function FM.SuffixUnknown(key)
    local item = FM.R().items[key]
    if item and item.v ~= nil then return false end
    return FM.IsGear(key)
end

-- Lowest price an auction can have. Stacking goods trade as commodities and copper prices are fine;
-- single items (gear, tools like the Blacksmith Hammer) need at least 1s: the server drops cheaper posts
-- without a word and the AH waits for an answer that never comes ("Creating 0/15"). Seen in the data:
-- no auction of a non-stacking item is ever under 1s. p (parsed listings) helps while item info loads.
local MIN_ITEM_PRICE = 100
local stackCache = {}

-- Whether an item stacks, i.e. trades as a commodity (true), or sells per auction (false); nil while its item info
-- is not loaded and no listing (p = parsed listings) holds more than one unit
function FM.ItemStacks(key, p)
    local stack = stackCache[key]
    if stack == nil then
        local id = tonumber(key)
        if id and C_Item and C_Item.GetItemMaxStackSizeByID then
            local ok, n = pcall(C_Item.GetItemMaxStackSizeByID, id)
            if ok and type(n) == "number" and not FM.IsSecret(n) then stack = n end
        end
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if stack == nil and id and getInfo then
            local ok, _, _, _, _, _, _, _, n = pcall(getInfo, id)
            if ok and type(n) == "number" then stack = n end
        end
        if stack ~= nil then stackCache[key] = stack end
    end
    if stack == nil then return (p and p.stacked) and true or nil end
    return stack > 1
end

function FM.MinListPrice(key, p)
    local stacks = FM.ItemStacks(key, p)
    -- not loaded yet and no stack listed: the safe floor, which counts for an item listed about as low
    if stacks == nil and not (p and p.ladder and p.ladder[1] and p.ladder[1][1] > 2 * MIN_ITEM_PRICE) then
        FM.AwaitItem(FM.ItemIDFromKey and FM.ItemIDFromKey(key) or key)
    end
    return stacks and 1 or MIN_ITEM_PRICE
end

---------------------------------------------------------------- what you own
-- C_Item.GetItemCount counts what you wear too, and soulbound items can't go to the AH. So bags are read
-- slot by slot (not bound = sellable). The bank (FRV-98): while it is open, its slots as read on every item move;
-- closed, GetItemCount with - without the bank when the client counts the bank then (some item of the last reading
-- shows in it: whether it does on Forever is not verified in game, so it is asked, never assumed), else that last
-- reading (this session's, or R.bank as saved when the bank last closed; its contents change only while it is
-- open); with no reading at all, or one without any item, GetItemCount. Sellable units of the bank: the reading's, else the item's bind type
-- (bind on pickup, quest = unsellable). Without the container API (old clients) GetItemCount is all there is.

local bagIndex          -- [itemID] = { all = units in bags, free = units not bound }
local bankIndex = {}    -- [itemID] = { all, free } from the last time the bank was open

-- One slot: its item ID, units, whether it is bound and its item link (FRV-206: the gear you own)
local function ContainerSlot(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" then return info.itemID, info.stackCount or 1, info.isBound, info.hyperlink end
        return nil
    end
    if GetContainerItemInfo then
        local ok, _, count, _, _, _, _, link, _, _, id, bound = pcall(GetContainerItemInfo, bag, slot)
        if ok and id then return id, count or 1, bound, link end
    end
    return nil
end

local function SlotCount(bag)
    local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not f then return 0 end
    local ok, n = pcall(f, bag)
    return (ok and type(n) == "number") and n or 0
end

local function HasContainerAPI()
    return (C_Container and C_Container.GetContainerItemInfo) or GetContainerItemInfo
end

-- The gear of the containers as "key/variant" -> true (FRV-206): weapons and armor (FM.IsGear), each with the variant
-- of its link (FM.GearVariant: its suffix); gear = the set to fill, isGear = the answers per item ID so far
local function AddGear(gear, isGear, id, link)
    if FM.IsSecret(id) or type(id) ~= "number" then return end
    local yes = isGear[id]
    if yes == nil then
        yes = FM.IsGear(id)
        isGear[id] = yes
    end
    if not yes or FM.IsSecret(link) or type(link) ~= "string" then return end
    gear[id .. "/" .. FM.GearVariant(link)] = true
end

-- [itemID] = { all, free } of the containers; with gear (a table) their gear goes into it too (AddGear)
local function Scan(bags, gear)
    local index = {}
    local isGear = gear and {}
    for _, bag in ipairs(bags) do
        for slot = 1, SlotCount(bag) do
            local id, count, bound, link = ContainerSlot(bag, slot)
            if id then
                local e = index[id]
                if not e then
                    e = { all = 0, free = 0 }
                    index[id] = e
                end
                e.all = e.all + count
                if not bound then e.free = e.free + count end
                if gear then AddGear(gear, isGear, id, link) end
            end
        end
    end
    return index
end

local function BagIDs()
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    local list = {}
    for bag = 0, last do list[#list + 1] = bag end
    return list
end

-- Every slot of your bags that holds an item, in bag order (FRV-50, the Sell tab posts from them):
-- { bag, slot, id, count, bound, link }; empty without the container API
function FM.BagSlots()
    local out = {}
    if not HasContainerAPI() then return out end
    for _, bag in ipairs(BagIDs()) do
        for slot = 1, SlotCount(bag) do
            local id, count, bound, link = ContainerSlot(bag, slot)
            if id then out[#out + 1] = { bag = bag, slot = slot, id = id, count = count, bound = bound, link = link } end
        end
    end
    return out
end

-- Bank containers: Forever uses retail's bank tabs (Enum.BagIndex.CharacterBankTab_1..9 = 6..14; -1 is the
-- keyring there), older clients the bank container -1 plus bank bags
local function BankIDs()
    local list, seen = {}, {}
    local function add(id)
        if id and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    local index = Enum and Enum.BagIndex
    if index and index.CharacterBankTab_1 then
        for i = 1, 9 do add(index["CharacterBankTab_" .. i]) end
    else
        add(BANK_CONTAINER or -1)
        local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
        for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do add(bag) end
    end
    return list
end

-- fresh: read the bags again even when a reading of them is cached (scan/Characters.lua at login, FRV-73)
local function BagIndex(fresh)
    if fresh or not bagIndex then bagIndex = Scan(BagIDs()) end
    return bagIndex
end
FM.BagIndex = BagIndex -- [itemID] = { all, free } of your bags (trade/Cost.lua measures deposits of them)
FM.ScanContainers = Scan -- [itemID] = { all, free } of the given containers (scan/Characters.lua: the account bank)

local bankOpen = false
local bankScanned = false
local apiBank -- whether GetItemCount counts the closed bank: nil = not asked since the last change
local bankGear, bankGearAt -- the bank's gear as read this session ("key/variant" -> true, a new table at each read)
local function ScanBank()
    if bankOpen then
        local gear = {}
        bankIndex = Scan(BankIDs(), gear)
        bankScanned = true
        bankGear, bankGearAt = gear, FM.Now()
    end
end
-- [itemID] = { all, free } of the bank, and whether it was scanned this session (scan/Worth.lua keeps it)
FM.BankIndex = function() return bankIndex, bankScanned end

---------------------------------------------------------------- the gear you own (FRV-206, the Upgrades tab)
-- Saved as "t|key/variant,key/variant,..." (t = FM.Stamp, the variant FM.GearVariant's, "" for a plain item): the
-- character's bank in R.gearBank[char], written as the bank closes from its last reading while open, like R.bank
-- (scan/Worth.lua); the account bank in R.accountGear (scan/Characters.lua, at each read while the bank is open). The
-- bags are read live and need nothing saved.

-- "key/variant" -> true as one string, sorted (the same reading gives the same text)
function FM.EncodeGear(gear)
    local list = {}
    for entry in pairs(gear or {}) do list[#list + 1] = entry end
    table.sort(list)
    return table.concat(list, ",")
end

-- A saved reading -> { { key, variant }, ... } and its time; nil for none or one that does not parse
function FM.DecodeGear(text)
    if type(text) ~= "string" then return nil end
    local stamp, body = text:match("^([0-9a-z]*)|(.*)$")
    local at = stamp and FM.Unstamp(stamp)
    if not at then return nil end
    local list = {}
    for key, variant in body:gmatch("(%d+)/([%d:]*)") do list[#list + 1] = { key = key, variant = variant } end
    return list, at
end

-- The gear in your bags now: "key/variant" -> true, the same table until a bag changes. A read that finds no item at
-- all may come before the bags loaded (FRV-73): it is read again next time
local bagGear
local NO_GEAR = {} -- the answer while the bags read empty (the same table, so the Upgrades rows stay; never written)
function FM.BagGear()
    if bagGear then return bagGear end
    local gear = {}
    if next(Scan(BagIDs(), gear)) == nil then return NO_GEAR end
    bagGear = gear
    return gear
end

-- A saved reading as "key/variant" -> true, parsed once per text: the same table while the text stays (kind: "bank"
-- or "account", the newest text of each is kept)
local decoded = {}
local function SavedGear(kind, text)
    local d = decoded[kind]
    if not d or d.text ~= text then
        local list, at = FM.DecodeGear(text)
        d = { text = text, at = at }
        if list then
            d.gear = {}
            for _, e in ipairs(list) do d.gear[e.key .. "/" .. e.variant] = true end
        end
        decoded[kind] = d
    end
    return d.gear, d.at
end

-- The gear in your bank: "key/variant" -> true, when it was read and whether the bank is open now (live while it is
-- open, else this session's last reading, else the saved one); nil without any reading
function FM.BankGear()
    if bankGear then return bankGear, bankGearAt, bankOpen end
    local r = FM.realm or (FM.R and FM.R())
    local gear, at = SavedGear("bank", r and type(r.gearBank) == "table" and r.gearBank[FM.PlayerName()] or nil)
    return gear, at, false
end

-- The gear in the account bank as last read (scan/Characters.lua) and when; nil without a reading
function FM.AccountGear()
    local r = FM.realm or (FM.R and FM.R())
    return SavedGear("account", r and r.accountGear or nil)
end

local function GetCount(id, bank)
    if not (C_Item and C_Item.GetItemCount) then return 0 end
    local ok, n = pcall(C_Item.GetItemCount, id, bank)
    return (ok and type(n) == "number" and not FM.IsSecret(n)) and n or 0
end

-- This character's bank as saved when it last closed (R.bank, scan/Worth.lua: "t|id:all:free,..."), parsed once
-- per saved text: [itemID] = { all, free }, and when it was read
local savedText, savedBank, savedAt
local function SavedBank()
    local r = FM.realm or (FM.R and FM.R())
    local text = r and type(r.bank) == "table" and r.bank[FM.PlayerName()] or nil
    if text ~= savedText then
        savedText, savedBank, savedAt = text, nil, nil
        if type(text) == "string" then
            local stamp, body = text:match("^([^|]*)|(.*)$")
            savedBank, savedAt = {}, FM.Unstamp(stamp)
            for id, all, free in (body or ""):gmatch("([^:,]+):([^:,]+):([^:,]+)") do
                local i, a, f = FM.Dec(id), FM.Dec(all), FM.Dec(free)
                if i and a then savedBank[i] = { all = a, free = f or 0 } end
            end
        end
    end
    return savedBank, savedAt
end

-- The last reading of your bank: this session's scan (live while it is open), else the saved one; nil without any
local function BankReading()
    if bankScanned then return bankIndex, bankOpen and "open" or "session" end
    local saved = SavedBank()
    if saved then return saved, "saved" end
    return nil
end

-- Whether GetItemCount counts your bank while it is closed: some item of the last reading shows in its bank part
-- (asked again after every bag or bank change). An empty reading has nothing to ask with and may be a read before the
-- bank's containers loaded (FRV-73 saw that for bags): the client's count then, which is 0 for a bank that is empty
-- or that the client cannot see
local function ApiSeesBank()
    if apiBank == nil then
        apiBank = false
        local any = false
        local reading = BankReading()
        for id, e in pairs(reading or {}) do
            if (e.all or 0) > 0 then
                any = true
                if GetCount(id, true) - GetCount(id, false) > 0 then
                    apiBank = true
                    break
                end
            end
        end
        if not any then apiBank = true end
    end
    return apiBank
end

-- How the bank part of your stock is counted right now (/ffm item says it): "open" (the bank is open: its slots),
-- "client" (closed: the client's count), "session" / "saved" (closed: the last reading, the client does not count
-- the bank), "none" (no reading: the client's count); with the time of a saved reading
function FM.BankCountSource()
    if bankOpen and bankScanned then return "open" end
    local reading, how = BankReading()
    if not reading then return "none" end
    if ApiSeesBank() then return "client" end
    return how, how == "saved" and select(2, SavedBank()) or nil
end

FM.On("BAG_UPDATE_DELAYED", function()
    bagIndex = nil
    bagGear = nil
    apiBank = nil
    ScanBank()
end)
FM.On("BANKFRAME_OPENED", function()
    bankOpen = true
    apiBank = nil
    ScanBank()
end)
FM.On("BANKFRAME_CLOSED", function()
    bankOpen = false
    apiBank = nil
    -- the bank's gear as last read while it was open (never a reading as it closes: its containers may be gone)
    if bankGear then
        local r = FM.R()
        if type(r.gearBank) ~= "table" then r.gearBank = {} end
        r.gearBank[FM.PlayerName()] = FM.Stamp(bankGearAt) .. "|" .. FM.EncodeGear(bankGear)
    end
end)
FM.On("PLAYERBANKSLOTS_CHANGED", function()
    apiBank = nil
    ScanBank()
end)

-- Bind on pickup (1) and quest items (4) never go to the AH
local function NeverSellable(id)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return false end
    local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(getInfo, id)
    return ok and (bindType == 1 or bindType == 4) or false
end

-- Bind on pickup and quest items never go to the AH, so they get no AH price either
function FM.NeverSellable(key)
    local id = FM.ItemIDFromKey(key)
    return (id and NeverSellable(id)) or false
end

-- Units you own: usable (bags + bank, not what you wear), sellable (of those, not soulbound), sellable in bags, all in
-- bags (Picks says where its materials come from, FRV-90)
function FM.Owned(key)
    local id = FM.ItemIDFromKey(key)
    if not id then return 0, 0, 0, 0 end
    if not HasContainerAPI() then
        local total = GetCount(id, true)
        local bags = GetCount(id, false)
        if NeverSellable(id) then return total, 0, 0, bags end
        return total, total, bags, bags
    end
    local b = BagIndex()[id]
    local bagAll, bagFree = b and b.all or 0, b and b.free or 0
    local reading = BankReading()
    local seen = reading and reading[id]
    local bankAll, bankFree
    if reading and ((bankOpen and bankScanned) or not ApiSeesBank()) then
        -- the bank open (its slots now), or closed while the client does not count it: the last reading
        bankAll, bankFree = seen and seen.all or 0, seen and seen.free or 0
    else
        bankAll = math.max(0, GetCount(id, true) - GetCount(id, false))
        if seen and seen.all == bankAll then
            bankFree = seen.free
        else
            bankFree = NeverSellable(id) and 0 or bankAll
        end
    end
    return bagAll + bankAll, bagFree + bankFree, bagFree, bagAll
end

-- The units of every item in your bags and bank, by item key (the bank as read this session, else as last seen):
-- what your pools are set against (trade/Pool.lua, FRV-88)
function FM.StockUnits()
    local units = {}
    local function add(index)
        for id, e in pairs(index or {}) do
            local key = tostring(id)
            units[key] = (units[key] or 0) + (e.all or 0)
        end
    end
    add(BagIndex())
    -- bags that read empty: their containers are not loaded (FRV-73); nothing is told then
    if next(units) == nil then return units end
    add((BankReading()))
    return units
end

---------------------------------------------------------------- your mail (FRV-309)
-- What waits in your mail is yours to a Picks plan, as your bags and bank are: the logged-in character's mailbox as
-- last seen (scan/Worth.lua reads it at every MAIL_INBOX_UPDATE; cash on delivery mail is not yours until paid and
-- never counts) plus its AH purchases after that look (the purchase log, trade/Cost.lua: they wait in the mail;
-- without any reading the purchases since login, as scan/Worth.lua counts them) and what your other characters mailed
-- to it (R.sent, FRV-907: until 1.224 those units were in nobody's stock until the mailbox was opened, and a plan made
-- before bought them again). A mail taken out leaves the reading
-- at the MAIL_INBOX_UPDATE that comes with it while its units enter your bags, so no unit counts in both; a purchase
-- counts once, on its way, until a look finds it in the mailbox.
local MAIL_LIFE = 30 * 86400 -- a purchase older than a mail's life is no longer on its way
local mailMemo -- the last read and what it was read from

-- { [item ID] = { units in the mailbox reading, units bought or mailed to you since it } }, read again when one changes
local function MailIndex()
    local r = FM.R()
    local char = FM.PlayerName()
    local text = type(r.mailbox) == "table" and r.mailbox[char] or nil
    if type(text) ~= "string" then text = nil end
    local buys = type(r.buys) == "table" and r.buys or nil
    local n = buys and #buys or 0
    local last = buys and buys[n] or nil
    local lateText = type(r.mailboxLate) == "table" and r.mailboxLate[char] or nil
    local sent = type(r.sent) == "table" and type(r.sent[char]) == "table" and r.sent[char] or nil
    local sentN = sent and #sent or 0
    local m = mailMemo
    if m and m.r == r and m.char == char and m.text == text and m.lateText == lateText and m.n == n and m.last == last
        and m.sent == sent and m.sentN == sentN
        and m.readAt == FM.mailboxReadAt and m.loginAt == FM.loginAt then
        return m.units
    end
    local units = {}
    local function add(id, slot, count)
        local u = units[id]
        if not u then
            u = { 0, 0 }
            units[id] = u
        end
        u[slot] = u[slot] + count
    end
    local since
    if text then
        local stamp, _, list = text:match("^(%w*)|(%w*)|(.*)$")
        since = FM.Unstamp(stamp)
        for entry in (list or ""):gmatch("[^,]+") do
            local id, count = entry:match("^(%w+):(%w+)$")
            id, count = FM.Dec(id), FM.Dec(count)
            if id and count and count > 0 then add(id, 1, count) end
        end
        -- the second the reading was made, not only its minute
        local second, late = tostring(lateText or ""):match("^(%w+)|(.*)$")
        local exact = FM.mailboxReadAt or second and FM.Dec(second)
        if since and type(exact) == "number" and exact >= since and exact < since + 60 then since = exact end
        -- and what was bought before it whose mail it does not hold yet (scan/Worth.lua, FRV-739)
        for at, id, count in (late or ""):gmatch("(%w+):(%w+):(%w+)") do
            at, id, count = FM.Dec(at), FM.Dec(id), FM.Dec(count)
            if at and id and count and since and at <= since and FM.Now() - at <= MAIL_LIFE then add(id, 2, count) end
        end
    end
    local now = FM.Now()
    -- a look at the whole mailbox ends these lines (scan/Worth.lua SaveMailbox): one that is left came after it. After a
    -- look that showed only a part of the mail, those of before it may be in the reading: they do not count twice
    local part = text and not (type(r.mailboxFull) == "table" and r.mailboxFull[char])
    for _, line in ipairs(sent or {}) do
        local stamp, items = line:match("^(%w+)|(.*)$")
        local t = FM.Unstamp(stamp)
        if t and now - t < MAIL_LIFE and not (part and since and t <= since) then
            for id, count in items:gmatch("(%w+):(%w+)") do
                id, count = FM.Dec(id), FM.Dec(count)
                if id and count and count > 0 then add(id, 2, count) end
            end
        end
    end
    since = since or FM.loginAt
    if type(since) == "number" and buys then
        -- newest last: the walk ends at the first purchase made before the look
        for i = n, 1, -1 do
            local t, key, qty, who = buys[i]:match("^(%d+),([^,]+),(%d+),%d+,?([^,]*)$")
            t, qty = tonumber(t), tonumber(qty)
            if not t or t <= since or now - t > MAIL_LIFE then break end
            local id = FM.ItemIDFromKey(key)
            -- a line without a character is its writer's (FM.BuyOwner, FRV-230)
            who = FM.BuyOwner(r, t, who)
            if id and qty and qty > 0 and (who == char or who == "") then add(id, 2, qty) end
        end
    end
    -- whether these are all (FM.StockKnown): the last look showed every mail, or no look and no purchase before the login
    local whole = true
    if text then
        whole = type(r.mailboxFull) == "table" and r.mailboxFull[char] ~= nil
    else
        for i = n, 1, -1 do
            local t, who = tonumber(buys[i]:match("^(%d+),")), buys[i]:match("^%d+,[^,]+,%d+,%d+,?([^,]*)$")
            if not t or FM.Now() - t > MAIL_LIFE then break end
            who = who and FM.BuyOwner(r, t, who)
            if t <= (tonumber(since) or 0) and (who == char or who == "") then
                whole = false
                break
            end
        end
    end
    mailMemo = { r = r, char = char, text = text, lateText = lateText, n = n, last = last, sent = sent, sentN = sentN, readAt = FM.mailboxReadAt,
        loginAt = FM.loginAt, units = units, whole = whole }
    return units
end

-- Units of an item waiting in your mail (FRV-309): all (the mailbox as last seen, the AH purchases since and the mail your
-- other characters sent), the
-- sellable ones (bind on pickup and quest items never go to the AH) and of all, the ones the mailbox reading showed
function FM.InMail(key)
    local id = FM.ItemIDFromKey(key)
    if not id then return 0, 0, 0 end
    local ok, units = pcall(MailIndex)
    local u = ok and units[id]
    if not u then return 0, 0, 0 end
    local all = u[1] + u[2]
    return all, NeverSellable(id) and 0 or all, u[1]
end

-- Whether FM.Owned and FM.InMail count all this character has (FRV-739): not right after a login, as its bags are not
-- loaded and read empty (FRV-73); not while the inbox held more mail than it showed at the last look, nor, when nobody ever
-- looked, with purchases of before this login
function FM.StockKnown()
    if HasContainerAPI() and next(BagIndex()) == nil then return false end
    MailIndex()
    return mailMemo == nil or mailMemo.whole
end

-- The tables FM.Owned and FM.InMail read your bags, bank and mail from: a new one each time their units may have
-- changed, never one written into, so a work over several frames (a plan, FRV-570) sees by them whether to look again
function FM.StockTables()
    return BagIndex(), (BankReading()), MailIndex()
end

-- The mail's units in one text, "id:units" in ID order: a look into the mailbox or a purchase on its way changes what
-- a plan holds (FRV-309)
local function MailSignature()
    local units = MailIndex()
    local ids = {}
    for id in pairs(units) do ids[#ids + 1] = id end
    table.sort(ids)
    local parts = {}
    for i, id in ipairs(ids) do parts[i] = id .. ":" .. (units[id][1] + units[id][2]) end
    return table.concat(parts, ",")
end

---------------------------------------------------------------- changes of what you hold (FRV-98)
-- FM.stockVersion counts the changes of your bags and bank (what FM.Owned reads) and of your mail (FM.InMail,
-- FRV-309): STOCK_SETTLE seconds after the last BAG_UPDATE_DELAYED, bank slot change or MAIL_INBOX_UPDATE, their
-- units are compared with the last look, and a change counts once (moving items within your bags does not; a
-- purchase on its way counts at the next look); in combat the look waits for its end. The plan stores the version
-- it was made with (trade/Calc.lua), and Refresh's tooltip says your bags, bank or mail changed. FM.stockBase: the
-- version of the session's first look (nil before it).
-- A change counts for the plan (its trigger, FRV-721) only when the units of an item the numbers read changed, over the bags, the bank
-- and the mail together (FRV-673: loot, food and arrows start none, nor does a mail taken out).
local STOCK_SETTLE = 2
FM.stockVersion = 0
local stockSig    -- the units of the last look
local stockMailSig -- the mail's units at the last look (FRV-309)
local stockWait = 0 -- counts the events: only the check of the last one runs

-- Your bags' and bank's units in one text: "id:all:free" per item in ID order, bags then bank
local function StockSignature()
    local parts = {}
    local function add(index, mark)
        local ids = {}
        for id in pairs(index or {}) do ids[#ids + 1] = id end
        table.sort(ids)
        parts[#parts + 1] = mark
        for _, id in ipairs(ids) do
            local e = index[id]
            parts[#parts + 1] = id .. ":" .. (e.all or 0) .. ":" .. (e.free or 0)
        end
    end
    add(BagIndex(), "b")
    add(BankReading(), "k")
    return table.concat(parts, ",")
end

local heldUnits -- item ID -> your units in bags, bank and mail together at the last look

local function HeldUnits()
    local bags = BagIndex()
    if next(bags) == nil then return nil end -- not loaded yet
    local units = {}
    for _, index in ipairs({ bags, (BankReading()) or {} }) do
        for id, e in pairs(index) do units[id] = (units[id] or 0) + (e.all or 0) end
    end
    for id, u in pairs(MailIndex()) do units[id] = (units[id] or 0) + u[1] + u[2] end
    return units
end

-- Your units by item ID as they are now, nil while the bags are not loaded: which came or left between two passes (FRV-769)
function FM.UnitsHeld()
    local ok, units = pcall(HeldUnits)
    return ok and units or nil
end

-- The items whose units the numbers shown read: what your recipes make and need, the resells, the flips and the picks
local readsOf, reads
local function StockReads()
    local trade = FM.trade
    if type(trade) ~= "table" then return {} end
    if readsOf == trade and reads then return reads end
    readsOf, reads = trade, {}
    for _, list in ipairs({ trade.crafts or {}, trade.learn or {}, trade.vendor or {}, trade.flips or {}, trade.picks or {} }) do
        for _, row in ipairs(list) do
            reads[row.key or ""] = true
            for _, g in ipairs(type(row.craft) == "table" and row.craft.reagents or {}) do reads[g.key] = true end
            for _, b in ipairs(type(row.buys) == "table" and row.buys or {}) do reads[b.key or ""] = true end
            for _, s in ipairs(type(row.stations) == "table" and row.stations or {}) do reads[s.key or ""] = true end -- FRV-740
        end
    end
    return reads
end

-- Whether units of an item the numbers read came or left since the last look
local function ReadUnitsMoved()
    local ok, now = pcall(HeldUnits)
    if not ok or not now then return false end
    local before = heldUnits
    heldUnits = now
    if not before then return false end -- the session's first look
    local keys = StockReads()
    for _, pair in ipairs({ { now, before }, { before, now } }) do
        for id, n in pairs(pair[1]) do
            if n ~= (pair[2][id] or 0) and keys[tostring(id)] then return true end
        end
    end
    return false
end

-- An AH purchase is on its way: the look that finds it in your mail tells nothing new (trade/Cost.lua, FM.LogPurchase)
function FM.StockBought(key, qty)
    local id = FM.ItemIDFromKey(key)
    if heldUnits and id then heldUnits[id] = (heldUnits[id] or 0) + qty end
end

-- The settled look: a change counts, and the open table shows the plan's progress
function FM.CheckStock()
    local ok, sig = pcall(StockSignature)
    if not ok then return false end
    local gold = FM.goldMoved
    FM.goldMoved = nil
    local unitsMoved = ReadUnitsMoved()
    -- your mail (FRV-309): a change of it alone moves the plan, never your pools (they follow your bags and bank)
    local mailOk, mailSig = pcall(MailSignature)
    local mailMoved = mailOk and mailSig ~= stockMailSig
    -- at the mailbox (or just after it) a change is your mail's (FRV-721): what you take out counted before and moves no
    -- unit, but makes a new plan where you ticked that trigger
    local atMail = FM.MailOpen ~= nil and FM.MailOpen()
    if FM.DataMoved and (unitsMoved or atMail and mailMoved and stockMailSig ~= nil and FM.AutoTrigger("mail")) then
        FM.DataMoved(atMail and "mail" or "stock")
    elseif FM.DataMoved and gold and FM.AutoTrigger("stock") then
        -- gold alone (FRV-769): the plan has more or less to spend; where the trigger is not ticked nothing waits for it
        FM.DataMoved("stock")
    end
    local first = stockSig == nil
    if mailOk then stockMailSig = mailSig end
    if sig == stockSig then
        -- no unit came or left: a bag event at the mailbox explains no later rise (trade/Pool.lua)
        if FM.PoolSettled then FM.PoolSettled() end
        if not mailMoved then return false end
    else
        stockSig = sig
        -- your pools follow what you hold (FRV-88, trade/Pool.lua): what came in, at what it cost; what left
        if FM.PoolUpdate then
            local done, err = pcall(FM.PoolUpdate)
            if not done and geterrorhandler then geterrorhandler()(err) end
        end
        -- a vendor resell whose amount you set counts the units you bought of it (FRV-188, trade/picks/Progress.lua)
        if FM.SetPicksStock then
            local done, err = pcall(FM.SetPicksStock)
            if not done and geterrorhandler then geterrorhandler()(err) end
        end
    end
    FM.stockVersion = FM.stockVersion + 1
    if first then
        -- the session's first look finds what was there: a plan shown before it saw no change of it (FRV-633)
        FM.stockBase = FM.stockVersion
        if FM.trade and FM.trade.pickStock == FM.stockVersion - 1 then FM.trade.pickStock = FM.stockVersion end
    end
    if not first and FM.SnipeFollowStock then
        -- the sniper buys again what is gone of a pick's units (FRV-739, trade/Calc.lua)
        local done, err = pcall(FM.SnipeFollowStock)
        if not done and geterrorhandler then geterrorhandler()(err) end
    end
    if FM.trade and not FM.trade.empty and FM.TableAnyShown() and FM.RefreshTable then
        -- the plan stays, its craft picks' Make and make step show what you crafted since (FRV-104)
        FM.RefreshTable()
    end
    return true
end

-- In combat every arrow, reagent or potion used changes your bags: the look waits for the end of the fight, which
-- counts as one change (else a Hunter's Auto Shot would start a pass every shot or two)
local stockAfterCombat = false
local function StockMoved()
    stockWait = stockWait + 1
    local mine = stockWait
    C_Timer.After(STOCK_SETTLE, function()
        if mine ~= stockWait then return end -- a later event waits for its own
        if InCombatLockdown and InCombatLockdown() then
            stockAfterCombat = true
            return
        end
        FM.CheckStock()
    end)
end
FM.On("BAG_UPDATE_DELAYED", StockMoved)
-- Gold that came or left by a vendor sale, a repair, a quest reward, loot, a trade (scan/Ledger.lua): looked at with your bags
-- (FM.goldMoved: since their last look)
function FM.GoldMoved()
    FM.goldMoved = true
    StockMoved()
end
FM.On("PLAYERBANKSLOTS_CHANGED", StockMoved)
-- a look into the mailbox (FRV-309): scan/Worth.lua saves it 1 s after the event, the look comes after that
FM.On("MAIL_INBOX_UPDATE", StockMoved)
FM.On("PLAYER_REGEN_ENABLED", function()
    if not stockAfterCombat then return end
    stockAfterCombat = false
    StockMoved()
end)
