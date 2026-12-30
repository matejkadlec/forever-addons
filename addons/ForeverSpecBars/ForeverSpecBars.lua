local addonName, ns = ...

-- ForeverSpecBars: after a dual spec swap the macros of the other spec's spells stay on the action bars, where
-- they show a question mark and do nothing. A run (after a swap, at login, /fsb run) takes each such macro off its
-- slot and remembers it for the talent spec it belongs to; when that spec is active again, the macro goes back to
-- its slot (FRV-931). A macro goes only when none of its spells is known now and one of them is known in another
-- talent spec (Core.lua: ns.Verdict), so macros without a spell and macros of spells not learned yet are never
-- touched. Nothing changes in combat, while the cursor holds something, or before the game has told the spells.
-- A spell the game itself put into a held macro's slot on the swap gives way to the macro (FRV-1250); anything else
-- in the slot stays, and the macro waits.
-- This file holds the messages, the saved data, a run and its steps, /fsb debug's log, the events and the slash
-- commands; what it reads from the client comes from ForeverSpecBarsClient.lua. Game functions are called as globals
-- at call time, never kept in upvalues.

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret
local Client = ns.Client
local Str = Client.Str
local Num = Client.Num
local Call = Client.Call
local ActiveGroup = Client.ActiveGroup
local GroupCount = Client.GroupCount
local SpellBookLoaded = Client.SpellBookLoaded
local SpellKnown = Client.SpellKnown
local SpellID = Client.SpellID
local SpellName = Client.SpellName
local TalentNames = Client.TalentNames
local ReadMacros = Client.ReadMacros
local ReadSlot = Client.ReadSlot
local CursorKind = Client.CursorKind
local SlotMacros = Client.SlotMacros
local SlotSpell = Client.SlotSpell

local print = print
local ipairs = ipairs
local pairs = pairs
local type = type
local tostring = tostring
local select = select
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

-- "secret", "nil" or the value as text (the debug log)
local function ShowValue(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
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

-- The lower case name of a spell by its ID, nil when the client does not tell
local function LowerName(id)
    local name = SpellName(id)
    return name and string_lower(name)
end

-- Put a macro into a slot that is empty or, with pushed, holds a spell the game put there on the swap, which goes.
-- Returns whether the slot holds a macro afterwards
local function Place(macro, slot, pushed)
    PickupMacro(macro.index)
    if CursorKind() ~= "macro" then
        -- nothing of this AddOn's on the cursor: leave it alone
        Log(string_format("PUT slot %d '%s': the macro did not come onto the cursor", slot, macro.name))
        return false
    end
    PlaceAction(slot)
    local kind = CursorKind()
    if kind and pushed and kind == "spell" then
        ClearCursor()
    elseif kind then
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

-- The spells the game pushed onto the bars (Core.lua), and whether a swap's run is still to come, so that a push
-- now belongs to the swap
local pushes, swapOpen = {}, false

-- The record held now for a copy of it ({ slot, name, body, group }), nil when it is no longer held
local function HeldOf(record)
    for _, entry in ipairs(char.held[record.group] or {}) do
        if entry.slot == record.slot and entry.name == record.name then
            return entry
        end
    end
    return nil
end

-- What a run did: the names of the macros taken off, put back and given up, the records that wait because their
-- slot is in use, and those whose macro is back in its slot
local function NewOutcome()
    return { taken = {}, put = {}, dropped = {}, waiting = {}, back = {} }
end

-- Give records their slots back: each of `records` ({ slot, name, body, group }) that is still held goes back into
-- its slot when that is empty or holds a spell the swap pushed there. What happened goes into out (NewOutcome)
local function PutBackRecords(records, macros, out)
    for _, record in ipairs(records) do
        local held = HeldOf(record)
        if held then
            local slot = ReadSlot(held.slot)
            local pushed = ns.SwapPush(pushes, held.slot, slot, LowerName) ~= nil
            local action, detail = ns.PutBack(held, slot, macros, pushed)
            if action == "place" then
                if pushed then
                    Log(string_format("PUSHED slot %d %s: gives way", held.slot, ns.SlotText(slot)))
                end
                if Place(detail, held.slot, pushed) then
                    ns.RemoveHeld(char.held, record.group, held.slot, held.name)
                    out.put[#out.put + 1] = held.name
                    out.back[#out.back + 1] = { slot = held.slot, name = held.name, body = detail.body }
                end
            elseif action == "there" then
                Log(string_format("FORGET slot %d '%s': the macro is there already", held.slot, held.name))
                ns.RemoveHeld(char.held, record.group, held.slot, held.name)
                out.back[#out.back + 1] = { slot = held.slot, name = held.name, body = held.body }
            elseif action == "drop" then
                Log(string_format("DROP slot %d '%s': %s", held.slot, held.name, detail))
                ns.RemoveHeld(char.held, record.group, held.slot, held.name)
                out.dropped[#out.dropped + 1] = held.name
            else
                Log(string_format("WAIT slot %d '%s': %s", held.slot, held.name, detail))
                if detail == "filled" then
                    out.waiting[#out.waiting + 1] = record
                end
            end
        end
    end
end

-- Take the spells the swap pushed into other slots off again when a macro that casts them came back (back: the
-- records whose macro did) and is on the bars. Any other pushed spell stays: it may really be new
local function ClearPushed(back)
    local onBars = {}
    for _, record in ipairs(back) do
        local slot = ReadSlot(record.slot)
        if slot and slot.type == "macro" and (slot.text or record.name) == record.name then
            onBars[#onBars + 1] = record
        end
    end
    for _, push in ipairs(pushes) do
        local cast = false
        for _, record in ipairs(onBars) do
            cast = cast or ns.CastsSpell(record.body, push.name)
        end
        if cast and ns.SwapPush(pushes, push.slot, ReadSlot(push.slot), LowerName) == push then
            PickupAction(push.slot)
            local kind = CursorKind()
            if kind == "spell" then
                ClearCursor()
            elseif kind then
                -- not what the slot told: back where it was
                PlaceAction(push.slot)
                if CursorKind() then
                    ns.PrintError(string_format(L.ERROR_ON_CURSOR, push.slot))
                end
            end
            Log(string_format("PUSHED slot %d '%s' (cursor %s): %s", push.slot, push.name, tostring(kind),
                ns.SlotText(ReadSlot(push.slot))))
        end
    end
end

-- The records held for a talent spec (or for all of them) as a list of their own, each with its group, by slot; of
-- several of one slot the newest comes first, since its macro was the last one there
local function HeldRecords(only)
    local records = {}
    for group, list in pairs(char.held) do
        if not only or group == only then
            for i, record in ipairs(list) do
                records[#records + 1] = { slot = record.slot, name = record.name, body = record.body, group = group,
                    order = i }
            end
        end
    end
    table_sort(records, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end
        if a.slot ~= b.slot then
            return a.slot < b.slot
        end
        return a.order > b.order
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

-- Say what a run did, by the chat level; a run the player asked for always answers. A record that waits for its slot
-- is told once, not at each swap
local function Report(out, manual)
    local level = ns.GetDB().chat
    local waiting = {}
    for _, record in ipairs(out.waiting) do
        local held = HeldOf(record)
        if held and (manual or not held.told) then
            waiting[#waiting + 1] = held
        end
    end
    local summary, droppedText, waitingText = ns.Summary(out.taken, out.put), ns.DroppedText(out.dropped),
        ns.WaitingText(waiting)
    if manual or level ~= "off" then
        if summary then
            ns.Print(summary)
        end
        if droppedText then
            ns.Print(droppedText)
        end
        if waitingText then
            ns.Print(waitingText)
            for _, held in ipairs(waiting) do
                held.told = true
            end
        end
    end
    if not summary and not droppedText and not waitingText and (manual or level == "all") then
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

-- Ask for a run once the bars are quiet (after a swap, at login, after combat); manual: the player asked for it
local function RequestRun(reason, tries, manual)
    wantSpells = nil
    pending = { requested = Now(), reason = reason, tries = tries or 0, manual = manual }
    engine:SetScript("OnUpdate", OnUpdate)
end

-- A run that cannot start yet is tried again after the quiet time, a few times; one that gave up for the spells
-- starts again when they change (wantSpells). Returns whether the run is still to come
local function TryLater(request, text, forSpells)
    if request.manual then
        ns.Print(text)
    elseif request.tries < MAX_TRIES then
        Log("RUN " .. request.reason .. ": " .. text .. " (trying again)")
        RequestRun(request.reason, request.tries + 1)
        return true
    else
        wantSpells = forSpells or nil
        Explain(request, text)
    end
    return wantSpells == true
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
-- With the AddOn off it only puts back everything it still holds.
-- Returns "later" when it cannot happen now and is still to come, "failed" when it cannot and is not, else nil
local function TryRun(request)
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
        return "later"
    end
    if not ns.PushesLanded(pushes, Now()) then
        -- a macro put back now would be written over by a spell that is still on its way to the slot
        Log("RUN " .. request.reason .. ": pushed spells are still landing")
        RequestRun(request.reason, request.tries, request.manual)
        return "later"
    end
    if CursorKind() then
        return TryLater(request, L.WAIT_CURSOR) and "later" or "failed"
    end
    local macros = ReadMacros()
    -- no macro at all while some are held: the macros are not loaded yet, and a record would look deleted
    if not macros or (#macros == 0 and HoldsAny()) then
        return TryLater(request, L.WAIT_MACROS) and "later" or "failed"
    end
    local out = NewOutcome()
    if not enabled then
        -- off: the bars as they were without the AddOn
        Log("RUN " .. request.reason .. ": off, putting back what is held")
        PutBackRecords(HeldRecords(), macros, out)
        ClearPushed(out.back)
        Report(out, request.manual)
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
        return "failed"
    end
    if not SpellBookLoaded() then
        return TryLater(request, L.WAIT_SPELLS, true) and "later" or "failed"
    end
    Log(string_format("RUN %s: talent spec %d of %d, %d macros", request.reason, active, count, #macros))
    local state = ReadState(active, count)
    if db.restore then
        PutBackRecords(HeldRecords(active), macros, out)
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
        PutBackRecords(learned, macros, out)
    end
    local records = TakeMacros(state, macros, out.taken)
    if #records > 0 then
        char.last = records
        -- a slot is free now that held the other spec's macro: the one that waits for it goes back
        local waiting = out.waiting
        out.waiting = {}
        PutBackRecords(waiting, macros, out)
    end
    ClearPushed(out.back)
    Remember(state, macros)
    Report(out, request.manual)
    LogSlots()
    Log(string_format("RUN %s done: took %d off, put %d back, gave up %d, %d wait", request.reason, #out.taken,
        #out.put, #out.dropped, #out.waiting))
end

-- A run, and what becomes of the swap's pushes: they are kept while the run is still to come, kept without new ones
-- when it failed (the next run needs them), and forgotten after it
local function Run(request)
    if not (db and char) then
        return
    end
    local result = TryRun(request)
    if result ~= "later" then
        swapOpen = false
        if result ~= "failed" then
            pushes = {}
        end
    end
end
ns.Run = Run

-- The waiting run starts once the bars were quiet long enough and the spells the game pushed are in their slots
OnUpdate = function()
    if not pending then
        engine:SetScript("OnUpdate", nil)
        return
    end
    if not ns.SettleDue(Now(), pending.requested, lastChange, ns.QUIET_SECONDS, ns.MAX_WAIT_SECONDS)
        or not ns.PushesLanded(pushes, Now()) then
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
    if not ns.PushesLanded(pushes, Now()) then
        ns.Print(L.WAIT_PUSHES)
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
    local out = NewOutcome()
    Log("UNDO")
    PutBackRecords(char.last, macros, out)
    -- a macro that could not go back is still held, and the next /fsb undo tries it again
    local left = {}
    for _, record in ipairs(char.last) do
        if HeldOf(record) then
            left[#left + 1] = record
        end
    end
    char.last = left
    if #out.put == 0 and #out.dropped == 0 and #out.waiting == 0 then
        ns.Print(L.NOTHING_TO_UNDO)
        return
    end
    Report(out, true)
    if #out.put > 0 and db.enabled then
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
        swapOpen = true
        ns.StartSwap(pushes, Now())
        RequestRun("swap")
    elseif event == "SPELL_PUSHED_TO_ACTIONBAR" then
        local spell, slot = ...
        spell, slot = Num(spell), Num(slot)
        -- with the gamepad UI the event can name slot 0: such a push is not known, and its slot counts as in use
        if spell and ns.ValidSlot(slot) then
            lastChange = Now()
            ns.NotePush(pushes, { slot = slot, spell = spell, name = LowerName(spell), at = lastChange }, swapOpen)
        end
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

-- /fsb run: the rule now, without the wait for the bars to settle (only pushed spells still on their way hold it up)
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
