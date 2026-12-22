local addonName, ns = ...

-- ForeverSpecBars: after a dual spec swap the macros of the other spec's spells stay on the action bars, where
-- they show a question mark and do nothing. A run (after a swap, at login, /fsb run) takes each such macro off its
-- slot and remembers it for the talent spec it belongs to; when that spec is active again, the macro goes back to
-- its slot (FRV-931). A macro goes only when none of its spells is known now and one of them is known in another
-- talent spec (Core.lua: ns.Verdict), so macros without a spell and macros of spells not learned yet are never
-- touched. Nothing changes in combat, while the cursor holds something, or before the game has told the spells.
-- This file holds the messages, the saved data, what it reads from the client (talent specs, spells, macros, action
-- slots), a run and its steps, /fsb debug's log, the events and the slash commands. Game functions are called as
-- globals at call time, never kept in upvalues.

local L = ns.L
local COLOR = ns.COLOR

local print = print
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local select = select
local math_min = math.min
local math_floor = math.floor
local string_format = string.format
local string_lower = string.lower
local table_concat = table.concat
local table_sort = table.sort

local ADDON_PREFIX = "FSB"
local ADDON_FULL_NAME = "ForeverSpecBars"
local ADDON_DISPLAY_NAME = "Forever Spec Bars"
local SLASH_COMMAND = "/fsb"
-- Times a run that cannot start yet (the cursor holds something, the spells or macros are not told) is tried again
local MAX_TRIES = 10
-- The macro indices: the account's first, the character's after them (Constants.MacroConsts when the client has it)
local ACCOUNT_MACROS = 120
local CHARACTER_MACROS = 30
-- The events /fsb debug writes down; the first five also mark the bars as not settled yet
local SETTLE_EVENTS = { "ACTIONBAR_SLOT_CHANGED", "SPELLS_CHANGED", "UPDATE_MACROS", "PLAYER_TALENT_UPDATE",
    "TRAIT_CONFIG_UPDATED" }
local LOG_EVENTS = { "ACTIVE_TALENT_GROUP_CHANGED", "ACTIVE_COMBAT_CONFIG_CHANGED", "SPELL_PUSHED_TO_ACTIONBAR",
    "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }

ns.ADDON_PREFIX = ADDON_PREFIX
ns.ADDON_FULL_NAME = ADDON_FULL_NAME
ns.ADDON_DISPLAY_NAME = ADDON_DISPLAY_NAME
ns.SLASH_COMMAND = SLASH_COMMAND

--------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------

-- Format general messages with prefix and optional value
local function FormatMessage(prefix, msg, value)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, prefix)
    if value then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, value)
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
local function FormatErrorMessage(prefix, msg)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %s%s %s|r", COLOR.ORANGE, prefix, COLOR.RED, L.FAILED_TO, msg)
end

ns.FormatMessage = FormatMessage
ns.FormatErrorMessage = FormatErrorMessage

-- Print a message with the AddOn prefix
function ns.Print(msg, value)
    print(FormatMessage(ADDON_PREFIX, msg, value))
end

-- Print an error message with the AddOn prefix
function ns.PrintError(msg)
    print(FormatErrorMessage(ADDON_PREFIX, msg))
end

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

-- "secret", "nil" or the value as text (the debug log)
local function ShowValue(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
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

-- Read the AddOn version from the .toc file
local function GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end
ns.GetVersion = GetVersion

-- Seconds on the most exact clock the client has (the settle wait, the debug log)
local function Now()
    local clock = GetTimePreciseSec or GetTime
    return clock()
end

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

-- The account's settings (ForeverSpecBarsSettings) and the character's data (ForeverSpecBarsDB), set at load
local db, char

-- Fill in and clean up the saved data (it can hold anything after an edit)
local function InitializeSavedData()
    if type(ForeverSpecBarsSettings) ~= "table" then
        ForeverSpecBarsSettings = {}
    end
    db = ns.CleanSettings(ForeverSpecBarsSettings)
    char = ns.CleanCharacter(ForeverSpecBarsDB)
    ForeverSpecBarsDB = char
end

-- The saved settings (defaults before ADDON_LOADED, so early calls never fail)
function ns.GetDB()
    return db or ns.DEFAULTS
end

-- The character's saved data, nil before ADDON_LOADED
function ns.GetCharacter()
    return char
end

function ns.IsEnabled()
    return ns.GetDB().enabled
end

-- True while the character holds a record for any talent spec
local function HoldsAny()
    return char ~= nil and next(char.held) ~= nil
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

--------------------------------------------------------------------------------
-- /fsb debug: a log of what the game does to the bars around a swap
--------------------------------------------------------------------------------

-- When this session's log lines started, what each slot held at the last look, and the slot events since the
-- last line that changed nothing: how many, and when the last of them came
local logStart
local slotSeen = {}
local sameCount, sameAt = 0, nil

-- Write a line into the debug log, with the seconds since the log started in this session
local function Log(text)
    if not (char and char.debug) then
        return
    end
    logStart = logStart or Now()
    if sameCount > 0 then
        -- one line for a row of slot events that changed nothing, with the time of the last one
        ns.AppendLog(char.log, string_format("%.3f SLOT EVENTS without a change: %d", sameAt - logStart, sameCount))
        sameCount = 0
    end
    ns.AppendLog(char.log, string_format("%.3f %s", Now() - logStart, text))
end

-- Write down each slot whose content changed since the last look (one slot, or all of them).
-- Returns whether a slot had changed
local function LogSlots(only)
    if not (char and char.debug) then
        return false
    end
    local changed = false
    for slot = only or 1, only or ns.MAX_SLOT do
        local text = ns.SlotText(ReadSlot(slot))
        if slotSeen[slot] ~= text then
            if slotSeen[slot] then
                Log(string_format("SLOT %d: %s -> %s", slot, slotSeen[slot], text))
            elseif text ~= "empty" then
                Log(string_format("SLOT %d = %s", slot, text))
            end
            slotSeen[slot] = text
            changed = true
        end
    end
    return changed
end

-- The sorted keys of a set as one text
local function SetText(set)
    local list = {}
    for name in pairs(set) do
        list[#list + 1] = name
    end
    table_sort(list)
    return table_concat(list, ", ")
end

-- What a run knows about the spells: what the active spec knows (asked once per name) and what each other knows
--   state.known[name]: the answer for a name; state.talents: the active spec's talents; state.others: Core's list
local function ReadState(active, count)
    local state = { active = active, known = {}, talents = TalentNames(active) or {}, others = {} }
    for group = 1, count do
        if group ~= active then
            local known = {}
            for name in pairs(char.known[group] or {}) do
                known[name] = true
            end
            -- what the other spec's talents say now counts with what was seen while it was active
            for name in pairs(TalentNames(group) or {}) do
                known[name] = true
            end
            state.others[#state.others + 1] = { group = group, known = known }
        end
    end
    return state
end

-- True when the active talent spec knows a spell of Core.lua: by the slot's own ID, as one of its talents, or by
-- the name as the macro writes it
local function KnownNow(spell, state)
    if spell.id and SpellKnown(spell.id) then
        return true
    end
    local known = state.known[spell.name]
    if known == nil then
        known = state.talents[spell.name] == true or SpellKnown(SpellID(spell.token))
            or SpellKnown(SpellID(spell.name))
        state.known[spell.name] = known
    end
    return known
end

-- The log's line for a macro: its spells, each with whether the active spec knows it and which others do;
-- nil for a macro that names no spell
local function MacroLine(macro, state)
    local parts = {}
    for i, spell in ipairs(ns.ParseMacro(macro.body)) do
        local others = {}
        for _, other in ipairs(state.others) do
            if other.known[spell.name] then
                others[#others + 1] = tostring(other.group)
            end
        end
        parts[i] = string_format("%s (now %s, other %s)", spell.name, KnownNow(spell, state) and "yes" or "no",
            #others > 0 and table_concat(others, "+") or "no")
    end
    if #parts == 0 then
        return nil
    end
    return string_format("MACRO %d '%s': %s", macro.index, macro.name, table_concat(parts, "; "))
end

-- The log's opening lines: the character's talent specs with their talents, the macros and what the bars hold
local function LogStart(title)
    if not (char and char.debug) then
        return
    end
    local active, count = ActiveGroup(), GroupCount()
    local class
    if type(UnitClass) == "function" then
        class = select(2, UnitClass("player"))
    end
    Log(string_format("%s %s v%s, %s, class %s, talent specs %d, active %s, spell book %s, combat %s", title,
        ADDON_FULL_NAME, GetVersion(), type(date) == "function" and date("%Y-%m-%d %H:%M:%S") or "?",
        ShowValue(class), count, tostring(active), SpellBookLoaded() and "loaded" or "not loaded",
        tostring(Call(InCombatLockdown))))
    for group = 1, count do
        local names, talents, configID, shared = TalentNames(group)
        if names then
            Log(string_format("SPEC %d: config %s, shared action bars %s, %d talent spells: %s", group,
                tostring(configID), ShowValue(shared), talents, SetText(names)))
        else
            Log(string_format("SPEC %d: talents unreadable", group))
        end
        if char.known[group] then
            Log(string_format("SPEC %d remembered: %s", group, SetText(char.known[group])))
        end
        for _, record in ipairs(char.held[group] or {}) do
            Log(string_format("SPEC %d holds: slot %d '%s'", group, record.slot, record.name))
        end
    end
    local macros = ReadMacros()
    if macros and active then
        local state = ReadState(active, count)
        local lines = {}
        for _, macro in ipairs(macros) do
            lines[#lines + 1] = MacroLine(macro, state)
        end
        Log(string_format("MACROS: %d, %d of them name a spell", #macros, #lines))
        for _, line in ipairs(lines) do
            Log(line)
        end
    else
        Log("MACROS: unreadable, or no active talent spec")
    end
    for slot in pairs(slotSeen) do
        slotSeen[slot] = nil
    end
    LogSlots()
end

-- /fsb debug: start a new log, or stop the running one
local function ToggleDebug()
    if char.debug then
        Log("STOP")
        char.debug = false
        ns.Print(string_format(L.DEBUG_OFF, #char.log))
        return
    end
    char.debug = true
    char.log = {}
    logStart, sameCount = nil, 0
    LogStart("START")
    ns.Print(string_format(L.DEBUG_ON, SLASH_COMMAND))
end

--------------------------------------------------------------------------------
-- Changing a slot
--------------------------------------------------------------------------------

-- Put a macro into an empty slot. Returns whether the slot holds a macro afterwards
local function Place(macro, slot)
    PickupMacro(macro.index)
    if CursorKind() ~= "macro" then
        -- nothing of this AddOn's on the cursor: leave it alone
        Log(string_format("PUT slot %d '%s': the macro did not come onto the cursor", slot, macro.name))
        return false
    end
    PlaceAction(slot)
    if CursorKind() then
        -- the slot was not empty after all: what it held is on the cursor, so it goes back and the macro comes off
        PlaceAction(slot)
        ClearCursor()
        Log(string_format("PUT slot %d '%s': the slot was in use, left as it was", slot, macro.name))
        return false
    end
    local now = ReadSlot(slot)
    local placed = type(now) == "table" and now.type == "macro"
    Log(string_format("PUT slot %d '%s' (macro %d): %s", slot, macro.name, macro.index, ns.SlotText(now)))
    return placed
end

-- Take the macro of a slot off the bars. candidates: the macros the slot can mean (guessed: found without the
-- slot's name). Returns the macro it was, or nil when the slot was left (or put back) as it was
local function TakeOff(slot, candidates, guessed, macros, slotSpell, state)
    PickupAction(slot)
    local kind, index = CursorKind()
    local picked = kind == "macro" and ns.PickedMacro(macros, candidates, index) or nil
    if picked and picked.index ~= index and guessed then
        -- a guess the cursor does not confirm
        picked = nil
    end
    if picked and picked.index == index then
        -- the cursor names the macro, so it decides alone (the slot's name can be shared by several)
        local verdict = ns.Verdict({ picked }, slotSpell, function(spell)
            return KnownNow(spell, state)
        end, state.others)
        if verdict ~= "take" then
            picked = nil
        end
    end
    if not picked then
        -- not a macro, or not the one expected: back where it was
        if kind then
            PlaceAction(slot)
        end
        if CursorKind() then
            ns.PrintError(string_format(L.ERROR_ON_CURSOR, slot))
        end
        Log(string_format("TAKE slot %d: left as it was (cursor %s %s)", slot, tostring(kind), tostring(index)))
        return nil
    end
    ClearCursor()
    local now = ReadSlot(slot)
    Log(string_format("TAKE slot %d '%s' (macro %d): %s", slot, picked.name, picked.index, ns.SlotText(now)))
    if now then
        -- the slot still holds something: nothing came off as far as the client tells, so nothing is held
        return nil
    end
    -- empty, or not told: the macro was on the cursor, so it is held (a record whose macro is in its slot after
    -- all is forgotten when its spec returns)
    return picked
end

-- Give records their slots back: each of `records` ({ slot, name, body, group }) that is still held goes back into
-- its empty slot. put: the names put back; dropped: Core's list of the records given up
local function PutBackRecords(records, macros, put, dropped)
    for _, record in ipairs(records) do
        local held
        for _, entry in ipairs(char.held[record.group] or {}) do
            if entry.slot == record.slot and entry.name == record.name then
                held = entry
            end
        end
        if held then
            local action, detail = ns.PutBack(held, ReadSlot(held.slot), macros)
            if action == "place" then
                if Place(detail, held.slot) then
                    ns.RemoveHeld(char.held, record.group, held.slot)
                    put[#put + 1] = held.name
                end
            elseif action == "there" then
                Log(string_format("FORGET slot %d '%s': the macro is there already", held.slot, held.name))
                ns.RemoveHeld(char.held, record.group, held.slot)
            elseif action == "drop" then
                Log(string_format("DROP slot %d '%s': %s", held.slot, held.name, detail))
                ns.RemoveHeld(char.held, record.group, held.slot)
                dropped[#dropped + 1] = { name = held.name, slot = held.slot, reason = detail }
            else
                Log(string_format("WAIT slot %d '%s': the slot is unreadable", held.slot, held.name))
            end
        end
    end
end

-- The records held for a talent spec (or for all of them) as a list of their own, each with its group
local function HeldRecords(only)
    local records = {}
    for group, list in pairs(char.held) do
        if not only or group == only then
            for _, record in ipairs(list) do
                records[#records + 1] = { slot = record.slot, name = record.name, body = record.body, group = group }
            end
        end
    end
    table_sort(records, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end
        return a.slot < b.slot
    end)
    return records
end

--------------------------------------------------------------------------------
-- A run
--------------------------------------------------------------------------------

-- The run that waits for the bars to settle ({ requested, reason, tries }), the last change of a slot, the spells
-- or the macros, the run that waits for the end of combat, the last action the game blocked, and whether a run
-- that gave up starts again when the spells change
local pending, lastChange, waitingCombat, blocked, wantSpells
local engine = CreateFrame("Frame")
ns.engine = engine

-- Say what a run did, by the chat level; a run the player asked for always answers
local function Report(taken, put, dropped, manual)
    local level = ns.GetDB().chat
    local summary, droppedText = ns.Summary(taken, put), ns.DroppedText(dropped)
    if manual or level ~= "off" then
        if summary then
            ns.Print(summary)
        end
        if droppedText then
            ns.Print(droppedText)
        end
    end
    if not summary and not droppedText and (manual or level == "all") then
        ns.Print(L.NOTHING_TO_CHANGE)
    end
end

-- Say why a run does not happen now (a run the player asked for, or the chat level "all")
local function Explain(request, text)
    Log("RUN " .. request.reason .. ": " .. text)
    if request.manual or ns.GetDB().chat == "all" then
        ns.Print(text)
    end
end

local OnUpdate

-- Ask for a run once the bars are quiet (after a swap, at login, after combat)
local function RequestRun(reason, tries)
    wantSpells = nil
    pending = { requested = Now(), reason = reason, tries = tries or 0 }
    engine:SetScript("OnUpdate", OnUpdate)
end

-- A run that cannot start yet is tried again after the quiet time, a few times; one that gave up for the spells
-- starts again when they change (wantSpells)
local function TryLater(request, text, forSpells)
    if request.manual then
        ns.Print(text)
    elseif request.tries < MAX_TRIES then
        Log("RUN " .. request.reason .. ": " .. text .. " (trying again)")
        RequestRun(request.reason, request.tries + 1)
    else
        wantSpells = forSpells or nil
        Explain(request, text)
    end
end

-- Take the macros of the other specs' spells off the bars. taken: the names; returns the records made
local function TakeMacros(state, macros, taken)
    local records = {}
    local function Known(spell)
        return KnownNow(spell, state)
    end
    for slot = 1, ns.MAX_SLOT do
        local held = ReadSlot(slot)
        if held and held.type == "macro" then
            local candidates, guessed = SlotMacros(held, macros)
            local slotSpell = SlotSpell(held)
            local verdict, detail = ns.Verdict(candidates, slotSpell, Known, state.others)
            Log(string_format("CHECK slot %d '%s': %s %s", slot, tostring(held.text), verdict, tostring(detail)))
            if verdict == "take" then
                local macro = TakeOff(slot, candidates, guessed, macros, slotSpell, state)
                if macro then
                    local record = { slot = slot, name = macro.name, body = macro.body }
                    ns.AddHeld(char.held, detail, record)
                    records[#records + 1] = { slot = slot, name = macro.name, body = macro.body, group = detail }
                    taken[#taken + 1] = macro.name
                end
            end
        end
    end
    return records
end

-- Remember which of the macros' spells the active talent spec knows, and forget the names no macro uses any more
local function Remember(state, macros)
    if #macros == 0 then
        return
    end
    local known = char.known[state.active] or {}
    char.known[state.active] = known
    local inUse = {}
    for _, macro in ipairs(macros) do
        for _, spell in ipairs(ns.ParseMacro(macro.body)) do
            inUse[spell.name] = true
            known[spell.name] = KnownNow(spell, state) and true or nil
        end
    end
    for _, record in ipairs(HeldRecords()) do
        for _, spell in ipairs(ns.ParseMacro(record.body)) do
            inUse[spell.name] = true
        end
    end
    ns.PruneKnown(char.known, inUse)
end

-- One run: put back what the active talent spec gets back, take off what belongs to another, remember the spells.
-- With the AddOn off it only puts back everything it still holds
local function Run(request)
    if not (db and char) then
        return
    end
    local enabled = db.enabled
    if not enabled and not HoldsAny() then
        if request.manual then
            ns.Print(string_format(L.IS_OFF, ADDON_DISPLAY_NAME, SLASH_COMMAND))
        end
        return
    end
    if Call(InCombatLockdown) ~= false then
        waitingCombat = request
        Explain(request, L.WAIT_COMBAT)
        return
    end
    if CursorKind() then
        TryLater(request, L.WAIT_CURSOR)
        return
    end
    local macros = ReadMacros()
    -- no macro at all while some are held: the macros are not loaded yet, and a record would look deleted
    if not macros or (#macros == 0 and HoldsAny()) then
        TryLater(request, L.WAIT_MACROS)
        return
    end
    local taken, put, dropped = {}, {}, {}
    if not enabled then
        -- off: the bars as they were without the AddOn
        Log("RUN " .. request.reason .. ": off, putting back what is held")
        PutBackRecords(HeldRecords(), macros, put, dropped)
        Report(taken, put, dropped, request.manual)
        LogSlots()
        return
    end
    local count = GroupCount()
    if count < 2 then
        Explain(request, L.NO_DUAL_SPEC)
        return
    end
    local active = ActiveGroup()
    if not active then
        Explain(request, L.NO_GROUP)
        return
    end
    if not SpellBookLoaded() then
        TryLater(request, L.WAIT_SPELLS, true)
        return
    end
    Log(string_format("RUN %s: talent spec %d of %d, %d macros", request.reason, active, count, #macros))
    local state = ReadState(active, count)
    if db.restore then
        PutBackRecords(HeldRecords(active), macros, put, dropped)
        -- a macro held for another spec whose spell this spec knows after all (learned since) goes back as well
        local learned = {}
        for _, record in ipairs(HeldRecords()) do
            if record.group ~= active then
                for _, spell in ipairs(ns.ParseMacro(record.body)) do
                    if KnownNow(spell, state) then
                        learned[#learned + 1] = record
                        break
                    end
                end
            end
        end
        PutBackRecords(learned, macros, put, dropped)
    end
    local records = TakeMacros(state, macros, taken)
    if #records > 0 then
        char.last = records
    end
    Remember(state, macros)
    Report(taken, put, dropped, request.manual)
    LogSlots()
    Log(string_format("RUN %s done: took %d off, put %d back, gave up %d", request.reason, #taken, #put, #dropped))
end
ns.Run = Run

-- The waiting run starts once the bars were quiet long enough
OnUpdate = function()
    if not pending then
        engine:SetScript("OnUpdate", nil)
        return
    end
    if not ns.SettleDue(Now(), pending.requested, lastChange, ns.QUIET_SECONDS, ns.MAX_WAIT_SECONDS) then
        return
    end
    local request = pending
    pending = nil
    engine:SetScript("OnUpdate", nil)
    Run(request)
end

-- /fsb undo: what the last run took off goes back, and is no longer held
local function Undo()
    if #char.last == 0 then
        ns.Print(L.NOTHING_TO_UNDO)
        return
    end
    if Call(InCombatLockdown) ~= false then
        ns.Print(L.UNDO_COMBAT)
        return
    end
    if CursorKind() then
        ns.Print(L.WAIT_CURSOR)
        return
    end
    local macros = ReadMacros()
    if not macros or #macros == 0 then
        ns.Print(L.WAIT_MACROS)
        return
    end
    local put, dropped = {}, {}
    Log("UNDO")
    PutBackRecords(char.last, macros, put, dropped)
    char.last = {}
    if #put == 0 and #dropped == 0 then
        ns.Print(L.NOTHING_TO_UNDO)
        return
    end
    Report({}, put, dropped, true)
    if #put > 0 and db.enabled then
        ns.Print(string_format(L.UNDONE_NOTE, ADDON_DISPLAY_NAME, SLASH_COMMAND))
    end
    LogSlots()
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local function RefreshPanel()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

-- Turn the AddOn on or off without a reload (on: a run; off: every macro it holds goes back)
function ns.SetAddonEnabled(enabled)
    if db.enabled == enabled then
        ns.Print(string_format(enabled and L.ALREADY_ENABLED or L.ALREADY_DISABLED, ADDON_DISPLAY_NAME))
        return
    end
    db.enabled = enabled
    ns.Print(string_format(enabled and L.ENABLED or L.DISABLED, ADDON_DISPLAY_NAME))
    pending, waitingCombat = nil, nil
    if not enabled and HoldsAny() then
        ns.Print(L.OFF_PUT_BACK)
    end
    Run({ reason = enabled and "on" or "off", tries = 0 })
    RefreshPanel()
end

-- Change "Put macros back when the spec returns"
function ns.SetRestore(on)
    db.restore = on and true or false
    RefreshPanel()
end

-- Change how much the chat says ("off", "changes", "all")
function ns.SetChatLevel(level)
    for _, known in ipairs(ns.CHAT_LEVELS) do
        if level == known then
            db.chat = level
        end
    end
    RefreshPanel()
end

-- Restore the default settings (what the character holds stays held)
function ns.ResetToDefaults()
    local wasEnabled = db.enabled
    for key, value in pairs(ns.DEFAULTS) do
        db[key] = value
    end
    if not wasEnabled then
        Run({ reason = "on", tries = 0 })
    end
    RefreshPanel()
    ns.Print(L.DEFAULTS_RESTORED)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

engine:RegisterEvent("ADDON_LOADED")
for _, event in ipairs(SETTLE_EVENTS) do
    engine:RegisterEvent(event)
end
for _, event in ipairs(LOG_EVENTS) do
    engine:RegisterEvent(event)
end

local settles = {}
for _, event in ipairs(SETTLE_EVENTS) do
    settles[event] = true
end

-- An event's arguments as one text of the debug log
local function ArgumentText(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = ShowValue((select(i, ...)))
    end
    return table_concat(parts, ", ")
end

engine:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            InitializeSavedData()
            if char.debug then
                Log("RELOAD: the log goes on")
            end
        end
        return
    end
    if not db then
        return
    end
    if settles[event] then
        lastChange = Now()
    end
    if char.debug then
        local slot = event == "ACTIONBAR_SLOT_CHANGED" and Num((...)) or nil
        if ns.ValidSlot(slot) then
            -- one slot: only its change is written, the event comes far too often for a line each; those that
            -- changed nothing are counted into one line (Log)
            if not LogSlots(slot) then
                logStart = logStart or Now()
                sameCount, sameAt = sameCount + 1, Now()
            end
        else
            Log(string_format("EVENT %s(%s)", event, ArgumentText(...)))
            LogSlots()
        end
    end
    if event == "ACTIVE_TALENT_GROUP_CHANGED" then
        RequestRun("swap")
    elseif event == "SPELLS_CHANGED" then
        if wantSpells and not pending then
            wantSpells = nil
            RequestRun("spells")
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isLogin, isReload = ...
        -- a login or /reload, not every loading screen
        local entered = (not IsSecret(isLogin) and isLogin) or (not IsSecret(isReload) and isReload)
        if char.debug and entered then
            LogStart("WORLD")
            ns.Print(string_format(L.DEBUG_RESUMED, #char.log, SLASH_COMMAND))
        end
        if entered then
            RequestRun("login")
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if waitingCombat then
            local request = waitingCombat
            waitingCombat = nil
            RequestRun(request.reason)
        end
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local name, action = ...
        if Str(name) == addonName then
            blocked = Str(action) or "?"
        end
    end
end)

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Print the help text
local function PrintHelp()
    ns.Print(L.HELP_HEADER)
    local lines = {
        { "", L.HELP_BARE },
        { " on", L.HELP_ON },
        { " off", L.HELP_OFF },
        { " status", L.HELP_STATUS },
        { " run", L.HELP_RUN },
        { " undo", L.HELP_UNDO },
        { " options", L.HELP_OPTIONS },
        { " debug", L.HELP_DEBUG },
        { " help", L.HELP_HELP }
    }
    for _, line in ipairs(lines) do
        print(string_format("  %s%s%s %s- %s|r", COLOR.ORANGE, SLASH_COMMAND, line[1], COLOR.YELLOW, line[2]))
    end
end

-- /fsb status: on or off, the talent specs and what is held for each
local function PrintStatus()
    ns.Print(string_format(L.STATUS_HEADER, ADDON_DISPLAY_NAME, GetVersion()), db.enabled and L.ON or L.OFF)
    local active, count = ActiveGroup(), GroupCount()
    if count < 2 then
        ns.Print(L.STATUS_SINGLE)
    else
        ns.Print(string_format(L.STATUS_GROUPS, tostring(active or "?"), count))
    end
    local groups = {}
    for group = 1, count do
        groups[group] = true
    end
    for group in pairs(char.held) do
        groups[group] = true
    end
    for group = 1, ns.MAX_GROUPS do
        if groups[group] and (count >= 2 or char.held[group]) then
            local parts = {}
            for i, record in ipairs(char.held[group] or {}) do
                parts[i] = string_format(L.STATUS_RECORD, record.name, record.slot)
            end
            local mark = group == active and L.STATUS_ACTIVE or ""
            if #parts > 0 then
                ns.Print(string_format(L.STATUS_HOLDING, group, mark), table_concat(parts, ", "))
            else
                ns.Print(string_format(L.STATUS_HOLDING_NONE, group, mark))
            end
        end
    end
    if waitingCombat then
        ns.Print(L.STATUS_WAITING)
    end
    if blocked then
        ns.Print(L.STATUS_BLOCKED, blocked)
    end
    ns.Print(string_format(L.STATUS_DEBUG, char.debug and L.ON or L.OFF, #char.log))
end

local function EnableAddon()
    ns.SetAddonEnabled(true)
end

local function DisableAddon()
    ns.SetAddonEnabled(false)
end

-- /fsb run: the rule now, without the wait for the bars to settle
local function RunNow()
    pending = nil
    Run({ reason = "manual", manual = true, tries = 0 })
end

local function OpenOptions()
    if ns.OpenSettings then
        ns.OpenSettings()
    end
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["status"] = { handler = PrintStatus, args = 0 },
    ["run"] = { handler = RunNow, args = 0 },
    ["undo"] = { handler = Undo, args = 0 },
    ["options"] = { handler = OpenOptions, args = 0 },
    ["debug"] = { handler = ToggleDebug, args = 0 },
    ["help"] = { handler = PrintHelp, args = 0 }
}

-- /fsb: without a subcommand it shows the help
SLASH_FSB1 = SLASH_COMMAND
SlashCmdList["FSB"] = function(msg)
    if not (db and char) then
        return
    end
    local normalizedMsg = string_lower(strtrim(msg or ""))
    if normalizedMsg == "" then
        PrintHelp()
        return
    end

    local subcommand, rawArgs = strsplit(" ", normalizedMsg, 2)
    local command = SUBCOMMANDS[subcommand]
    rawArgs = strtrim(rawArgs or "")

    if not command then
        ns.PrintError(string_format(L.ERROR_UNKNOWN_COMMAND, subcommand, SLASH_COMMAND))
        return
    end

    local argCount = rawArgs == "" and 0 or select("#", strsplit(" ", rawArgs))
    if argCount ~= command.args then
        ns.PrintError(string_format(L.ERROR_ARGUMENT_COUNT, subcommand, tostring(command.args)))
        return
    end

    command.handler(rawArgs)
end
