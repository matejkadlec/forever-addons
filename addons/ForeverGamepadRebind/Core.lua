local _, ns = ...

-- The pure logic, no game calls (tested in tests/forevergamepadrebind/core_test.lua): the default layout of FRV-227,
-- the names of pad buttons, chords and keyboard keys, the table's rows (those of the default layout, less the removed
-- ones, and the added ones, FRV-594) and how a set of settings holds them, and the plan of a Save: which row's
-- chord becomes the second keybinding of its keyboard key's action, which keybinding this AddOn wrote earlier comes
-- out, and why a row cannot be written (nothing is ever overwritten). The keybindings come in through a reader that
-- ForeverGamepadRebind.lua makes from the game's binding functions:
--   reader.action(key) -> the action bound to the key ("" for none), reader.keys(action) -> its keys, first one first
-- A chord is the key string of the game: modifiers in the order ALT, CTRL, SHIFT, then the pad button ("CTRL-PAD3").
-- With the Gamepad UI the game reports LT as SHIFT and RT as CTRL (GAMEPAD_MOD_LEFT / GAMEPAD_MOD_RIGHT in
-- Blizzard_SharedXML/Shared/GamepadConstants.lua), so "LT + X" is "SHIFT-PAD3".

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local tostring = tostring
local table_sort = table.sort
local table_concat = table.concat
local string_format = string.format

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000",
    GREEN = "|cFF20FF20",
    GREY = "|cFF9D9D9D",
    WHITE = "|cFFFFFFFF"
}
ns.COLOR = COLOR

-- The right mouse button's row: a keybinding cannot click a mouse button, so its chord runs Interact With Mouseover
-- (Blizzard_FrameXML/Bindings_Camelot.xml), the closest action for the world
ns.RIGHT_CLICK_KEY = "BUTTON2"
ns.RIGHT_CLICK_ACTION = "INTERACTMOUSEOVER"

-- The default layout (FRV-227) in table order: a keyboard key and the pad button or chord its action gets as the
-- second keybinding. X = PAD3, A = PAD1, B = PAD2, Y = PAD4; LT = SHIFT-, RT = CTRL-
ns.DEFAULT_ROWS = {
    { key = "1", chord = "PAD3" },
    { key = "2", chord = "PAD1" },
    { key = "3", chord = "PAD2" },
    { key = "4", chord = "PAD4" },
    { key = "ALT-1", chord = "PADDLEFT" },
    { key = "ALT-2", chord = "PADDDOWN" },
    { key = "ALT-3", chord = "PADDRIGHT" },
    { key = "ALT-4", chord = "PADDUP" },
    { key = "SHIFT-1", chord = "CTRL-PAD3" },
    { key = "SHIFT-2", chord = "CTRL-PAD1" },
    { key = "SHIFT-3", chord = "CTRL-PAD2" },
    { key = "SHIFT-4", chord = "CTRL-PAD4" },
    { key = "CTRL-1", chord = "CTRL-PADDLEFT" },
    { key = "CTRL-2", chord = "CTRL-PADDDOWN" },
    { key = "CTRL-3", chord = "CTRL-PADDRIGHT" },
    { key = "CTRL-4", chord = "CTRL-PADDUP" },
    { key = "BUTTON2", chord = "SHIFT-PAD3" },
    { key = "TAB", chord = "SHIFT-PAD1" },
    { key = "SEMICOLON", chord = "SHIFT-PAD2" },
    { key = "G", chord = "SHIFT-PAD4" },
    { key = "R", chord = "SHIFT-PADDLEFT" },
    { key = "F", chord = "SHIFT-PADDDOWN" },
    { key = "X", chord = "SHIFT-PADDRIGHT" },
    { key = "Y", chord = "SHIFT-PADDUP" },
    { key = "F1", chord = "PADLSHOULDER" },
    { key = "F2", chord = "PADRSHOULDER" },
    { key = "ALT-F1", chord = "CTRL-PADLSHOULDER" },
    { key = "B", chord = "SHIFT-PADRSHOULDER" },
    { key = "I", chord = "PADBACK" }
}
local DEFAULT_CHORDS = {}
for _, row in ipairs(ns.DEFAULT_ROWS) do
    DEFAULT_CHORDS[row.key] = row.chord
end

-- The semicolon key's row of the default layout, and what the game calls that key (its keybindings file says ";")
local SEMICOLON_ROW, SEMICOLON_KEY = "SEMICOLON", ";"

-- What a set of settings holds for a row of the default layout that was removed, and for a free place of an added one
ns.NO_ROW = "none"
-- The places a set has for added rows: the shared settings code knows only settings declared by their path
ns.MAX_ADDED = 40

-- The pad buttons of the pick list, in its order (the triggers are modifiers, not buttons of their own)
ns.BUTTONS = { "PAD3", "PAD1", "PAD2", "PAD4", "PADDLEFT", "PADDDOWN", "PADDRIGHT", "PADDUP", "PADLSHOULDER",
    "PADRSHOULDER", "PADBACK", "PADFORWARD", "PADLSTICK", "PADRSTICK" }
-- The pick list's modifier groups: alone, with LT, with RT, with both
ns.PICK_MODIFIERS = { {}, { SHIFT = true }, { CTRL = true }, { CTRL = true, SHIFT = true } }
-- Every button of a pad the client names but the triggers (Blizzard_SharedXML/SharedConstants.lua, KEY_PAD...)
local PAD_BUTTONS = { "PAD1", "PAD2", "PAD3", "PAD4", "PAD5", "PAD6", "PADDLEFT", "PADDDOWN", "PADDRIGHT", "PADDUP",
    "PADLSHOULDER", "PADRSHOULDER", "PADLSTICK", "PADRSTICK", "PADLSTICKUP", "PADLSTICKRIGHT", "PADLSTICKDOWN",
    "PADLSTICKLEFT", "PADRSTICKUP", "PADRSTICKRIGHT", "PADRSTICKDOWN", "PADRSTICKLEFT", "PADPADDLE1", "PADPADDLE2",
    "PADPADDLE3", "PADPADDLE4", "PADFORWARD", "PADBACK", "PADSYSTEM", "PADSOCIAL" }

-- The triggers and the modifier each one is: pressed alone they make no chord
ns.TRIGGERS = { PADLTRIGGER = "SHIFT", PADRTRIGGER = "CTRL" }
-- Every key the game may report for a trigger pressed alone or with the other one held
ns.TRIGGER_KEYS = {
    PADLTRIGGER = { "PADLTRIGGER", "SHIFT-PADLTRIGGER", "CTRL-PADLTRIGGER", "CTRL-SHIFT-PADLTRIGGER" },
    PADRTRIGGER = { "PADRTRIGGER", "CTRL-PADRTRIGGER", "SHIFT-PADRTRIGGER", "CTRL-SHIFT-PADRTRIGGER" }
}

-- The modifiers of a chord, in the game's order; a keyboard key can have the Mac's Cmd too
-- (CreateKeyChordStringUsingMetaKeyState in Blizzard_SharedXML/BindingUtil.lua)
local MOD_ORDER = { "ALT", "CTRL", "SHIFT" }
local MOD_RANK = { ALT = 1, CTRL = 2, SHIFT = 3 }
local KEY_MOD_ORDER = { "ALT", "CTRL", "SHIFT", "META" }
-- What is no key of a row: a modifier alone, Escape (it cancels), the left mouse button, a key the client cannot name
local NO_KEYS = { UNKNOWN = true, ESCAPE = true, BUTTON1 = true, ALT = true, CTRL = true, SHIFT = true, META = true,
    LALT = true, RALT = true, LCTRL = true, RCTRL = true, LSHIFT = true, RSHIFT = true, LMETA = true, RMETA = true }
-- The mouse buttons a row can be added for, by their names in a click
local MOUSE_KEYS = { RightButton = "BUTTON2", MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

--------------------------------------------------------------------------------
-- Chords and keys
--------------------------------------------------------------------------------

-- The parts of a key string ("CTRL-PAD3" -> { "CTRL", "PAD3" }); nil for an empty part ("CTRL--")
local function Parts(text)
    if type(text) ~= "string" or text == "" or text:sub(1, 1) == "-" or text:sub(-1) == "-"
        or text:find("--", 1, true) then
        return nil
    end
    local parts = {}
    for part in text:gmatch("[^%-]+") do
        parts[#parts + 1] = part
    end
    return parts
end

-- A chord's pad button and its modifiers ({ SHIFT = true, ... }); nil when it is no chord of a pad button
-- (modifiers out of order or twice, a trigger as the button, no PAD button)
function ns.ParseChord(chord)
    local parts = Parts(chord)
    if not parts then
        return nil
    end
    local button = parts[#parts]
    if not button:match("^PAD%w+$") or ns.TRIGGERS[button] then
        return nil
    end
    local mods, last = {}, 0
    for i = 1, #parts - 1 do
        local rank = MOD_RANK[parts[i]]
        if not rank or rank <= last then
            return nil
        end
        last = rank
        mods[parts[i]] = true
    end
    return button, mods
end

-- The key string of a pad button with modifiers ("PAD3", { SHIFT = true } -> "SHIFT-PAD3")
function ns.BuildChord(button, mods)
    local parts = {}
    for _, mod in ipairs(MOD_ORDER) do
        if mods and mods[mod] then
            parts[#parts + 1] = mod
        end
    end
    parts[#parts + 1] = button
    return table_concat(parts, "-")
end

-- A pad button as the table shows it, by the "Button names" in use ("PAD3" -> "X", "Square"; an unknown one keeps its
-- game name). ns.ButtonNames (ForeverGamepadRebind.lua) tells which names those are
function ns.ButtonLabel(button)
    local names = L.BUTTON_NAME_SETS[ns.ButtonNames and ns.ButtonNames()] or L.BUTTON_NAME_SETS.xbox
    return names[button] or button
end

-- A modifier held with a pad button: the triggers by the pad's names ("LT", "L2"), the keyboard's Alt
local MOD_TRIGGERS = { SHIFT = "PADLTRIGGER", CTRL = "PADRTRIGGER" }
function ns.ModLabel(mod)
    return MOD_TRIGGERS[mod] and ns.ButtonLabel(MOD_TRIGGERS[mod]) or mod == "ALT" and L.ALT_NAME or mod
end

-- A chord as the table shows it ("SHIFT-PAD3" -> "LT + X", "CTRL-SHIFT-PADDUP" -> "LT + RT + D-pad Up"); a key
-- string that is no chord stays as it is, "" stays ""
function ns.ChordLabel(chord)
    if chord == nil or chord == "" then
        return ""
    end
    local button, mods = ns.ParseChord(chord)
    if not button then
        local parts = Parts(chord)
        local last = parts and parts[#parts]
        -- a trigger pressed with modifiers (debug lines): "SHIFT-PADLTRIGGER" -> "LT (with LT)"
        if last and ns.TRIGGERS[last] then
            local held = {}
            for i = 1, #parts - 1 do
                held[#held + 1] = ns.ModLabel(parts[i])
            end
            local text = ns.ButtonLabel(last)
            return #held > 0 and (text .. " (with " .. table_concat(held, " + ") .. ")") or text
        end
        return chord
    end
    local parts = {}
    -- Alt first, then LT, then RT, as the pad's hands read them
    for _, mod in ipairs({ "ALT", "SHIFT", "CTRL" }) do
        if mods[mod] then
            parts[#parts + 1] = ns.ModLabel(mod)
        end
    end
    parts[#parts + 1] = ns.ButtonLabel(button)
    return table_concat(parts, " + ")
end

-- The name of a group of the pick list ("Alone", "With LT", "With LT + RT")
function ns.PickLabel(mods)
    local held = {}
    for _, mod in ipairs({ "SHIFT", "CTRL" }) do
        if mods[mod] then
            held[#held + 1] = ns.ModLabel(mod)
        end
    end
    return #held > 0 and string_format(L.PICK_WITH, table_concat(held, " + ")) or L.PICK_ALONE
end

-- What a row can hold, as the shared settings code checks it: no button (""), or a pad button with any modifiers; and
-- that the row was removed (ns.NO_ROW). Their names change with "Button names": ns.DescribeChord
ns.CHORD_CHOICES = { { value = "" }, { value = ns.NO_ROW } }
local IS_CHORD = {}
for _, button in ipairs(PAD_BUTTONS) do
    for bits = 0, 7 do
        local chord = ns.BuildChord(button, { SHIFT = bits % 2 == 1, CTRL = bits % 4 >= 2, ALT = bits >= 4 })
        IS_CHORD[chord] = true
        ns.CHORD_CHOICES[#ns.CHORD_CHOICES + 1] = { value = chord }
    end
end

-- True for a chord a row can hold
function ns.IsChord(chord)
    return IS_CHORD[chord] == true
end

-- A key string as its key and its modifiers in the game's order ("SHIFT-1" -> "1", { "SHIFT" }; the minus key is "-",
-- with Shift "SHIFT--"). What is no key string comes back with the rest of it as the key
local function SplitKey(key)
    local mods = {}
    for _, mod in ipairs(KEY_MOD_ORDER) do
        if #key > #mod + 1 and key:sub(1, #mod + 1) == mod .. "-" then
            mods[#mods + 1] = mod
            key = key:sub(#mod + 2)
        end
    end
    return key, mods
end

-- A keyboard key as the table shows it ("SHIFT-1" -> "Shift-1", "BUTTON2" -> "Right mouse button", "SEMICOLON" -> ";")
function ns.KeyLabel(key)
    if type(key) ~= "string" then
        return ""
    end
    local base, mods = SplitKey(key)
    local out = {}
    for i, mod in ipairs(mods) do
        out[i] = L.KEY_MOD_NAMES[mod]
    end
    out[#out + 1] = L.KEY_NAMES[base] or base
    return table_concat(out, "-")
end

-- True for the key string of a keyboard key (or a mouse button) a row can be for. Typed or imported text can be
-- anything: no blanks, control characters, markup or small letters, no pad button, the modifiers in the game's order.
-- A keyboard's own letters (the Czech ones, FRV-594) come as UTF-8 and are fine
function ns.IsKey(key)
    if type(key) ~= "string" or #key > 40 or key:find("[%z\1-\32\127|a-z]") then
        return false
    end
    local base = SplitKey(key)
    if base == "" or NO_KEYS[base] or base:find("^PAD%w") then
        return false
    end
    return base == "-" or not base:find("-", 1, true)
end

-- True for a key of the default layout; its row keeps its place in the table
function ns.IsDefaultKey(key)
    return DEFAULT_CHORDS[key] ~= nil
end

-- The row key of a key (or a mouse button's click name) that was pressed with modifiers held ({ SHIFT = true, ... });
-- nil when no row can be for it (a modifier alone)
function ns.PressedKey(key, held)
    if type(key) ~= "string" then
        return nil
    end
    local parts = {}
    for _, mod in ipairs(KEY_MOD_ORDER) do
        if held[mod] then
            parts[#parts + 1] = mod
        end
    end
    parts[#parts + 1] = MOUSE_KEYS[key] or key
    local pressed = table_concat(parts, "-")
    if pressed == SEMICOLON_KEY then
        return SEMICOLON_ROW
    end
    return ns.IsKey(pressed) and pressed or nil
end

-- A keybinding's key as the table shows it: a chord of the pad as a chord ("LT + X"), any other key as a key
function ns.AnyKeyLabel(key)
    if ns.ParseChord(key) then
        return ns.ChordLabel(key)
    end
    return ns.KeyLabel(key)
end

--------------------------------------------------------------------------------
-- The saved rows
--------------------------------------------------------------------------------

-- The table's rows: { [keyboard key] = chord or "" (no gamepad button) }; a key without an entry has no row. A set of
-- settings holds them in two parts (SettingsList.lua): rows[key] for every key of the default layout (ns.NO_ROW: removed),
-- and added["1"] to added["40"], a text per added row: the key, a blank and its chord ("Q SHIFT-PAD1"; "Q": no button)

-- The part of the default layout in a set: every key of it. A broken or missing entry takes its default; "" (a cleared
-- row) and ns.NO_ROW are kept; other keys are dropped
function ns.CleanRows(saved)
    local rows = {}
    for _, row in ipairs(ns.DEFAULT_ROWS) do
        local chord = type(saved) == "table" and saved[row.key] or nil
        if chord == "" or chord == ns.NO_ROW or (type(chord) == "string" and ns.IsChord(chord)) then
            rows[row.key] = chord
        else
            rows[row.key] = row.chord
        end
    end
    return rows
end

-- The key and the chord of an added row's text; nil when it is none (a free place, a broken text, a key whose row is one
-- of the default layout). A broken chord leaves the row without a button
function ns.ParseAdded(text)
    if type(text) ~= "string" then
        return nil
    end
    local key, chord = text:match("^([^ ]+) ?([^ ]*)$")
    if not ns.IsKey(key) or ns.IsDefaultKey(key) or key == SEMICOLON_KEY then
        return nil
    end
    return key, ns.IsChord(chord) and chord or ""
end

-- The rows of a set of settings
function ns.RowsOf(set)
    local rows = {}
    for key, chord in pairs(ns.CleanRows(set.rows)) do
        if chord ~= ns.NO_ROW then
            rows[key] = chord
        end
    end
    local added = type(set.added) == "table" and set.added or {}
    for place = 1, ns.MAX_ADDED do
        local key, chord = ns.ParseAdded(added[tostring(place)])
        -- a key twice (an edited text): the first one counts
        if key and rows[key] == nil then
            rows[key] = chord
        end
    end
    return rows
end

-- The added rows' keys: by the key, then the ones with modifiers after the one without
function ns.AddedKeys(rows)
    local keys = {}
    for key in pairs(rows) do
        if not DEFAULT_CHORDS[key] then
            keys[#keys + 1] = key
        end
    end
    table_sort(keys, function(a, b)
        local baseA, baseB = SplitKey(a), SplitKey(b)
        if baseA ~= baseB then
            return baseA < baseB
        elseif #a ~= #b then
            return #a < #b
        end
        return a < b
    end)
    return keys
end

-- Rows as a set of settings holds them: { [path of the setting] = value } for every one of them
function ns.RowSettings(rows)
    local values = {}
    for _, row in ipairs(ns.DEFAULT_ROWS) do
        values["rows." .. row.key] = rows[row.key] or ns.NO_ROW
    end
    local keys = ns.AddedKeys(rows)
    for place = 1, ns.MAX_ADDED do
        local key = keys[place]
        local chord = key and rows[key]
        values["added." .. place] = not key and ns.NO_ROW or chord == "" and key or key .. " " .. chord
    end
    return values
end

-- What the settings of a row say (an import's preview): of one of the default layout, of an added one
function ns.DescribeChord(chord)
    return chord == ns.NO_ROW and L.NO_ROW or chord == "" and L.PICK_CLEAR or ns.ChordLabel(chord)
end

function ns.DescribeAdded(text)
    local key, chord = ns.ParseAdded(text)
    return key and string_format(L.ADDED_ROW, ns.KeyLabel(key), ns.DescribeChord(chord)) or L.NO_ROW
end

-- The default rows
function ns.DefaultRows()
    return ns.CleanRows(nil)
end

-- The rows with no gamepad button at all: what the keybindings hold of the table while the AddOn is off
function ns.ClearedRows()
    local rows = {}
    for _, row in ipairs(ns.DEFAULT_ROWS) do
        rows[row.key] = ""
    end
    return rows
end

-- A copy of rows
function ns.CopyRows(rows)
    local copy = {}
    for key, chord in pairs(rows) do
        copy[key] = chord
    end
    return copy
end

-- True when two tables have the same rows with the same chords
function ns.SameRows(a, b)
    for key, chord in pairs(a) do
        if b[key] ~= chord then
            return false
        end
    end
    for key in pairs(b) do
        if a[key] == nil then
            return false
        end
    end
    return true
end

-- True when two tables ask for the same keybindings: a row without a button is as good as none
function ns.SameChords(a, b)
    for key, chord in pairs(a) do
        if (b[key] or "") ~= chord then
            return false
        end
    end
    for key, chord in pairs(b) do
        if (a[key] or "") ~= chord then
            return false
        end
    end
    return true
end

-- Rows as the table's list: those of the default layout in its order, then the added ones: { { key, chord }, ... }
function ns.RowList(rows)
    local list = {}
    for _, row in ipairs(ns.DEFAULT_ROWS) do
        if rows[row.key] then
            list[#list + 1] = { key = row.key, chord = rows[row.key] }
        end
    end
    for _, key in ipairs(ns.AddedKeys(rows)) do
        list[#list + 1] = { key = key, chord = rows[key] }
    end
    return list
end

-- The rows that were written into the keybindings last, cleaned: what is no row is dropped
function ns.CleanRecord(saved)
    local rows = {}
    for key, chord in pairs(saved) do
        if (ns.IsDefaultKey(key) or ns.IsKey(key)) and (chord == "" or ns.IsChord(chord)) then
            rows[key] = chord
        end
    end
    return rows
end

-- What this AddOn wrote, cleaned: { [chord] = action } with strings only
function ns.CleanWritten(saved)
    local written = {}
    if type(saved) ~= "table" then
        return written
    end
    for chord, action in pairs(saved) do
        if type(chord) == "string" and type(action) == "string" and chord ~= "" and action ~= "" then
            written[chord] = action
        end
    end
    return written
end

--------------------------------------------------------------------------------
-- The plan of a Save
--------------------------------------------------------------------------------

local function Action(reader, key)
    local action = reader.action(key)
    if type(action) ~= "string" then
        return ""
    end
    return action
end

-- The action a row's keyboard key runs
local function RowAction(reader, key)
    if key == ns.RIGHT_CLICK_KEY then
        return ns.RIGHT_CLICK_ACTION
    end
    local action = Action(reader, key)
    if action == "" and key == SEMICOLON_ROW then
        return Action(reader, SEMICOLON_KEY)
    end
    return action
end

local function SortedKeys(map)
    local keys = {}
    for key in pairs(map) do
        keys[#keys + 1] = key
    end
    table_sort(keys)
    return keys
end

-- The plan for a list of rows (ns.RowList) against the keybindings in use (the reader) and what this AddOn wrote
-- there ({ [chord] = action }):
--   plan.rows[i] = { key, chord, action, state, mine, other, others } with state
--     "none" (no gamepad button), "unbound" (nothing is bound to the keyboard key), "duplicate" (the chord is in
--     another row too), "taken" (the chord runs another action: other), "full" (the action has two keybindings
--     besides the chord: others), "bound" (the chord runs the action already; mine when this AddOn wrote it),
--     "write" (Save writes it as the action's second keybinding)
--   plan.write = { { chord, action } }   keybindings Save writes
--   plan.remove = { { chord, action } }  keybindings this AddOn wrote that no row wants any more (they still run
--                                        the action it wrote): Save removes them
--   plan.forget = { chord }              keybindings this AddOn wrote that were changed since (in Options): no
--                                        longer its own, Save forgets them and never touches them
function ns.Plan(rows, reader, written)
    written = written or {}
    local plan = { rows = {}, write = {}, remove = {}, forget = {} }
    local uses = {}
    for i, row in ipairs(rows) do
        local action = RowAction(reader, row.key)
        plan.rows[i] = { key = row.key, chord = row.chord or "", action = action }
        if row.chord and row.chord ~= "" then
            uses[row.chord] = (uses[row.chord] or 0) + 1
        end
    end

    -- the chords the rows want for their actions
    local wanted = {}
    for _, r in ipairs(plan.rows) do
        if r.chord ~= "" and r.action ~= "" and uses[r.chord] == 1 then
            wanted[r.chord] = r.action
        end
    end

    -- what this AddOn wrote: changed since -> forgotten; no longer wanted -> removed
    local removed = {}
    for _, chord in ipairs(SortedKeys(written)) do
        local action = written[chord]
        if Action(reader, chord) ~= action then
            plan.forget[#plan.forget + 1] = chord
        elseif wanted[chord] ~= action then
            plan.remove[#plan.remove + 1] = { chord = chord, action = action }
            removed[chord] = action
        end
    end

    -- chords this plan writes already, per action: they count as keybindings of the later rows of that action (the
    -- right mouse button's row runs Interact With Mouseover, which a keyboard key of the table may run too)
    local queued = {}
    for _, r in ipairs(plan.rows) do
        if r.chord == "" then
            r.state = "none"
        elseif r.action == "" then
            r.state = "unbound"
        elseif uses[r.chord] > 1 then
            r.state = "duplicate"
        else
            local current = removed[r.chord] and "" or Action(reader, r.chord)
            if current == r.action then
                r.state = "bound"
                r.mine = written[r.chord] == r.action
            elseif current ~= "" then
                r.state = "taken"
                r.other = current
            else
                -- the action's keybindings besides the chord and besides those of its that Save removes, and the
                -- chords this Save writes for it in earlier rows
                local others = {}
                for _, key in ipairs(reader.keys(r.action) or {}) do
                    if key ~= r.chord and removed[key] ~= r.action then
                        others[#others + 1] = key
                    end
                end
                for _, chord in ipairs(queued[r.action] or {}) do
                    others[#others + 1] = chord
                end
                if #others >= 2 then
                    r.state = "full"
                    r.others = others
                else
                    r.state = "write"
                    plan.write[#plan.write + 1] = { chord = r.chord, action = r.action }
                    queued[r.action] = queued[r.action] or {}
                    table.insert(queued[r.action], r.chord)
                end
            end
        end
    end
    return plan
end

-- Whether the player is told at login that a table is not in the keybindings: it differs from the one written there
-- last (lastRows, nil: none written since 1.2.0; then only a character's own table is told of), and writing it would
-- change something. rows: the table wanted there, every row cleared while the AddOn is off; plan: its plan
function ns.NeedsApply(rows, lastRows, isOwn, plan)
    if #plan.write + #plan.remove == 0 then
        return false
    end
    if lastRows then
        return not ns.SameChords(rows, lastRows)
    end
    return isOwn
end

-- The override keybindings that make the table win over the Gamepad UI: every row whose chord runs its action
function ns.Overrides(plan)
    local list = {}
    for _, r in ipairs(plan.rows) do
        if r.state == "bound" then
            list[#list + 1] = { chord = r.chord, action = r.action }
        end
    end
    return list
end

-- The trigger keys to block, so the Gamepad UI's action set switching does not fire on top of the table: LT's
-- when a chord holds LT (SHIFT), RT's when one holds RT (CTRL)
function ns.BlockedKeys(overrides)
    local need = {}
    for _, entry in ipairs(overrides) do
        local _, mods = ns.ParseChord(entry.chord)
        if mods then
            if mods.SHIFT then
                need.PADLTRIGGER = true
            end
            if mods.CTRL then
                need.PADRTRIGGER = true
            end
        end
    end
    local keys = {}
    for _, trigger in ipairs({ "PADLTRIGGER", "PADRTRIGGER" }) do
        if need[trigger] then
            for _, key in ipairs(ns.TRIGGER_KEYS[trigger]) do
                keys[#keys + 1] = key
            end
        end
    end
    return keys
end

-- The status of a row in the table: its text and color. nameOf(action) gives an action's name; removing is true
-- when its action has a keybinding of this AddOn that goes; button: what writes the keybindings, Save or Apply; isOff:
-- the AddOn is off, so that button binds nothing and takes out what is still bound
function ns.RowStatus(r, nameOf, removing, button, isOff)
    local state = r.state
    if isOff and (state == "write" or state == "bound" and r.mine) then
        if removing then
            return string_format(L.STATUS_REMOVE, button), COLOR.YELLOW
        end
        return L.STATUS_OFF, COLOR.GREY
    elseif state == "none" then
        if removing then
            return string_format(L.STATUS_REMOVE, button), COLOR.YELLOW
        end
        return L.STATUS_NONE, COLOR.GREY
    elseif state == "unbound" then
        return string_format(L.STATUS_UNBOUND, ns.KeyLabel(r.key)), COLOR.RED
    elseif state == "duplicate" then
        return string_format(L.STATUS_DUPLICATE, ns.ChordLabel(r.chord)), COLOR.RED
    elseif state == "taken" then
        return string_format(L.STATUS_TAKEN, ns.ChordLabel(r.chord), nameOf(r.other)), COLOR.RED
    elseif state == "full" then
        return string_format(L.STATUS_FULL, nameOf(r.action), ns.AnyKeyLabel(r.others[1]),
            ns.AnyKeyLabel(r.others[2])), COLOR.RED
    elseif state == "bound" then
        if r.mine then
            return L.STATUS_BOUND, COLOR.GREEN
        end
        return L.STATUS_BOUND_OTHER, COLOR.ORANGE
    end
    return string_format(L.STATUS_WRITE, button), COLOR.WHITE
end

-- Counts of a plan's rows for the chat line of a Save: written now, removed, not possible
function ns.PlanCounts(plan)
    local blocked = 0
    for _, r in ipairs(plan.rows) do
        if r.state == "unbound" or r.state == "duplicate" or r.state == "taken" or r.state == "full" then
            blocked = blocked + 1
        end
    end
    return #plan.write, #plan.remove, blocked
end
