local H = require("harness")
local P = require("settings_page")

-- ForeverCampFeatures on the shared settings code (FRV-581) on a faked client: the declared defaults are those of before,
-- saved settings load unchanged but for the dropped option, a character's own set, the settings page. What the settings
-- do to the alerts and to sharing is in addon_test.lua.

local ME, ALT = "Elfiehu Ntress", "Shapri Estess"
local Copy, Click, Tip, Printed = P.Copy, P.Click, P.Tip, P.Printed

-- options.noTomTom, options.arrowOff: TomTom missing, its own arrow switched off
local function Login(db, name, options)
    options = options or {}
    return P.Login({ addon = "ForeverCampFeatures", saved = "ForeverCampFeaturesSettings", db = db, name = name,
        Setup = function(env)
            env.C_Timer.NewTicker = function() return { Cancel = function() end } end
            env.Enum = { UIMapType = { Zone = 3, Dungeon = 4, Micro = 5 } }
            env.C_Map = { GetBestMapForUnit = function() end, GetMapInfo = function() end }
            env.SOUNDKIT = { RAID_WARNING = 8959, READY_CHECK = 8960, IG_MAINMENU_OPTION_CHECKBOX_ON = 856 }
            env.sounds = {}
            env.PlaySound = function(kit) table.insert(env.sounds, kit) end
            if not options.noTomTom then
                env.TomTom = { AddWaypoint = function() end, SetCrazyArrow = function() end,
                    profile = { arrow = { enable = not options.arrowOff } } }
            end
            -- what the page's texts, dropdowns and search need beyond the shared helper
            local create = env.CreateFrame
            env.CreateFrame = function(kind, frameName, ...)
                local frame = create(kind, frameName, ...)
                function frame:SetAlpha(alpha) self.alpha = alpha end
                function frame:SetupMenu(fill) self.fill = fill end
                function frame:OverrideText(text) self.shownText = text end
                local text = frame.CreateFontString
                function frame:CreateFontString(textName)
                    local created = text(self)
                    if textName then env[textName] = created end
                    return created
                end
                return frame
            end
        end })
end

-- The entries of a dropdown's menu: { name, value, Pick() }
local function Menu(dropdown)
    local entries, root = {}, {}
    function root:CreateRadio(name, _, Pick, value)
        table.insert(entries, { name = name, value = value, Pick = function() Pick(value) end })
        return { SetOnEnter = function() end, SetOnLeave = function() end }
    end
    function root:SetScrollMode() end
    function root:CreateDivider() end
    function root:CreateTitle() end
    dropdown.fill(dropdown, root)
    return entries
end

-- Today's defaults, and those of the settings of FRV-591
local function Defaults(ns)
    local defaults = {
        enabled = true, alertText = true, alertSeconds = 6, alertFont = "default", alertFontSize = 20,
        alertTextColor = { r = 1, g = 0.82, b = 0 }, alertBackground = { r = 0.2, g = 0.2, b = 0.2 },
        alertBackgroundOpacity = 50, alertSound = true, alertSoundKit = "RAID_WARNING", waypoint = true,
        waypointArrow = true, chatLine = "noWaypoint", alertOnce = true, alertOwn = false, holdAlerts = false,
        share = true, showShared = true, shareWith = "everyone", sharedDistance = 0, objects = {}
    }
    for _, object in ipairs(ns.OBJECTS) do defaults.objects[object.key] = true end
    return defaults
end

-- The declared settings of a set (the one of All characters is the saved table itself)
local function Declared(ns, set)
    local values = {}
    for key in pairs(Defaults(ns)) do values[key] = set[key] end
    return values
end

local function Has(text, part)
    H.eq(text:find(part, 1, true) ~= nil, true, part .. " in: " .. text)
end

H.test("a new install has the defaults of before (FRV-581)", function()
    local ns, env = Login(nil)
    H.same(Declared(ns, env.ForeverCampFeaturesSettings), Defaults(ns), "saved")
    local objects = 0
    for _ in pairs(ns.settings:Used().objects) do objects = objects + 1 end
    H.eq(objects, #ns.OBJECTS, "a switch per camp feature")
end)

H.test("the settings of an earlier version load unchanged but for the dropped option (FRV-581)", function()
    local known = { { key = "loom", map = 1455, x = 0.5, y = 0.5, time = 0, expires = 900, kind = "p",
        source = "shared", alerted = true } }
    local ns, env = Login({
        enabled = true, alertText = false, alertSound = false, alertSoundKit = "READY_CHECK", alertFont = "",
        alertFontSize = 31, alertTextColor = { r = 0, g = 1, b = 0 }, alertBackground = { r = 0, g = 0, b = 1, a = 0.25 },
        alertPosition = { x = 5, y = 6 }, waypoint = true, waypointArrow = false, alertOnce = false,
        alertOnceReset = true, alertOwn = true, share = false, showShared = true,
        objects = { loom = false, anvil = false }, placeSpells = { [5] = "ironoven" }, chars = {}, known = Copy(known)
    })
    local expected = Defaults(ns)
    expected.alertText, expected.alertSound, expected.alertSoundKit = false, false, "READY_CHECK"
    expected.alertFontSize, expected.alertTextColor = 31, { r = 0, g = 1, b = 0 }
    expected.alertBackground, expected.alertBackgroundOpacity = { r = 0, g = 0, b = 1 }, 25
    expected.waypointArrow, expected.alertOnce, expected.alertOwn, expected.share = false, false, true, false
    expected.objects.loom, expected.objects.anvil = false, false
    local saved = env.ForeverCampFeaturesSettings
    H.same(Declared(ns, saved), expected, "the settings")
    H.eq(saved.alertOnceReset, nil, "Reset on reload is gone")
    H.same({ saved.alertPosition, saved.placeSpells, saved.known }, { { x = 5, y = 6 }, { [5] = "ironoven" }, known },
        "what is one for the account")
end)

H.test("a character's own set changes only that character (FRV-581)", function()
    local ns, env = Login(nil)
    ns.settings:CreateSet(ME)
    ns.SetOption("share", false)
    ns.SetObjectEnabled("loom", false)
    ns.SetAlertPosition({ x = 1, y = 2 })
    local ns2, env2, Control = Login(Copy(env.ForeverCampFeaturesSettings), ALT)
    H.same({ ns2.GetDB().share, ns2.IsObjectEnabled("loom") }, { true, true }, "the other character shares")
    H.same(ns2.AlertPosition(), { x = 1, y = 2 }, "the alerts' place is one for both")

    -- the page shows the first one's set: a change there does nothing to the character that is played
    ns2.settings:Pick(ME)
    H.same({ Control("share").checked, Control("objects.loom").checked }, { false, false }, "its values show")
    Printed(env2)
    Click(Control("enabled"))
    H.same({ ns2.GetDB().enabled, Printed(env2) }, { true, "" }, "still on here, no chat line")
    H.eq(Control("share").enabled, false, "greyed: that character's is off")
    Click(Control("enabled"))
    Control("AllOff").scripts.OnClick()
    H.eq(ns2.IsObjectEnabled("anvil"), true, "All off is that character's too")
    Control("Profession_TAILORING").scripts.OnClick()
    local set = env2.ForeverCampFeaturesSettings.characters[ME]
    H.same({ set.objects.anvil, set.objects.loom, set.share }, { false, true, false }, "saved in its set")
    H.eq((Login(Copy(env2.ForeverCampFeaturesSettings))).GetDB().share, false, "and used there")
end)

H.test("every setting is on the page with its tooltip and changes the shown set (FRV-581, FRV-591)", function()
    local ns, env, Control = Login(nil)
    for _, entry in ipairs(ns.settings.def.list) do
        local path = entry.path
        local default = "Default: " .. ns.settings:Describe(path, entry.default)
        if path == "alertBackgroundOpacity" then
            H.eq(entry.default, 50, "set in the background's color picker, below")
        elseif entry.kind == "boolean" then
            Has(Tip(env, Control(path)), default)
            Has(Tip(env, Control(path)), entry.tip)
            Click(Control(path))
            H.eq(ns.settings:Get(path), not entry.default, path .. " saved")
        elseif entry.kind == "number" then
            local slider = Control(path)
            H.same(slider.range, { entry.min, entry.max, (entry.max - entry.min) / entry.step }, path)
            Has(Tip(env, slider.Slider), default)
            slider:SetValue(entry.max)
            H.eq(ns.settings:Get(path), entry.max, path .. " saved")
        elseif entry.kind == "color" then
            Has(Tip(env, Control(path)), default)
            local picker = env.ColorPickerFrame
            function picker:GetColorRGB() return 0.5, 0.25, 0.75 end
            function picker:GetColorAlpha() return 0.3 end
            Control(path).scripts.OnClick()
            local isBackground = path == "alertBackground"
            H.eq(picker.info.hasOpacity, isBackground, path .. ": the opacity")
            picker.info.swatchFunc()
            H.same(ns.settings:Get(path), { r = 0.5, g = 0.25, b = 0.75 }, path .. " follows the color picker")
            H.eq(ns.settings:Get("alertBackgroundOpacity"), isBackground and 30 or 50, "the opacity")
            picker.info.cancelFunc()
            H.same({ ns.settings:Get(path), ns.settings:Get("alertBackgroundOpacity") }, { entry.default, 50 }, "Cancel")
        else
            -- a font or a choice: the dropdown's text and its menu
            local dropdown = Control(path)
            Has(Tip(env, dropdown), default)
            H.eq(dropdown.shownText, ns.settings:Describe(path, entry.default), path .. " shows its value")
            for _, option in ipairs(Menu(dropdown)) do
                option.Pick()
                H.same({ ns.settings:Get(path), dropdown.shownText }, { option.value, option.name }, path .. " saved")
            end
        end
        ns.SetOption(path, entry.default)
    end
    H.same(Declared(ns, ns.settings:Used()), Defaults(ns), "everything back")
end)

H.test("greyed controls say why in their tooltips (FRV-581)", function()
    local ns, env, Control = Login(nil, nil, { noTomTom = true })
    for _, control in ipairs({ "waypoint", "waypointArrow" }) do
        H.eq(Control(control).enabled, false, control .. " greyed without TomTom")
        Has(Tip(env, Control(control)), "Needs TomTom.")
    end
    ns, env, Control = Login(nil)
    -- { what is switched off, the controls that need it, the reason }
    local text, sound = 'Needs "Text on the screen".', 'Needs "Sound".'
    for _, case in ipairs({
        { { "waypoint" }, { "waypointArrow" }, 'Needs "Set a TomTom waypoint".' },
        { { "alertText" }, { "alertFont", "alertTextColor", "alertBackground", "Move", "ResetPosition" }, text },
        { { "alertSound" }, { "alertSoundKit", "PlaySound" }, sound },
        { { "alertText", "alertSound" }, { "holdAlerts" }, 'Needs "Text on the screen" or "Sound".' },
        { { "share", "showShared" }, { "shareWith" },
            'Needs "Share the camp features I place or find" or "Show camp features others found".' },
        { { "enabled" }, { "alertText", "Test", "chatLine", "alertOnce", "holdAlerts", "share", "shareWith", "AllOn",
            "objects.loom", "Profession_COOKING" }, 'Needs "Enable Forever Camp Features".' }
    }) do
        for _, path in ipairs(case[1]) do ns.SetOption(path, false) end
        for _, control in ipairs(case[2]) do
            H.eq(Control(control).enabled, false, control .. " greyed")
            Has(Tip(env, Control(control)), case[3])
        end
        for _, path in ipairs(case[1]) do ns.SetOption(path, true) end
        for _, control in ipairs(case[2]) do
            H.eq(Control(control).enabled, control ~= "ResetPosition", control .. " back")
        end
    end
    -- sliders keep their tooltip on the bar
    ns.SetOption("showShared", false)
    H.eq(Control("sharedDistance").enabled, false, "the distance is about shared ones")
    Has(Tip(env, Control("sharedDistance").Slider), 'Needs "Show camp features others found".')
    H.eq(Control("shareWith").enabled, true, "one of the two sharing options is enough")
    Has(Tip(env, Control("ResetPosition")), "They are at that place now.")
end)

H.test("the wording of the page (FRV-581, FRV-591)", function()
    local ns, _, Control = Login(nil)
    for path, label in pairs({
        alertText = "Text on the screen", waypoint = "Set a TomTom waypoint", waypointArrow = "Point TomTom's arrow at it",
        holdAlerts = "Hold alerts until the fight is over"
    }) do
        H.eq(Control(path).Text.text, label, path)
    end
    H.eq(ns.L.PANEL_SHARING, "Sharing", "the card")
    Has(ns.L.PANEL_NOTE, "Hover works for everything but the Anvil: that one is found only when someone places or reports it.")
    Has(ns.L.PANEL_SHARING_NOTE, "member list")
    H.eq(ns.settings:Describe("sharedDistance", 0), "whole zone", "no limit")
    H.eq(ns.settings:Describe("sharedDistance", 150), "150 yards", "a limit")
end)

H.test("Move, Reset position, Test and the play button (FRV-122, FRV-581)", function()
    local ns, env, Control = Login(nil)
    Click(Control("Move"))
    H.same({ ns.IsMoving(), Control("Move").text }, { true, "Done" }, "the preview shows")
    Click(Control("Move"))
    H.same({ ns.IsMoving(), Control("Move").text }, { false, "Move" }, "Done")
    ns.SetAlertPosition({ x = 10, y = 20 })
    H.eq(Control("ResetPosition").enabled, true, "moved")
    Click(Control("ResetPosition"))
    H.same({ ns.AlertPosition() or false, Control("ResetPosition").enabled }, { false, false }, "back at its place")
    Click(Control("Test"))
    H.same({ #ns.ShownAlertTexts(), env.sounds }, { 1, { 8959 } }, "a test alert")
    ns.SetOption("alertSoundKit", "READY_CHECK")
    Click(Control("PlaySound"))
    H.eq(env.sounds[2], 8960, "the chosen sound")
end)

H.test("Defaults leaves the switch, the place and what is known alone and can be undone (FRV-581)", function()
    local ns, env, Control = Login({ enabled = false, alertFontSize = 30, alertPosition = { x = 5, y = 6 },
        objects = { loom = false } })
    Click(Control("Defaults"))
    H.eq(ns.settings:Get("alertFontSize"), 30, "it asks first")
    env.Accept()
    local expected = Defaults(ns)
    expected.enabled = false
    H.same(Declared(ns, ns.settings:Used()), expected, "reset")
    H.same(ns.AlertPosition(), { x = 5, y = 6 }, "the place stays")
    ns.settings:Undo(1)
    H.same({ ns.settings:Get("alertFontSize"), ns.IsObjectEnabled("loom") }, { 30, false }, "back")
end)

H.test("the search fades the features it does not match and is empty again after leaving the page (FRV-158)", function()
    local ns, env, Control = Login(nil)
    local search = Control("Search")
    local function Box(key) return Control("objects." .. key) end
    local function Type(text)
        search.text = text
        for _, fn in ipairs(search.hooks.OnTextChanged) do fn(search) end
    end
    H.eq(Box("anvil").alpha, 1, "no search: every feature shows")
    H.eq(Control("Profession_COOKING").text, "Cooking", "the profession's name")
    -- a part of a name: both forges, nothing else
    Type("forge")
    H.same({ Box("masterforge").alpha, Box("arcaneforge").alpha }, { 1, 1 }, "the forges")
    H.eq(Box("anvil").alpha < 1, true, "the Anvil fades")
    H.eq(Control("Profession_BLACKSMITHING").alpha, 1, "a profession with a match")
    H.eq(Control("Profession_COOKING").alpha < 1, true, "a profession without one fades")
    -- a profession's name: its whole group
    Type("COOK")
    for _, key in ipairs({ "basiccampfire", "journeymancampfire", "expertcampfire", "cookiesfeast", "ironoven" }) do
        H.eq(Box(key).alpha, 1, key)
    end
    H.same(Declared(ns, ns.settings:Used()), Defaults(ns), "the search switched nothing")
    -- a faded checkbox still works, and the refresh after its click keeps the search
    Click(Box("loom"))
    H.eq(ns.IsObjectEnabled("loom"), false, "the Loom switched off")
    H.same({ Box("loom").alpha < 1, Box("ironoven").alpha }, { true, 1 }, "still faded")
    Click(Control("Profession_TAILORING"))
    H.same({ ns.IsObjectEnabled("loom"), Box("loom").checked }, { true, true }, "Tailoring on again")
    -- leaving the page empties the search
    for _, fn in ipairs(env.ForeverCampFeaturesSettingsPanel.hooks.OnHide) do fn() end
    H.same({ search.text, Box("anvil").alpha, Control("Profession_COOKING").alpha }, { "", 1, 1 }, "whole again")
end)

H.test("\"You have TomTom arrows disabled\" shows only while it applies (FRV-184)", function()
    local ns, env, Control = Login(nil, nil, { arrowOff = true })
    local warning = Control("ArrowWarning")
    Has(warning.text, "You have TomTom arrows disabled")
    H.eq(warning.shown, true, "TomTom's arrow is off")
    for _, path in ipairs({ "waypointArrow", "waypoint", "enabled" }) do
        ns.SetOption(path, false)
        H.eq(warning.shown, false, path .. " off")
        ns.SetOption(path, true)
        H.eq(warning.shown, true, path .. " on")
    end
    -- switched on in TomTom while the page was closed: opening it reads it again
    env.TomTom.profile.arrow.enable = true
    env.ForeverCampFeaturesSettingsPanel.scripts.OnShow()
    H.eq(warning.shown, false, "TomTom's arrow is on")
end)
