local H = require("harness")
local Stubs = require("wow_stubs")

-- The shared settings file JimsForeverSettings.lua (FRV-575), loaded with JimsForeverAddOns.lua the way the client loads
-- them: one copy per AddOn into one environment, each AddOn's saved tables read before its ADDON_LOADED, then
-- PLAYER_LOGIN. Checked: the sets (create, copy, remove, the way back to All characters, a setting added later), the
-- check of a value, the account's characters (merged copies, a renamed one), Defaults with its question and Undo, the
-- game's own Defaults, "Settings for" with its orange line, the tooltips and the newest copy running. How the header
-- looks and what the live client answers is the in-game test's job.

local function Source(file)
    local handle = assert(io.open("addons/ForeverSpellTimers/" .. file, "rb"))
    local text = handle:read("*a")
    handle:close()
    return text
end
local MAIN, SETTINGS = Source("JimsForeverAddOns.lua"), Source("JimsForeverSettings.lua")

local HUNTER, PALADIN = "Shapri Estess", "Elfiehu Ntress"
local RED, BLUE = { r = 1, g = 0, b = 0 }, { r = 0, g = 0, b = 1 }

-- A frame that keeps its scripts, hooks, text and height
local function AddWidgets(env)
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, parent)
        local frame = create(kind, name, parent)
        function frame:HookScript(script, hook)
            local before = self.scripts[script]
            self.scripts[script] = function(...)
                if before then before(...) end
                hook(...)
            end
        end
        function frame:IsVisible() return self.shown == true end
        function frame:SetHeight(height) self.height = height end
        function frame:SetupMenu(fill) self.fill = fill end
        function frame:OverrideText(text) self.choice = text end
        return frame
    end
    env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
        SetText = function(_, text) env.tip = { text } end,
        AddLine = function(_, text) env.tip[#env.tip + 1] = text end }
end

-- A client with a character: { name, surname, guid, class, realm }, uniqueNames false: a realm without surnames
local function NewClient(who)
    local env = Stubs.NewEnvironment()
    env.clock = who.time or 1000
    AddWidgets(env)
    env.UnitNameUnmodified = function() return who.name, who.surname end
    env.UnitClass = function() return who.class or "Hunter", who.class or "HUNTER" end
    env.UnitGUID = function() return who.guid end
    env.RegionalUniqueNamesEnabled = function() return who.uniqueNames ~= false end
    env.GetRealmName = function() return who.realm end
    env.StaticPopup_ShowCustomGenericConfirmation = function(data) env.popup = data end
    env.callbacks = {}
    env.EventRegistry = { RegisterCallback = function(_, _, func, owner) env.callbacks[owner] = func end }
    env.C_AddOns = { GetAddOnMetadata = function() return "1.0.0" end, GetNumAddOns = function() return 0 end }
    return env
end

-- The files of one AddOn; source: another version of the settings file, false for an AddOn without it
local function LoadFiles(env, addon, source)
    for _, text in ipairs({ MAIN, source == nil and SETTINGS or source or nil }) do
        local chunk = assert(loadstring(text, "=" .. addon))
        setfenv(chunk, env)
        chunk(addon, {})
    end
end

-- The test AddOn's settings; log: what its callbacks were called for
local function Declare(env, log, more)
    local def = {
        addon = "ForeverTest", name = "Test", title = "Forever Test", prefix = "FTT", description = "A test.",
        list = {
            { path = "enabled", kind = "boolean", default = true, label = "Enable Forever Test", isSwitch = true },
            { path = "width", kind = "number", default = 200, min = 60, max = 400, label = "Width", unit = " px" },
            { path = "text.mode", kind = "choice", default = "a", label = "Mode",
                choices = { { value = "a", name = "First" }, { value = "b", name = "Second" } } },
            { path = "text.color", kind = "color", default = RED, label = "Color" },
            { path = "font", kind = "string", default = "Arial", label = "Font",
                Format = function(value) return "font " .. value end }
        },
        OnChange = function() log[#log + 1] = "change" end,
        OnRefresh = function() log[#log + 1] = "refresh" end
    }
    for key, value in pairs(more or {}) do def[key] = value end
    return env.JimsForeverAddOns:NewSettings(def)
end

-- One login: the test AddOn with its saved table and its copy of the shared one; returns the settings and the log
local function Login(who, saved, shared, more)
    local env = NewClient(who)
    local log = {}
    LoadFiles(env, "ForeverTest")
    local settings = Declare(env, log, more)
    env.JimsForeverAddOnsDB = shared
    settings:Load(saved)
    env.FireEvent("ADDON_LOADED", "ForeverTest")
    env.FireEvent("PLAYER_LOGIN")
    return settings, env, log
end

local function Hunter(time) return { name = "Shapri", surname = "Estess", guid = "Player-1", class = "HUNTER", time = time } end
local function Paladin(time) return { name = "Elfiehu", surname = "Ntress", guid = "Player-2", class = "PALADIN", time = time } end

H.test("All characters is the saved table as it was; what is missing or broken gets its default", function()
    local saved = { enabled = false, width = 300, x = 12, text = { mode = "nothing", color = BLUE }, log = { 1 } }
    local settings = Login(Hunter(), saved)
    H.eq(settings:Used(), saved, "the same table")
    H.same(saved, { enabled = false, width = 300, x = 12, text = { mode = "a", color = BLUE }, font = "Arial", log = { 1 } },
        "no key moved, none added besides the defaults")
    H.eq(settings:Shown(), saved, "on the page too")
end)

H.test("a value is brought into its range; one of the wrong kind or no choice is none", function()
    local settings = Login(Hunter(), {})
    for _, case in ipairs({
        { "width", 250.4, 250 }, { "width", 1, 60 }, { "width", 1 / 0, 400 }, { "width", "90", 90 }, { "width", "wide" },
        { "width", 0 / 0 }, { "width", true }, { "enabled", 1 }, { "enabled", false, false }, { "text.mode", "b", "b" },
        { "text.mode", "c" }, { "font", "" }, { "font", 3 }, { "text.color", "red" }, { "text.color", { r = 1, g = 1 } }
    }) do
        H.eq(settings:Check(case[1], case[2]), case[3], case[1] .. " " .. tostring(case[2]))
    end
    local color = { r = 2, g = -1, b = 0.5, name = "x" }
    H.same(settings:Check("text.color", color), { r = 1, g = 0, b = 0.5 }, "a color")
    H.eq(settings:Set("text.mode", "c"), false, "not saved")
    H.eq(settings:Used().text.mode, "a", "the old one stays")
    H.eq(pcall(settings.Set, settings, "wdith", 1), false, "a name that is not declared is an error")
end)

H.test("a character's own set: a whole copy that changes alone, gone with Remove", function()
    local saved = { width = 300, x = 5 }
    local settings, _, log = Login(Hunter(), saved)
    settings:CreateSet(HUNTER)
    local own = settings:Used()
    H.same(own, { enabled = true, width = 300, text = { mode = "a", color = RED }, font = "Arial" },
        "a copy of the settings, without the rest of the table")
    H.eq(own.text ~= saved.text and own.text.color ~= saved.text.color, true, "no table is shared")
    H.eq(settings:Set("width", 100), true, "the set in use")
    H.eq(settings:Set("text.color", BLUE), true, "a color")
    H.same({ saved.width, own.width, saved.text.color, own.text.color }, { 300, 100, RED, BLUE }, "only its own")

    settings:CreateSet(PALADIN)
    settings:Pick(PALADIN)
    H.eq(settings:Set("width", 222), false, "another character's set is not in use")
    H.eq(settings:SetUsed("width", 111), true, "a slash command changes the one in use")
    H.same({ saved.width, own.width, saved.characters[PALADIN].width }, { 300, 111, 222 }, "each its own")

    for i = #log, 1, -1 do log[i] = nil end
    settings:RemoveSet(PALADIN)
    H.same(log, { "refresh" }, "another character's: nothing to apply")
    settings:RemoveSet(HUNTER)
    H.same(log, { "refresh", "change", "refresh" }, "the playing one: applied")
    H.eq(settings:Used(), saved, "All characters again")
    H.eq(saved.characters, nil, "no trace in the saved table")
end)

H.test("a character without a set uses All characters; a setting added later comes from there once", function()
    local saved = { width = 300, font = "Morpheus", characters = {
        [HUNTER] = { enabled = false, width = 9999, text = { mode = "b" } }, [PALADIN] = "broken" } }
    local settings = Login(Paladin(), saved)
    H.eq(settings:Used(), saved, "the Paladin has none (a broken one is dropped)")
    settings = Login(Hunter(), saved)
    H.same(settings:Used(), { enabled = false, width = 400, text = { mode = "b", color = RED }, font = "Morpheus" },
        "checked, the missing ones as in All characters")
    settings:Pick("*")
    settings:Set("font", "Skurri")
    H.eq(settings:Used().font, "Morpheus", "its own from then on")
end)

H.test("the characters of the account: merged one by one from every AddOn's copy, saved with each", function()
    local env = NewClient(Hunter(5000))
    for _, addon in ipairs({ { "ForeverA", { updated = 9, characters = { [PALADIN] = { class = "PALADIN", seen = 10 } } } },
        { "ForeverB", { updated = 1, characters = { [PALADIN] = { class = "PALADIN", seen = 20, guid = "Player-2" },
            ["Retribae Tion"] = { class = "PALADIN", seen = 3 }, broken = 7 } } } }) do
        LoadFiles(env, addon[1])
        env.JimsForeverAddOnsDB = addon[2]
        env.FireEvent("ADDON_LOADED", addon[1])
    end
    env.FireEvent("PLAYER_LOGIN")
    H.same(env.JimsForeverAddOnsDB.characters, {
        [HUNTER] = { class = "HUNTER", guid = "Player-1", seen = 5000 },
        [PALADIN] = { class = "PALADIN", seen = 20, guid = "Player-2" }, ["Retribae Tion"] = { class = "PALADIN", seen = 3 }
    }, "the entry seen last of each")
    H.eq(env.JimsForeverAddOnsDB.updated, 9, "the shared settings themselves still come from one copy")
end)

H.test("a renamed character keeps its set, also in an AddOn that was off when it logged in", function()
    local shared = { characters = { ["Old Name"] = { guid = "Player-1", seen = 10, former = { ["Older Name"] = true } },
        [PALADIN] = { guid = "Player-2", seen = 5 } } }
    local saved = { characters = { ["Old Name"] = { width = 100 } } }
    local settings, env, log = Login(Hunter(), saved, shared)
    H.eq(settings:Used().width, 100, "under the new name")
    H.eq(saved.characters["Old Name"], nil, "moved")
    H.eq(log[1], "change", "and applied")
    local list = env.JimsForeverAddOnsDB.characters
    H.eq(list["Old Name"], nil, "one entry")
    H.same(list[HUNTER].former, { ["Old Name"] = true, ["Older Name"] = true }, "that knows its names")

    saved = { characters = { ["Older Name"] = { width = 150 } } }
    settings = Login(Paladin(), saved, { characters = list })
    H.eq(settings:GetSet(HUNTER).width, 150, "from another character, later")

    saved = { characters = { ["Old Name"] = { width = 170 } } }
    list["Old Name"] = { guid = "Player-9", seen = 2000 }
    settings = Login(Paladin(), saved, { characters = list })
    H.eq(settings:GetSet("Old Name").width, 170, "a new character with the old name keeps what stands under it")
end)

H.test("the playing character's name: surname, realm, and a client that tells it late", function()
    local settings, env = Login({ name = "Shapri", surname = "x", uniqueNames = false, realm = "Camelot" }, {})
    H.eq(env.JimsForeverAddOns:GetPlayingName(), "Shapri - Camelot", "without unique names: the realm")
    H.eq(settings:GetUsedKey(), "*", "All characters")

    local who = { name = "Shapri", guid = "Player-1" }
    env = NewClient(who)
    local log = {}
    LoadFiles(env, "ForeverTest")
    settings = Declare(env, log)
    settings:Load({ width = 300, characters = { [HUNTER] = { width = 100 } } })
    H.eq(settings:Used().width, 300, "no surname yet: All characters")
    who.surname = "Estess"
    env.JimsForeverAddOns.playingName = nil
    env.FireEvent("PLAYER_LOGIN")
    H.eq(settings:Used().width, 100, "its own")

    env = NewClient(who)
    env.issecretvalue = function(value) return value == "Shapri" end
    LoadFiles(env, "ForeverTest")
    settings = Declare(env, log)
    settings:Load({})
    env.FireEvent("PLAYER_LOGIN")
    H.eq(settings:GetUsedKey() == "*" and next(env.JimsForeverAddOns.characters), nil, "a hidden name is not used")
end)

local function LinkOf(text) return text:match("|H(addon:[^|]+)|h%[Undo%]") end
local function ClickLink(env, link)
    for _, callback in pairs(env.callbacks) do callback(nil, link) end
end

H.test("Defaults asks, names the set and the number, leaves the switch, and Undo brings the values back", function()
    local saved = { enabled = false, width = 300, text = { mode = "b", color = BLUE }, x = 7 }
    local settings, env, log = Login(Hunter(), saved)
    settings:AskReset()
    H.eq(env.popup.text, "Reset the Test settings of All characters?\n\n3 of 4 differ from the defaults.", "the question")
    H.eq(saved.width, 300, "nothing before the answer")
    env.popup.callback()
    H.same(saved, { enabled = false, width = 200, text = { mode = "a", color = RED }, font = "Arial", x = 7 }, "reset")
    H.same(log, { "change", "refresh" }, "and applied")
    local link = LinkOf(env.printed[#env.printed])
    H.eq(env.printed[#env.printed]:find("[FTT] |cFFFFFF00All characters: Test settings reset", 1, true) ~= nil, true, "the line")

    saved.enabled = true
    ClickLink(env, link)
    H.same({ saved.width, saved.text.mode, saved.text.color, saved.enabled }, { 300, "b", BLUE, true }, "back, the switch as it is")
    ClickLink(env, link)
    H.eq(env.printed[#env.printed]:find("Failed to undo", 1, true) ~= nil, true, "only once")

    settings:ResetSet("*")
    settings:Set("width", 350)
    settings:ResetSet("*")
    ClickLink(env, link)
    H.eq(saved.width, 200, "an older line brings nothing back")
    ClickLink(env, LinkOf(env.printed[#env.printed - 1]))
    H.eq(saved.width, 350, "the last one does")

    -- the question open twice and accepted twice (FRV-959)
    settings:AskReset()
    local first = env.popup.callback
    settings:AskReset()
    first()
    env.popup.callback()
    ClickLink(env, LinkOf(env.printed[#env.printed]))
    H.eq(saved.width, 350, "the second answer resets nothing more, Undo still works")

    settings:ResetSet("*")
    env.popup = nil
    settings:AskReset()
    H.eq(env.popup, nil, "nothing to reset: no question")
end)

H.test("Defaults on another character's set, a part of the settings, and the AddOn's own choice of parts", function()
    local saved = { width = 300, characters = { [PALADIN] = { width = 100, text = { mode = "b" } } } }
    local texts = { name = "Text settings", label = "This tab", Includes = function(entry) return entry.keys[1] == "text" end }
    local parts = { texts, { name = "Test settings", label = "Every tab" } }
    local settings, env, log = Login(Hunter(), saved, nil, { GetResetParts = function() return parts end })
    env.MenuUtil = { CreateContextMenu = function(_, fill)
        env.menu = {}
        fill(nil, { CreateTitle = function() end, CreateButton = function(_, text, pick) env.menu[text] = pick end })
    end }
    settings:Pick(PALADIN)
    settings:OnDefaultsClick()
    env.menu["This tab"]()
    H.eq(env.popup.text, "Reset the Text settings of Elfiehu Ntress?\n\n1 of 2 differ from the defaults.", "a part")
    log[1], log[2] = nil, nil
    env.popup.callback()
    H.same({ settings:Shown().text.mode, settings:Shown().width, saved.width }, { "a", 100, 300 }, "only that part of that set")
    H.eq(log[1], "refresh", "nothing to apply for the playing character")
    env.menu["Every tab"]()
    settings:RemoveSet(PALADIN)
    env.popup.callback()
    H.eq(saved.width, 300, "a set removed while the question stood: nothing happens")
end)

H.test("the game's own Defaults: the playing character's set, without a question, with Undo", function()
    local saved = { width = 300, characters = { [HUNTER] = { width = 100, enabled = false } } }
    local settings, env = Login(Hunter(), saved)
    settings:Pick("*")
    settings:OnGameDefaults()
    H.same({ saved.width, settings:Used().width, settings:Used().enabled, env.popup }, { 300, 200, false }, "its own set")
    ClickLink(env, LinkOf(env.printed[#env.printed]))
    H.eq(settings:Used().width, 100, "Undo")
    settings:ResetSet(HUNTER)
    local lines = #env.printed
    settings:OnGameDefaults()
    H.eq(#env.printed, lines, "nothing differs: no line")
end)

H.test("Settings for: the list, a set made after a question, the orange line, Remove, and back when the page closes", function()
    local note
    local saved = {}
    local settings, env = Login(Paladin(), saved, { characters = { [HUNTER] = { seen = 1 } } },
        { GetNote = function() return note end })
    local page = env.CreateFrame("Frame")
    page:Show()
    settings:BuildHeader(page, "Test")
    local header = settings.header
    -- the menu as { text = pick }, its texts in order
    local function Menu()
        local menu = {}
        local function Add(_, text, isOn, pick, value)
            menu[#menu + 1] = text:gsub("|c%x%x%x%x%x%x%x%x", function(c) return c == "|cFFFFFFFF" and "+" or "-" end):gsub("|r", "")
            menu[menu[#menu]] = function() if pick then pick(value) else isOn() end end
        end
        header.dropdown.fill(nil, { CreateRadio = Add, CreateButton = Add, CreateDivider = function() end, SetScrollMode = function() end })
        return menu
    end
    local menu = Menu()
    H.same({ menu[1], menu[2], menu[3], menu[4] }, { "All characters", "-Elfiehu Ntress (playing)", "-Shapri Estess" }, "the list")
    H.eq(header.dropdown.choice, "All characters", "in use")
    local height = header.frame.height

    menu["-Shapri Estess"]()
    H.eq(env.popup.acceptText, "Create", "asks first")
    H.eq(settings:GetShownKey(), "*", "and still shows All characters")
    env.popup.callback()
    H.eq(header.dropdown.choice, HUNTER, "now its own")
    H.eq(header.lines[1].text, "Editing Shapri Estess. Elfiehu Ntress (playing) uses All characters.", "the orange line")
    H.eq(header.frame.height > height, true, "has its room")
    settings:Set("width", 100)
    H.same({ saved.width, saved.characters[HUNTER].width }, { 200, 100 }, "edits that set")

    menu = Menu()
    H.same({ menu[3], menu[4] }, { "+Shapri Estess", "Remove Shapri Estess's settings" }, "white, and it can be removed")
    page:Hide()
    H.eq(settings:GetShownKey(), "*", "the page closed: the set in use again")

    settings:CreateSet(PALADIN)
    note = "A note"
    menu["All characters"]()
    H.same({ header.lines[1].text, header.lines[2].text },
        { "A note", "Editing All characters. Elfiehu Ntress (playing) uses its own settings." }, "under the AddOn's own line")
    settings:Pick(HUNTER)
    Menu()["Remove Shapri Estess's settings"]()
    H.eq(saved.characters[HUNTER].width, 100, "asks first")
    env.popup.callback()
    H.eq(saved.characters[HUNTER], nil, "removed")
    settings:Pick(HUNTER)
    page:Hide()
    env.popup.callback()
    H.same({ saved.characters[HUNTER] ~= nil, settings:GetShownKey() }, { true, PALADIN },
        "Create after the page was closed: made, the page opens on the set in use (FRV-959)")
    H.eq(header.dropdown.choice, PALADIN, "the page is back on the set in use")
end)

H.test("a tooltip: the label, what it does, the default, and last why it is greyed", function()
    local settings, env = Login(Hunter(), {})
    local reason
    local function Tip(tip)
        local frame = env.CreateFrame("Frame")
        settings:AddTip(frame, tip)
        frame.scripts.OnEnter(frame)
        return env.tip
    end
    H.same(Tip({ path = "width", text = "How wide.", GetReason = function() return reason end }),
        { "Width", "How wide.", "Default: 200 px" }, "a number")
    reason = "Needs a sword."
    H.eq(Tip({ path = "width", text = "How wide.", GetReason = function() return reason end })[4], reason, "the last line")
    H.eq(Tip({ path = "enabled", text = "" })[3], "Default: on", "a switch")
    H.eq(Tip({ path = "text.mode", text = "" })[3], "Default: First", "a choice")
    H.eq(Tip({ path = "font", text = "" })[3], "Default: font Arial", "the AddOn's words")
    H.eq(Tip({ path = "text.color", text = "" })[3]:find(":255:0:0|t", 1, true) ~= nil, true, "a square in the color")
    H.same(Tip({ title = "Test", text = "Shows samples." }), { "Test", "Shows samples." }, "a button")
end)

H.test("the newest copy runs, also for settings an older copy declared; an AddOn without the file is no trouble", function()
    local newer, versions = SETTINGS:gsub("local VERSION = (%d+)\n", function(n) return "local VERSION = " .. n + 1 .. "\n" end)
    local changed
    newer, changed = newer:gsub('return tostring%(value%) %.%. %(entry%.unit or ""%)', 'return "newer " .. tostring(value)')
    H.same({ versions, changed }, { 1, 1 }, "the test's changes of the file")
    for _, order in ipairs({ { SETTINGS, newer }, { newer, SETTINGS } }) do
        local env = NewClient(Hunter())
        LoadFiles(env, "ForeverOld", false)
        LoadFiles(env, "ForeverTest", order[1])
        local settings = Declare(env, {})
        LoadFiles(env, "ForeverOther", order[2])
        settings:Load({})
        env.FireEvent("ADDON_LOADED", "ForeverOld")
        env.FireEvent("PLAYER_LOGIN")
        H.eq(settings:Describe("width", 5), "newer 5", "the newer code")
        H.eq(env.JimsForeverAddOnsDB.characters[HUNTER].class, "HUNTER", "the list is saved")
    end
end)
