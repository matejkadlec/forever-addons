local H = require("harness")

-- ForeverGamepadRebind loaded whole on stubs (FRV-227) over a faked keybinding store (SetBinding, GetBindingKey,
-- SaveBindings and the override keybindings): Save writes each free chord as the second keybinding of its keyboard
-- key's action and saves the set in use, the keyboard keys stay first, a taken chord stays as it was, the override
-- keybindings follow the bound rows (priority, this AddOn's own frame) and step aside while a gamepad menu is open,
-- the trigger keys are blocked only with the Gamepad UI on, a cleared row and /fgr off remove only what the AddOn
-- wrote, Save in combat waits for its end, the window's cells (a press on the pad with LT held, Save, Revert,
-- Reset), /fgr and its subcommands, the Gamepad UI's binding stack of both clients (the manager of 1.60.1, the module
-- of 1.60.2, FRV-745), the saved settings cleaned at load. Whether the live client answers like this is the in-game
-- test's job.

local FOLDER = "addons/ForeverGamepadRebind"
local FILES = { "Locale.lua", "Core.lua", "ForeverGamepadRebind.lua", "Window.lua", "SettingsPanel.lua" }

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The chat lines (plain) that contain a text
local function Printed(env, text)
    local found = {}
    for _, line in ipairs(env.printed) do
        local plain = Plain(line)
        if plain:find(text, 1, true) then found[#found + 1] = plain end
    end
    return found
end

-- A fake keybinding store: key -> action, and each action's keys in the order they were bound
-- client: nil for 1.60.1 (the Gamepad UI's binding stack is a global manager), "module" for 1.60.2 (the stack is the
-- module Blizzard_GamepadInputStack, reached with import), "noimport" for 1.60.2 when import gives AddOns nothing
local function InstallBindings(env, initial, client)
    local store = { map = {}, order = {}, saves = {}, overrides = {}, gamepadUI = true, menuOpen = false,
        combat = false, set = 1 }
    local function Unbind(key)
        local action = store.map[key]
        if not action then return end
        store.map[key] = nil
        local keys = store.order[action]
        for i = #keys, 1, -1 do
            if keys[i] == key then table.remove(keys, i) end
        end
    end
    local function Bind(key, action)
        Unbind(key)
        store.map[key] = action
        store.order[action] = store.order[action] or {}
        table.insert(store.order[action], key)
    end
    for _, entry in ipairs(initial or {}) do
        Bind(entry[1], entry[2])
    end
    store.Bind = Bind
    -- the Gamepad UI's context (GamepadModeInGameCore): while the Gamepad UI is on, a read that names no context
    -- answers its actions for the pad's keys (review round 2), so the AddOn must name the normal context
    store.pad = { PAD1 = "GAMEPADACTIONBUTTON4", PAD2 = "GAMEPADACTIONBUTTON3", PAD3 = "GAMEPADACTIONBUTTON2",
        PAD4 = "GAMEPADACTIONBUTTON1", PADDLEFT = "GAMEPADACTIONBUTTON5", PADLSHOULDER = "GAMEPADLEFTTARGETMODIFIER",
        PADRSHOULDER = "GAMEPADRIGHTTARGETMODIFIER", PADLTRIGGER = "GAMEPADLEFTMOD", PADRTRIGGER = "GAMEPADRIGHTMOD",
        ["SHIFT-PAD3"] = "GAMEPADACTIONBUTTON6", ["CTRL-PAD3"] = "GAMEPADACTIONBUTTON7" }
    local NONE, PAD_CONTEXT = 0, 9
    env.SetBinding = function(key, action, context)
        assert(not store.combat, "SetBinding in combat")
        assert(context == NONE, "SetBinding without the normal context")
        if action == nil then
            Unbind(key)
        else
            Bind(key, action)
        end
        return true
    end
    env.GetBindingAction = function(key, checkOverride, context)
        if checkOverride and store.overrides[key] then
            return store.overrides[key].action
        end
        if context == PAD_CONTEXT then
            return store.pad[key] or ""
        end
        if context == nil and store.gamepadUI and store.pad[key] then
            return store.pad[key]
        end
        assert(context == nil or context == NONE, "an unknown context")
        return store.map[key] or ""
    end
    env.GetBindingKey = function(action, _, context)
        assert(context == NONE or context == PAD_CONTEXT, "GetBindingKey without a context")
        if context == PAD_CONTEXT then
            local keys = {}
            for key, padAction in pairs(store.pad) do
                if padAction == action then keys[#keys + 1] = key end
            end
            return unpack(keys)
        end
        return unpack(store.order[action] or {})
    end
    env.GetBindingName = function(action) return "Name of " .. action end
    env.GetCurrentBindingSet = function() return store.set end
    env.SaveBindings = function(set)
        assert(not store.combat, "SaveBindings in combat")
        store.saves[#store.saves + 1] = set
    end
    env.ClearOverrideBindings = function(owner)
        assert(not store.combat, "ClearOverrideBindings in combat")
        for key, entry in pairs(store.overrides) do
            if entry.owner == owner then store.overrides[key] = nil end
        end
    end
    env.SetOverrideBinding = function(owner, priority, key, action)
        assert(not store.combat, "SetOverrideBinding in combat")
        store.overrides[key] = { owner = owner, priority = priority, action = action }
    end
    env.SetOverrideBindingClick = function(owner, priority, key, button)
        assert(not store.combat, "SetOverrideBindingClick in combat")
        store.overrides[key] = { owner = owner, priority = priority, action = "CLICK " .. button .. ":LeftButton" }
    end
    env.InCombatLockdown = function() return store.combat end
    env.Enum = {
        BindingSet = { Default = 0, Account = 1, Character = 2, Current = 3 },
        BindingContext = { None = 0, GamepadModeInGameCore = 9 },
        InputDeviceInterfaceType = { Mkb = 0, Gamepad = 1 }
    }
    env.C_InputInterfaceStyle = { GetCurrentStyle = function() return store.gamepadUI and 1 or 0 end }
    -- the Gamepad UI's binding stack: a menu open means more than its core set
    local manager = {}
    function manager:IsOnlyCoreBindingSetActive() return not store.menuOpen end
    function manager:AddBindingSet() store.menuOpen = true end
    function manager:RemoveSet() store.menuOpen = false end
    function manager:ClearBindings() store.menuOpen = false end
    function manager:AssumeCoreBindingsAreUsable() end
    store.imports = 0
    env.import = function(name)
        store.imports = store.imports + 1
        assert(client == "module" and name == "Blizzard_GamepadInputStack", "no such module")
        -- plain functions without a self, as Blizzard_GamepadInputStack/Secure.lua has them
        return {
            IsOnlyCoreBindingSetActive = function(...)
                assert(select("#", ...) == 0, "the module's function takes no argument")
                return not store.menuOpen
            end,
            RegisterCoreBindingsActiveCallback = function(callback, owner)
                assert(type(callback) == "function" and type(owner) == "table", "a callback and its owner")
                store.coreCallback = function() callback(owner, not store.menuOpen) end
                return owner
            end
        }
    end
    -- unfocused: windows left open while the player has the pad back (Blizzard keeps them in the list)
    env.GamepadMode = { FrameControlsManager = setmetatable({
        GetShownFrameCount = function() return (store.menuOpen or store.unfocused) and 1 or 0 end
    }, { __index = function(_, key)
        if key == "isUIFocused" then
            return store.menuOpen == true
        end
    end }) }
    env.GamepadSharedUtility = client and { BindingStack = {} } or { InputBindingManager = manager }
    env.C_Timer.NewTicker = function(_, callback) store.tick = callback end
    env.IsAltKeyDown = function() return false end
    env.IsShiftKeyDown = function() return false end
    env.IsControlKeyDown = function() return false end
    env.Settings = nil
    env.GameTooltip = env.CreateFrame()
    return store
end

-- The AddOn loaded and logged in over a keybinding store with these keybindings
local function Load(initial, saved, client)
    local ns, env = H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua" })
    -- load the rest into the same environment after the fakes are in place
    local store = InstallBindings(env, initial, client)
    env.ForeverGamepadRebindSettings = saved
    for _, file in ipairs({ "ForeverGamepadRebind.lua", "Window.lua", "SettingsPanel.lua" }) do
        local chunk = assert(loadfile(FOLDER .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverGamepadRebind", ns)
    end
    env.FireEvent("ADDON_LOADED", "ForeverGamepadRebind")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return ns, env, store
end

-- The keyboard keys of the ticket's table, each bound to an action of its own (the right mouse button too)
local function KeyboardBindings()
    local list = {}
    for i, row in ipairs({ "1", "2", "3", "4", "ALT-1", "ALT-2", "ALT-3", "ALT-4", "SHIFT-1", "SHIFT-2", "SHIFT-3",
        "SHIFT-4", "CTRL-1", "CTRL-2", "CTRL-3", "CTRL-4", "BUTTON2", "TAB", "SEMICOLON", "G", "R", "F", "X", "Y",
        "F1", "F2", "ALT-F1", "B", "I" }) do
        list[i] = { row, row == "BUTTON2" and "TURNORACTION" or ("ACTION_" .. row) }
    end
    return list
end

H.test("Save writes each free chord as the second keybinding and never overwrites one", function()
    local initial = KeyboardBindings()
    -- X already set in Options for Action 1 (as the maintainer did), A taken by Jump, F2's action full
    initial[#initial + 1] = { "PAD3", "ACTION_1" }
    initial[#initial + 1] = { "PAD1", "JUMP" }
    initial[#initial + 1] = { "F12", "ACTION_F2" }
    local ns, env, store = Load(initial)
    ns.Save(ns.DefaultRows())
    -- the keyboard key stays first, the chord second
    H.same(store.order.ACTION_3, { "3", "PAD2" })
    H.same(store.order["ACTION_SHIFT-1"], { "SHIFT-1", "CTRL-PAD3" })
    H.same(store.order.INTERACTMOUSEOVER, { "SHIFT-PAD3" }, "LT + X runs Interact With Mouseover")
    H.same(store.order.TURNORACTION, { "BUTTON2" }, "the right mouse button is untouched")
    -- nothing overwritten
    H.eq(store.map.PAD1, "JUMP", "A still jumps")
    H.same(store.order.ACTION_2, { "2" }, "Action 2 did not get A")
    H.same(store.order.ACTION_F2, { "F2", "F12" }, "F2's action had two keybindings")
    H.eq(store.map.PADRSHOULDER, nil, "RB not written")
    H.same(store.order.ACTION_1, { "1", "PAD3" }, "X set in Options stays as it was")
    H.same(store.saves, { 1 }, "the account set saved once")
    -- what it wrote is tracked, the one set in Options is not its own
    local written = env.ForeverGamepadRebindSettings.written.account
    H.eq(written.PAD2, "ACTION_3")
    H.eq(written.PAD3, nil)
    H.eq(written.PAD1, nil)
    H.eq(#Printed(env, "Saved: 26 bound, 0 removed, 2 not possible"), 1)
end)

H.test("the bound rows win as priority override keybindings; the triggers are blocked with the Gamepad UI", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.Save(ns.DefaultRows())
    local owner = env.ForeverGamepadRebindOwner
    H.eq(store.overrides.PAD2.action, "ACTION_3")
    H.eq(store.overrides.PAD2.priority, true)
    H.eq(store.overrides.PAD2.owner, owner)
    H.eq(store.overrides["SHIFT-PAD3"].action, "INTERACTMOUSEOVER")
    H.eq(store.overrides.PADLTRIGGER.action, "CLICK ForeverGamepadRebindBlocker:LeftButton")
    H.eq(store.overrides["SHIFT-PADRTRIGGER"].action, "CLICK ForeverGamepadRebindBlocker:LeftButton")
    -- without the Gamepad UI the triggers are not blocked
    store.gamepadUI = false
    env.FireEvent("INPUT_DEVICE_INTERFACE_TRANSITION", 0, 1)
    H.eq(store.overrides.PADLTRIGGER, nil)
    H.eq(store.overrides.PAD2.action, "ACTION_3", "the rows still win")
    -- the options: no blocking, no overrides
    store.gamepadUI = true
    ns.SetOption("block", false)
    H.eq(store.overrides.PADLTRIGGER, nil, "block off")
    ns.SetOption("override", false)
    H.eq(store.overrides.PAD2, nil, "override off")
    ns.SetOption("override", true)
    H.eq(store.overrides.PAD2.action, "ACTION_3")
end)

H.test("a gamepad menu takes the pad and gives it back when it closes", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.Save(ns.DefaultRows())
    H.eq(store.imports, 0, "the old manager answers: no module asked for")
    local manager = env.GamepadSharedUtility.InputBindingManager
    manager:AddBindingSet({})
    H.eq(store.overrides.PAD2, nil, "a menu open: no override")
    H.eq(ns.OverrideState(), "menu")
    manager:RemoveSet({})
    H.eq(store.overrides.PAD2.action, "ACTION_3", "the menu closed: back")
    -- in combat nothing changes until it ends
    store.combat = true
    store.menuOpen = true
    store.tick()
    H.eq(store.overrides.PAD2.action, "ACTION_3", "still set in combat")
    H.eq(ns.OverrideState(), "combat")
    store.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(store.overrides.PAD2, nil, "after combat the menu has the pad")
end)

H.test("client 1.60.2: the binding stack's module tells when a gamepad menu has the pad", function()
    local ns, env, store = Load(KeyboardBindings(), nil, "module")
    ns.Save(ns.DefaultRows())
    H.eq(store.overrides.PAD2.action, "ACTION_3")
    store.menuOpen = true
    store.coreCallback()
    H.eq(store.overrides.PAD2, nil, "a menu open: no override")
    H.eq(ns.OverrideState(), "menu")
    store.menuOpen = false
    store.coreCallback()
    H.eq(store.overrides.PAD2.action, "ACTION_3", "the menu closed: back")
    H.eq(store.imports, 1, "the module is looked up once")
end)

H.test("client 1.60.2 without the module for AddOns: the Gamepad UI's shown windows tell it", function()
    local ns, env, store = Load(KeyboardBindings(), nil, "noimport")
    ns.Save(ns.DefaultRows())
    H.eq(store.overrides.PAD2.action, "ACTION_3")
    store.menuOpen = true
    store.tick()
    H.eq(store.overrides.PAD2, nil, "a window shown: no override")
    store.menuOpen = false
    store.tick()
    H.eq(store.overrides.PAD2.action, "ACTION_3", "none shown: back")
    store.unfocused = true
    store.tick()
    H.eq(store.overrides.PAD2.action, "ACTION_3", "bags left open without the focus: the table keeps the pad")
    env.SlashCmdList.FGR("debug")
    H.eq(#Printed(env, "gamepad menu open false (from FrameControlsManager)"), 1, "the debug line names the source")
end)

H.test("a cleared row and /fgr off remove only what the AddOn wrote", function()
    local initial = KeyboardBindings()
    initial[#initial + 1] = { "PAD3", "ACTION_1" }
    local ns, env, store = Load(initial)
    ns.Save(ns.DefaultRows())
    local rows = ns.DefaultRows()
    rows.G = ""
    rows["1"] = ""
    ns.Save(rows)
    H.eq(store.map["SHIFT-PAD4"], nil, "G's chord removed")
    H.same(store.order.ACTION_G, { "G" }, "G keeps its key")
    H.eq(store.map.PAD3, "ACTION_1", "X set in Options stays")
    H.eq(store.overrides["SHIFT-PAD4"], nil, "and its override")
    -- a chord of the AddOn rebound in Options since: left alone and forgotten
    store.Bind("SHIFT-PAD1", "JUMP")
    SlashCmdList = env.SlashCmdList
    env.SlashCmdList.FGR("off")
    H.eq(store.map["SHIFT-PAD1"], "JUMP", "rebound in Options: untouched")
    H.eq(store.map.PAD2, nil, "its own removed")
    H.eq(store.map.PAD3, "ACTION_1", "X set in Options stays")
    H.same(store.order.ACTION_3, { "3" })
    for key, entry in pairs(store.overrides) do
        error("override left: " .. key .. " " .. tostring(entry.action))
    end
    H.eq(env.ForeverGamepadRebindSettings.written.account, nil, "nothing of it left: the set leaves the saved settings")
    -- on again: the saved table written again
    env.SlashCmdList.FGR("on")
    H.same(store.order.ACTION_3, { "3", "PAD2" })
    H.eq(store.map["SHIFT-PAD4"], nil, "G's row stays cleared")
end)

H.test("Save in combat waits for its end and says so", function()
    local ns, env, store = Load(KeyboardBindings())
    env.SlashCmdList.FGR("")
    local frame = env.ForeverGamepadRebindFrame
    store.combat = true
    -- F's row cleared in the window during the fight
    env.ForeverGamepadRebindFrameClear22.scripts.OnClick()
    H.eq(Plain(frame.state:GetText()):find("they apply after combat", 1, true) ~= nil, true, "the edit says so")
    env.ForeverGamepadRebindFrameSave.scripts.OnClick()
    H.eq(Plain(frame.state:GetText()):find("Saved: applies after combat", 1, true) ~= nil, true, "and the Save")
    H.eq(env.ForeverGamepadRebindSettings.rows.F, "", "kept at once: a /reload in the fight loses no edit")
    H.eq(store.map.PAD2, nil, "nothing written in combat")
    H.eq(#Printed(env, "as soon as the fight ends"), 1)
    H.eq(ns.SavePending(), true)
    -- one more edit while that Save waits: not saved, and the line says so
    env.ForeverGamepadRebindFrameClear21.scripts.OnClick()
    local state = Plain(frame.state:GetText())
    H.eq(state:find("they apply after combat", 1, true) ~= nil, true, "the later edit is unsaved")
    H.eq(state:find("Saved: applies after combat", 1, true), nil, "and not called saved")
    env.ForeverGamepadRebindFrameRevert.scripts.OnClick()
    H.eq(Plain(frame.state:GetText()):find("Saved: applies after combat", 1, true) ~= nil, true, "reverted: the Save waits")
    store.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(store.map.PAD2, "ACTION_3", "written when the fight ended")
    H.eq(store.map["SHIFT-PADDDOWN"], nil, "without the row cleared in the fight")
    H.eq(ns.SavePending(), false)
    -- /fgr off in combat: removed when it ends
    store.combat = true
    env.SlashCmdList.FGR("off")
    H.eq(store.map.PAD2, "ACTION_3")
    store.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(store.map.PAD2, nil)
end)

H.test("the character's own keybindings are tracked apart from the account's", function()
    local ns, env, store = Load(KeyboardBindings())
    store.set = 2
    ns.Save(ns.DefaultRows())
    H.same(store.saves, { 2 }, "saved into the character set")
    H.eq(env.ForeverGamepadRebindSettings.written["char:Tester-TestRealm"].PAD2, "ACTION_3")
    H.eq(env.ForeverGamepadRebindSettings.written.account, nil)
end)

H.test("the window: a press on the pad with LT held sets a cell, Save writes it, Revert and Reset", function()
    local ns, env, store = Load(KeyboardBindings())
    env.SlashCmdList.FGR("")
    local frame = env.ForeverGamepadRebindFrame
    H.eq(frame:IsShown(), true, "/fgr opens the window")
    -- click row 2's cell, hold LT, press Y
    env.ForeverGamepadRebindFrameChord2.scripts.OnClick(env.ForeverGamepadRebindFrameChord2, "LeftButton")
    H.eq(Plain(env.ForeverGamepadRebindFrameChord2:GetText()), "Press on the pad...")
    frame.scripts.OnGamePadButtonDown(frame, "PADLTRIGGER")
    frame.scripts.OnGamePadButtonDown(frame, "PAD4")
    H.eq(Plain(env.ForeverGamepadRebindFrameChord2:GetText()), "LT + Y")
    H.eq(Plain(frame.state:GetText()):find("Unsaved changes", 1, true) ~= nil, true)
    -- LT + Y is G's chord too: both rows red until one changes
    env.ForeverGamepadRebindFrameSave.scripts.OnClick()
    H.eq(store.map["SHIFT-PAD4"], nil, "a chord in two rows is not written")
    H.eq(store.map.PAD3, "ACTION_1", "the other rows are")
    -- the pick list is not there in the stubs; clear G's row with its X and save again
    env.ForeverGamepadRebindFrameClear20.scripts.OnClick()
    env.ForeverGamepadRebindFrameSave.scripts.OnClick()
    H.same(store.order.ACTION_2, { "2", "SHIFT-PAD4" })
    H.same(store.order.ACTION_G, { "G" })
    -- Revert drops an edit, Reset puts the default layout back for the next Save
    env.ForeverGamepadRebindFrameClear1.scripts.OnClick()
    H.eq(Plain(env.ForeverGamepadRebindFrameChord1:GetText()), "-")
    env.ForeverGamepadRebindFrameRevert.scripts.OnClick()
    H.eq(Plain(env.ForeverGamepadRebindFrameChord1:GetText()), "X")
    env.ForeverGamepadRebindFrameReset.scripts.OnClick()
    env.ForeverGamepadRebindFrameSave.scripts.OnClick()
    H.same(store.order.ACTION_2, { "2", "PAD1" }, "A back on 2")
    H.same(store.order.ACTION_G, { "G", "SHIFT-PAD4" }, "LT + Y back on G")
    env.SlashCmdList.FGR("")
    H.eq(frame:IsShown(), false, "/fgr closes it again")
end)

H.test("/fgr: help, debug, unknown subcommands", function()
    local ns, env = Load(KeyboardBindings())
    env.SlashCmdList.FGR("help")
    H.eq(#Printed(env, "/fgr debug - "), 1)
    H.eq(#Printed(env, "/fgr on - "), 1)
    env.C_GamePad = {
        GetDeviceMappedState = function() return { name = "Pad", buttonCount = 1, buttons = { true } } end,
        ButtonIndexToBinding = function(index) return index == 0 and "PAD3" or nil end,
        IsEnabled = function() return true end
    }
    env.C_KeyBindings = { IsBindingContextActive = function() return true end }
    env.C_CVar = { GetCVar = function(name) return name == "GamePadEnable" and "1" or nil end }
    env.SlashCmdList.FGR("debug")
    H.eq(#Printed(env, "GamePadEnable 1"), 1, "the CVars")
    H.eq(#Printed(env, "GamePadEmulateShift missing"), 1)
    H.eq(#Printed(env, "Debug on"), 1)
    env.SlashCmdList.FGR("debug")
    H.eq(#Printed(env, "Debug off"), 1)
    env.SlashCmdList.FGR("nonsense")
    H.eq(#Printed(env, "Failed to find subcommand 'nonsense'"), 1)
    env.SlashCmdList.FGR("on extra")
    H.eq(#Printed(env, "Wrong number of arguments for 'on' (expected 0)"), 1)
    H.eq(env.BINDING_NAME_FOREVERGAMEPADREBIND_TOGGLE, "Show or hide the gamepad binding table")
end)

H.test("the saved settings are cleaned at load", function()
    local ns, env = Load(KeyboardBindings(), {
        enabled = "yes", override = false, rows = { ["1"] = "", ["2"] = "bad" },
        written = { account = { PAD2 = "ACTION_3", [3] = "x" }, [7] = {} }, window = { point = 1 }
    })
    local db = env.ForeverGamepadRebindSettings
    H.eq(db.enabled, true)
    H.eq(db.override, false)
    H.eq(db.block, true)
    H.eq(db.rows["1"], "")
    H.eq(db.rows["2"], "PAD1")
    H.same(db.written, { account = { PAD2 = "ACTION_3" } })
    H.eq(db.window, nil)
end)
