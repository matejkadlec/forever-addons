local _, ns = ...

-- The pure logic, no game calls (tested in tests/foreverspecbars/core_test.lua, FRV-931): the spells a macro's text
-- names, whether a macro on the action bars goes (none of its spells known now, one of them known in another talent
-- spec), which macro a slot or a record means (by name, and by body when several share a name; never by index, since
-- indices shift), what happens to a record when its talent spec returns, which spells the game pushed onto the bars
-- on a swap, when a run that waits for the bars to settle is due, the chat lines of a run, the debug log's lines and
-- the cleanup of the saved data.
-- ForeverSpecBars.lua reads the client and carries the decisions out.
--   a spell:  { name = "holy light" (lower case, without its rank), token = "Holy Light(Rank 3)" (as written) }
--   a macro:  { index = 121, name = "Repent", body = "#showtooltip\n/cast Repentance" }
--   a slot:   nil when empty, false when the client does not tell, else { type, id, subType, text, texture }
--   a record: { slot = 37, name = "Repent", body = "..." }, held for the talent spec it goes back in; told = true
--             once the chat has said that it waits for its slot
--   a push:   { slot = 63, spell = 19574, name = "bestial wrath", at = seconds }, swap = true when it came with a swap

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local tostring = tostring
local math_floor = math.floor
local table_sort = table.sort
local table_concat = table.concat
local table_remove = table.remove
local string_format = string.format

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}
ns.COLOR = COLOR

-- The action slots the AddOn may read and change: a hard whitelist, since PlaceAction on a slot that does not exist
-- can crash the client. 1-72 the main bar's pages and the four extra bars, 73-120 the stance bars, 121-180 the
-- possess slots and the extra bars 5 to 7
ns.MAX_SLOT = 180
-- Talent specs a character can have (Forever has two; a saved number above this is not one)
ns.MAX_GROUPS = 8
-- Lines the debug log holds
ns.LOG_LIMIT = 4000
-- A run waits until the bars, spells and macros were quiet this long (seconds), at most MAX_WAIT_SECONDS
ns.QUIET_SECONDS = 1
ns.MAX_WAIT_SECONDS = 10
-- A spell the game pushed onto the bars at most this long before a swap is reported came with the swap (seconds)
ns.PUSH_LEAD_SECONDS = 3
-- Seconds until a pushed spell is surely in its slot: on the bars where the game shows it flying in, its code writes
-- the spell into the slot, over whatever is there, only when that ends (1.6 s, IconIntroAnimation); the rest is margin
ns.PUSH_LAND_SECONDS = 2.5

-- How much the chat says: nothing, a line per run that changed something, or also why a run changed nothing
ns.CHAT_LEVELS = { "off", "changes", "all" }

-- Account-wide settings (ForeverSpecBarsSettings)
ns.DEFAULTS = {
    enabled = true,
    -- macros go back to their slot when their talent spec is active again
    restore = true,
    chat = "changes"
}

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

local function Trim(text)
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- True for an action slot of the whitelist
function ns.ValidSlot(slot)
    return type(slot) == "number" and slot >= 1 and slot <= ns.MAX_SLOT and slot == math_floor(slot)
end

-- True for the number of a talent spec
function ns.ValidGroup(group)
    return type(group) == "number" and group >= 1 and group <= ns.MAX_GROUPS and group == math_floor(group)
end

--------------------------------------------------------------------------------
-- The spells a macro names
--------------------------------------------------------------------------------

-- Slash commands whose arguments name spells: one name per alternative, a list, or a sequence with its reset rule
local CAST_COMMANDS = {
    cast = "one",
    spell = "one",
    use = "one",
    castrandom = "list",
    userandom = "list",
    castsequence = "sequence"
}

-- The text after the conditions of one alternative: "[mod:shift,@focus][] Repentance" -> "Repentance"
local function StripConditions(text)
    text = Trim(text)
    while text:sub(1, 1) == "[" do
        local close = text:find("]", 1, true)
        if not close then
            return ""
        end
        text = Trim(text:sub(close + 1))
    end
    return text
end

-- One name of an alternative as a spell: nil for what names none (nothing, an inventory or bag slot, an item by
-- its ID). The rank goes from the name ("Holy Light(Rank 3)", "Holy Light()"), a part of the name stays
-- ("Faerie Fire (Feral)")
local function SpellOf(text)
    -- "!Auto Shot" keeps a toggled spell on
    text = Trim((Trim(text):gsub("^!", "")))
    local lower = text:lower()
    if text == "" or lower == "null" or lower:match("^item:%d+") or text:match("^%d+$")
        or text:match("^%d+%s+%d+$") then
        return nil
    end
    local name = lower
    -- the last bracket: a rank when it is empty or holds a number
    local rank = lower:match("%(([^()]*)%)%s*$")
    if rank and (rank == "" or rank:find("%d")) then
        name = Trim((lower:gsub("%s*%([^()]*%)%s*$", "")))
    end
    if name == "" then
        return nil
    end
    return { name = name, token = text }
end

-- The spells a macro's text names, each once, in the text's order: the names on its #showtooltip / #show line and
-- on its /cast, /use, /castsequence, /castrandom and /userandom lines, conditions and ; alternatives resolved.
-- An item's name on a /use line comes out too: it is no spell any spec knows, so it decides nothing
function ns.ParseMacro(body)
    local spells, seen = {}, {}
    if type(body) ~= "string" then
        return spells
    end
    local function Add(text)
        local spell = SpellOf(text)
        if spell and not seen[spell.name] then
            seen[spell.name] = true
            spells[#spells + 1] = spell
        end
    end
    for line in body:gmatch("[^\r\n]+") do
        line = Trim(line)
        local kind, rest
        local directive, shown = line:match("^#(%a+)%s*(.*)$")
        if directive then
            directive = directive:lower()
            if directive == "showtooltip" or directive == "show" then
                kind, rest = "one", shown
            end
        else
            local command, arguments = line:match("^/(%a+)%s+(.*)$")
            if command then
                kind, rest = CAST_COMMANDS[command:lower()], arguments
            end
        end
        if kind then
            for alternative in (rest .. ";"):gmatch("([^;]*);") do
                local text = StripConditions(alternative)
                if kind == "one" then
                    Add(text)
                else
                    if kind == "sequence" then
                        -- "reset=target/5 Judgement, Holy Shock": the reset rule is no spell
                        text = Trim((text:gsub("^reset=%S+%s*", "")))
                    end
                    for part in (text .. ","):gmatch("([^,]*),") do
                        Add(part)
                    end
                end
            end
        end
    end
    return spells
end

--------------------------------------------------------------------------------
-- Whether a macro on the bars goes
--------------------------------------------------------------------------------

-- names: the names of a macro's spells; knownNow[name]: the active spec knows it; others: what each other talent
-- spec knows, { { group = 1, known = { [name] = true } }, ... } in the order to ask them.
-- Returns "take" and the talent spec the macro belongs to, or "keep" and why:
--   "nospell" the macro names no spell (/say, /script, equipment), "known" the active spec knows one of them,
--   "unknown" no spec knows any (not learned yet at the trainer, an item, a typing error)
function ns.Decide(names, knownNow, others)
    if #names == 0 then
        return "keep", "nospell"
    end
    for _, name in ipairs(names) do
        if knownNow[name] then
            return "keep", "known"
        end
    end
    for _, other in ipairs(others) do
        for _, name in ipairs(names) do
            if other.known[name] then
                return "take", other.group
            end
        end
    end
    return "keep", "unknown"
end

-- The macros of a name (a slot tells only its macro's name, and several macros can share one)
function ns.Candidates(macros, name)
    local found = {}
    if type(name) ~= "string" or name == "" then
        return found
    end
    for _, macro in ipairs(macros) do
        if macro.name == name then
            found[#found + 1] = macro
        end
    end
    return found
end

-- The verdict on a slot's macro: every macro of its name must go for the slot's one to go, since the name does not
-- tell which of them it is. slotSpell: the spell the client says the slot shows (a spell like the text's ones), or
-- nil; knownNow(spell): whether the active spec knows it. Returns Decide's answers, "keep", "nomacro" without one
function ns.Verdict(candidates, slotSpell, knownNow, others)
    if #candidates == 0 then
        return "keep", "nomacro"
    end
    local group
    for _, macro in ipairs(candidates) do
        local spells = ns.ParseMacro(macro.body)
        local names, known = {}, {}
        for i, spell in ipairs(spells) do
            names[i] = spell.name
            known[spell.name] = knownNow(spell) and true or nil
        end
        if slotSpell and known[slotSpell.name] == nil then
            local listed = false
            for _, name in ipairs(names) do
                listed = listed or name == slotSpell.name
            end
            if not listed then
                names[#names + 1] = slotSpell.name
            end
            known[slotSpell.name] = knownNow(slotSpell) and true or nil
        end
        local verdict, detail = ns.Decide(names, known, others)
        if verdict ~= "take" then
            return verdict, detail
        end
        group = group or detail
    end
    return "take", group
end

-- True when every macro of a list has the same text
local function SameBodies(macros)
    for i = 2, #macros do
        if macros[i].body ~= macros[1].body then
            return false
        end
    end
    return true
end

-- The macro that was in a slot, once it is on the cursor: the one at the index the cursor names; when the cursor
-- names none, the only one the slot can mean (several with one text are the same to a record); nil when that
-- cannot be told
function ns.PickedMacro(macros, candidates, cursorIndex)
    for _, macro in ipairs(macros) do
        if macro.index == cursorIndex then
            return macro
        end
    end
    if #candidates > 0 and SameBodies(candidates) then
        return candidates[1]
    end
    return nil
end

--------------------------------------------------------------------------------
-- Records: the macros taken off, and their way back
--------------------------------------------------------------------------------

-- The macro a record means among the macros that exist now: found by its name, and by its text when several share
-- the name. Returns it, or nil when it is gone (deleted, renamed, or one of several namesakes with another text)
function ns.FindMacro(macros, name, body)
    local found = ns.Candidates(macros, name)
    if #found == 1 then
        return found[1]
    end
    for _, macro in ipairs(found) do
        if macro.body == body then
            return macro
        end
    end
    return nil
end

-- What happens to a record when its talent spec is active: slot is what its slot holds now, pushed whether that is
-- a spell the game put there on the swap, which gives way to the macro (FRV-1250).
-- Returns "place" and the macro to put there; "there" when the slot holds a macro of that name already (the game
-- or the player put it back); "drop" and "gone" when the macro no longer exists; "wait" and why ("filled": the slot
-- holds something else, "unreadable": the client does not tell what it holds)
function ns.PutBack(record, slot, macros, pushed)
    if slot == false then
        return "wait", "unreadable"
    end
    if slot and not pushed then
        if slot.type == "macro" and slot.text == record.name then
            return "there"
        end
    end
    local macro = ns.FindMacro(macros, record.name, record.body)
    if not macro then
        return "drop", "gone"
    end
    if slot and not pushed then
        return "wait", "filled"
    end
    return "place", macro
end

-- Hold a record for a talent spec, after the older ones: a slot can have several there, of macros of different names,
-- when one waited while another had its slot. An older one of the same macro comes out and is returned
function ns.AddHeld(held, group, record)
    local list = held[group]
    if not list then
        list = {}
        held[group] = list
    end
    local replaced
    for i = #list, 1, -1 do
        if list[i].slot == record.slot and list[i].name == record.name then
            replaced = table_remove(list, i)
        end
    end
    list[#list + 1] = record
    return replaced
end

-- Stop holding a slot's record of a macro for a talent spec; returns it, or nil
function ns.RemoveHeld(held, group, slot, name)
    local list = held[group]
    local removed
    if list then
        for i = #list, 1, -1 do
            if list[i].slot == slot and list[i].name == name then
                removed = table_remove(list, i)
            end
        end
        if #list == 0 then
            held[group] = nil
        end
    end
    return removed
end

--------------------------------------------------------------------------------
-- Spells the game pushes onto the bars
--------------------------------------------------------------------------------

-- A swap teaches the spec's talent spells again, and the game puts a spell it has just taught into an empty slot by
-- itself, also into one that is empty only because this AddOn took its macro off (FRV-1250)

-- Forget the pushes that came with no swap and are too old for one that is reported now
local function DropOldPushes(pushes, now)
    for i = #pushes, 1, -1 do
        if not pushes[i].swap and now - pushes[i].at > ns.PUSH_LEAD_SECONDS then
            table_remove(pushes, i)
        end
    end
end

-- Remember a push; inSwap: a swap's run has not happened yet, so the push belongs to the swap
function ns.NotePush(pushes, push, inSwap)
    DropOldPushes(pushes, push.at)
    push.swap = inSwap or nil
    pushes[#pushes + 1] = push
end

-- A swap is reported: the pushes shortly before it came with it
function ns.StartSwap(pushes, now)
    DropOldPushes(pushes, now)
    for _, push in ipairs(pushes) do
        push.swap = true
    end
end

-- True once every push has had the time to land in its slot
function ns.PushesLanded(pushes, now)
    for _, push in ipairs(pushes) do
        if now - push.at < ns.PUSH_LAND_SECONDS then
            return false
        end
    end
    return true
end

-- The swap's push a slot still holds, nil for anything else: the slot's newest push, when the slot holds that very
-- spell, by its ID or, under another rank's ID, by its name. number: the slot's number, slot: what it holds now,
-- nameOf(id): a spell's lower case name
function ns.SwapPush(pushes, number, slot, nameOf)
    if not slot or slot.type ~= "spell" then
        return nil
    end
    for i = #pushes, 1, -1 do
        local push = pushes[i]
        if push.swap and push.slot == number then
            if slot.id == push.spell or (push.name and nameOf(slot.id) == push.name) then
                return push
            end
            return nil
        end
    end
    return nil
end

-- True when a macro's commands name a spell (lower case); one that only its #showtooltip names does not count
function ns.CastsSpell(body, name)
    for _, spell in ipairs(ns.ParseMacro((body:gsub("#[^\r\n]*", "")))) do
        if spell.name == name then
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- When a run is due
--------------------------------------------------------------------------------

-- A run asked for at `requested` waits until the bars were quiet for `quiet` seconds (lastChange: the last change
-- of a slot, the spells or the macros), and no longer than maxWait
function ns.SettleDue(now, requested, lastChange, quiet, maxWait)
    if now - requested >= maxWait then
        return true
    end
    local since = requested
    if lastChange and lastChange > since then
        since = lastChange
    end
    return now - since >= quiet
end

--------------------------------------------------------------------------------
-- Chat texts
--------------------------------------------------------------------------------

-- Names in orange inside a yellow line
local function Names(list)
    return COLOR.ORANGE .. table_concat(list, ", ") .. COLOR.YELLOW
end

-- The line of a run that changed something, from the names of the macros taken off and put back:
-- "Took 1 macro off (Repentance), put 2 back (Holy Shock, Divine Favor)"; nil when neither happened
function ns.Summary(taken, put)
    local parts = {}
    if #taken > 0 then
        parts[#parts + 1] = string_format(L.SUMMARY_TOOK, #taken, #taken == 1 and L.MACRO or L.MACROS, Names(taken))
    end
    if #put > 0 then
        parts[#parts + 1] = string_format(L.SUMMARY_PUT, #put, Names(put))
    end
    if #parts == 0 then
        return nil
    end
    local text = table_concat(parts, ", ")
    return text:sub(1, 1):upper() .. text:sub(2)
end

-- The line for the records given up, from the names of their macros; nil without one
function ns.DroppedText(dropped)
    if #dropped == 0 then
        return nil
    end
    local parts = {}
    for i, name in ipairs(dropped) do
        parts[i] = string_format(L.DROP_GONE, name)
    end
    return string_format(L.SUMMARY_DROPPED, Names(parts))
end

-- The line for the records that wait because their slot is in use; nil without one
function ns.WaitingText(records)
    if #records == 0 then
        return nil
    end
    local parts = {}
    for i, record in ipairs(records) do
        parts[i] = string_format(L.WAIT_FILLED, Names({ record.name }), record.slot)
    end
    return table_concat(parts, ", ")
end

--------------------------------------------------------------------------------
-- The debug log
--------------------------------------------------------------------------------

-- What a slot holds as one text of the debug log
function ns.SlotText(slot)
    if slot == nil then
        return "empty"
    end
    if slot == false then
        return "unreadable"
    end
    return string_format("%s:%s:%s '%s' texture %s", tostring(slot.type), tostring(slot.id), tostring(slot.subType),
        tostring(slot.text or ""), tostring(slot.texture))
end

-- Add a line to the debug log; the last line of a full log says that it is full. Returns whether the line went in
function ns.AppendLog(log, line)
    local count = #log
    if count >= ns.LOG_LIMIT then
        return false
    end
    if count == ns.LOG_LIMIT - 1 then
        log[count + 1] = string_format("LOG FULL: %d lines, nothing more is written", ns.LOG_LIMIT)
        return false
    end
    log[count + 1] = line
    return true
end

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

-- Fill in and clean up the account's settings in place (they can hold anything after an edit)
function ns.CleanSettings(db)
    for key, value in pairs(ns.DEFAULTS) do
        if type(db[key]) ~= type(value) then
            db[key] = value
        end
    end
    local known = false
    for _, level in ipairs(ns.CHAT_LEVELS) do
        known = known or db.chat == level
    end
    if not known then
        db.chat = ns.DEFAULTS.chat
    end
    return db
end

-- A record as it is saved, or nil for anything else
local function CleanRecord(saved)
    if type(saved) ~= "table" or not ns.ValidSlot(saved.slot) or type(saved.name) ~= "string" or saved.name == ""
        or type(saved.body) ~= "string" then
        return nil
    end
    return { slot = saved.slot, name = saved.name, body = saved.body, told = saved.told == true or nil }
end

-- Sort records by their slot; those of one slot keep their order (the newest is the last one)
local function SortBySlot(records)
    local order = {}
    for i, record in ipairs(records) do
        order[record] = i
    end
    table_sort(records, function(a, b)
        if a.slot ~= b.slot then
            return a.slot < b.slot
        end
        return order[a] < order[b]
    end)
end

-- The character's saved data (ForeverSpecBarsDB) cleaned into a new table:
--   held[group]: the records of the macros taken off, by the talent spec they go back in, one per slot and macro
--   name, by slot
--   known[group][name]: the macros' spells seen known while that talent spec was active
--   last: what the last run took off, each record with its group (/fsb undo)
--   debug, log: the debug log, on or off, and its lines (at most LOG_LIMIT)
function ns.CleanCharacter(saved)
    local db = { version = 1, held = {}, known = {}, last = {}, debug = false, log = {} }
    if type(saved) ~= "table" then
        return db
    end
    if type(saved.held) == "table" then
        for group, list in pairs(saved.held) do
            if ns.ValidGroup(group) and type(list) == "table" then
                for _, entry in ipairs(list) do
                    local record = CleanRecord(entry)
                    if record then
                        ns.AddHeld(db.held, group, record)
                    end
                end
                if db.held[group] then
                    SortBySlot(db.held[group])
                end
            end
        end
    end
    if type(saved.known) == "table" then
        for group, names in pairs(saved.known) do
            if ns.ValidGroup(group) and type(names) == "table" then
                local known = {}
                for name, value in pairs(names) do
                    if type(name) == "string" and name ~= "" and value == true then
                        known[name] = true
                    end
                end
                db.known[group] = known
            end
        end
    end
    if type(saved.last) == "table" then
        for _, entry in ipairs(saved.last) do
            local record = CleanRecord(entry)
            if record and ns.ValidGroup(entry.group) then
                record.group = entry.group
                db.last[#db.last + 1] = record
            end
        end
    end
    db.debug = saved.debug == true
    if type(saved.log) == "table" then
        for _, line in ipairs(saved.log) do
            if type(line) == "string" and #db.log < ns.LOG_LIMIT then
                db.log[#db.log + 1] = line
            end
        end
    end
    return db
end

-- Forget the remembered spells that no macro names any more (inUse[name]: named by a macro that exists or by a
-- record); a talent spec left without one goes too. Returns how many names went
function ns.PruneKnown(known, inUse)
    local removed = 0
    for group, names in pairs(known) do
        for name in pairs(names) do
            if not inUse[name] then
                names[name] = nil
                removed = removed + 1
            end
        end
        if next(names) == nil then
            known[group] = nil
        end
    end
    return removed
end
