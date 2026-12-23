local H = require("harness")
local Stubs = require("wow_stubs")

-- Import and export in the shared settings file JimsForeverSettings.lua (FRV-576) with faked encoders: the round trip in
-- both formats, what an export holds, every rule for a text that comes from outside, copying between the characters of
-- the account, the one step back and an export of several AddOns. The client's own encoders and how the windows look
-- are the in-game test's job.

local function Source(file)
    local handle = assert(io.open("addons/ForeverSpellTimers/" .. file, "rb"))
    local text = handle:read("*a")
    handle:close()
    return text
end
local MAIN, SETTINGS = Source("JimsForeverAddOns.lua"), Source("JimsForeverSettings.lua")
local ALL, HUNTER, PALADIN = "*", "Shapri Estess", "Elfiehu Ntress"
local RED, ODD = { r = 1, g = 0, b = 0 }, { r = 128 / 255, g = 1 / 3, b = 0.1 }

-- Encoders that keep the tables aside and hand out a text for them, as the client's do for whoever reads them back
local function FakeEncoders(env)
    local kept = {}
    env.C_EncodingUtil = {
        SerializeCBOR = function(value) kept[#kept + 1] = value; return "cbor" .. #kept end,
        CompressString = function(text) return "deflate-" .. text end,
        EncodeBase64 = function(text) return "b64-" .. text end,
        DecodeBase64 = function(text) return text:match("^b64%-(.*)$") end,
        DecompressString = function(text) return (assert(text, "nothing to read"):match("^deflate%-(.*)$")) end,
        DeserializeCBOR = function(text) return kept[tonumber(assert(text, "nothing to read"):match("^cbor(%d+)$"))] end
    }
    return function(value) return env.C_EncodingUtil.EncodeBase64("deflate-" .. env.C_EncodingUtil.SerializeCBOR(value)) end
end

local function Declare(env, folder, name)
    local settings = env.JimsForeverAddOns:NewSettings({
        addon = folder, name = name, title = "Forever " .. name, prefix = "FTT", description = "A test.", hasTransfer = true,
        list = {
            { path = "enabled", kind = "boolean", default = true, label = "Enable", isSwitch = true },
            { path = "width", kind = "number", default = 200, min = 60, max = 400, label = "Width", unit = " px" },
            { path = "text.mode", kind = "choice", default = "a", label = "Mode", group = "Text",
                choices = { { value = "a", name = "First" }, { value = "b", name = "Second" } } },
            { path = "text.color", kind = "color", default = RED, label = "Color" },
            { path = "font", kind = "string", default = "Arial", label = "Font" }
        }
    })
    return settings
end

-- The Hunter's client with two AddOns; returns the first one's settings, the shared table, the environment, the encoder
local function Login(saved, more)
    local env = Stubs.NewEnvironment()
    env.UnitNameUnmodified = function() return "Shapri", "Estess" end
    env.UnitClass = function() return "Hunter", "HUNTER" end
    env.UnitGUID = function() return "Player-1" end
    env.RegionalUniqueNamesEnabled = function() return true end
    env.date = function() return "2026-12-23" end
    env.StaticPopup_ShowCustomGenericConfirmation = function(data) env.popup = data end
    env.C_AddOns = { GetAddOnMetadata = function() return "1.2.3" end, GetNumAddOns = function() return 0 end }
    local encode = FakeEncoders(env)
    for key, value in pairs(more or {}) do env[key] = value end
    for _, text in ipairs({ MAIN, SETTINGS }) do
        local chunk = assert(loadstring(text, "=shared"))
        setfenv(chunk, env)
        chunk("ForeverTest", {})
    end
    local JFA = env.JimsForeverAddOns
    local settings, other = Declare(env, "ForeverTest", "Test"), Declare(env, "ForeverOther", "Other")
    env.JimsForeverAddOnsDB = { characters = { [PALADIN] = { class = "PALADIN", seen = 1 } } }
    settings:Load(saved or {})
    other:Load({ width = 111 })
    env.FireEvent("ADDON_LOADED", "ForeverTest")
    env.FireEvent("PLAYER_LOGIN")
    return settings, JFA, env, encode, other
end

local MINE = { width = 300, x = 12, log = { 1 }, text = { mode = "b", color = ODD }, font = 'My "own" \\ font\ttab' }
local function Mine() return { width = 300, x = 12, log = { 1 },
    text = { mode = "b", color = { r = ODD.r, g = ODD.g, b = ODD.b } }, font = MINE.font } end

H.test("transfer: a set exported and imported elsewhere gives the same values, in both formats", function()
    for _, isReadable in ipairs({ false, true }) do
        local from, JFA, env = Login(Mine())
        local text = JFA:Export({ from }, ALL, isReadable)
        H.eq(text:find(isReadable and '^{\n  "addons": {\n    "ForeverTest": {' or "^!JFA1!ForeverTest!b64%-") ~= nil, true, "its form")
        H.eq(text:find("log") or text:find('"x"'), nil, "nothing that is no setting")
        local to, there = Login({ width = 90 })
        if not isReadable then there = JFA; to = JFA:NewSettings(to.def); to:Load({ width = 90 }) end
        local preview = there:PreviewImport(text, to, ALL)
        H.eq(preview.problem, nil, "no problem")
        H.same({ preview.changed, preview.same, preview.skipped }, { 4, 1, 0 }, "what it says")
        H.eq(to:Used().width, 90, "nothing is written while it is looked at")
        there:ApplyImport(preview)
        for _, path in ipairs({ "enabled", "width", "text.mode", "text.color", "font" }) do
            H.same(to:Get(path), from:Get(path), path)
        end
        H.eq(to:Used().text.color ~= from:Used().text.color, true, "no table is shared")
        H.eq(to:Used().x, nil, "no place")
        H.eq(env.popup, nil, "no question")
    end
end)

H.test("transfer: a text from outside: what is refused and why", function()
    local settings, JFA, _, encode = Login()
    local function Problem(text) return JFA:PreviewImport(text, settings, ALL).problem end
    local function String(data, owner) return "!JFA1!" .. (owner or "ForeverTest") .. "!" .. encode(data) end
    local good = { width = 90 }
    H.eq(Problem("  \n"), nil, "nothing pasted yet")
    for _, case in ipairs({
        { "hello", "This is not a settings export." }, { "!WA:2!abc", "This is not a settings export." },
        { "[1, 2]", "This is not a settings export." }, { '{ "width": 90 }', "This is not a settings export." },
        { String({ format = 1, addons = {} }), "This is not a settings export." },
        { String({ format = 1, addons = { ForeverTest = 3 } }), "This is not a settings export." },
        { ("x"):rep(200001), "This is not a settings export." },
        { "!JFA1!ForeverTest!b64-defl", "The string is damaged or not complete. Copy all of it." },
        { "!JFA1!ForeverTest!", "The string is damaged or not complete. Copy all of it." },
        { '{ "format": 1, "addons": {', "The text is damaged or not complete. Copy all of it." },
        { ('{"a":'):rep(5000), "The text is damaged or not complete. Copy all of it." },
        { "!JFA2!ForeverTest!anything", "Made by a newer version: update Forever Test first." },
        { "!JFA2!*!anything", "Made by a newer version: update your AddOns first." },
        { '{ "format": 2, "addons": {} }', "Made by a newer version: update your AddOns first." },
        { String({ format = 1, addons = { ForeverOther = { settings = good } } }, "ForeverOther"),
            "This is an export of Forever Other, not of Forever Test." },
        { String({ format = 1, addons = { ["|cFFNo"] = { settings = good } } }), "This is an export of ||cFFNo, not of Forever Test." }
    }) do
        H.eq(Problem(case[1]), case[2], case[1]:sub(1, 40))
    end
    H.eq(Problem(String({ format = 1, addons = { ForeverTest = { settings = good }, ForeverOther = { settings = good } } })), nil,
        "one of several AddOns is this one")
end)

H.test("transfer: a value the AddOn does not take: out of range, of the wrong kind, no choice, unknown", function()
    local settings, JFA, _, encode = Login()
    local text = "!JFA1!ForeverTest!" .. encode({ format = 1, from = "A|cFF000000B", addons = { ForeverTest = { version = "0.1", settings = {
        width = 9999, enabled = 1, ["text.mode"] = "zzz", ["text.color"] = { r = 2, g = 0, b = 0.5 }, font = "|cFFFF0000x|r", glow = true, [7] = 1 } } } })
    local preview = JFA:PreviewImport(text, settings, ALL)
    H.same({ preview.changed, preview.same, preview.skipped }, { 2, 0, 5 }, "the counts")
    H.eq(preview.data.from, "A||cFF000000B", "no markup of a stranger")
    local lines = table.concat(preview.lines, "\n")
    for _, part in ipairs({ "Width: 200 px  ->  400 px|cFFFF8000  (brought into its range)|r", "Skipped: Enable (not valid here)",
        "Skipped: Text: Mode (not valid here)", "Skipped: Font (not valid here)", "Skipped: glow (not a setting of this version)" }) do
        H.eq(lines:find(part, 1, true) ~= nil, true, part)
    end
    JFA:ApplyImport(preview)
    H.same(settings:Used(), { enabled = true, width = 400, text = { mode = "a", color = { r = 1, g = 0, b = 0.5 } }, font = "Arial" },
        "applied; what the text lacks keeps its value")
end)

H.test("transfer: from and to another character, with a question, and the one step back", function()
    local settings, _, env = Login({ width = 300 })
    H.same(settings:ListSources(), {}, "no other set")
    H.same(settings:ListTargets(), { HUNTER, PALADIN }, "everybody")
    settings:AskCopy(ALL, PALADIN)
    H.eq(env.popup.text:find("0 of 5 will change. " .. PALADIN .. " gets its own settings.", 1, true) ~= nil, true, "a new set")
    env.popup.callback()
    settings:Change(PALADIN, "width", 80)
    H.same(settings:ListSources(), { PALADIN }, "a source now")
    env.popup = nil
    settings:AskCopy(PALADIN, ALL)
    H.eq(env.popup.text, "Copy the Test settings of Elfiehu Ntress to All characters?\n\n1 of 5 will change.", "the question")
    H.eq(settings:Used().width, 300, "asked first")
    env.popup.callback()
    H.eq(settings:Used().width, 80, "copied")
    settings:Undo(settings.undo.id)
    H.eq(settings:Used().width, 300, "back")
    env.popup = nil
    settings:Change(PALADIN, "width", 300)
    settings:AskCopy(PALADIN, ALL)
    H.eq(env.popup, nil, "the same already: no question")
end)

H.test("transfer: an import for a character without its own set makes one; undone it is gone again", function()
    local settings, JFA = Login({ width = 300 })
    local text = JFA:Export({ settings }, ALL, true):gsub('"width": 300', '"width": 70')
    JFA:ApplyImport(JFA:PreviewImport(text, settings, HUNTER))
    H.same({ settings:Used().width, settings:GetSet(ALL).width }, { 70, 300 }, "its own")
    settings:Undo(settings.undo.id)
    H.eq(settings:Used(), settings:GetSet(ALL), "All characters again")
    H.eq(settings.saved.characters, nil, "no trace")
end)

H.test("transfer: what could be undone is gone with the character's set, one made later stays", function()
    local settings, JFA, env = Login({ width = 300 })
    local text = JFA:Export({ settings }, ALL, true):gsub('"width": 300', '"width": 70')
    JFA:ApplyImport(JFA:PreviewImport(text, settings, HUNTER))
    local id = settings.undo.id
    settings:RemoveSet(HUNTER)
    settings:CreateSet(HUNTER)
    settings:Change(HUNTER, "width", 123)
    env.printed = {}
    settings:Undo(id)
    H.eq(settings:GetSet(HUNTER).width, 123, "the player's own set")
    H.eq(env.printed[1]:find("Failed to undo", 1, true) ~= nil, true, "and says so")
    -- another character's set removed: the way back stays
    JFA:ApplyImport(JFA:PreviewImport(text, settings, HUNTER))
    settings:CreateSet(PALADIN)
    settings:RemoveSet(PALADIN)
    settings:Undo(settings.undo.id)
    H.eq(settings:GetSet(HUNTER).width, 123, "undone")
end)

H.test("transfer: every AddOn in one text; an unticked one and one that is not here change nothing", function()
    local settings, JFA, _, _, other = Login({ width = 300 })
    local text = JFA:Export(JFA:ListSettings())
    H.eq(text:sub(1, 8), "!JFA1!*!", "several")
    settings:Set("width", 100)
    other:Set("width", 100)
    local preview = JFA:PreviewImport(text, nil, nil, { ForeverOther = true })
    H.same({ #preview.parts, preview.changed }, { 2, 1 }, "one is unticked")
    JFA:ApplyImport(preview)
    H.same({ settings:Used().width, other:Used().width }, { 300, 100 }, "only the ticked one")
    JFA.settingsObjects.ForeverOther = nil
    preview = JFA:PreviewImport(text)
    H.same({ preview.parts[2].name, preview.parts[2].isOn, preview.problem }, { "ForeverOther", false }, "named, not applied")
end)

H.test("transfer: without the client's encoders the readable text is the one format", function()
    local settings, JFA = Login(Mine(), { C_EncodingUtil = false })
    H.eq(JFA:Export({ settings }, ALL, false), nil, "no compact string")
    H.eq(JFA:PreviewImport("!JFA1!ForeverTest!abc", settings, ALL).problem,
        "This client cannot read the compact string. Export it as readable text.", "none read")
    H.eq(JFA:PreviewImport(JFA:Export({ settings }, ALL, true), settings, ALL).same, 5, "the text works")
end)

-- Widgets that keep what the windows' code puts on them
local function AddWidgets(env)
    local create = env.CreateFrame
    env.made = {}
    env.CreateFrame = function(kind, name, parent, template)
        local frame = create(kind, name, parent)
        function frame:HookScript(script, hook)
            local before = self.scripts[script]
            self.scripts[script] = function(...)
                if before then before(...) end
                hook(...)
            end
        end
        function frame:SetEnabled(on) self.isOn = on end
        function frame:SetChecked(on) self.isChecked = on end
        function frame:GetChecked() return self.isChecked end
        function frame:SetupMenu(fill) self.fill = fill end
        function frame:OverrideText(text) self.choice = text end
        frame.Text, frame.text = create(), nil
        if template == "UIRadioButtonTemplate" then frame.text = create() end
        if template == "InputScrollFrameTemplate" then
            frame.EditBox, frame.CharCount = env.CreateFrame("EditBox"), create()
            local box = frame.EditBox
            function box:SetText(text)
                local isNew = text ~= self.text
                self.text = text
                if isNew and self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, false) end
            end
            box.text = ""
        end
        if kind == "Button" then env.made[#env.made + 1] = frame end
        return frame
    end
end

H.test("transfer: the windows: export shows the text, import previews it, waits for the fight's end, then applies", function()
    local isInCombat = false
    local settings, JFA, env = Login({ width = 300 }, { InCombatLockdown = function() return isInCombat end })
    AddWidgets(env)
    JFA:ShowExport({ settings }, ALL)
    local text = env.JimsForeverSettingsExport.box.text
    H.eq(text:find("^!JFA1!ForeverTest!") ~= nil, true, "compact by itself")
    H.eq(env.JimsForeverSettingsExport.status.text, "5 settings. The text is selected: Ctrl+C copies it.", "the line")
    settings:Set("width", 100)

    JFA:ShowImport(settings, ALL)
    local window = env.JimsForeverSettingsImport
    H.eq(window.accept.isOn, false, "nothing pasted")
    window.box:SetText("nonsense")
    H.eq(window.status.text, "|cFFFF0000This is not a settings export.|r", "why not")
    window.box:SetText(text)
    H.same({ window.accept.isOn, window.status.text, window.count.text }, { true,
        "From All characters, Forever Test 1.2.3, exported 2026-12-23.",
        "5 settings: 1 change, 4 are the same already, 0 skipped." }, "the preview")
    H.eq(window.lines.text, "Width: 100 px  ->  300 px", "old and new")
    -- as in the client: the event comes just before the lockdown
    env.FireEvent("PLAYER_REGEN_DISABLED")
    isInCombat = true
    H.eq(window.accept.isOn, false, "not in a fight")
    H.eq(window.status.text, "|cFFFF8000You are in combat: the import waits for its end.|r", "and says so")
    window.accept.scripts.OnClick()
    H.eq(settings:Used().width, 100, "nothing written")
    isInCombat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    window.accept.scripts.OnClick()
    H.eq(settings:Used().width, 300, "imported")
    H.same({ window:IsShown(), window.box.text }, { false, "" }, "closed and empty")
end)
