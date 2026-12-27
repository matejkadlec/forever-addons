local H = require("harness")
local P = require("settings_page")

-- ForeverEnhancedChat on the shared settings code (FRV-580) on a faked client: the declared defaults, a character's own
-- set, the settings page (every setting there with its tooltip, both ways, greyed with the reason) and the commands. How
-- it looks is in-game QA.

local Copy, Click, Tip, Printed = P.Copy, P.Click, P.Tip, P.Printed
local ADDON, SAVED = "ForeverEnhancedChat", "ForeverEnhancedChatSettings"
local ME, ALT = "Elfiehu Ntress", "Shapri Estess"

-- Log a character in and enter the world. env.applied counts how often every tweak was applied
local function Login(db, name)
    local ns, env, Control = P.Login({ addon = ADDON, saved = SAVED, db = db, name = name, Setup = function(env)
        env.EventRegistry = { RegisterCallback = function() end }
        env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    end })
    env.applied = 0
    ns.RegisterTweak("Test", function() env.applied = env.applied + 1 end)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return ns, env, Control
end

local function Has(text, part, what)
    H.eq(text:find(part, 1, true) ~= nil, true, (what or part) .. " in: " .. text)
end

-- What the AddOn plays by, without the sets and the saved data beside them
local function Values(ns)
    local values = {}
    for _, entry in ipairs(ns.settings.def.list) do
        local value = ns.GetSettings()[entry.path]
        values[entry.path] = type(value) == "number" and tonumber(string.format("%.2f", value)) or value
    end
    return values
end

local DEFAULTS = {
    enabled = true, chatMode = "auto", chatSize = 14, chatHistoryArrows = true, chatCopy = true, chatCopyClick = true
}

local function With(changes)
    local values = Copy(DEFAULTS)
    for key, value in pairs(changes) do values[key] = value end
    return values
end

H.test("a new install has the declared defaults, applied when the world is entered", function()
    local ns, env = Login(nil)
    H.same(Values(ns), DEFAULTS, "defaults")
    H.eq(env.applied, 1, "applied once")
    H.eq(Printed(env):find("Failed", 1, true), nil, "no error")
end)

H.test("a character's own set changes only that character", function()
    local ns, env = Login(nil)
    ns.settings:CreateSet(ME)
    env.SlashCmdList.FEC("size 20")
    H.same(Values(ns), With({ chatMode = "size", chatSize = 20 }), "the playing character's")

    local ns2, env2, Control = Login(Copy(env[SAVED]), ALT)
    H.same(Values(ns2), DEFAULTS, "another character plays by All characters")

    -- the page shows the first one's set: what is changed there is not applied here
    ns2.settings:Pick(ME)
    H.eq(Control("chatSize").value, 20, "the page shows the picked set")
    local applied, lines = env2.applied, #env2.printed
    Control("chatSize"):SetValue(18)
    Click(Control("enabled"))
    H.same({ env2.applied, #env2.printed }, { applied, lines }, "nothing applied, no chat line")
    H.same(Values(ns2), DEFAULTS, "the playing character's settings stay")
    H.eq(env2[SAVED].characters[ME].chatSize, 18, "the other one's changed")
    H.eq(Control("chatSize").enabled, false, "greyed: that character's Enhanced Chat is off")
    H.same(Values((Login(Copy(env2[SAVED])))), With({ enabled = false, chatMode = "size", chatSize = 18 }), "the first one's own set")
end)

H.test("every setting is on the page with its tooltip, both ways", function()
    local ns, env, Control = Login(nil)
    for _, entry in ipairs(ns.settings.def.list) do
        local path = entry.path
        local default = "Default: " .. ns.settings:Describe(path, entry.default)
        if entry.kind == "boolean" then
            H.eq(Control(path).checked, entry.default, path .. " shows its default")
            Has(Tip(env, Control(path)), default)
            Click(Control(path))
            H.eq(ns.GetSettings()[path], not entry.default, path .. " saved")
            ns.SetOption(path, entry.default)
            H.eq(Control(path).checked, entry.default, path .. " follows")
        elseif entry.kind == "choice" then
            for _, choice in ipairs(entry.choices) do
                local radio = Control(path .. choice.value)
                Has(Tip(env, radio), default)
                H.eq(#env.tip, 3, path .. choice.value .. " says what it does")
                Click(radio)
                H.eq(ns.GetSettings()[path], choice.value, path .. " saved")
                for _, other in ipairs(entry.choices) do
                    H.eq(Control(path .. other.value).checked, other == choice, path .. ": one choice at a time")
                end
            end
            ns.SetOption(path, entry.default)
        else
            local slider = Control(path)
            H.same(slider.range, { entry.min, entry.max, math.floor((entry.max - entry.min) / entry.step + 0.5) }, path)
            Has(Tip(env, slider.Slider), default)
            slider:SetValue(entry.max)
            H.eq(ns.GetSettings()[path], entry.max, path .. " saved")
            ns.SetOption(path, entry.default)
            H.eq(slider.value, entry.default, path .. " follows")
        end
    end
    H.same(Values(ns), DEFAULTS, "everything back")
end)

H.test("a control that does not count is greyed and says why", function()
    local ns, env, Control = Login(nil)
    local function Grey(name, reason)
        local control = Control(name)
        H.eq(control.enabled, reason == nil, name)
        local tip = Tip(env, type(control.Slider) == "table" and control.Slider or control)
        if reason then Has(tip, reason) else H.eq(tip:find("Needs", 1, true), nil, name .. " needs nothing") end
    end
    Grey("chatSize", 'Needs "Custom font size".')
    ns.SetOption("chatMode", "size")
    Grey("chatSize", nil)
    Grey("chatCopyClick", nil)
    ns.SetOption("chatCopy", false)
    Grey("chatCopyClick", 'Needs "Copy text from the chat".')
    ns.SetOption("chatCopy", true)
    ns.SetOption("enabled", false)
    for _, name in ipairs({ "chatModeauto", "chatSize", "chatHistoryArrows", "chatCopy", "chatCopyClick" }) do
        Grey(name, 'Needs "Enable Forever Enhanced Chat".')
    end
    Grey("enabled", nil)
end)

H.test("the commands", function()
    local ns, env = Login(nil)
    local function Lines(command)
        env.printed = {}
        env.SlashCmdList.FEC(command)
        return Printed(env)
    end
    Lines("options")
    H.eq(env.opened, "Enhanced Chat", "opens the page")
    H.eq(Lines("debug"), "[FEC] Chat history: on, lines: 0, bindings active: false, in combat: false\n"
        .. "[FEC] Chat copy: on, click on a line: on, ready: true, lines under the mouse: 0, clicked: 0, last look: none", "debug")
    local help = Lines("help")
    H.eq(Lines(""), help, "the bare command is the help")
    for _, command in ipairs({ "on", "off", "size <8-24|auto|default>", "history <on|off>", "copy", "copy <on|off>", "options", "debug", "help" }) do
        Has(help, "/fec " .. command .. " - ")
    end
    Has(Lines("size 40"), "[FEC] Chat input font size set to 24", "a size past the limit")
    Has(Lines("size default"), "[FEC] Chat input font reset to Blizzard default.")
    Has(Lines("size auto"), "[FEC] Chat input font size now matches the chat window.")
    Has(Lines("size big"), "Invalid value 'big' for 'size' (expected 8-24, auto or default)")
    Has(Lines("history OFF"), "[FEC] Chat history on Up/Down: off")
    Has(Lines("history"), "Wrong number of arguments for 'history' (expected 1)")
    H.same(Values(ns), With({ chatSize = 24, chatHistoryArrows = false }), "what they saved")
    Has(Lines("off"), "[FEC] Forever Enhanced Chat disabled.")
    Has(Lines("off"), "[FEC] Forever Enhanced Chat is already disabled.")
    Has(Lines("size 12"), "Forever Enhanced Chat is disabled, the change applies after /fec on.")
    Has(Lines("on"), "[FEC] Forever Enhanced Chat enabled.")
    Has(Lines("anon"), "Failed to find subcommand 'anon'. Use /fec help to see available commands")
end)
