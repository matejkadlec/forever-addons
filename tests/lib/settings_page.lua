local Stubs = require("wow_stubs")

-- A small AddOn with a settings page on the shared settings code (FRV-579), logged in on a faked client: its files in
-- the order of its .toc, the frames its page is built of, the tooltip and the color picker.

local P = {}

function P.Copy(t)
    local copy = {}
    for k, v in pairs(t) do copy[k] = type(v) == "table" and P.Copy(v) or v end
    return copy
end

-- def: addon (its folder in addons/), saved (the saved table's global), db (what it holds), name ("First Surname"),
-- class (HUNTER without one), Setup(env) before the first file, others (folders of AddOns the client loads after it; their
-- namespaces are in env.others). Returns ns, env and Control(name): a control of the page
function P.Login(def)
    local env = Stubs.NewEnvironment()
    env[def.saved] = def.db
    local first, surname = (def.name or "Elfiehu Ntress"):match("^(%S+) (%S+)$")
    env.UnitNameUnmodified = function() return first, surname end
    env.RegionalUniqueNamesEnabled = function() return true end
    env.UnitClass = function() return "Class", def.class or "HUNTER" end
    env.UnitGUID = function() return "Player-1-" .. first end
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
    env.ColorPickerFrame = env.CreateFrame()
    function env.ColorPickerFrame:SetupColorPickerAndShow(info) self.info = info end
    env.GameTooltip = env.CreateFrame()
    function env.GameTooltip:SetText(text) env.tip = { text } end
    function env.GameTooltip:AddLine(text) table.insert(env.tip, text) end
    env.Settings = {
        RegisterCanvasLayoutCategory = function() return { ID = 1 } end,
        RegisterAddOnCategory = function() end,
        RegisterCanvasLayoutSubcategory = function(_, _, pageName) return { ID = pageName } end,
        OpenToCategory = function(id) env.opened = id end
    }
    -- Blizzard's question: the test accepts it with env.Accept()
    env.StaticPopup_ShowCustomGenericConfirmation = function(data)
        env.question = data.text
        env.Accept = data.callback
    end
    if def.Setup then def.Setup(env) end

    -- the client runs an AddOn's files and tells it that it is loaded before it goes on to the next one
    local function LoadAddOn(addon)
        local ns, folder = {}, "addons/" .. addon .. "/"
        for line in io.lines(folder .. addon .. ".toc") do
            local file = line:gsub("\r", ""):match("^([^#].*%.lua)$")
            if file and not file:find("^Libs") then
                local chunk = assert(loadfile(folder .. file:gsub("\\", "/")))
                setfenv(chunk, env)
                chunk(addon, ns)
            end
        end
        env.FireEvent("ADDON_LOADED", addon)
        return ns
    end
    local ns = LoadAddOn(def.addon)
    env.others = {}
    for _, addon in ipairs(def.others or {}) do env.others[addon] = LoadAddOn(addon) end
    env.FireEvent("PLAYER_LOGIN")
    return ns, env, function(control)
        return assert(env[def.addon .. "Settings" .. control], "no control " .. control)
    end
end

function P.Click(box)
    if box.checked ~= nil then box:SetChecked(not box.checked) end
    box.scripts.OnClick(box)
end

-- The tooltip's lines, joined
function P.Tip(env, control)
    env.tip = {}
    for _, fn in ipairs(control.hooks.OnEnter or {}) do fn(control) end
    return table.concat(env.tip, "\n")
end

-- What the chat got since the last call, without colors
function P.Printed(env)
    local text = table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    env.printed = {}
    return text
end

return P
