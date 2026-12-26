local H = require("harness")
local Stubs = require("wow_stubs")

-- ForeverTweaks on the shared settings code (FRV-580) on a faked client: the declared defaults, the saved data of older
-- versions, the arrows' scales kept while their switches are off, a character's own set, the settings page (every
-- setting there with its tooltip, both ways, greyed with the reason) and the commands. How it looks is in-game QA.

local FOLDER = "addons/ForeverTweaks"
local NAME = "ForeverTweaksSettings"
local ME, ALT = "Elfiehu Ntress", "Shapri Estess"

local function Copy(t)
    local copy = {}
    for k, v in pairs(t) do copy[k] = type(v) == "table" and Copy(v) or v end
    return copy
end

-- Log a character in with the files of the .toc. Returns ns, env and Control(name)
local function Login(db, name)
    local env = Stubs.NewEnvironment()
    env.ForeverTweaksDB = db
    local first, surname = (name or ME):match("^(%S+) (%S+)$")
    env.UnitNameUnmodified = function() return first, surname end
    env.RegionalUniqueNamesEnabled = function() return true end
    env.UnitClass = function() return "Hunter", "HUNTER" end
    env.UnitGUID = function() return "Player-1-" .. first end
    env.C_CVar = { GetCVarInfo = function() end, AreCVarsLoaded = function() return true end, SetCVar = function() end }
    local create = env.CreateFrame
    env.CreateFrame = function(kind, frameName, parent, template)
        local frame = create(kind, frameName, parent, template)
        frame.hooks = {}
        function frame:HookScript(script, fn)
            self.hooks[script] = self.hooks[script] or {}
            table.insert(self.hooks[script], fn)
        end
        function frame:SetEnabled(on) self.enabled = on and true or false end
        function frame:SetChecked(on) self.checked = on and true or false end
        function frame:GetChecked() return self.checked end
        if template == "UICheckButtonTemplate" then frame.Text = env.CreateFrame() end
        if template == "UIRadioButtonTemplate" then frame.text = env.CreateFrame() end
        if template == "MinimalSliderWithSteppersTemplate" then
            frame.Slider = env.CreateFrame()
            function frame:Init(value, low, high, steps) self.value, self.range = value, { low, high, steps } end
            function frame:RegisterCallback(_, fn, owner) self.callback, self.owner = fn, owner end
            function frame:SetValue(value)
                if value == self.value then return end
                self.value = value
                self.callback(self.owner, value)
            end
        end
        return frame
    end
    env.MinimalSliderWithSteppersMixin = { Event = { OnValueChanged = "OnValueChanged" } }
    env.EventRegistry = { RegisterCallback = function() end }
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    env.GameTooltip = env.CreateFrame()
    function env.GameTooltip:SetText(text) env.tip = { text } end
    function env.GameTooltip:AddLine(text) table.insert(env.tip, text) end
    env.Settings = {
        RegisterCanvasLayoutCategory = function() return { ID = 1 } end,
        RegisterAddOnCategory = function() end,
        RegisterCanvasLayoutSubcategory = function(_, _, pageName) return { ID = pageName } end,
        OpenToCategory = function(id) env.opened = id end
    }

    local ns = {}
    for line in io.lines(FOLDER .. "/ForeverTweaks.toc") do
        local file = line:gsub("\r", ""):match("^([^#].*%.lua)$")
        if file then
            local chunk = assert(loadfile(FOLDER .. "/" .. file:gsub("\\", "/")))
            setfenv(chunk, env)
            chunk("ForeverTweaks", ns)
        end
    end
    env.applied = 0
    ns.RegisterTweak("Test", function() env.applied = env.applied + 1 end)
    env.FireEvent("ADDON_LOADED", "ForeverTweaks")
    env.FireEvent("PLAYER_LOGIN")
    env.appliedAtLogin = env.applied
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return ns, env, function(control) return assert(env[NAME .. control], "no control " .. control) end
end

local function Click(box)
    box:SetChecked(not box.checked)
    box.scripts.OnClick(box)
end

local function Tip(env, control)
    env.tip = {}
    for _, fn in ipairs(control.hooks.OnEnter or {}) do fn(control) end
    return table.concat(env.tip, "\n")
end

local function Has(text, part, what)
    H.eq(text:find(part, 1, true) ~= nil, true, (what or part) .. " in: " .. text)
end

local function Printed(env)
    local text = table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return text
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
    enabled = true, zoneMode = "size", zoneSize = 14, chatMode = "auto", chatSize = 14, chatHistoryArrows = true,
    chatCopy = true, chatCopyClick = true,
    mapArrow = true, arrowScale = 0.9, minimapArrow = false, minimapArrowScale = 1.5
}

local function With(changes)
    local values = Copy(DEFAULTS)
    for key, value in pairs(changes) do values[key] = value end
    return values
end

H.test("a new install has the defaults of before", function()
    local ns, env = Login(nil)
    H.same(Values(ns), DEFAULTS, "defaults")
    H.same({ env.ForeverTweaksDB.anonMode, env.ForeverTweaksDB.anonHideChat }, { false, true }, "anonymous mode")
end)

H.test("the saved data of an older version means the same, also after another load", function()
    local base = { enabled = false, zoneMode = "hide", zoneSize = 20, chatMode = "size", chatSize = 10, chatHistoryArrows = false }
    for _, case in ipairs({
        { "both arrows on", { arrowScale = 0.6, minimapArrowScale = 1.2 },
            { mapArrow = true, arrowScale = 0.6, minimapArrow = true, minimapArrowScale = 1.2 } },
        { "both off", { arrowDefault = true }, { mapArrow = false, minimapArrow = false } },
        { "never touched", {}, { mapArrow = true } },
        { "a scale beside the flag counts", { arrowDefault = true, arrowScale = 0.5 }, { arrowScale = 0.5 } },
        { "a minimap scale below 1 was off", { minimapArrowScale = 0.5 }, { minimapArrow = false } },
        { "broken values", { arrowScale = "big", minimapArrowScale = {} }, {} }
    }) do
        local db, expected = Copy(base), With(base)
        for key, value in pairs(case[2]) do db[key] = value end
        for key, value in pairs(case[3]) do expected[key] = value end
        db.anonMode, db.anonCVars = true, { account = { UnitNameOwn = "1" } }
        local ns, env = Login(db)
        H.same(Values(ns), expected, case[1])
        H.same({ env.ForeverTweaksDB.anonMode, env.ForeverTweaksDB.anonCVars.account.UnitNameOwn }, { true, "1" },
            case[1] .. ": the anonymous mode's data")
        H.eq(env.ForeverTweaksDB.arrowDefault, nil, "the old flag is gone")
        H.same(Values((Login(Copy(env.ForeverTweaksDB)))), expected, case[1] .. ": the next load")
    end
end)

H.test("an arrow's scale is kept while its switch is off, also through a /reload", function()
    local ns, env, Control = Login(nil)
    Control("arrowScale"):SetValue(0.6)
    Click(Control("mapArrow"))
    H.eq(ns.GetSettings().mapArrow, false, "unticked")
    H.eq(Control("arrowScale").enabled, false, "the slider is greyed")
    ns, env, Control = Login(Copy(env.ForeverTweaksDB))
    H.eq(string.format("%.2f", Control("arrowScale").value), "0.60", "the greyed slider keeps its value")
    Click(Control("mapArrow"))
    H.same(Values(ns), With({ arrowScale = 0.6 }), "still 0.60x")

    -- the same through the commands
    local ftw = env.SlashCmdList.FTW
    ftw("arrow minimap 2")
    ftw("arrow minimap default")
    H.same(Values(ns), With({ arrowScale = 0.6, minimapArrowScale = 2 }), "/ftw arrow minimap default")
    ftw("arrow 0.7")
    H.same(Values(ns), With({ arrowScale = 0.7, minimapArrowScale = 2 }), "/ftw arrow 0.7")
    Has(Printed(env), "World map player arrow scale set to 0.7")
end)

H.test("a character's own set changes only that character, the anonymous mode is the same on every one", function()
    local ns, env = Login(nil)
    H.eq(env.appliedAtLogin, 0, "nothing is applied before the world is entered")
    H.eq(env.applied, 1, "then all of it")
    ns.settings:CreateSet(ME)
    env.SlashCmdList.FTW("chat 20")
    env.SlashCmdList.FTW("anon on")
    H.same(Values(ns), With({ chatMode = "size", chatSize = 20 }), "the playing character's")

    local ns2, env2, Control = Login(Copy(env.ForeverTweaksDB), ALT)
    H.same(Values(ns2), DEFAULTS, "another character plays by All characters")
    H.eq(ns2.IsAnonymousModeActive(), true, "the anonymous mode is on there too")

    -- the page shows the first one's set: what is changed there is not applied here
    ns2.settings:Pick(ME)
    H.eq(Control("chatSize").value, 20, "the page shows the picked set")
    local applied, lines = env2.applied, #env2.printed
    Control("chatSize"):SetValue(18)
    Click(Control("enabled"))
    H.same({ env2.applied, #env2.printed }, { applied, lines }, "nothing applied, no chat line")
    H.same(Values(ns2), DEFAULTS, "the playing character's settings stay")
    H.eq(env2.ForeverTweaksDB.characters[ME].chatSize, 18, "the other one's changed")
    H.eq(Control("chatSize").enabled, false, "greyed: that character's Tweaks are off")
    H.eq(Control("anonMode").enabled, true, "the anonymous mode goes by the character that plays")
    Click(Control("anonMode"))
    local ns3 = Login(Copy(env2.ForeverTweaksDB))
    H.eq(ns3.GetSaved().anonMode, false, "off on every character")
    H.same(Values(ns3), With({ enabled = false, chatMode = "size", chatSize = 18 }), "the first one's own set")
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
    Click(Control("anonMode"))
    Click(Control("anonHideChat"))
    H.same({ ns.GetSaved().anonMode, ns.GetSaved().anonHideChat }, { true, false }, "the anonymous mode's two boxes")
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
    Grey("chatSize", 'Needs "Custom font size".')
    Grey("chatCopyClick", nil)
    ns.SetOption("chatCopy", false)
    Grey("chatCopyClick", 'Needs "Copy text from the chat".')
    ns.SetOption("chatCopy", true)
    Grey("minimapArrowScale", 'Needs "Bigger minimap arrow (drawn over the default one)".')
    Grey("anonHideChat", 'Needs "Anonymous mode (for screenshots)".')
    ns.SetAnonymousMode(true)
    Grey("anonHideChat", nil)
    ns.SetOption("enabled", false)
    for _, name in ipairs({ "zoneModehide", "zoneSize", "chatHistoryArrows", "chatCopy", "chatCopyClick", "mapArrow", "arrowScale" }) do
        Grey(name, 'Needs "Enable Forever Tweaks".')
    end
    Grey("anonMode", "Forever Tweaks is disabled for the character you play.")
    Grey("enabled", nil)
end)

H.test("/ftw options, debug and the older status commands; the help lists no status", function()
    local _, env = Login(nil)
    local ftw = env.SlashCmdList.FTW
    ftw("options")
    H.eq(env.opened, "Tweaks", "opens the page")
    local function Lines(command)
        env.printed = {}
        ftw(command)
        return Printed(env)
    end
    local history = Lines("history status")
    local arrow, anon = Lines("arrow status"), Lines("anon status")
    Has(history, "Chat history: on, lines: 0, bindings active: false, in combat: false")
    Has(arrow, "World map arrow: 0.9, minimap arrow: default")
    Has(anon, "Anonymous mode: off, active: false")
    local copy = "[FTW] Chat copy: on, click on a line: on, ready: true, lines under the mouse: 0, clicked: 0, last look: none"
    H.eq(Lines("debug"), table.concat({ history, copy, arrow, anon }, "\n"), "debug prints all four")
    local help = Lines("help")
    H.eq(help:find("status", 1, true), nil, "no status in the help")
    Has(help, "/ftw options - ")
    Has(help, "/ftw debug - ")
    Has(Lines("off"), "[FTW] Forever Tweaks disabled.")
    Has(Lines("off"), "[FTW] Forever Tweaks is already disabled.")
    Has(Lines("zone hide"), "Forever Tweaks is disabled, the change applies after /ftw on.")
end)
