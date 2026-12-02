-- ForeverMarket ui/SettingsPanel.lua: the number inputs of the settings panel (FRV-86) that replaced the dropdowns.
-- Rule: minimum profit per item is three boxes (gold, silver, copper) for one value in copper, the two shares of C/24h
-- one box each with "%" (the first batch 1-10), the buy or craft rate one box (FRV-69, 0-20, default 2), the hours of
-- the materials' reference price one box (FRV-196, 0-24, default 8); Enter or a lost focus applies (out of range
-- clamped, an empty box counts 0 among the three,
-- nothing typed at all keeps the saved value), a changed value plans the picks again, Esc shows the saved value again.

local H = require("harness")

-- Edit boxes keep their text and focus; ClearFocus runs the OnEditFocusLost hooks as the client does
local function EditBoxes(env)
    local create = env.CreateFrame
    local boxes = { dropdowns = {}, checks = {}, buttons = {} }
    env.CreateFrame = function(kind, name, parent, template)
        local f = create(kind, name, parent, template)
        f.Text = create() -- a check button's label
        if kind == "CheckButton" then
            -- a checkbox keeps its state (FRV-250, FRV-251, FRV-253)
            function f:SetChecked(on) self.checked = on and true or false end
            function f:GetChecked() return self.checked == true end
            function f:SetEnabled(on) self.enabled = on and true or false end
            -- and where it is anchored (FRV-268: two options share a row)
            function f:SetPoint(point, rel, relPoint, x, y) self.point = { point, rel, relPoint, x, y } end
            table.insert(boxes.checks, f)
        end
        if kind == "Button" then table.insert(boxes.buttons, f) end -- a button keeps its text and OnClick
        if kind == "DropdownButton" then
            -- a dropdown keeps its menu's generator (FRV-126) and whether it is enabled (FRV-253)
            function f:SetupMenu(generator) self.generator = generator end
            function f:SetEnabled(on) self.enabled = on and true or false end
            table.insert(boxes.dropdowns, f)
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
            boxes[#boxes + 1] = f
        end
        return f
    end
    return boxes
end

-- The panel on saved settings; boxes 1-3 = gold, silver, copper of the minimum profit, 4 = share of C/24h,
-- 5 = first batch, 6 = the buy or craft rate (FRV-69), 7 = the hours of the materials' reference price (FRV-196).
-- plans() = how often the picks planned again
-- The checkbox of a setting, or of a part's switch ("market", "sniper")
local function CheckOf(boxes, key)
    for _, f in ipairs(boxes.checks) do
        if f.settingKey == key or f.part == key then return f end
    end
    return nil
end

local function Load(saved)
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "ui/Layers.lua", "ui/Filters.lua" })
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    local boxes = EditBoxes(env)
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
    FM.RegisterSettingsPanel()
    return FM, boxes, function() return plans end
end

-- Click into a box, type, press Enter (or Esc)
local function Type(box, text, key)
    box.focus = true
    box:SetText(text)
    box.scripts[key or "OnEnterPressed"](box)
end

-- The texts of the first seven boxes (the market's inputs); from, to: other boxes (8-10: the Watchlist section, FRV-145)
local function Shown(boxes, from, to)
    local texts = {}
    for i = from or 1, to or 7 do texts[#texts + 1] = boxes[i]:GetText() end
    return table.concat(texts, " ")
end

H.test("settings panel: a new install shows 0g 0s 1c, 25%, 2%, 2% per second and 8 hours", function()
    local _, boxes = Load(nil)
    H.eq(#boxes, 10, "ten boxes: seven of the market, three of the Watchlist section (FRV-145)")
    H.eq(Shown(boxes), "0 0 1 25 2 2 8", "the defaults")
end)

H.test("settings panel: values of the old dropdowns load into the inputs", function()
    local _, boxes = Load({ settings = { tableMinProfit = 2000, tableCircPct = 33, tableFirstPct = 10 } })
    H.eq(Shown(boxes), "0 20 0 33 10 2 8", "20s, 33%, 10%, the new rate's and hours' defaults")
end)

H.test("settings panel: gold, silver and copper are one value, an empty box counts 0, a change plans again", function()
    local FM, boxes, plans = Load(nil)
    boxes[1].focus = true
    boxes[1]:SetText("1")
    boxes[2]:SetText("")
    Type(boxes[3], "5")
    H.eq(FM.GetSettings().tableMinProfit, 10005, "1g 0s 5c")
    H.eq(Shown(boxes), "1 0 5 25 2 2 8", "shown again split")
    H.eq(plans(), 1, "planned again")
    Type(boxes[3], "5")
    H.eq(plans(), 1, "the same value plans nothing")
    for _, box in ipairs({ boxes[1], boxes[2] }) do box:SetText("") end
    Type(boxes[3], "")
    H.eq(FM.GetSettings().tableMinProfit, 10005, "nothing typed keeps the saved value")
    H.eq(Shown(boxes), "1 0 5 25 2 2 8", "the saved value shown again")
    Type(boxes[1], "0")
    boxes[3]:SetText("0")
    Type(boxes[3], "0")
    H.eq(FM.GetSettings().tableMinProfit, 0, "0g 0s 0c may be saved")
end)

H.test("settings panel: a share is clamped to its range, empty keeps it", function()
    local FM, boxes, plans = Load(nil)
    Type(boxes[4], "150")
    H.eq(FM.GetSettings().tableCircPct, 100, "150% is 100%")
    H.eq(boxes[4]:GetText(), "100", "shown clamped")
    Type(boxes[4], "0")
    H.eq(FM.GetSettings().tableCircPct, 1, "0% is 1%")
    Type(boxes[4], "")
    H.eq(FM.GetSettings().tableCircPct, 1, "empty keeps the saved value")
    H.eq(boxes[4]:GetText(), "1", "the saved value shown again")
    Type(boxes[5], "5")
    H.eq(FM.GetSettings().tableFirstPct, 5, "first batch 5%")
    Type(boxes[5], "50")
    H.eq(FM.GetSettings().tableFirstPct, 10, "first batch: at most 10%")
    H.eq(plans(), 4, "each change planned again")
end)

-- FRV-69: buying a craftable material may cost this many % more per second of crafting it saves; 0 = the cheaper route
H.test("settings panel: the buy or craft rate is one box, 0 to 20, a change plans again", function()
    local FM, boxes, plans = Load(nil)
    Type(boxes[6], "5")
    H.eq(FM.GetSettings().tableTimePct, 5, "5% per second")
    Type(boxes[6], "0")
    H.eq(FM.GetSettings().tableTimePct, 0, "0 may be saved: the cheaper route")
    Type(boxes[6], "50")
    H.eq(FM.GetSettings().tableTimePct, 20, "at most 20")
    H.eq(boxes[6]:GetText(), "20", "shown clamped")
    H.eq(plans(), 3, "each change planned again")
end)

-- FRV-196: a material bought on the AH costs at least its average cheapest price of these hours; 0 = the latest scan
H.test("settings panel: the hours of the materials' reference price are one box, 0 to 24, a change plans again", function()
    local FM, boxes, plans = Load(nil)
    Type(boxes[7], "4")
    H.eq(FM.GetSettings().tableMatRefHours, 4, "4 hours")
    Type(boxes[7], "0")
    H.eq(FM.GetSettings().tableMatRefHours, 0, "0 may be saved: the latest scan alone")
    Type(boxes[7], "30")
    H.eq(FM.GetSettings().tableMatRefHours, 24, "at most 24")
    H.eq(boxes[7]:GetText(), "24", "shown clamped")
    H.eq(plans(), 3, "each change planned again")
end)

H.test("settings panel: Esc shows the saved value again and saves nothing", function()
    local FM, boxes, plans = Load(nil)
    Type(boxes[4], "40", "OnEscapePressed")
    H.eq(FM.GetSettings().tableCircPct, 25, "still 25%")
    H.eq(boxes[4]:GetText(), "25", "25 shown again")
    Type(boxes[2], "50", "OnEscapePressed")
    H.eq(FM.GetSettings().tableMinProfit, 1, "still 1c")
    H.eq(Shown(boxes), "0 0 1 25 2 2 8", "the saved values shown")
    H.eq(plans(), 0, "nothing planned")
end)

-- The choices a dropdown offers: { text, IsSelected, SetSelected, value } per radio
local function Radios(dd)
    local list = {}
    dd.generator(dd, { CreateRadio = function(_, text, IsSelected, SetSelected, value)
        list[#list + 1] = { text = text, IsSelected = IsSelected, SetSelected = SetSelected, value = value }
    end })
    return list
end

-- FRV-126: "% + manual invest logic" and "% + manual profit logic", each "Either must apply" / "Both must apply"; a
-- choice is saved (it survives a /reload with the saved variables) and plans the picks again at once
H.test("settings panel: the two logic dropdowns save their choice and plan the picks again", function()
    local FM, boxes, plans = Load(nil)
    -- the window priority dropdowns (FRV-219) share the logic dropdowns' rows: Marketplace, Invest, Sniper, Profit;
    -- then the price watch's sound (FRV-147); the Settings scope (FRV-254) is made last
    H.eq(#boxes.dropdowns, 6, "six dropdowns")
    local invest, profit = Radios(boxes.dropdowns[2]), Radios(boxes.dropdowns[4])
    H.same({ invest[1].text, invest[2].text }, { "Either must apply", "Both must apply" }, "the choices")
    H.same({ invest[1].IsSelected(invest[1].value), invest[2].IsSelected(invest[2].value) }, { false, true },
        "Invest: Both must apply by default")
    H.same({ profit[1].IsSelected(profit[1].value), profit[2].IsSelected(profit[2].value) }, { true, false },
        "Profit: Either must apply by default")
    profit[2].SetSelected(profit[2].value)
    H.eq(FM.GetSettings().tableProfitLogic, "both", "saved")
    H.eq(plans(), 1, "the picks plan again")
    profit[2].SetSelected(profit[2].value)
    H.eq(plans(), 1, "the same choice again changes nothing")
    invest[1].SetSelected(invest[1].value)
    H.same({ FM.GetSettings().tableInvestLogic, plans() }, { "either", 2 }, "Invest: Either must apply")
end)

-- FRV-219: "Marketplace window priority" and "Sniper window priority", each Standard / Above vanilla / Above anything,
-- Standard by default; a choice is saved and applies at once (no /reload), without planning the picks again
H.test("settings panel: the two window priority dropdowns save their choice and apply it at once", function()
    local FM, boxes, plans = Load(nil)
    local applied = 0
    FM.LayersApply = function() applied = applied + 1 end
    local market, sniper = Radios(boxes.dropdowns[1]), Radios(boxes.dropdowns[3])
    H.same({ market[1].text, market[2].text, market[3].text }, { "Standard", "Above vanilla", "Above anything" }, "the choices")
    H.same({ sniper[1].text, sniper[2].text, sniper[3].text }, { "Standard", "Above vanilla", "Above anything" }, "the same for the sniper")
    H.eq(market[1].IsSelected(market[1].value), true, "Marketplace: Standard by default")
    H.eq(sniper[1].IsSelected(sniper[1].value), true, "Sniper: Standard by default")
    market[2].SetSelected(market[2].value)
    H.eq(FM.GetSettings().windowMarket, "vanilla", "Marketplace: Above vanilla saved")
    H.eq(applied, 1, "applied at once")
    sniper[3].SetSelected(sniper[3].value)
    H.eq(FM.GetSettings().windowSniper, "anything", "Sniper: Above anything saved")
    H.eq(FM.GetSettings().windowMarket, "vanilla", "the other one untouched")
    H.eq(applied, 2, "applied at once")
    H.eq(plans(), 0, "no plan is made again for it")
end)

-- FRV-250: "Allow picks budget over current gold" turned off brings a saved Invest % above the most (100) back to it
H.test("settings panel: Allow picks budget over current gold turned off brings 300% back to 100", function()
    local FM, boxes, plans = Load({ settings = { tablePicksOverGold = true, tableInvestPct = 300 } })
    FM.PicksPctMax = function(s) return s.tablePicksOverGold == true and 999 or 100 end -- trade/Picks.lua's rule
    local option = CheckOf(boxes, "tablePicksOverGold")
    H.eq(option ~= nil, true, "the checkbox")
    option.checked = false
    option.scripts.OnClick(option)
    H.same({ FM.GetSettings().tablePicksOverGold, FM.GetSettings().tableInvestPct }, { false, 100 }, "off: 300% is 100%")
    H.eq(plans(), 1, "the picks plan again")
end)

-- FRV-268: "Dynamic picks count" on by default, right after the budget option, a change plans again; the page had no
-- free row, so the two short display options share one and the rows below stay where they were
H.test("settings panel: Dynamic picks count, checked by default, plans again, in a row the display options made free", function()
    local FM, boxes, plans = Load(nil)
    local option = CheckOf(boxes, "tablePicksDynamic")
    H.eq(option ~= nil, true, "the checkbox")
    H.same({ option.Text:GetText(), option.checked, option.replan }, { "Dynamic picks count", true, true }, "checked by default")
    option.checked = false
    option.scripts.OnClick(option)
    H.same({ FM.GetSettings().tablePicksDynamic, plans() }, { false, 1 }, "off: saved, the picks plan again")
    -- its row: the one after the budget option's
    local over = CheckOf(boxes, "tablePicksOverGold")
    H.same({ option.point[1], option.point[5] }, { "TOPLEFT", over.point[5] - 26 }, "the row under Allow picks budget over current gold")
    -- One chat line after each saved scan right of the tooltips' option, on its row
    local chat, tips = CheckOf(boxes, "chatSummary"), CheckOf(boxes, "tooltip")
    H.same({ chat.point[1], chat.point[2], chat.point[3] }, { "LEFT", tips.Text, "RIGHT" }, "the chat option beside the tooltips' one")
    -- the Database tab's Ctrl+Alt+click option (FRV-77) is one row more: the page scrolls since FRV-145
    H.eq(CheckOf(boxes, "snipeConfirmClick").point[5], -66 - 10 * 26, "the last option's row: eleven rows")
end)

-- FRV-251: the five inputs showed empty boxes in game: the panel fills them at load, before Settings gives the page a
-- size, and an edit box filled then stays scrolled with its text out of sight. Every box's cursor is set to its start
-- after its text, and a frame after the page is shown they are filled once more
H.test("settings panel: every box shows its value from its start, the values in use", function()
    local _, boxes = Load(nil)
    H.eq(Shown(boxes), "0 0 1 25 2 2 8", "0g 0s 1c, 25, 2, 2, 8")
    for i, box in ipairs(boxes) do H.eq(box.cursor, 0, "box " .. i .. ": the cursor at its start") end
    local FM2, boxes2 = Load({ settings = { tableMinProfit = 12345, tableCircPct = 40, tableFirstPct = 3, tableTimePct = 5, tableMatRefHours = 12 } })
    H.eq(Shown(boxes2), "1 23 45 40 3 5 12", "a changed value after a /reload")
    H.eq(FM2 ~= nil, true, "loaded")
end)

H.test("settings panel: Deep scan again is greyed while Deep scan automatically is off, its choice kept", function()
    local FM, boxes = Load({ settings = { autoDeepScan = false, rescanWhileOpen = true } })
    local auto, again = CheckOf(boxes, "autoDeepScan"), CheckOf(boxes, "rescanWhileOpen")
    H.eq(again.enabled, false, "greyed and not clickable")
    H.eq(again.checked, true, "its saved choice shown")
    auto.checked = true
    auto.scripts.OnClick(auto)
    H.eq(FM.GetSettings().autoDeepScan, true, "Deep scan automatically on")
    H.eq(again.enabled, true, "Deep scan again works again")
    H.eq(FM.GetSettings().rescanWhileOpen, true, "and kept its choice")
end)

H.test("settings panel: the two clearer labels, the old texts in their tooltips", function()
    local _, boxes = Load(nil)
    H.eq(CheckOf(boxes, "feedAuctionator").Text:GetText(), "Feed Auctionator from Forever Marketplace", "Auctionator's label")
    H.eq(CheckOf(boxes, "tooltip").Text:GetText(), "Show auction house pricing on item tooltips", "the tooltips' label")
    H.eq(CheckOf(boxes, "feedAuctionator").scripts.OnEnter ~= nil, true, "a tooltip")
    H.eq(CheckOf(boxes, "tooltip").scripts.OnEnter ~= nil, true, "a tooltip")
    H.eq(CheckOf(boxes, "tablePicksOverGold").Text:GetText(), "Allow picks budget over current gold (% over 100 up to 999, any amount set)",
        "FRV-250: the budget option's label")
end)

-- FRV-253: "Enable marketplace" and "Enable sniper" at the top, both on by default; a part that is off greys its options
H.test("settings panel: Enable marketplace and Enable sniper, each greying its own options", function()
    local FM, boxes = Load(nil)
    FM.CloseTable, FM.HideSnipe = function() end, function() end
    local market, sniper = CheckOf(boxes, "market"), CheckOf(boxes, "sniper")
    H.eq(market.Text:GetText(), "Enable marketplace", "the marketplace's switch")
    H.eq(sniper.Text:GetText(), "Enable sniper", "the sniper's switch")
    H.same({ market.checked, sniper.checked }, { true, true }, "both on by default")
    H.same({ CheckOf(boxes, "tableNoOutliers").enabled, CheckOf(boxes, "snipeSound").enabled }, { true, true }, "nothing greyed")
    market.checked = false
    market.scripts.OnClick(market)
    H.eq(FM.GetSettings().marketEnabled, false, "the marketplace off")
    H.same({ CheckOf(boxes, "tableNoOutliers").enabled, CheckOf(boxes, "tableShiftTips").enabled, CheckOf(boxes, "tablePicksOverGold").enabled },
        { false, false, false }, "its checkboxes greyed")
    H.same({ boxes[1].enabled, boxes[4].enabled, boxes[5].enabled }, { false, false, false }, "its inputs greyed")
    H.same({ boxes[6].enabled ~= false, boxes[7].enabled ~= false }, { true, true }, "the material inputs, which the item tooltips use too, not")
    H.same({ boxes.dropdowns[1].enabled, boxes.dropdowns[2].enabled, boxes.dropdowns[4].enabled }, { false, false, false },
        "the Marketplace window priority and the logic dropdowns greyed")
    H.same({ CheckOf(boxes, "snipeSound").enabled, boxes.dropdowns[3].enabled }, { true, true }, "the sniper's options stay")
    H.same({ CheckOf(boxes, "autoDeepScan").enabled, CheckOf(boxes, "tooltip").enabled }, { nil, nil }, "the scans and tooltips are no part's")
    sniper.checked = false
    sniper.scripts.OnClick(sniper)
    H.same({ FM.GetSettings().sniperEnabled, CheckOf(boxes, "snipeSound").enabled, CheckOf(boxes, "snipeConfirmClick").enabled,
        boxes.dropdowns[3].enabled }, { false, false, false, false }, "the sniper off greys its own")
    market.checked = true
    market.scripts.OnClick(market)
    H.same({ FM.GetSettings().marketEnabled, CheckOf(boxes, "tableNoOutliers").enabled }, { true, true }, "on again: at once")
end)

-- FRV-254: the grey note "saved per character" is gone; a dropdown Settings scope, All characters by default
H.test("settings panel: Settings scope offers All characters and This character, All characters by default", function()
    local _, boxes = Load(nil)
    local scope = Radios(boxes.dropdowns[6])
    H.same({ scope[1].text, scope[2].text }, { "All characters", "This character" }, "the choices")
    H.same({ scope[1].IsSelected(scope[1].value), scope[2].IsSelected(scope[2].value) }, { true, false }, "All characters by default")
    local source = io.open("addons/ForeverMarket/ui/SettingsPanel.lua"):read("*a")
    H.eq(source:find("saved per character", 1, true), nil, "the note is gone")
end)

-- FRV-145: the Watchlist section under the buttons: "Chat line when a watch is met" (on), a new watch's min. units (1)
-- and change (10 %), the quiet time of every watch (60 min), each in its range; a change plans nothing again; its own
-- Defaults button resets the four; greyed while the marketplace is off; the page scrolls (a ScrollFrameTemplate whose
-- scroll child holds it)
H.test("settings panel: the Watchlist section shows its defaults, clamps, plans nothing again and resets", function()
    local FM, boxes, plans = Load(nil)
    H.eq(Shown(boxes, 8, 10), "1 10 60", "min. units 1, change 10, quiet time 60")
    local chat = CheckOf(boxes, "watchChat")
    H.eq(chat ~= nil and chat:GetChecked(), true, "the chat line on")
    Type(boxes[8], "0")
    H.eq(FM.GetSettings().watchMinUnits, 1, "min. units at least 1")
    Type(boxes[8], "20")
    H.eq(FM.GetSettings().watchMinUnits, 20, "min. units 20")
    Type(boxes[9], "25")
    H.eq(FM.GetSettings().watchChangePct, 25, "change 25")
    Type(boxes[10], "0")
    H.eq(FM.GetSettings().watchQuietMin, 0, "no quiet time")
    H.eq(plans(), 0, "no plan again: no input of the picks")
    chat:SetChecked(false) -- the client checks or unchecks before OnClick
    chat.scripts.OnClick(chat)
    H.eq(FM.GetSettings().watchChat, false, "the chat line off")
    local defaults
    for _, b in ipairs(boxes.buttons) do
        if b.text == "Defaults" then defaults = b end
    end
    H.eq(defaults ~= nil, true, "a Defaults button")
    defaults.scripts.OnClick(defaults)
    local s = FM.GetSettings()
    H.same({ s.watchChat, s.watchMinUnits, s.watchChangePct, s.watchQuietMin }, { true, 1, 10, 60 }, "the four back to their defaults")
    H.eq(Shown(boxes, 8, 10), "1 10 60", "shown")
    H.eq(Shown(boxes), "0 0 1 25 2 2 8", "the market's inputs untouched")
end)

-- FRV-147: how a met watch says so: "Chat line when a watch is met", "Text on the screen", "Sound" (with the list of
-- the game's sounds and a play button, greyed while Sound is off) and "Flash the taskbar icon"; a fresh install has the
-- first three on and the flash off; each checkbox applies at once; Defaults resets them and the sound; Test shows a
-- sample
H.test("settings panel: the Watchlist section's text, sound and flash options, their defaults, Defaults and Test", function()
    local FM, boxes = Load(nil)
    local text, sound, flash = CheckOf(boxes, "watchText"), CheckOf(boxes, "watchSound"), CheckOf(boxes, "watchFlash")
    H.same({ CheckOf(boxes, "watchChat"):GetChecked(), text:GetChecked(), sound:GetChecked(), flash:GetChecked() },
        { true, true, true, false }, "chat line, text and sound on, flash off")
    H.same({ text.Text:GetText(), sound.Text:GetText(), flash.Text:GetText() },
        { "Text on the screen", "Sound", "Flash the taskbar icon" }, "their labels")
    H.eq(FM.GetSettings().watchSoundKit, "ALARM_CLOCK_WARNING_2", "the game clock's alarm by default")
    local list = boxes.dropdowns[5]
    H.eq(list.enabled, true, "the sound list enabled")
    sound:SetChecked(false)
    sound.scripts.OnClick(sound)
    H.eq(FM.GetSettings().watchSound, false, "Sound off")
    H.eq(list.enabled, false, "its list greyed at once")
    flash:SetChecked(true)
    flash.scripts.OnClick(flash)
    text:SetChecked(false)
    text.scripts.OnClick(text)
    H.same({ FM.GetSettings().watchFlash, FM.GetSettings().watchText }, { true, false }, "flash on, text off")
    FM.GetSettings().watchSoundKit = "RAID_WARNING"
    local defaults, test
    for _, b in ipairs(boxes.buttons) do
        if b.text == "Defaults" then defaults = b end
        if b.text == "Test" then test = b end
    end
    defaults.scripts.OnClick(defaults)
    local s = FM.GetSettings()
    H.same({ s.watchChat, s.watchText, s.watchSound, s.watchSoundKit, s.watchFlash },
        { true, true, true, "ALARM_CLOCK_WARNING_2", false }, "Defaults: chat line, text and sound on, the alarm, flash off")
    H.same({ text:GetChecked(), sound:GetChecked(), flash:GetChecked(), list.enabled }, { true, true, false, true }, "shown")
    local tested = 0
    FM.WatchTest = function() tested = tested + 1 end
    H.eq(test ~= nil, true, "a Test button")
    test.scripts.OnClick(test)
    H.eq(tested, 1, "Test shows a sample notification")
end)

H.test("settings panel: the page scrolls, its content on the scroll child of the canvas", function()
    local src = assert(io.open("addons/ForeverMarket/ui/SettingsPanel.lua", "r")):read("*a")
    H.eq(src:find('CreateFrame("ScrollFrame", "ForeverMarketSettingsScroll", page, "ScrollFrameTemplate")', 1, true) ~= nil, true,
        "Blizzard's scroll frame on the canvas")
    H.eq(src:find("scroll:SetScrollChild(panel)", 1, true) ~= nil, true, "the content is its scroll child")
    H.eq(src:find("RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)", 1, true) ~= nil, true,
        "Settings shows the canvas")
end)
