local _, ns = ...

-- What ForeverSpecBars reads from the client: the talent specs with their talents, the spells the player knows, the
-- macros, the action slots and the cursor. Every answer passes the secret value check, and what the client does not
-- tell comes back as nil or false, never as a guess. ForeverSpecBars.lua takes the functions from ns.Client. Game
-- functions are called as globals at call time, never kept in upvalues.

local ipairs = ipairs
local pcall = pcall
local type = type
local math_min = math.min
local math_floor = math.floor
local string_lower = string.lower

local Client = {}
ns.Client = Client

-- The macro indices: the account's first, the character's after them (Constants.MacroConsts when the client has it)
local ACCOUNT_MACROS = 120
local CHARACTER_MACROS = 30

-- True if the client hides this value from addons (WoW: Forever secret values)
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end
ns.IsSecret = IsSecret

-- A string that is not secret, else nil
local function Str(value)
    if IsSecret(value) or type(value) ~= "string" then
        return nil
    end
    return value
end

-- A number that is not secret, else nil
local function Num(value)
    if IsSecret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

-- The first result of a client function, or nil when it fails, is missing or answers with a secret value
local function Call(func, ...)
    if type(func) ~= "function" then
        return nil
    end
    local ok, result = pcall(func, ...)
    if not ok or IsSecret(result) then
        return nil
    end
    return result
end

--------------------------------------------------------------------------------
-- What the client tells: talent specs, spells, macros, action slots
--------------------------------------------------------------------------------

-- The active talent spec (1 or 2), nil when the client does not tell
local function ActiveGroup()
    local group = Num(Call(C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup))
    return ns.ValidGroup(group) and group or nil
end

-- How many talent specs the character has (1 without dual spec), 0 when the client does not tell
local function GroupCount()
    local count = Num(Call(GetNumSpecGroups))
    if not count or count < 0 then
        return 0
    end
    return math_min(math_floor(count), ns.MAX_GROUPS)
end

-- True once the spell book has spells: before that no name resolves, and every spell would look unknown
local function SpellBookLoaded()
    local book = C_SpellBook
    local lines = book and Num(Call(book.GetNumSpellBookSkillLines))
    if not lines then
        return false
    end
    for index = 1, lines do
        local info = Call(book.GetSpellBookSkillLineInfo, index)
        local items = type(info) == "table" and Num(info.numSpellBookItems)
        if items and items > 0 then
            return true
        end
    end
    return false
end

-- True when the player knows the spell of an ID
local function IDKnown(id)
    id = Num(id)
    if not id or id <= 0 or not C_SpellBook then
        return false
    end
    return Call(C_SpellBook.IsSpellKnown, id) == true
end

-- True when the player knows a spell, the spell it replaces or the one that replaces it
local function SpellKnown(id)
    id = Num(id)
    if not id or id <= 0 then
        return false
    end
    if IDKnown(id) then
        return true
    end
    return IDKnown(Call(C_SpellBook and C_SpellBook.FindBaseSpellByID, id))
        or IDKnown(Call(C_Spell and C_Spell.GetOverrideSpell, id))
end

-- The spell a name as written in a macro means now, nil for none
local function SpellID(text)
    return Num(Call(C_Spell and C_Spell.GetSpellIDForSpellIdentifier, text))
end

-- The name of a spell by its ID, nil when the client does not tell
local function SpellName(id)
    id = Num(id)
    if not id or id <= 0 then
        return nil
    end
    return Str(Call(C_Spell and C_Spell.GetSpellName, id))
end

-- The talents bought in a talent spec, read the way the game's talent window reads the spec's tab: the lower case
-- names of their spells as a set, how many, the spec's config ID and whether it shares its action bars.
-- Nil when the client does not tell
local function TalentNames(group)
    local traits = C_Traits
    if not (traits and C_SpecializationInfo) then
        return nil
    end
    local configID = Num(Call(C_SpecializationInfo.GetCombatConfigIDForSpecGroup, group))
    local config = configID and Call(traits.GetConfigInfo, configID)
    if type(config) ~= "table" or type(config.treeIDs) ~= "table" then
        return nil
    end
    local names, count = {}, 0
    for _, treeID in ipairs(config.treeIDs) do
        local nodes = Num(treeID) and Call(traits.GetTreeNodes, treeID)
        for _, nodeID in ipairs(type(nodes) == "table" and nodes or {}) do
            local node = Num(nodeID) and Call(traits.GetNodeInfo, configID, nodeID)
            if type(node) == "table" and ((Num(node.ranksPurchased) or 0) > 0 or (Num(node.activeRank) or 0) > 0) then
                -- the talent's entry: the chosen one, else the node's only one
                local entryID = type(node.activeEntry) == "table" and Num(node.activeEntry.entryID)
                if not entryID and type(node.entryIDs) == "table" and #node.entryIDs == 1 then
                    entryID = Num(node.entryIDs[1])
                end
                local entry = entryID and Call(traits.GetEntryInfo, configID, entryID)
                local definitionID = type(entry) == "table" and Num(entry.definitionID)
                local definition = definitionID and Call(traits.GetDefinitionInfo, definitionID)
                local name = type(definition) == "table" and SpellName(definition.spellID)
                if name and not names[string_lower(name)] then
                    names[string_lower(name)] = true
                    count = count + 1
                end
            end
        end
    end
    return names, count, configID, config.usesSharedActionBars
end

-- Every macro of the account and the character as { index, name, body }; nil when the client does not tell them all
local function ReadMacros()
    if type(GetNumMacros) ~= "function" or type(GetMacroInfo) ~= "function" then
        return nil
    end
    local numAccount, numCharacter = GetNumMacros()
    numAccount, numCharacter = Num(numAccount), Num(numCharacter)
    if not (numAccount and numCharacter) then
        return nil
    end
    local consts = Constants and Constants.MacroConsts
    local accountSlots = (consts and Num(consts.MAX_ACCOUNT_MACROS)) or ACCOUNT_MACROS
    local characterSlots = (consts and Num(consts.MAX_CHARACTER_MACROS)) or CHARACTER_MACROS
    local macros = {}
    local function Read(first, count)
        for index = first, first + count - 1 do
            local name, _, body = GetMacroInfo(index)
            if IsSecret(name) or IsSecret(body) then
                return false
            end
            if type(name) == "string" then
                macros[#macros + 1] = { index = index, name = name, body = type(body) == "string" and body or "" }
            end
        end
        return true
    end
    if not Read(1, math_min(numAccount, accountSlots))
        or not Read(accountSlots + 1, math_min(numCharacter, characterSlots)) then
        return nil
    end
    return macros
end

-- What an action slot holds: nil when it is empty, false when the client does not tell, else
-- { type, id, subType, text, texture }. Only slots of the whitelist are ever asked
local function ReadSlot(slot)
    if not ns.ValidSlot(slot) or not (C_ActionBar and C_ActionBar.HasAction) or type(GetActionInfo) ~= "function" then
        return false
    end
    -- a slot the client refuses (its calls need a valid action slot) reads as not told
    local hasTold, has = pcall(C_ActionBar.HasAction, slot)
    local infoTold, actionType, id, subType = pcall(GetActionInfo, slot)
    if not hasTold or not infoTold or IsSecret(has) or IsSecret(actionType) or IsSecret(id) or IsSecret(subType) then
        return false
    end
    if actionType == nil then
        -- empty only when both calls say so
        if has then
            return false
        end
        return nil
    end
    local texture = Call(C_ActionBar.GetActionTexture, slot)
    return {
        type = actionType,
        id = id,
        subType = subType,
        text = Str(Call(C_ActionBar.GetActionText, slot)),
        texture = texture
    }
end

-- What the cursor holds: its kind ("macro", "item", ...; "secret" when hidden) and its ID, nil for an empty cursor
local function CursorKind()
    if type(GetCursorInfo) ~= "function" then
        return nil
    end
    local kind, id = GetCursorInfo()
    if IsSecret(kind) then
        return "secret"
    end
    return kind, Num(id)
end

-- The macros a macro slot can mean, and whether that is a guess: those of the name the slot shows; when the slot
-- shows no name, the macro at the index the slot gives (a guess: only the cursor proves it, see TakeOff)
local function SlotMacros(slot, macros)
    if slot.text and slot.text ~= "" then
        return ns.Candidates(macros, slot.text), false
    end
    local index = Num(slot.id)
    if index and slot.subType ~= "spell" and slot.subType ~= "item" then
        for _, macro in ipairs(macros) do
            if macro.index == index then
                return { macro }, true
            end
        end
    end
    return {}, false
end

-- The spell the client says a macro's slot shows now, as a spell of Core.lua with its ID; nil for none
local function SlotSpell(slot)
    if slot.subType ~= "spell" then
        return nil
    end
    local name = SpellName(slot.id)
    if not name then
        return nil
    end
    return { name = string_lower(name), token = name, id = slot.id }
end

Client.Str = Str
Client.Num = Num
Client.Call = Call
Client.ActiveGroup = ActiveGroup
Client.GroupCount = GroupCount
Client.SpellBookLoaded = SpellBookLoaded
Client.SpellKnown = SpellKnown
Client.SpellID = SpellID
Client.SpellName = SpellName
Client.TalentNames = TalentNames
Client.ReadMacros = ReadMacros
Client.ReadSlot = ReadSlot
Client.CursorKind = CursorKind
Client.SlotMacros = SlotMacros
Client.SlotSpell = SlotSpell
