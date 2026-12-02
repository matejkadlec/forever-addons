-- ForeverMarket ui/SettingsPanel.lua: the settings page (FRV-255: tabs General, Marketplace, Picks, Sniper, Watchlist,
-- About; groups in bordered boxes; short labels with the details in tooltips; sliders for percentages and hours).
-- Rules:
--   * every setting of the page before FRV-255 is on one of the tabs with the same saved key and behavior (the list
--     below), and Defaults resets every one of them (the two parts on again, the Settings scope kept); so does
--     Settings' "Restore All Defaults" (OnDefault)
--   * minimum profit per item is three boxes (gold, silver, copper) for one value in copper (FRV-86); the shares of
--     C/24h, the buy or craft rate (FRV-69) and the hours of the materials' reference price (FRV-196) are a slider and a
--     box each, in step; Enter or a lost focus applies (out of range clamped, an empty box among the three counts 0,
--     nothing typed at all keeps the saved value), a changed value plans the picks again, Esc shows the saved value
--   * the two logic dropdowns (FRV-126) save and plan again; the two window priorities (FRV-219) apply at once
--   * every box shows its value from its start (FRV-251); a dependent option is greyed while its parent is off; a part
--     that is off greys its controls (FRV-253); the Settings scope (FRV-254) offers All characters and This character
--   * the Watchlist tab: the chat line, the text, the sound with its list, the flash (FRV-145, FRV-147), the quiet time,
--     a new watch's min. units and change, Test, and "Check watched items while the sniper window is open" (FRV-151)
--   * the tab used last comes back (for the session); each tab scrolls on its own
-- How the page looks (nothing overlapping, nothing past the canvas) is the in-game test's job.

local H = require("harness")

-- Stub frames that keep what the page sets: edit boxes their text and focus, checkboxes their state, dropdowns their
-- menu, sliders their value (and run their callback on a change, as the client's OnValueChanged), buttons their text
local function Stubs(env)
    local create = env.CreateFrame
    local made = { boxes = {}, dropdowns = {}, checks = {}, buttons = {}, sliders = {}, tabs = {}, scrolls = {} }
    env.CreateFrame = function(kind, name, parent, template)
        local f = create(kind, name, parent, template)
        f.Text = create() -- a check button's label
        if kind == "CheckButton" then
            function f:SetChecked(on) self.checked = on and true or false end
            function f:GetChecked() return self.checked == true end
            function f:SetEnabled(on) self.enabled = on and true or false end
            function f:SetPoint(point, rel, relPoint, x, y) self.point = { point, rel, relPoint, x, y } end
            table.insert(made.checks, f)
        end
        if kind == "Button" then
            if template == "PanelTopTabButtonTemplate" then table.insert(made.tabs, f) else table.insert(made.buttons, f) end
            function f:SetEnabled(on) self.enabled = on and true or false end
        end
        if kind == "ScrollFrame" then table.insert(made.scrolls, f) end
        if kind == "DropdownButton" then
            function f:SetupMenu(generator) self.generator = generator end
            function f:SetEnabled(on) self.enabled = on and true or false end
            table.insert(made.dropdowns, f)
        end
        if template == "MinimalSliderWithSteppersTemplate" then
            function f:Init(value, min, max, steps) self.value, self.min, self.max, self.steps = value, min, max, steps end
            function f:RegisterCallback(_, fn, owner) self.callback, self.owner = fn, owner end
            function f:SetValue(value)
                self.value = value
                if self.callback then self.callback(self.owner, value) end
            end
            function f:SetEnabled(on) self.enabled = on and true or false end
            table.insert(made.sliders, f)
        end
        if kind == "EditBox" then
            f.hooks = {}
            -- SetText leaves the cursor at the end, as the client does; SetCursorPosition(0) brings it back (FRV-251)
            function f:SetText(text) self.text, self.cursor = tostring(text), nil end
            function f:SetCursorPosition(pos) self.cursor = pos end
            function f:SetEnabled(on) self.enabled = on and true or false end
            function f:GetText() return self.text or "" end
            function f:HasFocus() return self.focus == true end
            function f:HookScript(script, fn)
                self.hooks[script] = self.hooks[script] or {}
                table.insert(self.hooks[script], fn)
            end
            function f:ClearFocus()
                if not self.focus then return end
                self.focus = false
                for _, fn in ipairs(self.hooks.OnEditFocusLost or {}) do fn(self) end
            end
            table.insert(made.boxes, f)
        end
        return f
    end
    return made
end

local function Load(saved)
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "core/SlashCommands.lua", "ui/Layers.lua", "ui/Filters.lua" })
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    local made = Stubs(env)
    env.MinimalSliderWithSteppersMixin = { Event = { OnValueChanged = "OnValueChanged" } }
    env.Settings = {
        RegisterCanvasLayoutCategory = function() return {} end,
        RegisterAddOnCategory = function() end,
        RegisterCanvasLayoutSubcategory = function() return {} end,
    }
    local chunk = assert(loadfile("addons/ForeverMarket/ui/SettingsPanel.lua"))
    setfenv(chunk, env)
    chunk("ForeverMarket", FM)
    local plans = 0
    FM.trade = {}
    FM.PlanPicks = function() plans = plans + 1 end
    FM.CloseTable, FM.HideSnipe = function() end, function() end
    FM.RegisterSettingsPanel()
    return FM, made, function() return plans end, env
end

-- The checkbox of a setting, or of a part's switch ("market", "sniper")
local function CheckOf(made, key)
    for _, f in ipairs(made.checks) do
        if f.settingKey == key or f.part == key then return f end
    end
    return nil
end

local function DropdownOf(made, key)
    for _, f in ipairs(made.dropdowns) do
        if f.settingKey == key then return f end
    end
    return nil
end

-- The boxes of an input (one, or gold, silver and copper) and its slider
local function InputOf(FM, key)
    local input = FM.SettingsInputOf(key)
    return input and input.boxes, input and input.slider
end

local function Shown(FM, keys)
    local texts = {}
    for _, key in ipairs(keys) do
        for _, box in ipairs((InputOf(FM, key))) do texts[#texts + 1] = box:GetText() end
    end
    return table.concat(texts, " ")
end

local MARKET = { "tableMinProfit", "tableCircPct", "tableFirstPct", "tableTimePct", "tableMatRefHours" }

-- Click into a box, type, press Enter (or Esc)
local function Type(box, text, key)
    box.focus = true
    box:SetText(text)
    box.scripts[key or "OnEnterPressed"](box)
end

-- The choices a dropdown offers: { text, IsSelected, SetSelected, value } per radio
local function Radios(dd)
    local list = {}
    dd.generator(dd, { CreateRadio = function(_, text, IsSelected, SetSelected, value)
        list[#list + 1] = { text = text, IsSelected = IsSelected, SetSelected = SetSelected, value = value }
    end, SetScrollMode = function() end })
    return list
end

local function ButtonOf(made, text)
    for _, b in ipairs(made.buttons) do
        if b.text == text then return b end
    end
    return nil
end

H.test("settings page: six tabs, every setting of the page before FRV-255 on one of them with the same key", function()
    local FM, made = Load(nil)
    local names = {}
    for _, tab in ipairs(made.tabs) do names[#names + 1] = tab.text end
    H.same(names, { "General", "Marketplace", "Picks", "Sniper", "Watchlist", "About" }, "the tabs")
    H.eq(#made.scrolls, 6, "each tab scrolls on its own")
    local keys = FM.SettingsPageKeys()
    -- every key the page had in 1.81 (FRV-145) to 1.84 (FRV-77), and the new one of FRV-151, and where it is now
    local PLACES = {
        marketEnabled = "General > Parts", sniperEnabled = "General > Parts",
        autoDeepScan = "General > Scanning", rescanWhileOpen = "General > Scanning",
        feedAuctionator = "General > Integration and display", tooltip = "General > Integration and display",
        chatSummary = "General > Integration and display",
        windowMarket = "General > Windows", windowSniper = "General > Windows",
        tableNoOutliers = "Marketplace > Table", tableShiftTips = "Marketplace > Table", databaseClick = "Marketplace > Table",
        tableMinProfit = "Marketplace > Rows",
        tableMatRefHours = "Marketplace > Materials", tableTimePct = "Marketplace > Materials",
        tablePicksOverGold = "Picks > Budget", tableInvestLogic = "Picks > Budget", tableProfitLogic = "Picks > Budget",
        tablePicksDynamic = "Picks > Plan size", tableCircPct = "Picks > Plan size", tableFirstPct = "Picks > Plan size",
        snipeSound = "Sniper > Purchases", snipeConfirmClick = "Sniper > Purchases",
        watchChat = "Watchlist > Notifications", watchText = "Watchlist > Notifications", watchSound = "Watchlist > Notifications",
        watchSoundKit = "Watchlist > Notifications", watchFlash = "Watchlist > Notifications",
        watchQuietMin = "Watchlist > Notifications",
        watchMinUnits = "Watchlist > New watches", watchChangePct = "Watchlist > New watches",
        watchLiveCheck = "Watchlist > Live checks",
    }
    for key, place in pairs(PLACES) do H.eq(keys[key], place, key) end
    for key in pairs(keys) do H.eq(PLACES[key] ~= nil, true, "no setting the list does not know: " .. key) end
    H.eq(FM.SettingsTab(), "General", "General first")
end)

H.test("settings page: the tab used last comes back", function()
    local FM, made = Load(nil)
    made.tabs[3].scripts.OnClick(made.tabs[3])
    H.eq(FM.SettingsTab(), "Picks", "Picks shown")
    H.same({ made.scrolls[1]:IsShown(), made.scrolls[3]:IsShown() }, { false, true }, "its scroll frame alone")
    FM.OpenSettings()
    H.eq(FM.SettingsTab(), "Picks", "opened again (the gear, /fm options): still Picks")
end)

H.test("settings page: a new install shows 0g 0s 1c, 25%, 2%, 2% per second and 8 hours", function()
    local FM, made = Load(nil)
    H.eq(Shown(FM, MARKET), "0 0 1 25 2 2 8", "the defaults")
    local _, slider = InputOf(FM, "tableCircPct")
    H.same({ slider.value, slider.min, slider.max, slider.steps }, { 25, 1, 100, 99 }, "the slider: 1 to 100, a step per whole number")
    for i, box in ipairs(made.boxes) do H.eq(box.cursor == 0 or box.text == "https://github.com/matejkadlec/forever-addons/issues", true, "box " .. i .. ": the cursor at its start") end
end)

H.test("settings page: values of the old dropdowns load into the inputs", function()
    local FM = Load({ settings = { tableMinProfit = 2000, tableCircPct = 33, tableFirstPct = 10 } })
    H.eq(Shown(FM, MARKET), "0 20 0 33 10 2 8", "20s, 33%, 10%, the new rate's and hours' defaults")
    local _, slider = InputOf(FM, "tableCircPct")
    H.eq(slider.value, 33, "the slider shows it too")
end)

H.test("settings page: gold, silver and copper are one value, an empty box counts 0, a change plans again", function()
    local FM, _, plans = Load(nil)
    local boxes = InputOf(FM, "tableMinProfit")
    boxes[1].focus = true
    boxes[1]:SetText("1")
    boxes[2]:SetText("")
    Type(boxes[3], "5")
    H.eq(FM.GetSettings().tableMinProfit, 10005, "1g 0s 5c")
    H.eq(Shown(FM, MARKET), "1 0 5 25 2 2 8", "shown again split")
    H.eq(plans(), 1, "planned again")
    Type(boxes[3], "5")
    H.eq(plans(), 1, "the same value plans nothing")
    for _, box in ipairs({ boxes[1], boxes[2] }) do box:SetText("") end
    Type(boxes[3], "")
    H.eq(FM.GetSettings().tableMinProfit, 10005, "nothing typed keeps the saved value")
    Type(boxes[1], "0")
    boxes[3]:SetText("0")
    Type(boxes[3], "0")
    H.eq(FM.GetSettings().tableMinProfit, 0, "0g 0s 0c may be saved")
end)

H.test("settings page: a slider's box is clamped to its range, empty keeps it; slider and box stay in step", function()
    local FM, _, plans = Load(nil)
    local box, slider = InputOf(FM, "tableCircPct")
    Type(box[1], "150")
    H.eq(FM.GetSettings().tableCircPct, 100, "150% is 100%")
    H.same({ box[1]:GetText(), slider.value }, { "100", 100 }, "shown clamped, the slider follows")
    Type(box[1], "0")
    H.eq(FM.GetSettings().tableCircPct, 1, "0% is 1%")
    Type(box[1], "")
    H.eq(FM.GetSettings().tableCircPct, 1, "empty keeps the saved value")
    H.eq(plans(), 2, "each change planned again")
    -- the slider moved by the player: the box follows, the value is saved (once it rests: at once without a timer)
    slider:SetValue(40)
    H.same({ FM.GetSettings().tableCircPct, box[1]:GetText() }, { 40, "40" }, "the slider sets the value and the box")
    H.eq(plans(), 3, "planned again")
    local first = InputOf(FM, "tableFirstPct")
    Type(first[1], "50")
    H.eq(FM.GetSettings().tableFirstPct, 10, "first batch: at most 10%")
end)

-- FRV-69, FRV-196: the buy or craft rate 0 to 20, the materials' hours 0 to 24; 0 may be saved
H.test("settings page: the buy or craft rate and the materials' hours, 0 to 20 and 0 to 24", function()
    local FM, _, plans = Load(nil)
    local rate = InputOf(FM, "tableTimePct")
    Type(rate[1], "0")
    H.eq(FM.GetSettings().tableTimePct, 0, "0 may be saved: the cheaper route")
    Type(rate[1], "50")
    H.eq(FM.GetSettings().tableTimePct, 20, "at most 20")
    local hours = InputOf(FM, "tableMatRefHours")
    Type(hours[1], "30")
    H.eq(FM.GetSettings().tableMatRefHours, 24, "at most 24")
    Type(hours[1], "0")
    H.eq(FM.GetSettings().tableMatRefHours, 0, "0: the latest scan alone")
    H.eq(plans(), 4, "each change planned again")
end)

H.test("settings page: Esc shows the saved value again and saves nothing", function()
    local FM, _, plans = Load(nil)
    local share = InputOf(FM, "tableCircPct")
    Type(share[1], "40", "OnEscapePressed")
    H.eq(FM.GetSettings().tableCircPct, 25, "still 25%")
    H.eq(share[1]:GetText(), "25", "25 shown again")
    local money = InputOf(FM, "tableMinProfit")
    Type(money[2], "50", "OnEscapePressed")
    H.eq(FM.GetSettings().tableMinProfit, 1, "still 1c")
    H.eq(plans(), 0, "nothing planned")
end)

H.test("settings page: the two logic dropdowns save their choice and plan the picks again", function()
    local FM, made, plans = Load(nil)
    local invest, profit = Radios(DropdownOf(made, "tableInvestLogic")), Radios(DropdownOf(made, "tableProfitLogic"))
    H.same({ invest[1].text, invest[2].text }, { "Either must apply", "Both must apply" }, "the choices")
    H.same({ invest[1].IsSelected(invest[1].value), invest[2].IsSelected(invest[2].value) }, { false, true }, "Invest: Both by default")
    H.same({ profit[1].IsSelected(profit[1].value), profit[2].IsSelected(profit[2].value) }, { true, false }, "Profit: Either by default")
    profit[2].SetSelected(profit[2].value)
    H.eq(FM.GetSettings().tableProfitLogic, "both", "saved")
    H.eq(plans(), 1, "the picks plan again")
    profit[2].SetSelected(profit[2].value)
    H.eq(plans(), 1, "the same choice again changes nothing")
end)

H.test("settings page: the two window priority dropdowns save their choice and apply it at once", function()
    local FM, made, plans = Load(nil)
    local applied = 0
    FM.LayersApply = function() applied = applied + 1 end
    local market, sniper = Radios(DropdownOf(made, "windowMarket")), Radios(DropdownOf(made, "windowSniper"))
    H.same({ market[1].text, market[2].text, market[3].text }, { "Standard", "Above vanilla", "Above anything" }, "the choices")
    market[2].SetSelected(market[2].value)
    sniper[3].SetSelected(sniper[3].value)
    H.same({ FM.GetSettings().windowMarket, FM.GetSettings().windowSniper, applied, plans() }, { "vanilla", "anything", 2, 0 },
        "saved, applied at once, no plan")
end)

H.test("settings page: Allow a budget over your gold turned off brings 300% back to 100; Dynamic picks count", function()
    local FM, made, plans = Load({ settings = { tablePicksOverGold = true, tableInvestPct = 300 } })
    FM.PicksPctMax = function(s) return s.tablePicksOverGold == true and 999 or 100 end -- trade/Picks.lua's rule
    local option = CheckOf(made, "tablePicksOverGold")
    option.checked = false
    option.scripts.OnClick(option)
    H.same({ FM.GetSettings().tablePicksOverGold, FM.GetSettings().tableInvestPct, plans() }, { false, 100, 1 }, "off: 300% is 100%, planned")
    local dynamic = CheckOf(made, "tablePicksDynamic")
    H.same({ dynamic.checked, dynamic.replan }, { true, true }, "Dynamic picks count: on by default, an input of the plan")
    dynamic.checked = false
    dynamic.scripts.OnClick(dynamic)
    H.same({ FM.GetSettings().tablePicksDynamic, plans() }, { false, 2 }, "off: saved, planned again")
end)

H.test("settings page: short labels, the explanations in the tooltips", function()
    local _, made = Load(nil)
    H.eq(CheckOf(made, "feedAuctionator").Text:GetText(), "Feed Auctionator from Forever Marketplace", "Auctionator's label (FRV-251)")
    H.eq(CheckOf(made, "tooltip").Text:GetText(), "Show auction house pricing on item tooltips", "the tooltips' label (FRV-251)")
    H.eq(CheckOf(made, "tablePicksOverGold").Text:GetText(), "Allow a budget over your gold (up to 999%)", "the budget option")
    for _, f in ipairs(made.checks) do
        H.eq(f.scripts.OnEnter ~= nil, true, "a tooltip on " .. tostring(f.settingKey or f.part))
        H.eq(#f.Text:GetText() <= 52, true, "a short label: " .. f.Text:GetText())
    end
end)

H.test("settings page: Repeat every 15 min is greyed under Deep scan when the AH opens while it is off, its choice kept", function()
    local FM, made = Load({ settings = { autoDeepScan = false, rescanWhileOpen = true } })
    local auto, again = CheckOf(made, "autoDeepScan"), CheckOf(made, "rescanWhileOpen")
    H.eq(again.point[4], 10 + 20, "indented under its parent")
    H.same({ again.enabled, again.checked }, { false, true }, "greyed, its saved choice shown")
    auto.checked = true
    auto.scripts.OnClick(auto)
    H.same({ FM.GetSettings().autoDeepScan, again.enabled, FM.GetSettings().rescanWhileOpen }, { true, true, true }, "on again")
end)

H.test("settings page: Enable marketplace and Enable sniper, each greying its own controls", function()
    local FM, made = Load(nil)
    local market, sniper = CheckOf(made, "market"), CheckOf(made, "sniper")
    H.same({ market.Text:GetText(), sniper.Text:GetText(), market.checked, sniper.checked },
        { "Enable marketplace", "Enable sniper", true, true }, "both on by default")
    market.checked = false
    market.scripts.OnClick(market)
    H.eq(FM.GetSettings().marketEnabled, false, "the marketplace off")
    H.same({ CheckOf(made, "tableNoOutliers").enabled, CheckOf(made, "tablePicksOverGold").enabled, CheckOf(made, "watchChat").enabled },
        { false, false, false }, "its checkboxes greyed, on every tab")
    local money, share = InputOf(FM, "tableMinProfit"), select(2, InputOf(FM, "tableCircPct"))
    H.same({ money[1].enabled, share.enabled }, { false, false }, "its inputs and sliders greyed")
    local _, hours = InputOf(FM, "tableMatRefHours")
    H.eq(hours.enabled ~= false, true, "the material sliders, which the item tooltips use too, not")
    H.same({ DropdownOf(made, "windowMarket").enabled, DropdownOf(made, "tableInvestLogic").enabled }, { false, false }, "its dropdowns")
    H.same({ CheckOf(made, "snipeSound").enabled, DropdownOf(made, "windowSniper").enabled }, { true, true }, "the sniper's stay")
    H.eq(CheckOf(made, "autoDeepScan").enabled, nil, "the scans are no part's")
    sniper.checked = false
    sniper.scripts.OnClick(sniper)
    H.same({ CheckOf(made, "snipeConfirmClick").enabled, DropdownOf(made, "windowSniper").enabled }, { false, false }, "the sniper off greys its own")
    market.checked = true
    market.scripts.OnClick(market)
    H.same({ CheckOf(made, "tableNoOutliers").enabled, CheckOf(made, "watchLiveCheck").enabled }, { true, false },
        "on again at once; the live checks need the sniper too")
end)

H.test("settings page: Settings scope offers All characters and This character, All characters by default", function()
    local _, made = Load(nil)
    local scope
    for _, dd in ipairs(made.dropdowns) do
        local radios = dd.generator and Radios(dd)
        if radios and radios[1] and radios[1].text == "All characters" then scope = radios end
    end
    H.same({ scope[1].text, scope[2].text }, { "All characters", "This character" }, "the choices")
    H.same({ scope[1].IsSelected(scope[1].value), scope[2].IsSelected(scope[2].value) }, { true, false }, "All characters by default")
end)

H.test("settings page: the Watchlist tab's defaults, its numbers clamped, nothing planned", function()
    local FM, made, plans = Load(nil)
    H.eq(Shown(FM, { "watchMinUnits", "watchChangePct", "watchQuietMin" }), "1 10 60", "min. units 1, change 10, quiet time 60")
    H.same({ CheckOf(made, "watchChat").checked, CheckOf(made, "watchText").checked, CheckOf(made, "watchSound").checked,
        CheckOf(made, "watchFlash").checked, CheckOf(made, "watchLiveCheck").checked }, { true, true, true, false, true },
        "chat line, text, sound and the live checks on, flash off")
    local units = InputOf(FM, "watchMinUnits")
    Type(units[1], "0")
    H.eq(FM.GetSettings().watchMinUnits, 1, "min. units at least 1")
    local quiet = InputOf(FM, "watchQuietMin")
    Type(quiet[1], "0")
    H.eq(FM.GetSettings().watchQuietMin, 0, "no quiet time")
    local live = CheckOf(made, "watchLiveCheck")
    live.checked = false
    live.scripts.OnClick(live)
    H.eq(FM.GetSettings().watchLiveCheck, false, "the live checks off (FRV-151)")
    H.eq(plans(), 0, "no plan again: no input of the picks")
    local sound = CheckOf(made, "watchSound")
    sound.checked = false
    sound.scripts.OnClick(sound)
    local list
    for _, dd in ipairs(made.dropdowns) do
        if not dd.settingKey and not (dd.generator and Radios(dd)[1]) then list = dd end
    end
    H.eq(list and list.enabled, false, "the sound list greyed with Sound")
    local tested = 0
    FM.WatchTest = function() tested = tested + 1 end
    ButtonOf(made, "Test").scripts.OnClick()
    H.eq(tested, 1, "Test shows a sample notification")
end)

H.test("settings page: Defaults and Restore All Defaults reset every setting of the page, the scope stays", function()
    local saved = { settings = { tableMinProfit = 500, tableCircPct = 40, tableMatRefHours = 3, tableInvestLogic = "either",
        windowMarket = "anything", tableNoOutliers = false, autoDeepScan = false, watchQuietMin = 5, watchSoundKit = "RAID_WARNING",
        watchLiveCheck = false, databaseClick = false, sniperEnabled = false, tablePicksOverGold = true, tableInvestPct = 300 } }
    local FM, made, plans = Load(saved)
    FM.PicksPctMax = function(s) return s.tablePicksOverGold == true and 999 or 100 end
    ButtonOf(made, "Defaults").scripts.OnClick()
    local s = FM.GetSettings()
    for key in pairs(FM.SettingsPageKeys()) do H.eq(s[key], FM.DEFAULTS[key], key .. " back to its default") end
    H.same({ FM.PartEnabled("sniper"), s.tableInvestPct }, { true, 100 }, "the sniper on again, the Picks % back within 100")
    H.eq(Shown(FM, MARKET), "0 0 1 25 2 2 8", "shown")
    H.eq(plans(), 1, "planned once")
    s.tableCircPct = 70
    FM.SettingsPage().OnDefault()
    H.eq(s.tableCircPct, 25, "Settings' Restore All Defaults does the same")
    H.eq(FM.SettingsPage().OnRefresh ~= nil, true, "and Settings can refresh the page")
end)

H.test("settings page: the About tab lists the version, the commands of /fm help and where to report", function()
    local FM, made = Load(nil)
    H.eq(#FM.HELP_LINES, 25, "the commands of /fm help")
    local box
    for _, b in ipairs(made.boxes) do
        if b.text == "https://github.com/matejkadlec/forever-addons/issues" then box = b end
    end
    H.eq(box ~= nil, true, "the issues link to copy")
end)
