local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's settings page (FRV-688): every declared setting is on one of the tabs with a tooltip, shows its
-- value and saves what is changed, both ways; Defaults, a character's own set over All characters, the thresholds'
-- bounds, an export and import through the shared file; the weights, the pinned and skipped items and the statistics,
-- which are the playing character's; and what the new settings change: the status, the alerts, the averages (the plan:
-- plan_test.lua, the recording: games_test.lua). How the page looks is the in-game test's job.

local NAME = "ForeverPvPGearingSettings"
local ME = "Elfiehu Ntress"
local KEY = "6842-Elfiehu Ntress"
local ALL = {} -- set below: the key of All characters
local HANDS, SEAL, WSG_MARK = 272715, 275239, 20558
local WSG = nil

-- Load the AddOn with frames that keep what the page sets. Returns ns, env and Control(name)
local function Load(settings, data, before)
    local ns, env = P.Load(settings, data, function(env)
        local create = env.CreateFrame
        env.CreateFrame = function(kind, name, parent, template)
            local frame = create(kind, name, parent, template)
            frame.hooks = {}
            function frame:HookScript(script, fn)
                self.hooks[script] = self.hooks[script] or {}
                table.insert(self.hooks[script], fn)
            end
            function frame:SetEnabled(on) self.enabled = on and true or false end
            function frame:IsVisible() return true end
            if kind == "EditBox" then
                function frame:HasFocus() return self.focus == true end
                function frame:ClearFocus()
                    if not self.focus then return end
                    self.focus = false
                    for _, fn in ipairs(self.hooks.OnEditFocusLost or {}) do fn(self) end
                end
                function frame:Type(text, script)
                    self.focus = true
                    for _, fn in ipairs(self.hooks.OnEditFocusGained or {}) do fn(self) end
                    self:SetText(text)
                    self.scripts[script or "OnEnterPressed"](self)
                end
            elseif kind == "DropdownButton" then
                function frame:SetupMenu(fill) self.fill = fill end
                function frame:OverrideText(text) self.shown_text = text end
                -- the menu as { [text] = { IsSelected, Click } }
                function frame:Menu()
                    local menu = {}
                    local root = setmetatable({}, { __index = function() return function() end end })
                    function root:CreateRadio(text, isSelected, select, value)
                        menu[text] = { on = function() return isSelected(value) end, click = function() select(value) end }
                        return { SetOnEnter = function() end, SetOnLeave = function() end }
                    end
                    self.fill(self, root)
                    return menu
                end
            elseif template == "MinimalSliderWithSteppersTemplate" then
                function frame:Init(value, low, high) self.value, self.low, self.high = value, low, high end
                function frame:RegisterCallback(_, fn, owner) self.callback, self.owner = fn, owner end
                function frame:SetValue(value)
                    if value == self.value then return end
                    self.value = value
                    self.callback(self.owner, value)
                end
            end
            return frame
        end
        if before then before(env) end
    end)
    env.Advance(0)
    ALL = ns.settings:GetUsedKey()
    WSG = ns.MARKS[1].battleground
    return ns, env, function(name) return assert(env[NAME .. name], "no control " .. name) end
end

local function Click(box)
    box.checked = not box.checked
    box.scripts.OnClick(box)
end

-- The tooltip of a control: its lines as one text
local function Tip(env, control)
    env.tip = {}
    for _, fn in ipairs(control.hooks.OnEnter or {}) do fn(control) end
    return table.concat(env.tip, "\n")
end

H.test("every setting is on the page, shows its value, has a tooltip and saves what is changed, both ways", function()
    local ns, env, Control = Load()
    H.eq(env.pageName, "PvP Gearing", "the page's name")
    local count = 0
    for _, entry in ipairs(ns.settings.def.list) do
        local key = entry.path
        count = count + 1
        H.eq(entry.label ~= nil and ns.L.OPTION_TIPS[key] ~= nil, true, key .. " has its texts")
        if entry.kind == "boolean" then
            local box = Control(key)
            H.eq(box.checked, ns.DEFAULTS[key], key .. " shows the default")
            P.Has(Tip(env, box), ns.L.OPTION_TIPS[key])
            P.Has(Tip(env, box), "Default: " .. (ns.DEFAULTS[key] and "on" or "off"))
            Click(box)
            H.eq(ns.GetDB()[key], not ns.DEFAULTS[key], key .. " saved")
            ns.SetOption(key, ns.DEFAULTS[key])
            H.eq(box.checked, ns.DEFAULTS[key], key .. " follows")
        elseif entry.kind == "number" then
            local slider, box = Control(key .. "Slider"), Control(key .. "Input")
            H.same({ slider.value, slider.low, slider.high }, { ns.DEFAULTS[key], ns.LIMITS[key].min, ns.LIMITS[key].max }, key)
            P.Has(Tip(env, box), ns.L.OPTION_TIPS[key])
            slider:SetValue(entry.min + 1)
            H.same({ ns.GetDB()[key], box:GetText() }, { entry.min + 1, tostring(entry.min + 1) }, key .. "'s slider")
            box:Type("999")
            H.same({ ns.GetDB()[key], slider.value, box:GetText() }, { entry.max, entry.max, tostring(entry.max) },
                key .. ": the nearest end")
            box:Type("1")
            H.eq(ns.GetDB()[key], entry.min, key .. ": the lowest")
            box:Type("60", "OnEscapePressed")
            H.eq(ns.GetDB()[key], entry.min, key .. ": Esc")
            ns.SetOption(key, ns.DEFAULTS[key])
            H.eq(slider.value, ns.DEFAULTS[key], key .. " follows")
        end
    end
    local defaults = 0
    for _ in pairs(ns.DEFAULTS) do defaults = defaults + 1 end
    H.eq(count, defaults, "every default is declared")
    H.same({ ns.LIMITS.honorWarning.min, ns.LIMITS.honorWarning.max, ns.LIMITS.marksWarning.max }, { 50, 100, ns.MAX_MARKS },
        "the thresholds' bounds")
end)

H.test("a setting that belongs to another is greyed with the reason while that one is off", function()
    local ns, env, Control = Load()
    for key, others in pairs({ alertAim = { "alertText", "alertSound", "alertSoundKit", "Test" }, alertSound = { "alertSoundKit" },
        alertHonor = { "honorWarningInput" }, alertMarks = { "marksWarningInput" }, recordGames = { "alertGame" },
        showTracker = { "lockTracker", "trackerOpacityInput" }, enchantAdvice = { "onlyMyEnchants" } }) do
        for _, other in ipairs(others) do H.eq(Control(other).enabled, true, other) end
        ns.SetOption(key, false)
        for _, other in ipairs(others) do
            H.eq(Control(other).enabled, false, other .. " without " .. key)
            P.Has(Tip(env, Control(other)), 'Needs "' .. ns.L.OPTION_NAMES[key] .. '".')
        end
        ns.SetOption(key, true)
    end
    ns.SetOption("enabled", false)
    H.same({ Control("enabled").enabled, Control("trinketFirst").enabled, Control("Weights").enabled, Control("Bindings").enabled },
        { true, false, false, true }, "the AddOn is off")
end)

H.test("Defaults asks, restores every setting but the switch, and can be undone", function()
    local ns, env = Load({ enabled = false, trinketFirst = false, honorWarning = 55, alertSoundKit = "IG_CHARACTER_INFO_TAB" })
    P.Confirm(env, "Defaults")
    H.same(env.ForeverPvPGearingSettings, P.Settings(ns, { enabled = false }), "restored")
    ns.settings:Undo(ns.settings.undo.id)
    H.eq(ns.GetDB().honorWarning, 55, "undone")
    env.page = env.ForeverPvPGearingSettingsPanel
    env.page.OnDefault()
    H.eq(ns.GetDB().honorWarning, 90, "the game's own Defaults")
end)

H.test("a character's own set counts instead of All characters; the page changes the one it shows", function()
    local ns, env, Control = Load({ honorWarning = 70 })
    ns.settings:CreateSet(ME)
    ns.settings:Pick(ME)
    Control("honorWarningInput"):Type("80")
    H.same({ ns.GetDB().honorWarning, env.ForeverPvPGearingSettings.honorWarning }, { 80, 70 }, "its own")
    ns.settings:Pick(ALL)
    H.eq(Control("honorWarningInput"):GetText(), "70", "the page shows All characters")
    Click(Control("showTracker"))
    H.same({ env.ForeverPvPGearingSettings.showTracker, ns.GetDB().showTracker }, { false, true }, "changed there only")
    -- a chat command changes what the character uses
    env.SlashCmdList.FPG("tooltip")
    H.same({ env.ForeverPvPGearingSettings.planTooltip, ns.GetDB().planTooltip }, { true, false }, "/fpg tooltip")
    -- what is the character's own waits until its set is shown again
    H.eq(Control("Weights").enabled, false, "the weights")
    P.Has(Tip(env, Control("Weights")), "Belongs to the character you play.")
    ns.settings:Pick(ME)
    H.eq(Control("Weights").enabled, true, "again")
end)

H.test("an export and import through the shared file", function()
    local ns = Load({ honorWarning = 66, showTracker = false, alertSoundKit = "IG_CHARACTER_INFO_TAB" },
        { version = 1, characters = { [KEY] = { pin = HANDS, weights = { profile = "healer" } } } })
    local shared = ns.settings
    local JFA = getfenv(ns.SetOption).JimsForeverAddOns
    local text = JFA:Export({ shared }, ALL, true)
    H.eq(text:find("pin") or text:find("healer"), nil, "nothing that belongs to the character")
    for _, key in ipairs({ "honorWarning", "showTracker", "alertSoundKit" }) do ns.SetOption(key, ns.DEFAULTS[key]) end
    local preview = JFA:PreviewImport(text, shared, ALL)
    H.same({ preview.problem, preview.changed, preview.skipped }, { nil, 3, 0 }, "the preview")
    P.Has(table.concat(preview.lines, "\n"), "Alerts: From this much of the cap: 90%  ->  66%")
    JFA:ApplyImport(preview)
    H.same({ ns.GetDB().honorWarning, ns.GetDB().showTracker, ns.GetDB().alertSoundKit }, { 66, false, "IG_CHARACTER_INFO_TAB" },
        "back")
    H.eq(ns.GetCharacter().pin, HANDS, "the pin stays")
end)

H.test("the weights: Automatic on top, the choice marked, a red note when the chosen Pawn scale is gone", function()
    local ns, _, Control = Load()
    local dropdown = Control("Weights")
    H.eq(dropdown.shown_text, "Automatic", "nothing chosen")
    H.eq(dropdown:Menu()["Automatic"].on(), true, "marked")
    dropdown:Menu()["Healer (built-in)"].click()
    H.same(ns.GetCharacter().weights, { profile = "healer" }, "chosen")
    H.same({ dropdown.shown_text, dropdown:Menu()["Automatic"].on(), dropdown:Menu()["Healer (built-in)"].on() },
        { "Healer (built-in)", false, true }, "marked")
    dropdown:Menu()["Automatic"].click()
    H.eq(ns.GetCharacter().weights, nil, "the AddOn's choice again")
    ns.GetCharacter().weights = { scale = "My PvP" }
    local chosen, missing = ns.ChosenWeights()
    H.same({ chosen == nil, missing }, { true, "My PvP" }, "a scale that is gone")
    ns.RefreshSettingsPanel()
    H.eq(dropdown.shown_text, "My PvP", "still named")
end)

H.test("the pinned and skipped items: listed, removed one by one or all", function()
    local ns, env, Control = Load(nil, { version = 1, characters = { [KEY] = { pin = HANDS, skip = { [272713] = true } } } })
    H.same(ns.PinsAndSkips(), { { id = HANDS, pinned = true }, { id = 272713 } }, "the list")
    H.same({ Control("Item1"):IsShown(), Control("Item2"):IsShown() }, { true, true }, "two rows")
    Control("Remove2").scripts.OnClick()
    H.same({ next(ns.GetCharacter().skip), Control("Item2"):IsShown() }, { nil, false }, "no longer skipped")
    ns.SetSkipped(272713, true)
    H.eq(Control("Item2"):IsShown(), true, "skipped in the window: the page follows")
    P.Confirm(env, "ResetItems")
    H.same(ns.PinsAndSkips(), {}, "all of it")
    H.same({ Control("Item1"):IsShown(), Control("ResetItems"):IsShown() }, { false, false }, "an empty list")
    ns.SetPin(HANDS)
    Control("Remove1").scripts.OnClick()
    H.eq(ns.GetCharacter().pin, nil, "unpinned")
end)

H.test("the sound: every one of the game by name, played when picked; Test shows and plays what is set", function()
    local ns, env, Control = Load()
    local dropdown = Control("alertSoundKit")
    H.eq(dropdown.shown_text, "IG Quest List Complete", "the default")
    dropdown:Menu()["IG Character Info Tab"].click()
    H.same({ ns.GetDB().alertSoundKit, env.sounds[#env.sounds] }, { "IG_CHARACTER_INFO_TAB", 841 }, "picked and played")
    env.sounds = {}
    Control("Test").scripts.OnClick()
    H.same(env.sounds, { 841 }, "Test")
    ns.SetOption("alertSound", false)
    env.sounds = {}
    Control("Test").scripts.OnClick()
    H.same(env.sounds, {}, "without the sound")
    ns.SetOption("alertText", false)
    H.eq(Control("Test").enabled, false, "nothing to test")
    ns.SetOption("alertSoundKit", "GONE")
    ns.TrySound("GONE")
    H.same(env.sounds, { 878 }, "a sound the client lacks: the default")
end)

H.test("the bank: what lies there counts for the plan and the status, full marks always count it", function()
    local ns = Load()
    local char = { bags = { [WSG_MARK] = 4, [SEAL] = 1 }, bank = { [WSG_MARK] = 25, [SEAL] = 1 } }
    H.same({ ns.HeldItems(char)[SEAL], ns.HeldItems(char, true)[SEAL] }, { 2, 1 }, "seals")
    H.same({ ns.GameReading(char).marks[WSG_MARK], ns.GameReading(char, true).marks[WSG_MARK] }, { 29, 4 }, "marks")
    local mark = ns.StatusOf(char, P.Settings(ns)).marks[1]
    H.same({ mark.count, mark.held, mark.full }, { 29, 29, true }, "with the bank")
    mark = ns.StatusOf(char, P.Settings(ns, { countBank = false })).marks[1]
    H.same({ mark.count, mark.held, mark.full }, { 4, 29, true }, "without")
end)

H.test("the thresholds: from when Honor and marks are nearly full", function()
    local ns = Load()
    local char = { honor = { amount = 6000, cap = 10000 }, bags = { [WSG_MARK] = 20 } }
    local status = ns.StatusOf(char, P.Settings(ns))
    H.same({ status.honorFull, status.marks[1].full }, { false, false }, "90% and 28")
    status = ns.StatusOf(char, P.Settings(ns, { honorWarning = 60, marksWarning = 20 }))
    H.same({ status.honorFull, status.marks[1].full }, { true, true }, "60% and 20")
end)

H.test("games at the Honor cap: left out of the averages, or counted", function()
    local ns = Load()
    local games = {}
    for i = 1, 4 do
        games[i] = { battleground = WSG, entered = i * 1000, left = i * 1000 + 600, length = 600, result = "win",
            honor = i == 4 and 0 or 400, capped = i == 4 or nil, marks = {} }
    end
    H.same({ ns.AllRates(games)[WSG].honor.game, ns.AllRates(games, true)[WSG].honor.game }, { 400, 300 }, "a game")
    H.same({ ns.StatRows(games, 0)[1].honor.game, ns.StatRows(games, 0, true)[1].honor.game }, { 400, 300 }, "the table")
end)

H.test("the statistics: counted, deleted after a question; the button greyed without any", function()
    local ns, env, Control = Load(nil, { version = 1, characters = { [KEY] = { games = { { battleground = 1 }, { battleground = 1 } } } } })
    H.eq(Control("ResetStats").enabled, true, "two games")
    P.Confirm(env, "ResetStats")
    P.Has(env.popup.text, "Delete the 2 battlegrounds recorded")
    H.eq(#(ns.GetCharacter().games or {}), 0, "gone")
    H.eq(Control("ResetStats").enabled, false, "nothing left")
end)

H.test("the window's key and /fpg options", function()
    local opened = {}
    local _, env, Control = Load(nil, nil, function(env)
        env.GetBindingKey = function(action) if action == "FOREVERPVPGEARING_TOGGLE" then return "SHIFT-P" end end
    end)
    env.Settings.KEYBINDINGS_CATEGORY_ID = 7
    env.Settings.OpenToCategory = function(id, scrollTo) opened[#opened + 1] = { id, scrollTo } end
    Control("Bindings").scripts.OnClick()
    env.SlashCmdList.FPG("options")
    H.same(opened, { { 7, "Jim's Forever AddOns" }, { 1 } }, "the key bindings, the page")
    env.InCombatLockdown = function() return true end
    env.SlashCmdList.FPG("options")
    H.eq(#opened, 2, "not in a fight")
    P.Has(P.Plain(env), "Not available in combat")
end)
