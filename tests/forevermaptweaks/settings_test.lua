local H = require("harness")
local P = require("settings_page")

-- ForeverMapTweaks on the shared settings code (FRV-580) on a faked client: the declared defaults, the arrows' scales kept
-- while their switches are off, a character's own set, the settings page (every setting there with its tooltip, both ways,
-- greyed with the reason) and the commands. How it looks is in-game QA.

local Copy, Click, Tip, Printed = P.Copy, P.Click, P.Tip, P.Printed
local ADDON, SAVED = "ForeverMapTweaks", "ForeverMapTweaksSettings"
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
    enabled = true, zoneMode = "size", zoneSize = 14, mapArrow = true, arrowScale = 0.9, minimapArrow = false,
    minimapArrowScale = 1.5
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

H.test("an arrow's scale is kept while its switch is off, also through a /reload", function()
    local ns, env, Control = Login(nil)
    Control("arrowScale"):SetValue(0.6)
    Click(Control("mapArrow"))
    H.eq(ns.GetSettings().mapArrow, false, "unticked")
    H.eq(Control("arrowScale").enabled, false, "the slider is greyed")
    ns, env, Control = Login(Copy(env[SAVED]))
    H.eq(string.format("%.2f", Control("arrowScale").value), "0.60", "the greyed slider keeps its value")
    Click(Control("mapArrow"))
    H.same(Values(ns), With({ arrowScale = 0.6 }), "still 0.60x")

    -- the same through the commands
    env.SlashCmdList.FMT("arrow minimap 2")
    env.SlashCmdList.FMT("arrow minimap default")
    H.same(Values(ns), With({ arrowScale = 0.6, minimapArrowScale = 2 }), "/fmt arrow minimap default")
end)

H.test("a character's own set changes only that character", function()
    local ns, env = Login(nil)
    ns.settings:CreateSet(ME)
    env.SlashCmdList.FMT("zone 20")
    H.same(Values(ns), With({ zoneSize = 20 }), "the playing character's")

    local ns2, env2, Control = Login(Copy(env[SAVED]), ALT)
    H.same(Values(ns2), DEFAULTS, "another character plays by All characters")
    ns2.settings:Pick(ME)
    local applied, lines = env2.applied, #env2.printed
    Control("zoneSize"):SetValue(18)
    Click(Control("enabled"))
    H.same({ env2.applied, #env2.printed }, { applied, lines }, "nothing applied, no chat line")
    H.same(Values(ns2), DEFAULTS, "the playing character's settings stay")
    H.same(Values((Login(Copy(env2[SAVED])))), With({ enabled = false, zoneSize = 18 }), "the first one's own set")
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
    Grey("zoneSize", nil)
    ns.SetOption("zoneMode", "hide")
    Grey("zoneSize", 'Needs "Custom font size".')
    Grey("arrowScale", nil)
    Grey("minimapArrowScale", 'Needs "Bigger minimap arrow (drawn over the default one)".')
    ns.SetOption("enabled", false)
    for _, name in ipairs({ "zoneModehide", "zoneSize", "mapArrow", "arrowScale", "minimapArrow", "minimapArrowScale" }) do
        Grey(name, 'Needs "Enable Forever Map Tweaks".')
    end
    Grey("enabled", nil)
end)

H.test("the commands", function()
    local ns, env = Login(nil)
    local function Lines(command)
        env.printed = {}
        env.SlashCmdList.FMT(command)
        return Printed(env)
    end
    Lines("options")
    H.eq(env.opened, "Map Tweaks", "opens the page")
    H.eq(Lines("debug"), "[FMT] World map arrow: 0.9, minimap arrow: default", "debug")
    local help = Lines("help")
    H.eq(Lines(""), help, "the bare command is the help")
    for _, command in ipairs({ "on", "off", "zone <8-24|hide|default>", "arrow map <0.3-2|default>", "arrow minimap <1-3|default>", "options", "debug", "help" }) do
        Has(help, "/fmt " .. command .. " - ")
    end
    Has(Lines("zone 16"), "[FMT] Zone text font size set to 16")
    Has(Lines("zone hide"), "[FMT] Zone text hidden.")
    Has(Lines("zone tiny"), "Invalid value 'tiny' for 'zone' (expected 8-24, hide or default)")
    Has(Lines("arrow map 0.5"), "[FMT] World map player arrow scale set to 0.5")
    Has(Lines("arrow map 9"), "[FMT] World map player arrow scale set to 2", "a scale past the limit")
    Has(Lines("arrow minimap 0.5"), "it can only be made bigger")
    Has(Lines("arrow 0.7"), "Invalid value '0.7' for 'arrow' (expected map or minimap)")
    Has(Lines("arrow map"), "Wrong number of arguments for 'arrow map' (expected 1)")
    H.same(Values(ns), With({ zoneMode = "hide", zoneSize = 16, arrowScale = 2 }), "what they saved")
    Has(Lines("off"), "[FMT] Forever Map Tweaks disabled.")
    Has(Lines("off"), "[FMT] Forever Map Tweaks is already disabled.")
    Has(Lines("zone default"), "Forever Map Tweaks is disabled, the change applies after /fmt on.")
end)
