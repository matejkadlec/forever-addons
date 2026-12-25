local H = require("harness")
local P = require("settings_page")

-- ForeverRangeIndicator on the shared settings code (FRV-579) on a faked client: the declared defaults are those of
-- before, saved settings load unchanged, a character's own set, the settings page and the commands. The marker itself
-- (nameplates, range checks) is in-game QA.

local ME, ALT = "Elfiehu Ntress", "Shapri Estess"
local Copy, Click, Tip, Printed = P.Copy, P.Click, P.Tip, P.Printed

-- env.marker: what the marker's frame was told; env.updates: whether the range is followed
local function Login(db, name, class)
    return P.Login({ addon = "ForeverRangeIndicator", saved = "ForeverRangeIndicatorSettings", db = db, name = name,
        class = class, Setup = function(env)
            env.UnitExists = function() return false end
            env.C_Spell = { GetSpellInfo = function() return { minRange = 8, maxRange = 35 } end }
            local create = env.CreateFrame
            env.CreateFrame = function(kind, frameName, ...)
                local frame = create(kind, frameName, ...)
                if frameName == "ForeverRangeIndicatorMarker" then
                    function frame:SetSize(width) env.markerSize = width end
                end
                local set = frame.SetScript
                function frame:SetScript(script, fn)
                    if script == "OnUpdate" then env.updates = fn ~= nil end
                    set(self, script, fn)
                end
                return frame
            end
        end })
end

local DEFAULTS = {
    enabled = true, shape = "circle", outline = true, size = 12, position = "topLeft", offsetX = 0, offsetY = 1,
    colors = {
        inRange = { r = 0.2, g = 0.55, b = 1 },
        nearEdge = { r = 1, g = 0.82, b = 0 },
        tooClose = { r = 1, g = 0.15, b = 0.1 },
        tooFar = { r = 0.55, g = 0.55, b = 0.55 }
    },
    opacity = { inRange = 100, nearEdge = 100, tooClose = 100, tooFar = 100 }
}

local function Has(text, part)
    H.eq(text:find(part, 1, true) ~= nil, true, part .. " in: " .. text)
end

H.test("a new install has the defaults of before", function()
    local ns, env = Login(nil)
    H.same(env.ForeverRangeIndicatorSettings, DEFAULTS, "saved")
    H.same(ns.settings:Used(), DEFAULTS, "used")
    H.eq(env.updates, true, "a Hunter's marker is on")
    local _, mage = Login(nil, nil, "MAGE")
    H.eq(mage.updates or false, false, "nobody else's")
end)

H.test("the saved settings load unchanged, broken ones get their default", function()
    local saved = {
        enabled = false, shape = "ring", outline = false, size = 20, position = "right", offsetX = -30, offsetY = 30,
        colors = {
            inRange = { r = 0, g = 1, b = 0.5 }, nearEdge = { r = 0.1, g = 0.2, b = 0.3 },
            tooClose = { r = 1, g = 1, b = 1 }, tooFar = { r = 0, g = 0, b = 0 }
        },
        opacity = { inRange = 0, nearEdge = 50, tooClose = 100, tooFar = 1 }
    }
    local ns, env = Login(Copy(saved))
    H.same(ns.settings:Used(), saved, "kept")
    H.same({ env.markerSize, env.updates or false }, { 20, false }, "the marker follows them")

    ns = Login({ enabled = "yes", shape = "star", position = "middle", size = 99, offsetX = "x", colors = { inRange = { r = 1 }, tooFar = 3 } })
    local expected = Copy(DEFAULTS)
    expected.size = 32
    H.same(ns.settings:Used(), expected, "cleaned")
end)

H.test("switched off on one Hunter and on for another", function()
    local ns, env = Login(nil)
    ns.settings:CreateSet(ME)
    env.SlashCmdList.FRI("off")
    H.eq(env.updates, false, "off here")
    local ns2, env2, Control = Login(Copy(env.ForeverRangeIndicatorSettings), ALT)
    H.eq(env2.updates, true, "on for the other one")

    -- the page shows the first one's set: what is changed there does not reach the marker here
    ns2.settings:Pick(ME)
    H.eq(Control("size").enabled, false, "greyed: that Hunter's is off")
    Printed(env2)
    Click(Control("enabled"))
    Control("size"):SetValue(30)
    H.same({ env2.markerSize, Printed(env2) }, { 12, "" }, "nothing applied, no chat line")
    H.same(ns2.settings:Used(), (function()
        local all = Copy(DEFAULTS)
        all.characters = env2.ForeverRangeIndicatorSettings.characters
        return all
    end)(), "All characters stays")
    H.eq(env2.ForeverRangeIndicatorSettings.characters[ME].size, 30, "the first one's changed")
    H.eq(select(2, Login(Copy(env2.ForeverRangeIndicatorSettings))).markerSize, 30, "and is used there")
end)

H.test("every setting is on the page with its tooltip and changes the marker's settings", function()
    local ns, env, Control = Login(nil)
    for _, entry in ipairs(ns.settings.def.list) do
        local path = entry.path
        local default = "Default: " .. ns.settings:Describe(path, entry.default)
        local controls = { env["ForeverRangeIndicatorSettings" .. path] }
        if entry.path:find("^opacity") then
            -- set in the color picker of its state's color, below
            H.eq(entry.default, 100, path .. ": solid")
        elseif entry.kind == "boolean" then
            Has(Tip(env, controls[1]), default)
            Click(controls[1])
            H.eq(ns.settings:Get(path), not entry.default, path .. " saved")
        elseif entry.kind == "choice" then
            for _, choice in ipairs(entry.choices) do
                local radio = Control(path .. choice.value)
                Has(Tip(env, radio), default)
                Click(radio)
                H.eq(ns.settings:Get(path), choice.value, path .. " saved")
                H.eq(radio.checked, true, choice.name .. " is the one ticked")
            end
        elseif entry.kind == "number" then
            local slider = controls[1]
            H.same(slider.range, { entry.min, entry.max, entry.max - entry.min }, path)
            Has(Tip(env, slider.Slider), default)
            Has(default, " px")
            slider:SetValue(entry.max)
            H.eq(ns.settings:Get(path), entry.max, path .. " saved")
        else
            Has(Tip(env, controls[1]), default)
            local picker, opacity = env.ColorPickerFrame, path:gsub("colors", "opacity")
            local alpha = 0.1
            function picker:GetColorRGB() return 0.5, 0.25, 0.75 end
            function picker:GetColorAlpha() return alpha end
            -- as the client's: it can tell of a change while it opens, with the opacity of the color it showed before
            function picker:SetupColorPickerAndShow(shown)
                self.info = shown
                shown.swatchFunc()
                alpha = shown.opacity
            end
            controls[1].scripts.OnClick(controls[1])
            local info = picker.info
            H.same({ ns.settings:Get(path), ns.settings:Get(opacity), info.opacity }, { entry.default, 100, 1 },
                path .. ": opening changes nothing")
            alpha = 0
            info.swatchFunc()
            H.same({ ns.settings:Get(path), ns.settings:Get(opacity) }, { { r = 0.5, g = 0.25, b = 0.75 }, 0 },
                path .. " follows the color picker")
            info.cancelFunc()
            H.same({ ns.settings:Get(path), ns.settings:Get(opacity) }, { entry.default, 100 }, path .. " back on Cancel")
        end
        ns.SetOption(path, entry.default)
    end
    H.same(ns.settings:Used(), DEFAULTS, "everything back")

    ns.SetOption("enabled", false)
    for _, control in ipairs({ "shapering", "outline", "offsetX", "colors.tooFar" }) do
        H.eq(Control(control).enabled, false, control .. " greyed")
    end
    Has(Tip(env, Control("outline")), 'Needs "Enable Forever Range Indicator".')
    H.eq(Control("enabled").enabled, true, "the switch is not")
end)

H.test("Defaults asks first, leaves the switch alone and can be undone", function()
    local ns, env, Control = Login({ enabled = false, size = 20, shape = "ring" })
    Click(Control("Defaults"))
    Has(env.question, "2 of 14 differ from the defaults.")
    H.eq(ns.settings:Get("size"), 20, "nothing before the answer")
    env.Accept()
    local expected = Copy(DEFAULTS)
    expected.enabled = false
    H.same(ns.settings:Used(), expected, "reset")
    H.eq(env.markerSize, 12, "the marker follows")
    ns.settings:Undo(1)
    H.same({ ns.settings:Get("size"), ns.settings:Get("shape"), env.markerSize }, { 20, "ring", 20 }, "back")
end)

H.test("the commands: options, the names in the chat and the help's order", function()
    local _, env = Login(nil)
    local fri = env.SlashCmdList.FRI
    fri("options")
    H.eq(env.opened, "Range Indicator", "opens the page")
    fri("off")
    H.eq(Printed(env):match("[^\n]*$"), "[FRI] Forever Range Indicator disabled.", "off")
    fri("off")
    H.eq(Printed(env), "[FRI] Forever Range Indicator is already disabled.", "off twice")
    fri("on")
    H.eq(Printed(env), "[FRI] Forever Range Indicator enabled.", "on")
    fri("help")
    local words = {}
    for word in Printed(env):gmatch("/fri (%l+) ") do words[#words + 1] = word end
    H.eq(table.concat(words, " "), "on off options debug help", "help")
end)
