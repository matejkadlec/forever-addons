local H = require("harness")
local P = require("settings_page")

-- ForeverGamepadRebind loaded whole on stubs (FRV-227) over a faked keybinding store (SetBinding, GetBindingKey,
-- SaveBindings and the override keybindings): Save writes each free chord as the second keybinding of its keyboard
-- key's action and saves the set in use, the keyboard keys stay first, a taken chord stays as it was, the override
-- keybindings follow the bound rows (priority, this AddOn's own frame) and step aside while a gamepad menu is open,
-- the trigger keys are blocked only with the Gamepad UI on, a cleared row and /fgr off remove only what the AddOn
-- wrote, Save in combat waits for its end, the window's cells (a press on the pad with LT held, Save, Revert,
-- Reset), /fgr and its subcommands, the Gamepad UI's binding stack of both clients (the manager of 1.60.1, the module
-- of 1.60.2, FRV-745), the saved settings cleaned at load. On the shared settings code (FRV-584): the two switches of
-- 1.1.7 read into one, a character's own table that reaches the account keybindings only by Apply (the chat's link, the
-- window's button), what is said at login, combat, turning it off, the page with Defaults that leaves the table, the
-- table in an export. Off for a character, the window tells what Apply does (FRV-1062). Rows (FRV-594): one added by a
-- key press, bound and removed again, the default ones back, the table with them in a character's set and an export,
-- "Button names". Whether the live client answers like this is the in-game test's job.

local FOLDER = "addons/ForeverGamepadRebind"
local FILES = { "JimsForeverSettings.lua", "Locale.lua", "Core.lua", "SettingsList.lua", "ForeverGamepadRebind.lua",
    "Window.lua", "SettingsPanel.lua" }

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"))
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
    -- as in the client, a frame that comes up runs its OnShow
    local create = env.CreateFrame
    env.CreateFrame = function(...)
        local frame = create(...)
        function frame:Show()
            local was = self.shown
            self.shown = true
            if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
        end
        function frame:SetEnabled(on) self.enabled = on == true end
        function frame:IsEnabled() return self.enabled ~= false end
        return frame
    end
    env.GameTooltip = env.CreateFrame()
    return store
end

-- The AddOn loaded and logged in over a keybinding store with these keybindings
-- name: the playing character ("First Surname"); Setup(env, store): a change of the client before the first file
local function Load(initial, saved, client, name, Setup)
    local store
    local ns, env = H.LoadAddon(FOLDER, FILES, function(env)
        store = InstallBindings(env, initial, client)
        env.ForeverGamepadRebindSettings = saved
        local first, surname = (name or "Elfiehu Ntress"):match("^(%S+) (%S+)$")
        env.UnitNameUnmodified = function() return first, surname end
        env.RegionalUniqueNamesEnabled = function() return true end
        env.UnitClass = function() return "Hunter", "HUNTER" end
        store.links = {}
        env.EventRegistry = { RegisterCallback = function(_, event, fn)
            if event == "SetItemRef" then store.links[#store.links + 1] = fn end
        end }
        if Setup then Setup(env, store) end
    end)
    env.FireEvent("ADDON_LOADED", "ForeverGamepadRebind")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    return ns, env, store
end

-- A click on the last chat line's [Apply]
local function ClickApply(env, store)
    local link = env.printed[#env.printed]:match("|H(.-)|h%[Apply%]|h")
    assert(link, "no [Apply] in: " .. tostring(env.printed[#env.printed]))
    for _, fn in ipairs(store.links) do fn(nil, link) end
end

-- The keybindings of a store as a list, for the next login over the same ones
local function Bindings(store)
    local list = {}
    for action, keys in pairs(store.order) do
        for _, key in ipairs(keys) do list[#list + 1] = { key, action } end
    end
    return list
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
    -- the one switch: neither overrides nor blocking (FRV-584)
    store.gamepadUI = true
    ns.SetOption("override", false)
    H.eq(next(store.overrides), nil, "off: nothing set")
    ns.SetOption("override", true)
    H.eq(store.overrides.PAD2.action, "ACTION_3")
    H.eq(store.overrides.PADLTRIGGER.action, "CLICK ForeverGamepadRebindBlocker:LeftButton")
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
    H.eq(#Printed(env, "in-game test"), 0, "no word of the development")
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
    H.eq(db.block, nil, "the second switch of 1.1.7 is gone")
    H.eq(db.rows["1"], "")
    H.eq(db.rows["2"], "PAD1")
    H.same(db.written, { account = { PAD2 = "ACTION_3" } })
    H.same(db.writtenRows, {})
    H.eq(db.window, nil)
end)

H.test("the two switches of 1.1.7 become one: off only where the first was off (FRV-584)", function()
    for _, case in ipairs({ { true, true, true }, { true, false, true }, { false, true, false }, { false, false, false },
        { nil, false, true }, { nil, nil, true } }) do
        local rows = { ["1"] = "PAD5", G = "" }
        local ns, env = Load(KeyboardBindings(), { enabled = true, override = case[1], block = case[2], rows = rows })
        local db = env.ForeverGamepadRebindSettings
        local what = tostring(case[1]) .. ", " .. tostring(case[2])
        H.eq(db.override, case[3], what)
        H.eq(db.block, nil, what)
        H.eq(db.rows["1"], "PAD5", "the table stays")
        H.eq(db.rows.G, "", "a cleared row too")
    end
end)

H.test("with no character set nothing is said at login and Save writes at once (FRV-584)", function()
    -- what 1.1.7 saved: no table noted beside the keybindings
    local initial = KeyboardBindings()
    initial[#initial + 1] = { "PAD2", "ACTION_3" }
    local ns, env, store = Load(initial, { enabled = true, override = true, block = true, rows = { ["1"] = "PAD5" },
        written = { account = { PAD2 = "ACTION_3" } } })
    H.eq(#env.printed, 0, "silent")
    H.eq(#store.saves, 0, "nothing written at login")
    ns.Save(ns.SavedRows())
    H.eq(store.map.PAD5, "ACTION_1")
    H.eq(#Printed(env, "[Apply]"), 0)
    -- a change in Options is the player's own: the next login is silent too
    store.Bind("PAD5", "JUMP")
    local _, env2 = Load(Bindings(store), env.ForeverGamepadRebindSettings)
    H.eq(#env2.printed, 0, "the same table: silent")
end)

H.test("a character's own table reaches the account keybindings only by Apply (FRV-584)", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.Save(ns.DefaultRows())
    local saved = env.ForeverGamepadRebindSettings
    ns.settings:CreateSet("Elfiehu Ntress")
    env.SlashCmdList.FGR("")
    local frame, save = env.ForeverGamepadRebindFrame, env.ForeverGamepadRebindFrameSave
    frame.scripts.OnShow(frame)
    H.eq(Plain(frame.state:GetText()):find("Apply writes it into the account keybindings", 1, true) ~= nil, true)
    -- G's row (20) from LT + Y to LT + RT + Y
    local before = #store.saves
    env.ForeverGamepadRebindFrameChord20.scripts.OnClick(env.ForeverGamepadRebindFrameChord20, "LeftButton")
    frame.scripts.OnGamePadButtonDown(frame, "PADLTRIGGER")
    frame.scripts.OnGamePadButtonDown(frame, "PADRTRIGGER")
    frame.scripts.OnGamePadButtonDown(frame, "PAD4")
    H.eq(save:GetText(), "Save")
    save.scripts.OnClick()
    H.eq(saved.characters["Elfiehu Ntress"].rows.G, "CTRL-SHIFT-PAD4", "kept in its own set")
    H.eq(saved.rows.G, "SHIFT-PAD4", "All characters' table is as it was")
    H.eq(store.map["SHIFT-PAD4"], "ACTION_G", "the others' button still does what it did")
    H.eq(#store.saves, before, "no keybinding touched")
    H.eq(#Printed(env, "This character's table differs from the account keybindings (your characters share them): "
        .. "1 to bind, 1 to remove. [Apply]"), 1)
    H.eq(save:GetText(), "Apply", "the button writes now")

    -- the next login: one line, and nothing rewritten
    local initial = Bindings(store)
    local _, env2, store2 = Load(initial, P.Copy(saved))
    H.eq(#Printed(env2, "[Apply]"), 1, "one line")
    H.eq(#store2.saves, 0)
    -- another character uses the table that is written: silent
    local _, env3 = Load(initial, P.Copy(saved), nil, "Shapri Estess")
    H.eq(#env3.printed, 0)

    -- Apply, from the line of the login
    ClickApply(env2, store2)
    H.eq(store2.map["SHIFT-PAD4"], nil, "only its own old button out")
    H.same(store2.order.ACTION_G, { "G", "CTRL-SHIFT-PAD4" })
    H.eq(store2.overrides["CTRL-SHIFT-PAD4"].action, "ACTION_G")
    H.eq(#Printed(env2, "Saved: 1 bound, 1 removed, 0 not possible"), 1)
    -- now the other character is the one that differs, this one is not told again
    local after = env2.ForeverGamepadRebindSettings
    local _, env4 = Load(Bindings(store2), P.Copy(after), nil, "Shapri Estess")
    H.eq(#Printed(env4, "[Apply]"), 1)
    local _, env5 = Load(Bindings(store2), P.Copy(after))
    H.eq(#env5.printed, 0)

    -- the window's Apply does the same
    save.scripts.OnClick()
    H.same(store.order.ACTION_G, { "G", "CTRL-SHIFT-PAD4" })
    H.eq(save:GetText(), "Apply")
end)

H.test("Apply keeps the rules of Save: nothing overwritten, only its own removed (FRV-584)", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.Save(ns.DefaultRows())
    ns.settings:CreateSet("Elfiehu Ntress")
    store.Bind("PADPADDLE1", "JUMP")
    store.Bind("SHIFT-PAD1", "JUMP") -- Tab's button, rebound in Options since
    local rows = ns.DefaultRows()
    rows["1"] = "PADPADDLE1"
    rows.TAB = ""
    ns.Save(rows)
    ClickApply(env, store)
    H.eq(store.map.PADPADDLE1, "JUMP", "taken: not overwritten")
    H.eq(store.map["SHIFT-PAD1"], "JUMP", "rebound in Options: not removed")
    H.eq(store.map.PAD3, nil, "its own, wanted by no row any more")
end)

H.test("a character's own keybindings are nobody else's: Save writes them at once (FRV-584)", function()
    local ns, env, store = Load(KeyboardBindings())
    store.set = 2
    ns.settings:CreateSet("Elfiehu Ntress")
    ns.Save(ns.DefaultRows())
    H.eq(store.map.PAD2, "ACTION_3")
    H.eq(#Printed(env, "[Apply]"), 0)
end)

H.test("Apply in combat waits for its end; a table changed meanwhile is asked for again (FRV-584)", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.settings:CreateSet("Elfiehu Ntress")
    ns.Save(ns.DefaultRows())
    store.combat = true
    ClickApply(env, store)
    H.eq(store.map.PAD2, nil)
    H.eq(ns.SavePending(), true)
    local rows = ns.DefaultRows()
    rows["3"] = ""
    ns.Save(rows)
    H.eq(ns.SavePending(), false, "the click was for the table before")
    store.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(store.map.PAD3, nil, "not written without a new Apply")
    store.combat = true
    env.printed[#env.printed + 1] = "|Haddon:ForeverGamepadRebind:apply|h[Apply]|h"
    ClickApply(env, store)
    store.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(store.map.PAD3, "ACTION_1")
    H.eq(store.map.PAD2, nil, "the row cleared in the fight")
    H.eq(#Printed(env, "Saved: 28 bound"), 1)
end)

H.test("off for one character: the others keep their buttons until Apply (FRV-584)", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.Save(ns.DefaultRows())
    ns.settings:CreateSet("Elfiehu Ntress")
    env.SlashCmdList.FGR("off")
    H.eq(store.map.PAD2, "ACTION_3", "still in the account keybindings")
    H.eq(next(store.overrides), nil, "its own override keybindings are gone at once")
    H.eq(env.ForeverGamepadRebindSettings.enabled, true, "on for All characters")
    H.eq(#Printed(env, "is off for this character, but 29 keybindings it wrote are still in the account keybindings"), 1)
    ClickApply(env, store)
    H.eq(store.map.PAD2, nil)
    H.eq(#Printed(env, "Removed the gamepad keybindings this AddOn wrote: 29"), 1)
    -- the other character has no buttons now: it is told
    local _, env2, store2 = Load(Bindings(store), P.Copy(env.ForeverGamepadRebindSettings), nil, "Shapri Estess")
    ClickApply(env2, store2)
    H.eq(store2.map.PAD2, "ACTION_3")
end)

H.test("off for one character: the window's button, rows and state line say what Apply does (FRV-1062)", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.Save(ns.DefaultRows())
    ns.settings:CreateSet("Elfiehu Ntress")
    env.SlashCmdList.FGR("off")
    env.SlashCmdList.FGR("")
    local frame, save = env.ForeverGamepadRebindFrame, env.ForeverGamepadRebindFrameSave
    -- the statuses of the rows shown, counted by their text
    local function Statuses()
        local counts = {}
        for index = 1, 29 do
            local status = env["ForeverGamepadRebindFrameChord" .. index].parent.status.full
            counts[status] = (counts[status] or 0) + 1
        end
        return counts
    end
    local function Says(text) return Plain(frame.state:GetText()):find(text, 1, true) ~= nil end
    H.eq(save:GetText(), "Apply")
    H.eq(save:IsEnabled(), true, "the table is the one written, and Apply takes it out")
    H.same(Statuses(), { ["Removed when you click Apply"] = 29 })
    H.eq(Says("Apply removes the 29 keybindings it wrote from the account keybindings"), true)
    H.eq(Says("Apply writes it"), false)
    -- an edit is saved first, and binds nothing
    env.ForeverGamepadRebindFrameClear1.scripts.OnClick()
    H.eq(save:GetText(), "Save")
    save.scripts.OnClick()
    H.eq(store.map.PAD3, "ACTION_1", "Save changes no keybinding")
    H.eq(save:GetText(), "Apply")
    -- in combat it waits, and does not speak of writing the table
    store.combat = true
    save.scripts.OnClick()
    H.eq(#Printed(env, "The table is written"), 0)
    H.eq(#Printed(env, "The keybindings change as soon as the fight ends"), 1)
    store.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(store.map.PAD2, nil)
    H.eq(#Printed(env, "Removed the gamepad keybindings this AddOn wrote: 29"), 1)
    -- nothing left: nothing to click, and no row promises a keybinding
    H.eq(save:IsEnabled(), false)
    H.same(Statuses(), { ["Not bound while off"] = 28, ["No gamepad button"] = 1 })
    H.eq(Says("Apply removes"), false)
end)

H.test("off with All characters: Apply takes out what a removed set left (FRV-1062)", function()
    local ns, env, store = Load(KeyboardBindings())
    env.SlashCmdList.FGR("off")
    ns.settings:CreateSet("Elfiehu Ntress")
    env.SlashCmdList.FGR("on")
    ns.Apply()
    ns.settings:RemoveSet("Elfiehu Ntress")
    H.eq(ns.IsEnabled(), false)
    H.eq(store.map.PAD2, "ACTION_3", "still written")
    env.SlashCmdList.FGR("")
    local save = env.ForeverGamepadRebindFrameSave
    H.eq(save:GetText(), "Apply")
    save.scripts.OnClick()
    H.eq(store.map.PAD2, nil)
    H.eq(save:GetText(), "Save")
    H.eq(save:IsEnabled(), false)
end)

H.test("another table by an import or a removed set: offered, never written, and the window's edits go (FRV-584)", function()
    local ns, env, store = Load(KeyboardBindings())
    ns.Save(ns.DefaultRows())
    env.SlashCmdList.FGR("")
    env.ForeverGamepadRebindFrameClear1.scripts.OnClick()
    local settings = ns.settings
    -- LT + RT + Y and a cleared row come in as a text would bring them; no chord at all is refused
    local compared = settings:Compare({ ["rows.G"] = "CTRL-SHIFT-PAD4", ["rows.R"] = "", ["rows.F"] = "JUMP" }, "*")
    H.eq(#compared.changes, 2)
    H.same(compared.skipped, { "Table: F (not valid here)" })
    settings:Apply("*", compared.changes, "a friend")
    H.eq(ns.SavedRows().G, "CTRL-SHIFT-PAD4")
    H.eq(ns.SavedRows().R, "")
    H.eq(store.map["SHIFT-PAD4"], "ACTION_G", "not written")
    H.eq(#Printed(env, "1 to bind, 2 to remove. [Apply]"), 1)
    H.eq(Plain(env.ForeverGamepadRebindFrameChord1:GetText()), "X", "the edit of the table before is gone")
    H.eq(settings:GetPart("*").settings["rows.G"], "CTRL-SHIFT-PAD4", "and an export holds the table")
    -- the character's own set, applied, then removed: All characters' table is offered
    settings:CreateSet("Elfiehu Ntress")
    ns.Save(ns.DefaultRows())
    ns.Apply()
    env.printed = {}
    settings:RemoveSet("Elfiehu Ntress")
    H.eq(#Printed(env, "1 to bind, 2 to remove. [Apply]"), 1)
end)

H.test("the page: one switch, Defaults asks and leaves the table (FRV-584)", function()
    local store
    local rows = { G = "" }
    local ns, env, Control = P.Login({ addon = "ForeverGamepadRebind", saved = "ForeverGamepadRebindSettings",
        db = { override = false, block = true, rows = rows, characters = nil },
        Setup = function(env)
            local settings, tooltip = env.Settings, env.GameTooltip
            store = InstallBindings(env, KeyboardBindings())
            env.Settings, env.GameTooltip = settings, tooltip
        end })
    local db = env.ForeverGamepadRebindSettings
    H.eq(Control("override"):GetChecked(), false)
    H.eq(Control("override").Text:GetText(), "Take priority over the Gamepad UI")
    H.eq(P.Tip(env, Control("override")):find("Default: on", 1, true) ~= nil, true)
    H.eq(P.Tip(env, Control("Defaults")):find("The table stays", 1, true) ~= nil, true, "Defaults says so before the click")
    Control("Defaults").scripts.OnClick(Control("Defaults"))
    H.eq(env.question, "Reset the Gamepad Rebind settings of All characters?\n\n\"Take priority over the Gamepad UI\" is "
        .. "turned on and \"Button names\" is Xbox again.\nThe table stays: \"Reset to default layout\" in the binding table "
        .. "resets that.")
    H.eq(db.override, false, "nothing before the answer")
    env.Accept()
    H.eq(db.override, true)
    H.eq(db.rows.G, "", "the table stays")
    H.eq(Control("override"):GetChecked(), true)
    env.question = nil
    Control("Defaults").scripts.OnClick(Control("Defaults"))
    H.eq(env.question, nil, "nothing to reset: no question")
    -- the game's own Defaults for all settings leaves the table too
    P.Click(Control("override"))
    env.ForeverGamepadRebindSettingsPanel.OnDefault()
    H.eq(db.override, true)
    H.eq(db.rows.G, "")
    -- off: the switch under it is greyed and says why
    P.Click(Control("enabled"))
    H.eq(db.enabled, false)
    H.eq(Control("override").enabled, false)
    H.eq(P.Tip(env, Control("override")):find("Needs \"Enable Forever Gamepad Rebind\"", 1, true) ~= nil, true)
    -- the page of another set changes that set alone
    ns.settings:CreateSet("Shapri Estess")
    ns.settings:Pick("Shapri Estess")
    P.Click(Control("enabled"))
    H.eq(db.characters["Shapri Estess"].enabled, true)
    H.eq(db.enabled, false)
    H.eq(next(store.map) ~= nil and store.map.PAD2, nil, "nothing written for a character that is not playing")
end)

-- The window open over these keybindings; Press(key): a click on Add a row and a key pressed; Cell(what, key): a part of
-- the row a key has now ("Chord", "Clear", "Remove"), nil when it has none
local function OpenTable(initial, saved)
    local ns, env, store = Load(initial, saved)
    env.SlashCmdList.FGR("")
    local frame = env.ForeverGamepadRebindFrame
    frame.keyboard = false
    function frame:EnableKeyboard(on) self.keyboard = on end
    local w = { ns = ns, env = env, store = store, frame = frame, db = env.ForeverGamepadRebindSettings }
    function w.Click(name, button)
        local control = env["ForeverGamepadRebindFrame" .. name]
        control.scripts.OnClick(control, button or "LeftButton")
    end
    function w.Press(key)
        w.Click("Add")
        frame.scripts.OnKeyDown(frame, key)
        frame.scripts.OnKeyUp(frame, key)
    end
    function w.Cell(what, key)
        for index = 1, 80 do
            local cell = env["ForeverGamepadRebindFrame" .. what .. index]
            if not cell then return nil end
            if cell.parent.rowKey == key and cell.parent:IsShown() then return what .. index end
        end
    end
    function w.Pad(key, ...)
        w.Click(w.Cell("Chord", key))
        for _, button in ipairs({ ... }) do frame.scripts.OnGamePadButtonDown(frame, button) end
    end
    return w
end

H.test("a row added for Q: bound second, and removing it takes out exactly that keybinding (FRV-594)", function()
    local initial = KeyboardBindings()
    initial[#initial + 1] = { "Q", "ACTION_Q" }
    initial[#initial + 1] = { "E", "ACTION_E" }
    initial[#initial + 1] = { "PADFORWARD", "ACTION_E" } -- set by the player in Options
    local w = OpenTable(initial)
    w.Click("Save")
    H.eq(w.Cell("Chord", "Q"), nil)
    w.Press("Q")
    H.eq(w.frame.keyboard, false, "the keyboard is the game's again")
    H.eq(w.Cell("Chord", "Q"), "Chord30", "under the default layout")
    H.eq(Plain(w.frame.state:GetText()):find("Unsaved changes", 1, true) ~= nil, true)
    w.Pad("Q", "PADLTRIGGER", "PADFORWARD")
    H.eq(Plain(w.env[("ForeverGamepadRebindFrame" .. w.Cell("Chord", "Q"))]:GetText()), "LT + Menu")
    H.eq(w.store.map["SHIFT-PADFORWARD"], nil, "not before Save")
    w.Click("Save")
    H.same(w.store.order.ACTION_Q, { "Q", "SHIFT-PADFORWARD" })
    H.eq(w.store.overrides["SHIFT-PADFORWARD"].action, "ACTION_Q")
    H.eq(w.db.added["1"], "Q SHIFT-PADFORWARD")
    H.eq(w.db.writtenRows.account.Q, "SHIFT-PADFORWARD")
    -- a row for E with the player's own button: bound, not the AddOn's
    w.Press("E")
    w.Pad("E", "PADFORWARD")
    w.Click("Save")
    H.eq(w.db.written.account.PADFORWARD, nil)
    -- the next login over the same data is silent, the row is there
    local _, env2 = Load(Bindings(w.store), P.Copy(w.db))
    H.eq(#env2.printed, 0)
    H.eq(env2.ForeverGamepadRebindSettings.writtenRows.account.Q, "SHIFT-PADFORWARD")
    -- both rows removed: one keybinding goes
    local before = P.Copy(w.store.map)
    w.Click(w.Cell("Remove", "Q"))
    w.Click(w.Cell("Remove", "E"))
    H.eq(w.Cell("Chord", "Q"), nil)
    H.eq(w.store.map["SHIFT-PADFORWARD"], "ACTION_Q", "not before Save")
    w.Click("Save")
    before["SHIFT-PADFORWARD"] = nil
    H.same(w.store.map, before, "exactly that keybinding")
    H.eq(w.store.map.PADFORWARD, "ACTION_E", "the player's own stays")
    H.eq(w.db.added["1"], "none")
    H.eq(#Printed(w.env, "Saved: 0 bound, 1 removed, 0 not possible"), 1)
end)

H.test("a default row removed stays away until Reset to default layout, or its key is added again (FRV-594)", function()
    local w = OpenTable(KeyboardBindings())
    w.Click("Save")
    w.Click(w.Cell("Remove", "G"))
    w.Click(w.Cell("Remove", "BUTTON2"))
    w.Press("Q")
    w.Click("Save")
    H.eq(w.store.map["SHIFT-PAD4"], nil)
    H.eq(w.store.map["SHIFT-PAD3"], nil)
    H.same(w.store.order.ACTION_G, { "G" })
    H.eq(w.db.rows.G, "none")
    local w2 = OpenTable(Bindings(w.store), P.Copy(w.db))
    H.eq(#w2.env.printed, 0, "a removed row is nothing to apply")
    H.eq(w2.Cell("Chord", "G"), nil, "still gone after the login")
    H.eq(w2.Cell("Chord", "Q") ~= nil, true, "and the added one there")
    -- G pressed: its row comes back in its place, without a button
    w2.Press("G")
    H.eq(w2.Cell("Chord", "G"), "Chord19", "after ; and before R, with the mouse button's row still gone")
    H.eq(w2.ns.SavedRows().G, nil, "not saved yet")
    -- the right mouse button: clicked on the waiting button
    w2.Click("Add")
    w2.Click("Add", "RightButton")
    H.eq(w2.Cell("Chord", "BUTTON2"), "Chord17")
    w2.Click("Reset")
    w2.Click("Save")
    H.same(w2.ns.SavedRows(), w2.ns.DefaultRows(), "the 29 default rows, and no other")
    H.eq(w2.store.map["SHIFT-PAD4"], "ACTION_G")
    H.eq(w2.store.map["SHIFT-PAD3"], "INTERACTMOUSEOVER")
end)

H.test("Add a row: a key with a row marks that row, Escape and a second click cancel, modifiers wait (FRV-594)", function()
    local w = OpenTable(KeyboardBindings())
    local env, frame = w.env, w.frame
    local function Marked()
        local list = {}
        for index = 1, 80 do
            local cell = env["ForeverGamepadRebindFrameChord" .. index]
            if cell and cell.parent.mark:IsShown() then list[#list + 1] = cell.parent.rowKey end
        end
        return table.concat(list, ",")
    end
    w.Press("G")
    H.eq(Marked(), "G")
    H.eq(w.Cell("Chord", "G"), "Chord20")
    H.eq(env.ForeverGamepadRebindFrameChord30, nil, "no new row")
    H.eq(Plain(frame.state:GetText()):find("Unsaved", 1, true), nil, "and nothing to save")
    w.Press(";")
    H.eq(Marked(), "SEMICOLON", "the client's name of the key")
    -- Shift held: its own press is no key, Shift + Q is
    env.IsShiftKeyDown = function() return true end
    w.Click("Add")
    H.eq(Plain(env.ForeverGamepadRebindFrameAdd:GetText()), "Press a key...")
    H.eq(frame.keyboard, true)
    frame.scripts.OnKeyDown(frame, "LSHIFT")
    frame.scripts.OnKeyUp(frame, "LSHIFT")
    H.eq(frame.keyboard, true, "still waiting")
    frame.scripts.OnKeyDown(frame, "Q")
    H.eq(frame.keyboard, true, "until the key is up again")
    frame.scripts.OnKeyUp(frame, "Q")
    H.eq(frame.keyboard, false)
    H.eq(Marked(), "SHIFT-Q")
    env.IsShiftKeyDown = function() return false end
    w.Press("ESCAPE")
    H.eq(w.Cell("Chord", "ESCAPE"), nil)
    H.eq(Plain(env.ForeverGamepadRebindFrameAdd:GetText()), "Add a row")
    w.Click("Add")
    w.Click("Add")
    H.eq(frame.keyboard, false, "a second click stops")
    frame.scripts.OnKeyDown(frame, "T")
    H.eq(w.Cell("Chord", "T"), nil, "no key taken without a click before")
    -- nothing pressed in time
    w.Click("Add")
    env.FlushTimers()
    H.eq(frame.keyboard, false)
    -- the window closed while it waits
    w.Click("Add")
    frame:Hide()
    H.eq(frame.keyboard, false)
end)

H.test("the table takes 40 added rows and says so (FRV-594)", function()
    local w = OpenTable(KeyboardBindings())
    for i = 1, 41 do w.Press("F" .. (100 + i)) end
    H.eq(w.Cell("Chord", "F140") ~= nil, true)
    H.eq(w.Cell("Chord", "F141"), nil)
    H.eq(#Printed(w.env, "Failed to add a row for F141. The table holds at most 40 rows"), 1)
    w.Click(w.Cell("Remove", "G"))
    w.Press("G")
    H.eq(w.Cell("Chord", "G") ~= nil, true, "a default row needs no place")
    w.Click("Save")
    H.eq(#w.ns.AddedKeys(w.ns.SavedRows()), 40)
end)

H.test("rows and button names are part of a character's set and of an export (FRV-594)", function()
    local ns, env = Load(KeyboardBindings())
    local rows = ns.DefaultRows()
    rows.G = nil
    rows.Q = "SHIFT-PAD1"
    ns.Save(rows)
    ns.SetOption("buttonNames", "playstation")
    ns.settings:CreateSet("Elfiehu Ntress")
    H.same(ns.SavedRows(), rows, "the character's copy")
    ns.Save(ns.DefaultRows())
    H.same(ns.RowsOf(env.ForeverGamepadRebindSettings), rows, "All characters' table is as it was")
    local data = env.JimsForeverAddOns:ReadExport(env.JimsForeverAddOns:Export({ ns.settings }, "*", true))
    local values = data.addons.ForeverGamepadRebind.settings
    -- another account
    local ns2, env2 = Load(KeyboardBindings())
    local compared = ns2.settings:Compare(values, "*")
    H.same(compared.skipped, {})
    local lines = {}
    for _, change in ipairs(compared.changes) do
        lines[#lines + 1] = change.entry.label .. ": " .. ns2.settings:Describe(change.entry.path, change.old) .. " -> "
            .. ns2.settings:Describe(change.entry.path, change.new)
    end
    H.same(lines, { "Button names: Xbox -> PlayStation", "G: LT + Y -> No row", "Added row 1: No row -> Q: LT + A" })
    ns2.settings:Apply("*", compared.changes, "a friend")
    H.same(ns2.SavedRows(), rows)
    H.eq(ns2.ButtonNames(), "playstation")
    -- the text of 1.2.0 has neither: the added rows stay
    values = { ["rows.G"] = "SHIFT-PAD4" }
    ns2.settings:Apply("*", ns2.settings:Compare(values, "*").changes, "an older version")
    H.eq(ns2.SavedRows().G, "SHIFT-PAD4")
    H.eq(ns2.SavedRows().Q, "SHIFT-PAD1")
end)

H.test("what 1.2.0 saved is the same table with Xbox names (FRV-594)", function()
    local old = { enabled = true, override = true, rows = { G = "", R = "PAD5" }, written = {}, writtenRows = {} }
    local ns0 = Load(KeyboardBindings())
    for key, chord in pairs(ns0.DefaultRows()) do old.rows[key] = old.rows[key] or chord end
    old.characters = { ["Elfiehu Ntress"] = { enabled = true, override = false, rows = P.Copy(old.rows) } }
    local expected = P.Copy(old.rows)
    local ns, env = Load(KeyboardBindings(), P.Copy(old))
    local db = env.ForeverGamepadRebindSettings
    H.same(ns.SavedRows(), expected)
    H.same(ns.RowsOf(db), expected)
    H.eq(ns.ButtonNames(), "xbox")
    H.eq(db.characters["Elfiehu Ntress"].override, false)
end)

H.test("Button names on the page: labels in the window, nothing in the keybindings (FRV-594)", function()
    local store
    local ns, env, Control = P.Login({ addon = "ForeverGamepadRebind", saved = "ForeverGamepadRebindSettings",
        Setup = function(env)
            local settings, tooltip = env.Settings, env.GameTooltip
            store = InstallBindings(env, KeyboardBindings())
            env.Settings, env.GameTooltip = settings, tooltip
            local create = env.CreateFrame
            env.CreateFrame = function(kind, ...)
                local frame = create(kind, ...)
                if kind == "DropdownButton" then
                    function frame:SetupMenu(fill) self.fill = fill end
                    function frame:OverrideText(text) self.choice = text end
                end
                return frame
            end
        end })
    ns.Save(ns.DefaultRows())
    ns.ShowWindow()
    local before, saves = P.Copy(store.map), #store.saves
    local dropdown = Control("buttonNames")
    H.eq(dropdown.choice, "Xbox")
    H.eq(P.Tip(env, dropdown):find("Default: Xbox", 1, true) ~= nil, true)
    local radios = {}
    dropdown.fill(dropdown, { CreateRadio = function(_, name, IsChosen, Pick, value)
        radios[#radios + 1] = { name = name, IsChosen = IsChosen, Pick = Pick, value = value }
    end })
    H.eq(#radios, 3)
    H.eq(radios[1].IsChosen(radios[1].value), true)
    H.eq(Plain(env.ForeverGamepadRebindFrameChord17:GetText()), "LT + X")
    radios[2].Pick(radios[2].value)
    H.eq(dropdown.choice, "PlayStation")
    H.eq(Plain(env.ForeverGamepadRebindFrameChord17:GetText()), "L2 + Square", "the open window at once")
    radios[3].Pick(radios[3].value)
    H.eq(Plain(env.ForeverGamepadRebindFrameChord17:GetText()), "L2 + Button 3")
    H.same(store.map, before, "no keybinding changes")
    H.eq(#store.saves, saves)
    H.eq(env.ForeverGamepadRebindSettings.rows.BUTTON2, "SHIFT-PAD3")
    -- Defaults brings Xbox back
    Control("Defaults").scripts.OnClick(Control("Defaults"))
    env.Accept()
    H.eq(ns.ButtonNames(), "xbox")
end)
