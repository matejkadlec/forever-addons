local _, FM = ...

-- Specializations: which one a recipe needs, which ones your characters have
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local string_match = string.match

local EscapePattern, List, PatternSpell = TS.EscapePattern, TS.List, TS.PatternSpell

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
-- FM.RecipeSpec) and names (SpecSpellName) share the table: the one file's main chunk was near Lua 5.1's 200 locals
-- until FRV-1070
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
        FM.ForgetSources()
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

-- Handed on to the files after this one
TS.SPECS, TS.SpecOfLine, TS.SpecOfLines, TS.SpecState = SPECS, SpecOfLine, SpecOfLines, SpecState
