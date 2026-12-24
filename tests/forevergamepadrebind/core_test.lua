local H = require("harness")

-- ForeverGamepadRebind's pure logic (Core.lua, FRV-227): the default layout is the ticket's table, chords and keys
-- as the table shows them, which key strings are chords of a pad button, the saved rows' cleanup, and the plan of a
-- Save: a chord becomes the second keybinding of its keyboard key's action, nothing is ever overwritten (a chord
-- that runs another action, an action with two keybindings already, a key with nothing bound, a chord in two rows),
-- only what this AddOn wrote is removed (and only while it still runs what it wrote), the right mouse button's row
-- runs Interact With Mouseover; the override keybindings, the blocked trigger keys and the statuses. Rows added and
-- removed, how a set of settings holds them, which keys a row can be for, and the three sets of button names (FRV-594).

local ns = H.LoadAddon("addons/ForeverGamepadRebind", { "Locale.lua", "Core.lua" })

-- A reader over a fake keybinding set: { [key] = action }, keys of an action in the order they were bound
local function Reader(bindings, order)
    return {
        action = function(key)
            return bindings[key] or ""
        end,
        keys = function(action)
            local keys = {}
            for _, key in ipairs(order or {}) do
                if bindings[key] == action then
                    keys[#keys + 1] = key
                end
            end
            return keys
        end
    }
end

-- Rows for the plan: { { key, chord } } from a list of pairs
local function Rows(pairsList)
    local rows = {}
    for i, entry in ipairs(pairsList) do
        rows[i] = { key = entry[1], chord = entry[2] }
    end
    return rows
end

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("the default layout is the ticket's table, in its order", function()
    local expected = {
        { "1", "X" }, { "2", "A" }, { "3", "B" }, { "4", "Y" },
        { "Alt-1", "D-pad Left" }, { "Alt-2", "D-pad Down" }, { "Alt-3", "D-pad Right" }, { "Alt-4", "D-pad Up" },
        { "Shift-1", "RT + X" }, { "Shift-2", "RT + A" }, { "Shift-3", "RT + B" }, { "Shift-4", "RT + Y" },
        { "Ctrl-1", "RT + D-pad Left" }, { "Ctrl-2", "RT + D-pad Down" }, { "Ctrl-3", "RT + D-pad Right" },
        { "Ctrl-4", "RT + D-pad Up" },
        { "Right mouse button", "LT + X" }, { "Tab", "LT + A" }, { ";", "LT + B" }, { "G", "LT + Y" },
        { "R", "LT + D-pad Left" }, { "F", "LT + D-pad Down" }, { "X", "LT + D-pad Right" }, { "Y", "LT + D-pad Up" },
        { "F1", "LB" }, { "F2", "RB" }, { "Alt-F1", "RT + LB" }, { "B", "LT + RB" }, { "I", "View" }
    }
    H.eq(#ns.DEFAULT_ROWS, #expected, "rows")
    for i, row in ipairs(ns.DEFAULT_ROWS) do
        H.eq(ns.KeyLabel(row.key), expected[i][1], "row " .. i .. " key")
        H.eq(ns.ChordLabel(row.chord), expected[i][2], "row " .. i .. " chord")
    end
    -- the game's names of the ticket (GamepadConstants.lua): X = PAD3, LT = SHIFT, RT = CTRL
    H.eq(ns.DEFAULT_ROWS[1].chord, "PAD3")
    H.eq(ns.DEFAULT_ROWS[9].chord, "CTRL-PAD3")
    H.eq(ns.DEFAULT_ROWS[17].chord, "SHIFT-PAD3")
    H.eq(ns.DEFAULT_ROWS[28].chord, "SHIFT-PADRSHOULDER")
    H.eq(ns.DEFAULT_ROWS[29].chord, "PADBACK")
    -- no chord twice, every chord a chord of a pad button
    local seen = {}
    for _, row in ipairs(ns.DEFAULT_ROWS) do
        H.eq(seen[row.chord], nil, row.chord .. " once")
        seen[row.chord] = true
        H.eq(ns.ParseChord(row.chord) ~= nil, true, row.chord .. " parses")
    end
    -- the deliberately unmapped PvP keys are not in it
    for _, key in ipairs({ "SHIFT-Q", "SHIFT-E", "SHIFT-R", "SHIFT-F", "ALT-Q", "ALT-E" }) do
        for _, row in ipairs(ns.DEFAULT_ROWS) do
            H.eq(row.key ~= key, true, key .. " unmapped")
        end
    end
end)

H.test("chords of a pad button: modifiers in the game's order, no trigger as the button", function()
    local button, mods = ns.ParseChord("CTRL-SHIFT-PADDUP")
    H.eq(button, "PADDUP")
    H.same(mods, { CTRL = true, SHIFT = true })
    H.same({ ns.ParseChord("PAD3") }, { "PAD3", {} })
    H.same({ ns.ParseChord("ALT-PAD1") }, { "PAD1", { ALT = true } })
    for _, bad in ipairs({ "", "SHIFT", "PADLTRIGGER", "SHIFT-PADRTRIGGER", "SHIFT-CTRL-PAD3", "SHIFT-SHIFT-PAD3",
        "CTRL--PAD3", "-PAD3", "PAD3-", "Q", "SHIFT-Q", "META-PAD3", "BUTTON2" }) do
        H.eq(ns.ParseChord(bad), nil, "'" .. bad .. "'")
    end
    H.eq(ns.ParseChord(nil), nil, "nil")
    H.eq(ns.ParseChord(5), nil, "a number")
    H.eq(ns.BuildChord("PAD3", { SHIFT = true, CTRL = true, ALT = true }), "ALT-CTRL-SHIFT-PAD3")
    H.eq(ns.BuildChord("PAD3", {}), "PAD3")
    H.eq(ns.BuildChord("PAD3", nil), "PAD3")
end)

H.test("the pick list: every button alone, with LT, with RT and with both (FRV-584)", function()
    local labels, first, last = {}, {}, {}
    for i, mods in ipairs(ns.PICK_MODIFIERS) do
        labels[i] = ns.PickLabel(mods)
        first[i] = ns.BuildChord(ns.BUTTONS[1], mods)
        last[i] = ns.ChordLabel(ns.BuildChord(ns.BUTTONS[#ns.BUTTONS], mods))
        for _, button in ipairs(ns.BUTTONS) do
            H.eq(ns.IsChord(ns.BuildChord(button, mods)), true, button .. " can be saved")
        end
    end
    H.same(labels, { "Alone", "With LT", "With RT", "With LT + RT" })
    H.same(first, { "PAD3", "SHIFT-PAD3", "CTRL-PAD3", "CTRL-SHIFT-PAD3" })
    H.same(last, { "Right stick press", "LT + Right stick press", "RT + Right stick press", "LT + RT + Right stick press" })
end)

H.test("what a row can hold: no button, or a button of a pad with any modifiers in the game's order (FRV-584)", function()
    H.eq(ns.DescribeChord(""), "No gamepad button")
    H.eq(ns.DescribeChord(ns.NO_ROW), "No row")
    H.eq(ns.DescribeChord("SHIFT-PAD3"), "LT + X")
    local seen = {}
    for _, choice in ipairs(ns.CHORD_CHOICES) do
        H.eq(seen[choice.value], nil, choice.value .. " once")
        seen[choice.value] = true
        H.eq(choice.value == "" or choice.value == ns.NO_ROW or ns.ParseChord(choice.value) ~= nil, true,
            choice.value .. " is a chord")
    end
    H.eq(ns.IsChord(ns.NO_ROW), false, "a removed row is no chord")
    H.eq(ns.IsChord("ALT-CTRL-SHIFT-PADPADDLE4"), true)
    for _, bad in ipairs({ "", "PADLTRIGGER", "SHIFT-CTRL-PAD3", "PAD9", "Q" }) do
        H.eq(ns.IsChord(bad), false, "'" .. bad .. "'")
    end
end)

H.test("a table differs from what is written: when the player is told (FRV-584)", function()
    -- the right mouse button's row has its action on its button already
    local reader = Reader({ G = "FRIEND", ["SHIFT-PAD4"] = "FRIEND", ["SHIFT-PAD3"] = "INTERACTMOUSEOVER" },
        { "G", "SHIFT-PAD4", "SHIFT-PAD3" })
    local written = { ["SHIFT-PAD4"] = "FRIEND" }
    local default, own = ns.DefaultRows(), ns.DefaultRows()
    own.G = "SHIFT-PAD2"
    own.TAB = "" -- the other row that wants LT + B
    own.SEMICOLON = ""
    local function Needs(rows, lastRows, isOwn)
        return ns.NeedsApply(rows, lastRows, isOwn, ns.Plan(ns.RowList(rows), reader, written))
    end
    H.eq(Needs(own, default, true), true, "another table was written")
    H.eq(Needs(own, default, false), true, "also for a character that uses All characters")
    H.eq(Needs(own, own, true), false, "this one was written: a change in Options since is the player's")
    H.eq(Needs(own, nil, true), true, "nothing known of what was written: a character's own table is told of")
    H.eq(Needs(own, nil, false), false, "but not that of All characters")
    H.eq(Needs(default, own, true), false, "nothing to write or remove: silent")
    H.eq(Needs(ns.ClearedRows(), default, true), true, "off, and its keybindings still there")
    for _, row in ipairs(ns.DEFAULT_ROWS) do
        H.eq(ns.ClearedRows()[row.key], "", row.key .. " cleared")
    end
end)

H.test("chords and keys as the table shows them", function()
    H.eq(ns.ChordLabel("CTRL-SHIFT-PAD4"), "LT + RT + Y")
    H.eq(ns.ChordLabel("ALT-PADLSHOULDER"), "Alt + LB")
    H.eq(ns.ChordLabel("PADFORWARD"), "Menu")
    H.eq(ns.ChordLabel("PAD5"), "PAD5", "an unknown pad button keeps its name")
    H.eq(ns.ChordLabel(""), "")
    H.eq(ns.ChordLabel(nil), "")
    -- what /fgr debug prints for the triggers themselves
    H.eq(ns.ChordLabel("PADLTRIGGER"), "LT")
    H.eq(ns.ChordLabel("SHIFT-PADLTRIGGER"), "LT (with LT)")
    H.eq(ns.ChordLabel("SHIFT-PADRTRIGGER"), "RT (with LT)")
    H.eq(ns.ChordLabel("Q"), "Q", "no chord stays as it is")
    H.eq(ns.KeyLabel("SHIFT-1"), "Shift-1")
    H.eq(ns.KeyLabel("CTRL-4"), "Ctrl-4")
    H.eq(ns.KeyLabel("ALT-F1"), "Alt-F1")
    H.eq(ns.KeyLabel("BUTTON2"), "Right mouse button")
    H.eq(ns.KeyLabel("SEMICOLON"), ";")
    H.eq(ns.KeyLabel("TAB"), "Tab")
    H.eq(ns.ButtonLabel("PADBACK"), "View")
end)

H.test("saved rows: every key of the table, a broken entry its default, a cleared one kept", function()
    local rows = ns.CleanRows(nil)
    H.eq(rows["1"], "PAD3")
    H.eq(rows["I"], "PADBACK")
    local count = 0
    for _ in pairs(rows) do count = count + 1 end
    H.eq(count, #ns.DEFAULT_ROWS, "keys")
    rows = ns.CleanRows({ ["1"] = "", ["2"] = "SHIFT-PAD4", ["3"] = "nonsense", ["4"] = 7, Q = "PAD1",
        ["ALT-1"] = "PADLTRIGGER" })
    H.eq(rows["1"], "", "a cleared row stays cleared")
    H.eq(rows["2"], "SHIFT-PAD4", "an edit stays")
    H.eq(rows["3"], "PAD2", "a broken chord takes the default")
    H.eq(rows["4"], "PAD4", "a number takes the default")
    H.eq(rows.Q, nil, "a key not in the table is dropped")
    H.eq(rows["ALT-1"], "PADDLEFT", "a trigger alone is no chord")
    H.same(ns.CleanRows("x"), ns.DefaultRows(), "no table")
    -- copies, comparison, the list in the table's order
    local copy = ns.CopyRows(rows)
    H.eq(ns.SameRows(copy, rows), true)
    copy["G"] = ""
    H.eq(ns.SameRows(copy, rows), false)
    local list = ns.RowList(rows)
    H.eq(#list, #ns.DEFAULT_ROWS)
    H.same(list[1], { key = "1", chord = "" })
    H.same(list[29], { key = "I", chord = "PADBACK" })
    H.same(ns.CleanWritten({ PAD3 = "ACTIONBUTTON1", [5] = "x", PAD1 = 3, PAD2 = "" }), { PAD3 = "ACTIONBUTTON1" })
    H.same(ns.CleanWritten(nil), {})
end)

H.test("a free chord is written as the second keybinding of the key's action", function()
    local reader = Reader({ ["1"] = "ACTIONBUTTON1", ["2"] = "ACTIONBUTTON2" }, { "1", "2" })
    local plan = ns.Plan(Rows({ { "1", "PAD3" }, { "2", "PAD1" } }), reader, {})
    H.eq(plan.rows[1].state, "write")
    H.eq(plan.rows[1].action, "ACTIONBUTTON1")
    H.same(plan.write, { { chord = "PAD3", action = "ACTIONBUTTON1" }, { chord = "PAD1", action = "ACTIONBUTTON2" } })
    H.same(plan.remove, {})
    H.same(plan.forget, {})
end)

H.test("nothing is overwritten: a taken chord, two keybindings, nothing bound, a chord in two rows", function()
    local bindings = { ["1"] = "ACTIONBUTTON1", PAD3 = "JUMP", ["2"] = "ACTIONBUTTON2", F5 = "ACTIONBUTTON2",
        ["3"] = "ACTIONBUTTON3", ["4"] = "ACTIONBUTTON4" }
    local reader = Reader(bindings, { "1", "PAD3", "2", "F5", "3", "4" })
    local plan = ns.Plan(Rows({ { "1", "PAD3" }, { "2", "PAD1" }, { "G", "PAD2" }, { "3", "PAD4" },
        { "4", "PAD4" } }), reader, {})
    H.eq(plan.rows[1].state, "taken")
    H.eq(plan.rows[1].other, "JUMP")
    H.eq(plan.rows[2].state, "full", "the second slot holds F5")
    H.same(plan.rows[2].others, { "2", "F5" })
    H.eq(plan.rows[3].state, "unbound", "nothing is bound to G")
    H.eq(plan.rows[4].state, "duplicate")
    H.eq(plan.rows[5].state, "duplicate")
    H.same(plan.write, {}, "no row is written")
    local written, removed, blocked = ns.PlanCounts(plan)
    H.eq(written, 0)
    H.eq(removed, 0)
    H.eq(blocked, 5)
end)

H.test("a chord that runs the action already is bound: this AddOn's own or one set in Options", function()
    local reader = Reader({ ["1"] = "ACTIONBUTTON1", PAD3 = "ACTIONBUTTON1", ["2"] = "ACTIONBUTTON2",
        PAD1 = "ACTIONBUTTON2" }, { "1", "PAD3", "2", "PAD1" })
    local plan = ns.Plan(Rows({ { "1", "PAD3" }, { "2", "PAD1" } }), reader, { PAD1 = "ACTIONBUTTON2" })
    H.eq(plan.rows[1].state, "bound")
    H.eq(plan.rows[1].mine, false, "set in Options")
    H.eq(plan.rows[2].state, "bound")
    H.eq(plan.rows[2].mine, true, "written by this AddOn")
    H.same(plan.write, {})
    H.same(ns.Overrides(plan), { { chord = "PAD3", action = "ACTIONBUTTON1" },
        { chord = "PAD1", action = "ACTIONBUTTON2" } })
end)

H.test("the right mouse button's row runs Interact With Mouseover", function()
    local plan = ns.Plan(Rows({ { "BUTTON2", "SHIFT-PAD3" } }), Reader({ BUTTON2 = "TURNORACTION" }, { "BUTTON2" }), {})
    H.eq(plan.rows[1].action, "INTERACTMOUSEOVER", "not the right mouse button's own action")
    H.eq(plan.rows[1].state, "write", "Interact With Mouseover without a key: the chord is its only keybinding")
    H.same(plan.write, { { chord = "SHIFT-PAD3", action = "INTERACTMOUSEOVER" } })
    plan = ns.Plan(Rows({ { "BUTTON2", "SHIFT-PAD3" } }), Reader({ V = "INTERACTMOUSEOVER" }, { "V" }), {})
    H.eq(plan.rows[1].state, "write", "with one key: the chord second")
    plan = ns.Plan(Rows({ { "BUTTON2", "SHIFT-PAD3" } }),
        Reader({ V = "INTERACTMOUSEOVER", N = "INTERACTMOUSEOVER" }, { "V", "N" }), {})
    H.eq(plan.rows[1].state, "full", "with two keys: not written")
end)

H.test("one Save never gives an action a third keybinding: a table key that runs Interact With Mouseover", function()
    -- review round 1: R runs Interact With Mouseover; the right mouse button's row and R's row both want it
    local reader = Reader({ BUTTON2 = "TURNORACTION", R = "INTERACTMOUSEOVER" }, { "BUTTON2", "R" })
    local plan = ns.Plan(Rows({ { "BUTTON2", "SHIFT-PAD3" }, { "R", "SHIFT-PADDLEFT" } }), reader, {})
    H.eq(plan.rows[1].state, "write", "the first row gets the second slot")
    H.eq(plan.rows[2].state, "full", "the second row would be a third keybinding")
    H.same(plan.rows[2].others, { "R", "SHIFT-PAD3" })
    H.same(plan.write, { { chord = "SHIFT-PAD3", action = "INTERACTMOUSEOVER" } })
    H.eq(Plain((ns.RowStatus(plan.rows[2], function(action) return action end))),
        "INTERACTMOUSEOVER has two keybindings already (R, LT + X)")
end)

H.test("only what this AddOn wrote comes out, and only while it still runs what it wrote", function()
    -- G's row cleared: its chord out; Y's chord was rebound in Options since: forgotten, untouched
    local bindings = { G = "TARGETNEARESTFRIEND", ["SHIFT-PAD4"] = "TARGETNEARESTFRIEND", Y = "TOGGLEAUTORUN",
        ["SHIFT-PADDUP"] = "JUMP", ["1"] = "ACTIONBUTTON1", PAD3 = "ACTIONBUTTON1" }
    local reader = Reader(bindings, { "G", "SHIFT-PAD4", "Y", "SHIFT-PADDUP", "1", "PAD3" })
    local written = { ["SHIFT-PAD4"] = "TARGETNEARESTFRIEND", ["SHIFT-PADDUP"] = "TOGGLEAUTORUN" }
    local plan = ns.Plan(Rows({ { "G", "" }, { "Y", "SHIFT-PADDUP" }, { "1", "" } }), reader, written)
    H.same(plan.remove, { { chord = "SHIFT-PAD4", action = "TARGETNEARESTFRIEND" } })
    H.same(plan.forget, { "SHIFT-PADDUP" })
    H.eq(plan.rows[2].state, "taken", "Y's chord runs Jump now")
    H.eq(plan.rows[3].state, "none")
    -- PAD3 of row 1 was set in Options, not by this AddOn: clearing the row leaves it
    for _, entry in ipairs(plan.remove) do
        H.eq(entry.chord ~= "PAD3", true, "PAD3 stays")
    end
    -- every row cleared (the AddOn off) takes out its own and nothing else
    local removal = ns.Plan(ns.RowList(ns.ClearedRows()), reader, written)
    H.same(removal.remove, { { chord = "SHIFT-PAD4", action = "TARGETNEARESTFRIEND" } })
    H.same(removal.write, {})
end)

H.test("a chord moved to another button or another row comes out and goes in again in one Save", function()
    -- G: from LT + Y to LT + B
    local reader = Reader({ G = "TARGETNEARESTFRIEND", ["SHIFT-PAD4"] = "TARGETNEARESTFRIEND" }, { "G", "SHIFT-PAD4" })
    local plan = ns.Plan(Rows({ { "G", "SHIFT-PAD2" } }), reader, { ["SHIFT-PAD4"] = "TARGETNEARESTFRIEND" })
    H.same(plan.remove, { { chord = "SHIFT-PAD4", action = "TARGETNEARESTFRIEND" } })
    H.eq(plan.rows[1].state, "write", "its old chord does not count as a second keybinding")
    H.same(plan.write, { { chord = "SHIFT-PAD2", action = "TARGETNEARESTFRIEND" } })
    -- X from row 1 to row 2
    reader = Reader({ ["1"] = "ACTIONBUTTON1", PAD3 = "ACTIONBUTTON1", ["2"] = "ACTIONBUTTON2" }, { "1", "PAD3", "2" })
    plan = ns.Plan(Rows({ { "1", "" }, { "2", "PAD3" } }), reader, { PAD3 = "ACTIONBUTTON1" })
    H.same(plan.remove, { { chord = "PAD3", action = "ACTIONBUTTON1" } })
    H.eq(plan.rows[2].state, "write")
    H.same(plan.write, { { chord = "PAD3", action = "ACTIONBUTTON2" } })
end)

H.test("the plan never writes or removes a keyboard key", function()
    local bindings, order = {}, {}
    for i, row in ipairs(ns.DEFAULT_ROWS) do
        bindings[row.key] = "ACTION" .. i
        order[#order + 1] = row.key
    end
    local plan = ns.Plan(ns.RowList(ns.DefaultRows()), Reader(bindings, order), {})
    H.eq(#plan.write, #ns.DEFAULT_ROWS, "every row written on an empty pad")
    for _, entry in ipairs(plan.write) do
        H.eq(ns.ParseChord(entry.chord) ~= nil, true, entry.chord .. " is a pad chord")
    end
    H.eq(plan.write[17].action, "INTERACTMOUSEOVER")
end)

H.test("trigger keys are blocked for the chords that hold LT or RT", function()
    H.same(ns.BlockedKeys({ { chord = "PAD3", action = "A" } }), {}, "no chord with a trigger")
    H.same(ns.BlockedKeys({ { chord = "SHIFT-PAD3", action = "A" } }),
        { "PADLTRIGGER", "SHIFT-PADLTRIGGER", "CTRL-PADLTRIGGER", "CTRL-SHIFT-PADLTRIGGER" })
    H.same(ns.BlockedKeys({ { chord = "CTRL-PAD3", action = "A" }, { chord = "SHIFT-PAD1", action = "B" } }),
        { "PADLTRIGGER", "SHIFT-PADLTRIGGER", "CTRL-PADLTRIGGER", "CTRL-SHIFT-PADLTRIGGER",
            "PADRTRIGGER", "CTRL-PADRTRIGGER", "SHIFT-PADRTRIGGER", "CTRL-SHIFT-PADRTRIGGER" })
    -- only bound rows become overrides
    local plan = ns.Plan(Rows({ { "1", "SHIFT-PAD3" }, { "2", "CTRL-PAD1" } }),
        Reader({ ["1"] = "A1", ["SHIFT-PAD3"] = "A1", ["2"] = "A2", ["CTRL-PAD1"] = "JUMP" },
            { "1", "SHIFT-PAD3", "2", "CTRL-PAD1" }), {})
    H.same(ns.Overrides(plan), { { chord = "SHIFT-PAD3", action = "A1" } })
end)

H.test("the statuses: red when it cannot be done, orange as a warning", function()
    local function Name(action) return "<" .. action .. ">" end
    local cases = {
        { { state = "none" }, false, "No gamepad button", ns.COLOR.GREY },
        { { state = "none" }, true, "Removed when you click Save", ns.COLOR.YELLOW },
        { { state = "unbound", key = "SHIFT-1" }, false, "Nothing is bound to Shift-1", ns.COLOR.RED },
        { { state = "duplicate", chord = "SHIFT-PAD3" }, false, "LT + X is in another row too", ns.COLOR.RED },
        { { state = "taken", chord = "PAD1", other = "JUMP" }, false, "A already runs <JUMP>", ns.COLOR.RED },
        { { state = "full", action = "ACTIONBUTTON2", others = { "2", "F5" } }, false,
            "<ACTIONBUTTON2> has two keybindings already (2, F5)", ns.COLOR.RED },
        { { state = "bound", mine = true }, false, "Bound", ns.COLOR.GREEN },
        { { state = "bound", mine = false }, false, "Bound in Options, not by this AddOn", ns.COLOR.ORANGE },
        { { state = "write" }, false, "Bound when you click Save", ns.COLOR.WHITE },
        { { state = "write" }, false, "Bound when you click Apply", ns.COLOR.WHITE, "Apply" }
    }
    for _, case in ipairs(cases) do
        local text, color = ns.RowStatus(case[1], Name, case[2], case[5] or "Save")
        H.eq(Plain(text), case[3])
        H.eq(color, case[4], case[3] .. " color")
    end
end)

H.test("every text is a string", function()
    local function Check(tbl, path)
        for key, value in pairs(tbl) do
            if type(value) == "table" then
                Check(value, path .. "." .. key)
            else
                H.eq(type(value), "string", path .. "." .. key)
            end
        end
    end
    Check(ns.L, "L")
end)

-- The settings of rows as a saved set ({ rows, added }), the way the shared settings code writes them by their paths
local function SavedSet(rows)
    local set = { rows = {}, added = {} }
    for path, value in pairs(ns.RowSettings(rows)) do
        local part, key = path:match("^(%a+)%.(.+)$")
        set[part][key] = value
    end
    return set
end

H.test("which keys a row can be for, and what a pressed key is (FRV-594)", function()
    for _, key in ipairs({ "Q", "5", "SHIFT-Q", "ALT-CTRL-SHIFT-F12", "-", "SHIFT--", "=", ".", "/", "NUMPAD1", "SPACE",
        "BUTTON3", "BUTTON2", "PAGEUP", "PAUSE", "META-Q", "ALT-;", "\196\154", "\194\168" }) do
        H.eq(ns.IsKey(key), true, "'" .. key .. "'")
    end
    for _, key in ipairs({ "", "q", "none", "SHIFT", "LSHIFT", "ALT-LCTRL", "ESCAPE", "SHIFT-ESCAPE", "BUTTON1", "UNKNOWN",
        "PAD1", "SHIFT-PADDUP", "SHIFT-ALT-Q", "SHIFT-SHIFT-Q", "Q-", "-Q", "Q W", "Q\n", "|cFFFF0000Q", "ALT-",
        string.rep("Q", 41) }) do
        H.eq(ns.IsKey(key), false, "'" .. key .. "'")
    end
    H.eq(ns.IsKey(nil), false)
    H.eq(ns.IsKey(5), false)
    H.eq(ns.PressedKey("Q", {}), "Q")
    H.eq(ns.PressedKey("Q", { SHIFT = true, ALT = true, CTRL = false }), "ALT-SHIFT-Q")
    H.eq(ns.PressedKey("-", { SHIFT = true }), "SHIFT--")
    H.eq(ns.PressedKey("LSHIFT", { SHIFT = true }), nil, "a modifier alone waits for its key")
    H.eq(ns.PressedKey("PAD1", {}), nil, "a pad button is no keyboard key")
    H.eq(ns.PressedKey("RightButton", {}), "BUTTON2", "the right mouse button's row can come back")
    H.eq(ns.PressedKey("MiddleButton", { CTRL = true }), "CTRL-BUTTON3")
    -- the client calls the semicolon key ";": it has a row in the default layout already
    H.eq(ns.PressedKey(";", {}), "SEMICOLON")
    H.eq(ns.PressedKey(";", { ALT = true }), "ALT-;")
    H.eq(ns.KeyLabel("SHIFT--"), "Shift--")
    H.eq(ns.KeyLabel("ALT-;"), "Alt-;")
    H.eq(ns.KeyLabel("SPACE"), "Space")
end)

H.test("the semicolon's row reads the key by the client's name for it (FRV-594)", function()
    local plan = ns.Plan(Rows({ { "SEMICOLON", "SHIFT-PAD2" } }), Reader({ [";"] = "PETATTACK" }, { ";" }), {})
    H.same(plan.write, { { chord = "SHIFT-PAD2", action = "PETATTACK" } })
    plan = ns.Plan(Rows({ { "SEMICOLON", "SHIFT-PAD2" } }), Reader({ SEMICOLON = "PETATTACK" }, { "SEMICOLON" }), {})
    H.same(plan.write, { { chord = "SHIFT-PAD2", action = "PETATTACK" } })
end)

H.test("rows added and removed survive the settings; the default layout holds neither (FRV-594)", function()
    local rows = ns.DefaultRows()
    H.same(ns.RowsOf(SavedSet(rows)), rows, "the default table")
    H.same(ns.RowsOf({ rows = ns.CleanRows(nil) }), rows, "a set of 1.2.0, which knows no added rows")
    rows.G = nil
    rows.R = ""
    rows.Q = "SHIFT-PADFORWARD"
    rows["SHIFT-Q"] = "CTRL-PADFORWARD"
    rows.E = ""
    rows["="] = "PADLSTICK"
    rows["-"] = ""
    rows["SHIFT--"] = "PADRSTICK"
    local set = SavedSet(rows)
    H.eq(set.rows.G, ns.NO_ROW)
    H.eq(set.rows.R, "")
    H.same({ set.added["1"], set.added["2"], set.added["3"], set.added["4"], set.added["5"], set.added["6"], set.added["7"] },
        { "-", "SHIFT-- PADRSTICK", "= PADLSTICK", "E", "Q SHIFT-PADFORWARD", "SHIFT-Q CTRL-PADFORWARD", ns.NO_ROW })
    H.same(ns.RowsOf(set), rows, "read back")
    -- the list: the default layout's rows in their order, then the added ones
    local list = ns.RowList(rows)
    H.eq(#list, 28 + 6)
    H.eq(list[19].key, "SEMICOLON")
    H.eq(list[20].key, "R", "G's row is gone")
    H.same(list[34], { key = "SHIFT-Q", chord = "CTRL-PADFORWARD" })
    -- every place taken: all of them come back
    local many = ns.DefaultRows()
    for i = 1, ns.MAX_ADDED do many["F" .. (100 + i)] = "PAD5" end
    H.same(ns.RowsOf(SavedSet(many)), many)
end)

H.test("a broken text of an added row is no row (FRV-594)", function()
    H.same({ ns.ParseAdded("Q SHIFT-PAD1") }, { "Q", "SHIFT-PAD1" })
    H.same({ ns.ParseAdded("Q") }, { "Q", "" })
    H.same({ ns.ParseAdded("Q nonsense") }, { "Q", "" }, "a broken chord leaves the row without a button")
    for _, text in ipairs({ ns.NO_ROW, "", " Q", "q PAD1", "Q PAD1 PAD2", "G PAD1", "; PAD1", "PAD1 PAD2", "ESCAPE PAD1" }) do
        H.eq(ns.ParseAdded(text), nil, "'" .. text .. "'")
        H.eq(ns.DescribeAdded(text), "No row")
    end
    H.eq(ns.ParseAdded(nil), nil)
    H.eq(ns.ParseAdded(7), nil)
    H.eq(ns.DescribeAdded("SHIFT-Q SHIFT-PAD3"), "Shift-Q: LT + X")
    H.eq(ns.DescribeAdded("Q"), "Q: No gamepad button")
    local rows = ns.RowsOf({ rows = {}, added = { ["1"] = "Q PAD5", ["2"] = "Q PAD6", ["3"] = 5, x = "E PAD1" } })
    H.eq(rows.Q, "PAD5", "a key twice: the first one counts")
    H.eq(rows.E, nil)
    H.same(ns.CleanRecord({ Q = "PAD5", G = "", R = "bad", q = "PAD1", [3] = "PAD2" }), { Q = "PAD5", G = "" })
end)

H.test("the same rows, and the same keybindings (FRV-594)", function()
    local a, b = ns.DefaultRows(), ns.DefaultRows()
    b.Q = ""
    H.eq(ns.SameRows(a, b), false, "a new row without a button is an edit")
    H.eq(ns.SameRows(b, a), false)
    H.eq(ns.SameChords(a, b), true, "but asks for no keybinding")
    H.eq(ns.SameChords(b, a), true)
    b.Q = "PAD5"
    H.eq(ns.SameChords(a, b), false)
    H.eq(ns.SameChords(b, a), false)
    a.G = nil
    b.Q, b.G = nil, ""
    H.eq(ns.SameChords(a, b), true, "a removed row and a cleared one")
    H.eq(ns.SameRows(a, b), false)
end)

H.test("a removed row: only the keybinding this AddOn wrote for it comes out (FRV-594)", function()
    local reader = Reader({ Q = "ACTION_Q", PAD5 = "ACTION_Q", E = "ACTION_E", PAD6 = "ACTION_E", T = "ACTION_T",
        PADPADDLE1 = "JUMP" }, { "Q", "PAD5", "E", "PAD6", "T", "PADPADDLE1" })
    local written = { PAD5 = "ACTION_Q", PADPADDLE1 = "ACTION_T" }
    -- Q written by the AddOn, E's PAD6 set in Options, T's button rebound in Options since
    local plan = ns.Plan(ns.RowList({}), reader, written)
    H.same(plan.remove, { { chord = "PAD5", action = "ACTION_Q" } })
    H.same(plan.forget, { "PADPADDLE1" })
    H.same(plan.write, {})
    H.same(plan.rows, {})
end)

H.test("the three sets of button names: labels only (FRV-594)", function()
    local chosen = "xbox"
    ns.ButtonNames = function() return chosen end
    local function Names()
        return { ns.ChordLabel("SHIFT-PAD3"), ns.ChordLabel("CTRL-SHIFT-PAD1"), ns.ChordLabel("PADLSHOULDER"),
            ns.ChordLabel("PADFORWARD"), ns.PickLabel({ SHIFT = true, CTRL = true }), ns.ChordLabel("SHIFT-PADLTRIGGER"),
            ns.ChordLabel("ALT-PAD4") }
    end
    H.same(Names(), { "LT + X", "LT + RT + A", "LB", "Menu", "With LT + RT", "LT (with LT)", "Alt + Y" })
    chosen = "playstation"
    H.same(Names(), { "L2 + Square", "L2 + R2 + Cross", "L1", "Options", "With L2 + R2", "L2 (with L2)", "Alt + Triangle" })
    H.eq(ns.BuildChord("PAD3", { SHIFT = true }), "SHIFT-PAD3", "the key codes stay")
    chosen = "generic"
    H.same(Names(), { "L2 + Button 3", "L2 + R2 + Button 1", "L1", "Start", "With L2 + R2", "L2 (with L2)", "Alt + Button 4" })
    H.eq(ns.ChordLabel("PADPADDLE1"), "PADPADDLE1", "a button without a name keeps the game's")
    chosen = "nonsense"
    H.eq(ns.ChordLabel("PAD3"), "X")
    -- every button of the pick list and both triggers have a name in each set, no name twice
    for set, names in pairs(ns.L.BUTTON_NAME_SETS) do
        for _, button in ipairs(ns.BUTTONS) do H.eq(type(names[button]), "string", set .. " " .. button) end
        H.eq(type(names.PADLTRIGGER), "string", set)
        H.eq(type(names.PADRTRIGGER), "string", set)
        local seen = {}
        for button, name in pairs(names) do
            H.eq(seen[name], nil, set .. ": " .. button .. " and " .. tostring(seen[name]) .. " are both " .. name)
            seen[name] = button
        end
    end
    ns.ButtonNames = nil
end)
