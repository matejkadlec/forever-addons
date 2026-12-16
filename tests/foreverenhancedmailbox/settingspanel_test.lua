local H = require("harness")

-- ForeverEnhancedMailbox's settings page (FRV-659): every setting is on one of the tabs General, Inbox and Send Mail with
-- a tooltip, shows its saved value and saves what is changed; the sliders and their boxes follow each other, a typed
-- number outside the range becomes the nearest end; a setting under another one is greyed while that one is off, and
-- everything but Enable while the AddOn is off; Defaults brings every one back. How the page looks is the in-game
-- test's job.

local NAME = "ForeverEnhancedMailboxSettings"
local FILES = { "Locale.lua", "Core.lua", "RecipientList.lua", "ForeverEnhancedMailbox.lua", "SettingsPanel.lua" }

-- Load the AddOn with a Settings window; frames keep what the page sets. Returns ns, env and Control(name)
local function Load(settings)
    local texts = {}
    local ns, env = H.LoadAddon("addons/ForeverEnhancedMailbox", FILES, function(env)
        local create = env.CreateFrame
        env.CreateFrame = function(kind, name, parent, template)
            local frame = create(kind, name, parent, template)
            frame.kind, frame.template, frame.hooks = kind, template, {}
            function frame:HookScript(script, fn)
                self.hooks[script] = self.hooks[script] or {}
                table.insert(self.hooks[script], fn)
            end
            function frame:SetEnabled(on) self.enabled = on and true or false end
            function frame:SetFontObject(font) self.font = font end
            local setText = frame.SetText
            function frame:SetText(text)
                setText(self, tostring(text))
                texts[tostring(text)] = true
            end
            if kind == "CheckButton" then
                frame.Text = env.CreateFrame()
                function frame:SetChecked(on) self.checked = on and true or false end
                function frame:GetChecked() return self.checked == true end
                function frame:Click()
                    self.checked = not self.checked
                    self.scripts.OnClick(self)
                end
            elseif kind == "EditBox" then
                function frame:HasFocus() return self.focus == true end
                function frame:ClearFocus()
                    if not self.focus then return end
                    self.focus = false
                    for _, fn in ipairs(self.hooks.OnEditFocusLost or {}) do fn(self) end
                end
                -- type a text and press a key
                function frame:Type(text, script)
                    self.focus = true
                    self:SetText(text)
                    self.scripts[script or "OnEnterPressed"](self)
                end
            elseif template == "MinimalSliderWithSteppersTemplate" then
                frame.Slider = env.CreateFrame()
                function frame:Init(value, low, high, steps)
                    self.value, self.low, self.high, self.steps = value, low, high, steps
                end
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
        env.Settings = {
            RegisterCanvasLayoutCategory = function() return {} end,
            RegisterAddOnCategory = function() end,
            RegisterCanvasLayoutSubcategory = function(_, page, name)
                env.page, env.pageName = page, name
                return {}
            end
        }
    end)
    env.ForeverEnhancedMailboxSettings = settings or {}
    env.FireEvent("ADDON_LOADED", "ForeverEnhancedMailbox")
    env.FireEvent("PLAYER_LOGIN")
    env.page.scripts.OnShow(env.page)
    env.FlushTimers()
    return ns, env, function(name) return assert(env[NAME .. name], "no control " .. name) end, texts
end

-- The checkboxes with their setting, and the number rows
local CHECKS = { Stacks = "stacks", Refresh = "refresh", AutoItems = "autoItems", AutoGold = "autoGold", Hint = "hint",
    RowColors = "rowColors", Expiring = "rowColorsExpiring", Recipients = "recipients", Alts = "recipientsAlts", GoldSubject = "goldSubject" }
local NUMBERS = { Keep = "keepFree", ExpireDays = "expireDays", Recent = "recentCount" }

H.test("every setting is on the page, shows its value, has a tooltip and saves what is changed", function()
    local ns, env, Control = Load()
    H.eq(env.pageName, "Enhanced Mailbox", "the page's name")
    local seen = { enabled = true, kinds = true }
    H.eq(Control("Enabled").checked, true, "enabled")
    for name, key in pairs(CHECKS) do
        local checkbox = Control(name)
        seen[key] = true
        H.eq(checkbox.checked, ns.DEFAULTS[key], name .. " shows the default")
        H.eq(#(checkbox.hooks.OnEnter or {}), 1, name .. " has a tooltip")
        checkbox:Click()
        H.eq(ns.GetDB()[key], not ns.DEFAULTS[key], name .. " saved")
        checkbox:Click()
    end
    for name, key in pairs(NUMBERS) do
        seen[key] = true
        H.eq(Control(name .. "Input"):GetText(), tostring(ns.DEFAULTS[key]), name .. "'s box shows the default")
        H.eq(Control(name .. "Slider").value, ns.DEFAULTS[key], name .. "'s slider too")
        H.eq(#(Control(name .. "Input").hooks.OnEnter or {}), 1, name .. " has a tooltip")
    end
    for key in pairs(ns.DEFAULTS) do H.eq(seen[key], true, key .. " is on the page") end
    for index, kind in ipairs(ns.KINDS) do
        local checkbox = Control("Type" .. index)
        H.eq(checkbox.Text:GetText(), ns.KindLabel(kind), "the mail type's name")
        H.eq(checkbox.checked, true, kind .. " on")
        checkbox:Click()
        H.eq(ns.GetDB().kinds[kind], false, kind .. " saved")
    end
end)

H.test("a slider and its box follow each other; a typed number outside the range becomes the nearest end", function()
    local ns, _, Control = Load()
    local function Try(name, key, typed, expected)
        Control(name .. "Input"):Type(typed)
        H.eq(ns.GetDB()[key], expected, name .. " typed " .. typed)
        H.eq(Control(name .. "Input"):GetText(), tostring(expected), name .. "'s box after " .. typed)
        H.eq(Control(name .. "Slider").value, expected, name .. "'s slider after " .. typed)
    end
    Try("ExpireDays", "expireDays", "0", 1)
    Try("ExpireDays", "expireDays", "30", 29)
    Try("ExpireDays", "expireDays", "7", 7)
    Try("Recent", "recentCount", "0", 1)
    Try("Recent", "recentCount", "999", 20)
    Try("Keep", "keepFree", "25", 20)
    Try("Keep", "keepFree", "0", 0)
    Try("Keep", "keepFree", "", 0)
    Control("KeepSlider"):SetValue(12)
    H.eq(ns.GetDB().keepFree, 12, "the slider saves")
    H.eq(Control("KeepInput"):GetText(), "12", "the box follows")
    Control("KeepInput"):Type("3", "OnEscapePressed")
    H.eq(ns.GetDB().keepFree, 12, "Esc keeps the saved value")
    H.eq(Control("KeepInput"):GetText(), "12", "and shows it")
end)

H.test("a setting that depends on another one is greyed while that one is off, everything while the AddOn is off", function()
    local ns, _, Control = Load()
    local function Greyed(...)
        local result = {}
        for _, name in ipairs({ ... }) do result[#result + 1] = Control(name).enabled == false and name or nil end
        return table.concat(result, " ")
    end
    local all = { "Stacks", "KeepInput", "KeepSlider", "Type1", "RowColors", "Expiring", "ExpireDaysInput", "ExpireDaysSlider",
        "Hint", "Recipients", "Alts", "RecentInput", "RecentSlider" }
    H.eq(Greyed(unpack(all)), "", "all usable")
    Control("RowColors"):Click()
    H.eq(Greyed(unpack(all)), "Expiring ExpireDaysInput ExpireDaysSlider", "without the row colors")
    H.eq(Control("Expiring").Text.font, "GameFontDisableMed2", "the label greyed too")
    Control("RowColors"):Click()
    Control("Recipients"):Click()
    H.eq(Greyed(unpack(all)), "Alts RecentInput RecentSlider", "without the dropdown")
    ns.SetAddonEnabled(false)
    H.eq(Greyed(unpack(all)), table.concat(all, " "), "the AddOn off")
    H.eq(Control("Enabled").enabled, true, "Enable stays usable")
end)

H.test("the tabs show one at a time; Defaults brings every setting back; no text of the old page is left", function()
    local ns, env, Control, texts = Load({ keepFree = 0, hint = false, expireDays = 9, recentCount = 8, recipients = false })
    local function Shown()
        local shown = {}
        for i = 1, 3 do shown[i] = Control("Scroll" .. i):IsShown() and "x" or "-" end
        return table.concat(shown)
    end
    H.eq(Shown(), "x--", "General first")
    H.eq(Control("Tab2"):GetText() .. ", " .. Control("Tab3"):GetText(), "Inbox, Send Mail", "the others")
    Control("Tab3").scripts.OnClick(Control("Tab3"))
    H.eq(Shown(), "--x", "Send Mail")
    H.eq(Control("RecentInput"):GetText(), "8", "its saved value")
    Control("Defaults").scripts.OnClick(Control("Defaults"))
    H.eq(Control("RecentInput"):GetText(), "5", "the default")
    H.eq(Control("KeepInput"):GetText(), "5", "on the other tabs too")
    H.eq(Control("Recipients").checked, true, "and the checkboxes")
    H.eq(ns.GetDB().hint, true, "saved")
    H.eq(env.page.OnDefault, ns.ResetToDefaults, "Settings' own Restore All Defaults")
    for text in pairs(texts) do
        H.eq(text:lower():find("kinds of mail", 1, true), nil, "Mail types: " .. text)
    end
end)
