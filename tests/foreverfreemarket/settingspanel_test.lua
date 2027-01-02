-- ForeverFreeMarket ui/settings/: the settings page (FRV-255: tabs General, Marketplace, Picks, Learn and Upgrades (FRV-1341), Sniper, Watchlist,
-- Tabs since FRV-330, Tooltips since FRV-546 and About, in this order since FRV-587; groups in bordered boxes; short labels with the details in tooltips; sliders for
-- percentages and hours).
-- Rules:
--   * every setting of the page before FRV-255 is on one of the tabs with the same saved key and behavior (the list
--     below)
--   * FRV-601 (ui/SettingsDefaults.lua): Defaults asks on the page: "This tab (<name>)" or "All tabs", each with how many
--     settings differ, the box "Also what is set in the windows" (off), how many are shared by all characters, Reset and
--     Cancel. Every key of the page belongs to exactly one tab; the Enable switches are never reset; with the box the
--     Picks row, every tab's filters and the sniper's budget too. Settings' "Restore All Defaults" (OnDefault): all tabs,
--     nothing of the windows, no question. The chat line's [Undo] brings back every value a reset changed, where it was
--   * an amount is three boxes (gold, silver, copper) for one value in copper (FRV-86); the shares of C/24h, the buy or
--     craft rate (FRV-69) and the hours of the materials' reference price (FRV-196) are a slider and a box each, in
--     step; Enter or a lost focus applies (out of range clamped, an empty box among the three counts 0, nothing typed at
--     all keeps the saved value), a changed input of the plan plans nothing (FRV-673: it waits for the next plan), Esc shows the saved value
--   * FRV-559: Marketplace > Rows, Min. Craft profit and Min. Flip profit: "[x] [10] % of what one item costs", "[ ] [g]
--     [s] [c] per item", "When both are checked:" Min. higher / lower / sum of values; an input greyed while its box is
--     unchecked, the dropdown while not both are; no plan again (Craft's and Flip's lists only)
--   * FRV-558: Sniper > Price thresholds, one section each of Global, Picks, Craft, Learn, Flip and Items: "Use global
--     threshold settings" (all but Global) greys the rest of its section, Picks' "Use dynamic snipe thresholds" greys
--     its % and amount rows and dropdown; "[ ] Add [1] % to snipes" (one decimal), "[ ] Add [g] [s] [c] to snipes",
--     "When both are checked:" Add higher / lower / sum of values; greyed controls keep their values; no plan again
--   * FRV-560: Sniper > Purchases: "Enable offer sound" and "Enable purchase sound" (off), each with Sound, Sound channel
--     and Time between sounds for the same item, greyed while it is off; then "Confirm every purchase ..."
--   * the two logic dropdowns (FRV-126) save and plan nothing; the two window priorities (FRV-219) apply at once
--   * every box shows its value from its start (FRV-251); a dependent option is greyed while its parent is off; a part
--     that is off greys its controls (FRV-253); the Settings scope (FRV-254) offers All characters and This character
--   * the Watchlist tab: the chat line, the text, the sound with its list, the flash (FRV-145, FRV-147), the quiet time,
--     a new watch's min. units and change, Test, and "Check watched items while the sniper window is open" (FRV-151)
--   * the tab used last comes back (for the session); each tab scrolls on its own
--   * Tabs (FRV-330): one group per group of the marketplace's tab strip with a checkbox for the group and one per tab,
--     every one checked by default; a click shows or hides at once; the last tab on outside the Auction House group and
--     the group that holds the last ones are greyed and say why; the AH tabs say they show only while the AH is open;
--     Defaults turns every tab on again (a copy of the default, never the default's own table)
--   * FRV-506: Sniper > Max units: "Every sniped item needs max units" on, "After adding an item without a plan to the
--     sniper" with three choices, the Amount dialog selected, "Add it without max units" greyed with why while the
--     requirement is on and pickable once it is off (on again, the dialog is the choice shown); the footnote under it;
--     each switch and Defaults tell the sniper (FM.SnipeUnitsRuleChanged); the sniper off greys all three
--   * FRV-1171: General's "Share market data" shows and changes the account's answer, its tooltip is the dialog's text
--     and no Defaults changes it
-- How the page looks (nothing overlapping, nothing past the canvas) is the in-game test's job.

local H = require("harness")

-- Stub frames that keep what the page sets: edit boxes their text and focus, checkboxes their state, dropdowns their
-- menu, sliders their value (and run their callback on a change, as the client's OnValueChanged), buttons their text
local function Stubs(env)
    local create = env.CreateFrame
    local made = { frames = {}, boxes = {}, dropdowns = {}, checks = {}, buttons = {}, sliders = {}, tabs = {}, scrolls = {}, texts = {} }
    env.CreateFrame = function(kind, name, parent, template)
        local f = create(kind, name, parent, template)
        if kind == "Frame" then
            table.insert(made.frames, f)
            f.globalName = name
            function f:SetHeight(h) self.high = h end
            function f:HookScript(script, fn) self.scripts[script] = self.scripts[script] or fn end
        end
        if kind == nil then table.insert(made.texts, f) end -- a font string (CreateFontString makes one this way)
        f.Text = create() -- a check button's label
        if kind == "CheckButton" then
            f.globalName = name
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
        if name == "ForeverMarketSettingsTabRow" then
            function f:SetHorizontalScroll(x) self.x = x end
        elseif kind == "ScrollFrame" then
            table.insert(made.scrolls, f)
        end
        if kind == "DropdownButton" then
            function f:SetupMenu(generator) self.generator = generator end
            function f:SetWidth(w) self.wide = w end
            function f:SetMotionScriptsWhileDisabled(on) self.hoverDisabled = on end
            function f:SetEnabled(on) self.enabled = on and true or false end
            function f:HookScript(script, fn) self.scripts[script] = fn end -- its tooltip's scripts are hooked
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

-- withTable: the marketplace's files too (ui/table/*.lua and what it needs), for the Tabs tab
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Upgrades.lua", "ui/Layers.lua",
    "trade/Leveling.lua", "trade/LevelSpans.lua", "ui/LevelUp.lua", "ui/LevelTicks.lua", "ui/SettingsDefaults.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", "ui/Chart.lua", H.MARKET_TABLE, "ui/Database.lua", "ui/Filters.lua",
    "core/SlashCommands.lua" }

local function Load(saved, withTable, withTour, setup)
    local files = withTable and TABLE_FILES or { "core/Core.lua", "core/SlashCommands.lua", "ui/Layers.lua", "ui/Filters.lua",
        "ui/SettingsDefaults.lua", "trade/SnipePrice.lua", "trade/Leveling.lua", "trade/LevelSpans.lua", "ui/LevelUp.lua", "ui/LevelTicks.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua" }
    if withTour then
        files = { unpack(files) }
        files[#files + 1] = "core/Tour.lua"
        files[#files + 1] = "ui/TourCover.lua"
        files[#files + 1] = "ui/Tour.lua"
    end
    -- chat links reach every "SetItemRef" callback of EventRegistry; env.Click(link) clicks one
    local links = {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files, function(world)
        world.EventRegistry = { RegisterCallback = function(_, event, fn, owner)
            if event == "SetItemRef" then links[owner] = fn end
        end }
        function world.Click(link)
            for owner, fn in pairs(links) do fn(owner, link, "", "LeftButton") end
        end
    end)
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    if setup then setup(FM) end -- before the page is built
    local made = Stubs(env)
    made.FM = FM
    env.MinimalSliderWithSteppersMixin = { Event = { OnValueChanged = "OnValueChanged" } }
    env.Settings = {
        RegisterCanvasLayoutCategory = function() return {} end,
        RegisterAddOnCategory = function() end,
        RegisterCanvasLayoutSubcategory = function() return {} end,
    }
    for _, file in ipairs(H.FolderFiles("addons/ForeverFreeMarket", "ui/settings/")) do
        local chunk = assert(loadfile("addons/ForeverFreeMarket/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    local plans = 0
    FM.trade = {}
    FM.RequestPass = function() plans = plans + 1 end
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

local MARKET = { "tableMinCraftPct", "tableMinCraftAmount", "tableCircPct", "tableFirstPct", "tableTimePct", "tableMatRefHours" }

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

-- Defaults clicked, the question it opens; own given: answered, "This tab" (true) or "All tabs" (false), windows: with
-- the box ticked
local function Defaults(made, own, windows)
    ButtonOf(made, "Defaults").scripts.OnClick()
    local q = made.FM.SettingsQuestion()
    if own ~= nil then
        local choice = own and q.tabRadio or q.allRadio
        choice.scripts.OnClick(choice)
        if windows then
            q.windows:SetChecked(true)
            q.windows.scripts.OnClick(q.windows)
        end
        q.reset.scripts.OnClick()
    end
    return q
end

H.test("settings page: ten tabs, every setting of the page before FRV-255 on one of them with the same key", function()
    local FM, made = Load(nil)
    local names = {}
    for _, tab in ipairs(made.tabs) do names[#names + 1] = tab.text end
    H.same(names, { "General", "Marketplace", "Picks", "Learn", "Upgrades", "Sniper", "Watchlist", "Tabs", "Tooltips", "About" }, "the tabs")
    H.eq(#made.scrolls, 10, "each tab scrolls on its own")
    local keys = FM.SettingsPageKeys()
    -- every key the page had in 1.81 (FRV-145) to 1.84 (FRV-77), and the new one of FRV-151, and where it is now
    local PLACES = {
        marketEnabled = "General > Marketplace and sniper", sniperEnabled = "General > Marketplace and sniper",
        -- FRV-587: the groups say where a thing happens; FRV-595, FRV-596: the new switches
        autoDeepScan = "General > At the Auction House", rescanWhileOpen = "General > At the Auction House",
        undercutOnOpen = "General > At the Auction House", flipCheck = "General > At the Auction House", -- FRV-729
        ahButtons = "General > At the Auction House",
        openWithAH = "General > At the Auction House", closeWithAH = "General > At the Auction House",
        ahRightClick = "General > At the Auction House", -- FRV-1239
        ahOpensOn = "General > At the Auction House", tableSellBid = "Marketplace > Marketplace and Auction House", -- FRV-809, FRV-810
        tableSellCheck = "Marketplace > Marketplace and Auction House", -- FRV-1232
        recipeLine = "Marketplace > Marketplace and Auction House", ahKey = "Marketplace > Marketplace and Auction House", -- FRV-499, FRV-505
        clicks = "General > Keybinds", -- FRV-710
        feedAuctionator = "General > Integrations", chatSummary = "General > Chat", chatLogin = "General > Chat",
        timingChat = "General > Chat", -- FRV-637
        -- FRV-546: the two tooltip options moved with their keys, the row tooltips' new ones
        tooltip = "Tooltips > Other tooltips", tableShiftTips = "Tooltips > Other tooltips",
        rowTips = "Tooltips > Row tooltips", rowTipMaterialNotes = "Tooltips > Row tooltips",
        rowTipResultMore = "Tooltips > Row tooltips", rowTipHints = "Tooltips > Row tooltips", rowTipSections = "Tooltips",
        rowTipShiftFull = "Tooltips > Row tooltips", -- FRV-553
        disenchantTooltip = "Tooltips > Other tooltips", -- FRV-550
        disenchantMode = "Tooltips > Other tooltips", disenchantDrops = "Tooltips > Other tooltips", -- FRV-1299
        windowMarket = "General > Windows", windowSniper = "General > Windows",
        scaleMarket = "General > Windows", scaleSniper = "General > Windows", -- FRV-597
        dateFormat = "General > Display", tableSellLength = "Marketplace > Marketplace and Auction House", -- FRV-600, FRV-599
        tableNoOutliers = "Marketplace > Marketplace and Auction House",
        clickFindGear = "General > Keybinds", clickSnipeMaterials = "General > Keybinds", clickSnipeCraftable = "General > Keybinds", -- FRV-711, FRV-712
        tableMatRefHours = "Marketplace > Advanced", tableTimePct = "Marketplace > Advanced",
        tablePicksOverGold = "Picks > Budget", tableInvestLogic = "Picks > Budget", tableProfitLogic = "Picks > Budget",
        tableListedLogic = "Picks > Budget", -- FRV-1087
        tablePicksDynamic = "Picks > Plan size", tableCircPct = "Picks > Advanced", tableFirstPct = "Picks > Advanced",
        tablePicksHideDone = "Picks > Completed and hidden picks", tablePicksHideMinutes = "Picks > Completed and hidden picks", -- FRV-626, FRV-627
        snipeConfirmClick = "Sniper > Purchases", snipeChat = "Sniper > Purchases", snipeReopen = "Sniper > Sniper window",
        snipeRequireUnits = "Sniper > Max units", snipeNoPlan = "Sniper > Max units", -- FRV-506
        watchChat = "Watchlist > Notifications", watchText = "Watchlist > Notifications", watchSound = "Watchlist > Notifications",
        watchSoundKit = "Watchlist > Notifications", watchFlash = "Watchlist > Notifications",
        watchQuietMin = "Watchlist > Notifications",
        watchMinUnits = "Watchlist > New watches", watchChangePct = "Watchlist > New watches",
        watchLiveCheck = "Watchlist > Live checks",
        tableTabs = "Tabs", -- FRV-330
        tableTabSize = "Tabs > Tab buttons", tableTabFont = "Tabs > Tab buttons", -- FRV-332
        stockOtherChars = "Marketplace > Characters", -- FRV-11
        farmDropTables = "Marketplace > Farm", -- FRV-699
        levelUpMode = "Learn > Level up", levelUpVendorOnly = "Learn > Level up", -- FRV-1341
        levelUpMin = "Learn > Level up", levelUpUsual = "Learn > Level up", levelUpUsualLow = "Learn > Level up", -- FRV-1338
        levelUpOptions = "Learn > Level up", -- FRV-1339
        upgradeOnly = "Upgrades > What it lists", upgradeBIS = "Upgrades > What it lists",
        upgradeBCS = "Upgrades > What it lists", upgradeSets = "Upgrades > What it lists",
    }
    -- FRV-558 to FRV-560: Min. Craft and Flip profit (in place of tableMinProfit), the sniper's sounds (in place of
    -- snipeSound) and its price thresholds
    for key in pairs(FM.DEFAULTS) do
        if key:find("^tableMinCraft") or key:find("^tableMinFlip") then PLACES[key] = "Marketplace > Rows" end
        if key:find("^snipeOffer") or key:find("^snipePurchase") then PLACES[key] = "Sniper > Purchases" end
        if key:find("^snipeThr") then PLACES[key] = "Sniper > Price thresholds" end
        if key:find("^snipeVendor") and key ~= "snipeVendorList" then PLACES[key] = "Sniper > Vendor items" end -- FRV-1319
        if key:find("^tableAuto") then PLACES[key] = "General > Auto-refresh triggers" end -- FRV-721, with the checkbox in the window
    end
    PLACES.tableAutoFeed = nil -- not without the feed's AddOn (FRV-901)
    PLACES.tablePicksLock = "General > Auto-refresh triggers"
    for key, place in pairs(PLACES) do H.eq(keys[key], place, key) end
    for key in pairs(keys) do H.eq(PLACES[key] ~= nil, true, "no setting the list does not know: " .. key) end
    H.eq(FM.SettingsTab(), "General", "General first")
end)

H.test("settings page: Auto-refresh and its triggers: greyed while it is off, each saved on its own, nothing computed (FRV-721)", function()
    local FM, made, plans = Load(nil)
    local s = FM.GetSettings()
    local master = CheckOf(made, "tablePicksLock")
    H.eq(master:GetChecked(), true, "on by default (FRV-1080)")
    local function State()
        local out = {}
        for i, trigger in ipairs(FM.ShownAutoTriggers()) do
            local check = CheckOf(made, trigger.key)
            out[i] = (check:GetChecked() and "x" or "-") .. (check.enabled and "" or " grey")
        end
        return table.concat(out, ",")
    end
    local defaults = "x,-,-,x,-,-,-,-,x,-,x" -- without the feed's AddOn (FRV-1080)
    local greyed = defaults:gsub("[x-]", "%0 grey")
    H.eq(State(), defaults, "the defaults ticked, none greyed")
    local function Click(check, on)
        check:SetChecked(on)
        check.scripts.OnClick(check)
    end
    Click(master, false)
    H.eq(State(), greyed, "all greyed while it is off")
    Click(master, true)
    H.same({ s.tablePicksLock, FM.AutoRefresh() }, { false, true }, "ticked: Auto-refresh on")
    H.eq(State(), defaults, "the triggers can be ticked")
    for _, trigger in ipairs(FM.ShownAutoTriggers()) do
        local check = CheckOf(made, trigger.key)
        local was = s[trigger.key]
        Click(check, not was)
        H.eq(s[trigger.key], not was, trigger.label .. ": saved")
        for _, cause in ipairs(trigger.why) do H.eq(FM.AutoTrigger(cause), not was, trigger.label .. ": " .. cause) end
        Click(check, was)
    end
    Click(master, false)
    H.same({ s.tablePicksLock, FM.AutoTrigger("scan") }, { true, false }, "unticked: off, no trigger counts")
    H.eq(State(), greyed, "greyed again, its choice kept")
    H.eq(plans(), 0, "nothing computed by any of it")
end)

-- FRV-901: "Data feed import" is the maintainer's own feed's: listed only with its AddOn, the two columns without a gap
H.test("settings page: the trigger Data feed import is listed only while the feed's AddOn is installed (FRV-901)", function()
    local function Columns(installed)
        local FM, made = Load(nil, nil, nil, function(FM) FM.FeedInstalled = function() return installed end end)
        local out = {}
        for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
            local check = CheckOf(made, trigger.key)
            if check then out[#out + 1] = { trigger.id, check.point[4], check.point[5] } end
        end
        return out, FM
    end
    local without, FM = Columns(false)
    local with = Columns(true)
    H.same({ #without, #with }, { #FM.AUTO_TRIGGERS - 1, #FM.AUTO_TRIGGERS }, "one fewer without it")
    H.same({ without[1][1], without[2][1], with[2][1] }, { "scan", "mail", "feed" }, "the feed's second, or gone")
    for i, entry in ipairs(without) do
        H.same({ entry[2], entry[3] }, { with[i][2], with[i][3] }, entry[1] .. ": at the place " .. i)
    end
    H.eq(FM.GetSettings().tableAutoFeed, true, "the saved choice stays")
end)

H.test("settings page: the tab used last comes back", function()
    local FM, made = Load(nil)
    made.tabs[3].scripts.OnClick(made.tabs[3])
    H.eq(FM.SettingsTab(), "Picks", "Picks shown")
    H.same({ made.scrolls[1]:IsShown(), made.scrolls[3]:IsShown() }, { false, true }, "its scroll frame alone")
    FM.OpenSettings()
    H.eq(FM.SettingsTab(), "Picks", "opened again (the gear, /ffm options): still Picks")
end)

-- FRV-1341: the row of tabs, each 80 px wide, 3 px apart, on a page of a given width
H.test("settings page: the row of tabs scrolls where they do not fit: arrows, wheel, the chosen tab in view", function()
    local FM, made = Load(nil)
    local strip, page = FM.SettingsTabRow, FM.SettingsPage()
    for _, tab in ipairs(made.tabs) do function tab:GetWidth() return 80 end end
    local width = 2000
    function page:GetWidth() return width end
    local function State() return { strip.left:IsShown(), strip.right:IsShown(), strip.frame.x } end
    FM.SettingsShowTab(1)
    H.same(State(), { false, false, 0 }, "all fit: no arrows, not scrolled")
    strip.frame.scripts.OnMouseWheel(strip.frame, -1)
    H.eq(strip.frame.x, 0, "the wheel moves nothing")
    -- 10 tabs of 80 and 9 gaps of 3, 4 before and 9 after: 840 in 660 - 20 - 48
    width = 660
    FM.SettingsShowTab(1)
    local most = 840 - 592
    H.same({ State(), strip.left.enabled, strip.right.enabled }, { { true, true, 0 }, false, true }, "the left end")
    local function Visible(i)
        local left = 4 + (i - 1) * 83
        return left >= strip.frame.x and left + 80 <= strip.frame.x + 592
    end
    strip.right.scripts.OnClick(strip.right)
    H.eq(strip.frame.x, 4 + 83 - 16, "one tab on: the second first, the end of the one before it beside it")
    H.same({ strip.left.enabled, strip.right.enabled }, { true, true }, "both ways")
    strip.frame.scripts.OnMouseWheel(strip.frame, -1)
    H.eq(strip.frame.x, 4 + 2 * 83 - 16, "the wheel down: one more")
    strip.frame.scripts.OnMouseWheel(strip.frame, 1)
    H.eq(strip.frame.x, 4 + 83 - 16, "up: back")
    for _ = 1, 9 do strip.right.scripts.OnClick(strip.right) end
    H.same({ strip.frame.x, strip.left.enabled, strip.right.enabled }, { most, true, false }, "the right end")
    for _ = 1, 9 do strip.left.scripts.OnClick(strip.left) end
    H.same({ strip.frame.x, strip.left.enabled }, { 0, false }, "and back")
    for _, w in ipairs({ 660, 400, 250 }) do
        width = w
        for _, name in ipairs({ "About", "General", "Tooltips", "Upgrades", "Learn", "About" }) do
            FM.OpenSettings(name)
            local i
            for n, tab in ipairs(made.tabs) do if tab.text == name then i = n end end
            local left, room = 4 + (i - 1) * 83, w - 68
            H.same({ FM.SettingsTab(), left >= strip.frame.x, left + 80 <= strip.frame.x + room }, { name, true, true }, name .. " whole at " .. w)
        end
    end
    width = 660
    FM.OpenSettings("About")
    H.same({ Visible(10), Visible(1) }, { true, false }, "About in view, General scrolled out")
    width = 2000
    page.scripts.OnSizeChanged(page)
    H.same(State(), { false, false, 0 }, "a wider page: all of them again")
end)

H.test("settings page: Learn and Upgrades hold the same settings as the marketplace (FRV-1341)", function()
    local FM, made, plans = Load(nil)
    local s, asked = FM.GetSettings(), {}
    FM.TableFiltersChanged = function(tab) asked[#asked + 1] = tab end
    local function Box(key)
        for _, f in ipairs(made.checks) do if f.globalName == "ForeverMarketSettings_" .. key then return f end end
    end
    local function Click(key, on)
        local box = Box(key)
        box:SetChecked(on)
        box.scripts.OnClick(box)
    end
    local function State() return { Box("upgradeOnly"):GetChecked(), Box("upgradeBIS"):GetChecked(), Box("upgradeBCS"):GetChecked(), Box("upgradeSets"):GetChecked() } end
    H.same(State(), { true, true, false, true }, "the defaults")
    Click("upgradeBCS", true)
    H.same({ State(), s.upgradeBIS, s.upgradeBCS }, { { true, false, true, true }, false, true }, "BCS: BIS off")
    Click("upgradeBIS", true)
    H.same(State(), { true, true, false, true }, "BIS: BCS off")
    Click("upgradeOnly", false)
    Click("upgradeSets", false)
    H.same({ s.upgradeOnly, s.upgradeSets }, { false, false }, "saved")
    H.eq(table.concat(asked, " "), "upgrades upgrades upgrades upgrades", "the tab follows each")
    FM.UpgradesSetCheck("upgradeOnly", true) -- from the tab's row
    H.eq(Box("upgradeOnly"):GetChecked(), true, "the open page follows the window")
    -- Level up
    local radios = Radios(DropdownOf(made, "levelUpMode"))
    H.same({ #radios, radios[1].text, radios[2].IsSelected(radios[2].value) }, { 4, "Profitable", true }, "its four routes, Cheapest chosen")
    radios[4].SetSelected(radios[4].value)
    H.same({ s.levelUpMode, FM.LevelUpMode() }, { "fastest", "fastest" }, "the route")
    Click("levelUpVendorOnly", true)
    H.same({ s.levelUpVendorOnly, FM.LevelUpVendorOnly() }, { true, true }, "vendors only")
    Click("levelUpVendorOnly", false)
    H.eq(s.levelUpVendorOnly, nil, "off: nothing saved")
    H.eq(plans(), 0, "no plan")
    -- the marketplace off greys them
    FM.SetPartEnabled("market", false)
    FM.RefreshSettingsPanel()
    H.same({ Box("upgradeBIS").enabled, Box("levelUpVendorOnly").enabled, DropdownOf(made, "levelUpMode").enabled }, { false, false, false }, "greyed")
    FM.SetPartEnabled("market", true)
    -- Defaults of each
    s.levelUpMode, s.levelUpVendorOnly = "fastest", true
    FM.OpenSettings("Learn")
    FM.SettingsShowTab(4)
    Defaults(made, true)
    H.same({ s.levelUpMode, s.upgradeSets }, { "cheapest", false }, "Learn's alone")
    H.eq(FM.LevelUpVendorOnly(), false, "both of them")
    FM.SettingsShowTab(5)
    Defaults(made, true)
    H.same(State(), { true, true, false, true }, "Upgrades'")
end)

H.test("settings page: a new install shows 10% and 0g 0s 0c, 25%, 2%, 2% per second and 8 hours", function()
    local FM, made = Load(nil)
    H.eq(Shown(FM, MARKET), "10 0 0 0 25 2 2 8", "the defaults")
    local _, slider = InputOf(FM, "tableCircPct")
    H.same({ slider.value, slider.min, slider.max, slider.steps }, { 25, 1, 100, 99 }, "the slider: 1 to 100, a step per whole number")
    for i, box in ipairs(made.boxes) do H.eq(box.cursor == 0 or box.text == nil or box.text == "https://github.com/matejkadlec/forever-addons/issues", true, "box " .. i .. ": the cursor at its start") end
end)

H.test("settings page: values of the old dropdowns load into the inputs", function()
    local FM = Load({ settings = { tableMinProfit = 2000, tableCircPct = 33, tableFirstPct = 10 } })
    H.eq(Shown(FM, MARKET), "10 0 0 0 33 10 2 8", "33%, 10%, the new rate's and hours' defaults; the retired 20s gone (FRV-559)")
    local _, slider = InputOf(FM, "tableCircPct")
    H.eq(slider.value, 33, "the slider shows it too")
end)

H.test("settings page: gold, silver and copper are one value, an empty box counts 0; Craft's minimum plans nothing", function()
    local FM, _, plans = Load(nil)
    local refreshed = 0
    FM.RefreshTable = function() refreshed = refreshed + 1 end
    local boxes = InputOf(FM, "tableMinCraftAmount")
    boxes[1].focus = true
    boxes[1]:SetText("1")
    boxes[2]:SetText("")
    Type(boxes[3], "5")
    H.eq(FM.GetSettings().tableMinCraftAmount, 10005, "1g 0s 5c")
    H.eq(Shown(FM, MARKET), "10 1 0 5 25 2 2 8", "shown again split")
    H.same({ plans(), refreshed }, { 0, 1 }, "no plan again (FRV-559: Craft's list only), the table follows")
    Type(boxes[3], "5")
    H.eq(refreshed, 1, "the same value changes nothing")
    for _, box in ipairs({ boxes[1], boxes[2] }) do box:SetText("") end
    Type(boxes[3], "")
    H.eq(FM.GetSettings().tableMinCraftAmount, 10005, "nothing typed keeps the saved value")
    Type(boxes[1], "0")
    boxes[3]:SetText("0")
    Type(boxes[3], "0")
    H.eq(FM.GetSettings().tableMinCraftAmount, 0, "0g 0s 0c may be saved")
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
    H.eq(plans(), 0, "no change plans (FRV-673)")
    -- the slider moved by the player: the box follows, the value is saved (once it rests: at once without a timer)
    slider:SetValue(40)
    H.same({ FM.GetSettings().tableCircPct, box[1]:GetText() }, { 40, "40" }, "the slider sets the value and the box")
    H.eq(plans(), 0, "nothing planned")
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
    H.eq(plans(), 0, "no change plans (FRV-673)")
end)

H.test("settings page: Esc shows the saved value again and saves nothing", function()
    local FM, _, plans = Load(nil)
    local share = InputOf(FM, "tableCircPct")
    Type(share[1], "40", "OnEscapePressed")
    H.eq(FM.GetSettings().tableCircPct, 25, "still 25%")
    H.eq(share[1]:GetText(), "25", "25 shown again")
    local money = InputOf(FM, "tableMinFlipAmount")
    Type(money[2], "50", "OnEscapePressed")
    H.eq(FM.GetSettings().tableMinFlipAmount, 0, "still 0")
    H.eq(plans(), 0, "nothing planned")
end)

H.test("settings page: the two logic dropdowns save their choice and plan nothing", function()
    local FM, made, plans = Load(nil)
    local invest, profit = Radios(DropdownOf(made, "tableInvestLogic")), Radios(DropdownOf(made, "tableProfitLogic"))
    H.same({ invest[1].text, invest[2].text }, { "The larger budget", "The smaller budget" }, "Invest's choices")
    H.same({ profit[1].text, profit[2].text }, { "One is enough", "Both are needed" }, "Profit's choices")
    H.same({ invest[1].IsSelected(invest[1].value), invest[2].IsSelected(invest[2].value) }, { false, true }, "Invest: Both by default")
    H.same({ profit[1].IsSelected(profit[1].value), profit[2].IsSelected(profit[2].value) }, { true, false }, "Profit: Either by default")
    profit[2].SetSelected(profit[2].value)
    H.eq(FM.GetSettings().tableProfitLogic, "both", "saved")
    H.eq(plans(), 0, "the picks stay until the next plan (FRV-673)")
    profit[2].SetSelected(profit[2].value)
    H.eq(plans(), 0, "the same choice again changes nothing")
end)

-- FRV-1087: how the thresholds of "Exclude already listed items" combine, under Invest and Profit
H.test("settings page: Exclude already listed items: all thresholds or at least one, the Picks tab without a scroll bar", function()
    local FM, made, plans = Load(nil)
    local drawn = 0
    FM.RefreshTable = function() drawn = drawn + 1 end
    local dd = DropdownOf(made, "tableListedLogic")
    local choices = Radios(dd)
    H.same({ choices[1].text, choices[2].text }, { "All must apply", "At least one must apply" }, "its choices")
    H.same({ choices[1].IsSelected(choices[1].value), choices[2].IsSelected(choices[2].value) }, { true, false }, "all by default")
    choices[2].SetSelected(choices[2].value)
    H.same({ FM.GetSettings().tableListedLogic, drawn, plans() }, { "any", 1, 0 }, "saved, drawn again (an open dialog follows), nothing planned")
    Defaults(made, false)
    H.eq(FM.GetSettings().tableListedLogic, "all", "the page's Defaults")
    for _, key in ipairs({ "tableInvestLogic", "tableProfitLogic", "tableListedLogic" }) do
        H.eq(DropdownOf(made, key).wide, 200, key .. ": wide enough for its longest choice")
    end
    -- the page is 601 px high (Blizzard_SettingsPanel.xml: 724 less 76, 46 and 1), a tab's scroll frame ends 92 and 4 inside
    for i, tab in ipairs(made.tabs) do
        if tab.text == "Picks" then
            local content
            for _, f in ipairs(made.frames) do
                if f.globalName == "ForeverMarketSettingsContent" .. i then content = f end
            end
            H.eq(content.high <= 505, true, "Picks needs " .. tostring(content.high) .. " of 505 px")
            return
        end
    end
    error("no Picks tab")
end)

H.test("settings page: the two window priority dropdowns save their choice and apply it at once", function()
    local FM, made, plans = Load(nil)
    local applied = 0
    FM.LayersApply = function() applied = applied + 1 end
    local market, sniper = Radios(DropdownOf(made, "windowMarket")), Radios(DropdownOf(made, "windowSniper"))
    H.same({ market[1].text, market[2].text, market[3].text }, { "Standard", "Above the game's windows", "Above all windows" }, "the choices")
    market[2].SetSelected(market[2].value)
    sniper[3].SetSelected(sniper[3].value)
    H.same({ FM.GetSettings().windowMarket, FM.GetSettings().windowSniper, applied, plans() }, { "vanilla", "anything", 2, 0 },
        "saved, applied at once, no plan")
end)

H.test("settings page: the windows' scale boxes, Reset window positions, Date format, Selling tab length (FRV-597 to FRV-600)", function()
    local FM, made, plans = Load(nil)
    local applied, resets = 0, 0
    FM.LayersApply = function() applied = applied + 1 end
    FM.WindowPlacesReset = function() resets = resets + 1 end
    H.eq(Shown(FM, { "scaleMarket", "scaleSniper" }), "100 100", "100% each")
    Type(InputOf(FM, "scaleMarket")[1], "200")
    Type(InputOf(FM, "scaleSniper")[1], "5")
    H.same({ FM.GetSettings().scaleMarket, FM.GetSettings().scaleSniper, applied, plans() }, { 130, 70, 2, 0 },
        "clamped to 70 to 130, applied at once, no plan")
    ButtonOf(made, "Reset window positions").scripts.OnClick()
    H.eq(resets, 1, "the button")
    local function Texts(key)
        local texts = {}
        for i, r in ipairs(Radios(DropdownOf(made, key))) do texts[i] = r.text end
        return texts
    end
    H.same(Texts("dateFormat"), { "Automatic", "MM/DD/YYYY", "DD.MM.YYYY", "YYYY-MM-DD" }, "the dates")
    H.same(Texts("tableSellLength"), { "Automatic", "2 hours", "8 hours", "24 hours" }, "the lengths")
    local length = Radios(DropdownOf(made, "tableSellLength"))
    length[2].SetSelected(length[2].value)
    H.same({ FM.GetSettings().tableSellLength, plans() }, { "2", 0 }, "saved, no plan")
end)

H.test("settings page: Sniper > Budget opens the sniper window (FRV-597)", function()
    local FM, made = Load(nil)
    local opened = 0
    FM.ShowSnipe = function() opened = opened + 1 end
    ButtonOf(made, "Open sniper").scripts.OnClick()
    H.eq(opened, 1, "opened")
end)

H.test("settings page: Allow a budget over your gold turned off brings 300% back to 100; the number of picks", function()
    local FM, made, plans = Load({ settings = { tablePicksOverGold = true, tableInvestPct = 300 } })
    FM.PicksPctMax = function(s) return s.tablePicksOverGold == true and 999 or 100 end -- trade/picks/'s rule
    local option = CheckOf(made, "tablePicksOverGold")
    option.checked = false
    option.scripts.OnClick(option)
    H.same({ FM.GetSettings().tablePicksOverGold, FM.GetSettings().tableInvestPct, plans() }, { false, 100, 0 }, "off: 300% is 100%, nothing planned")
    local dynamic = CheckOf(made, "tablePicksDynamic")
    H.same({ dynamic.checked, dynamic.replan }, { true, true }, "Let the plan choose the number of picks: on by default, an input of the plan")
    dynamic.checked = false
    dynamic.scripts.OnClick(dynamic)
    H.same({ FM.GetSettings().tablePicksDynamic, plans() }, { false, 0 }, "off: saved, nothing planned")
end)

-- FRV-587: the thresholds of "Exclude already listed items" are ticked in the Picks tab's Filters dialog alone
-- (filters_test.lua): the page has no checkbox for them and its Defaults leaves them
H.test("settings page: no Thresholds group, Defaults leaves the thresholds of the Picks filters", function()
    local FM, made = Load(nil)
    local s = FM.GetSettings()
    for _, key in ipairs({ "tableListedCountOn", "tableListedValueOn", "tableListedShare8On", "tableListedShare24On" }) do
        H.same({ CheckOf(made, key), FM.SettingsPageKeys()[key] }, {}, key .. " is not on the page")
        s[key] = not FM.DEFAULTS[key]
    end
    Defaults(made, false)
    H.same({ s.tableListedCountOn, s.tableListedValueOn, s.tableListedShare8On, s.tableListedShare24On },
        { false, true, false, true }, "as they were")
end)

-- FRV-587, FRV-595, FRV-596: General's checkboxes in their order, the new switches with their defaults; a child is
-- indented and greyed while its parent is off and keeps its value; none plans the picks again
H.test("settings page: General's switches in their order, with their defaults and parents", function()
    local FM, made, plans = Load(nil)
    local order = {}
    for _, f in ipairs(made.checks) do
        local key = f.settingKey or f.part
        local place = f.part and "General > Marketplace and sniper" or FM.SettingsPageKeys()[key]
        if place and place:find("^General") then order[#order + 1] = key .. (f.checked and "" or " off") end
    end
    H.same(order, { "market", "sniper", "autoDeepScan", "rescanWhileOpen", "undercutOnOpen", "flipCheck", "ahButtons",
        "openWithAH off", "closeWithAH off", "tablePicksLock", "tableAutoScan", "tableAutoMail off",
        "tableAutoLogin off", "tableAutoInputs", "tableAutoBuy off", "tableAutoCraft off", "tableAutoAuctions off",
        "tableAutoStock off", "tableAutoRecipes", "tableAutoCharacter off", "tableAutoLate", "clickFindGear", "clickSnipeMaterials", "clickSnipeCraftable", "chatSummary", "chatLogin", "timingChat off",
        "feedAuctionator" }, "top to bottom")
    local open, close = CheckOf(made, "openWithAH"), CheckOf(made, "closeWithAH")
    H.same({ close.point[4], close.enabled }, { 10 + 20, false }, "Close it with the AH: indented, greyed while its parent is off")
    open.checked = true
    open.scripts.OnClick(open)
    H.eq(close.enabled, true, "on with its parent")
    close.checked = true
    close.scripts.OnClick(close)
    open.checked = false
    open.scripts.OnClick(open)
    H.same({ close.enabled, close.checked, FM.GetSettings().closeWithAH }, { false, true, true }, "greyed again, its value kept")
    H.same({ CheckOf(made, "snipeChat").checked, CheckOf(made, "snipeReopen").checked }, { true, true }, "Sniper's two, on")
    H.eq(plans(), 0, "none is an input of the plan")
end)

-- FRV-1171: "Share market data" is the answer to the dialog's question, no setting: it shows and gives it, with the
-- dialog's text as its tooltip, and no Defaults changes it
H.test("settings page: Share market data shows and changes the account's answer, Defaults leave it alone", function()
    local FM, made, plans, env = Load(nil, false, false, function(FM)
        FM.SHARE_TERMS = 1
        FM.ShareAnswer = function() return FM.db.shareAnswer and FM.db.shareAnswer.answer end
        FM.SetShareAnswer = function(yes) FM.db.shareAnswer = { answer = yes and "yes" or "no", terms = 1 } end
    end)
    local box
    for _, f in ipairs(made.checks) do
        if f.answer and f.globalName == "ForeverMarketSettings_share" then
            H.eq(box, nil, "one such checkbox")
            box = f
        end
    end
    H.same({ box.Text:GetText(), box.checked }, { "Share market data", false }, "off while there is no answer")
    local tip = {}
    env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
        AddLine = function(_, text) tip[#tip + 1] = text end }
    env.GameTooltip_SetTitle = function(_, text) tip[#tip + 1] = text end
    box.scripts.OnEnter(box)
    H.eq(table.concat(tip, "\n"):find(FM.ShareAskText(), 1, true) ~= nil, true, "the dialog's text is its tooltip")
    box.checked = true
    box.scripts.OnClick(box)
    H.same({ FM.db.shareAnswer.answer, box.checked }, { "yes", true }, "ticked: yes")
    Defaults(made, false)
    FM.SettingsPage().OnDefault()
    H.same({ FM.db.shareAnswer.answer, box.checked }, { "yes", true }, "Defaults and the game's own leave it")
    box.checked = false
    box.scripts.OnClick(box)
    H.same({ FM.db.shareAnswer.answer, box.checked }, { "no", false }, "unticked: no")
    FM.db.shareAnswer = { answer = "yes", terms = 1 }
    FM.RefreshSettingsPanel()
    H.eq(box.checked, true, "answered in the dialog: the open page follows")
    H.eq(plans(), 0, "no input of the plan")
end)

-- FRV-637: "Chat line after each computing" is /ffm perf on and off; Defaults switches it off
H.test("settings page: the chat line after each computing is the one of /ffm perf on", function()
    local FM, made, plans, env = Load(nil)
    FM.RegisterSlashCommands()
    local slash, box = env.SlashCmdList.FOREVERFREEMARKET, CheckOf(made, "timingChat")
    slash("perf on")
    H.same({ box.checked, FM.GetSettings().timingChat }, { true, true }, "/ffm perf on: ticked at once")
    slash("perf off")
    H.same({ box.checked, FM.GetSettings().timingChat }, { false, false }, "/ffm perf off: unticked")
    box.checked = true
    box.scripts.OnClick(box)
    H.eq(FM.GetSettings().timingChat, true, "ticked: on")
    H.eq(plans(), 0, "no input of the plan")
    Defaults(made, false)
    H.same({ box.checked, FM.GetSettings().timingChat }, { false, false }, "Defaults: off")
end)

-- FRV-587: the key that opens each window beside its switch, as it is bound now
H.test("settings page: the keys beside the two parts' switches", function()
    local FM, made, _, env = Load(nil)
    local keys = {}
    env.GetBindingKey = function(action) return keys[action] end
    env.GetBindingText = function(key) return key end
    local function KeyTexts()
        local list = {}
        for _, f in ipairs(made.texts) do
            local text = tostring(f.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if (text:find("^key: ") or text == "no key") then list[#list + 1] = text end
        end
        return list
    end
    keys.FOREVERMARKET_TABLE = "U"
    FM.RefreshSettingsPanel()
    H.same(KeyTexts(), { "key: U", "no key" }, "the marketplace's key, the sniper has none")
    keys.FOREVERMARKET_SNIPE = "SHIFT-Y"
    FM.RefreshSettingsPanel()
    H.same(KeyTexts(), { "key: U", "key: SHIFT-Y" }, "bound: shown at the next refresh")
end)

-- FRV-596: the "FFM:" buttons come and go at once with their switch, also by Defaults
H.test("settings page: Show the FFM: buttons tells the Auction House's window at once", function()
    local FM, made = Load(nil)
    local told = 0
    FM.UpdateAHButton = function() told = told + 1 end
    local buttons = CheckOf(made, "ahButtons")
    buttons.checked = false
    buttons.scripts.OnClick(buttons)
    H.same({ FM.GetSettings().ahButtons, told }, { false, 1 }, "off: saved, the buttons follow")
    Defaults(made, false)
    H.eq(FM.GetSettings().ahButtons, true, "Defaults: on again")
    H.eq(told > 1, true, "and shown")
end)

H.test("settings page: short labels, the explanations in the tooltips", function()
    local _, made = Load(nil)
    H.eq(CheckOf(made, "feedAuctionator").Text:GetText(), "Feed Auctionator from Forever Free Market", "Auctionator's label (FRV-251)")
    H.eq(CheckOf(made, "tooltip").Text:GetText(), "Show Forever Free Market's lines on item tooltips", "the tooltips' label (FRV-251)")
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
    local money, share = InputOf(FM, "tableMinCraftPct"), select(2, InputOf(FM, "tableCircPct"))
    H.same({ money[1].enabled, share.enabled }, { false, false }, "its inputs and sliders greyed")
    local _, hours = InputOf(FM, "tableMatRefHours")
    H.eq(hours.enabled ~= false, true, "the material sliders, which the item tooltips use too, not")
    H.same({ DropdownOf(made, "windowMarket").enabled, DropdownOf(made, "tableInvestLogic").enabled }, { false, false }, "its dropdowns")
    H.same({ CheckOf(made, "snipeOfferSound").enabled, DropdownOf(made, "windowSniper").enabled }, { true, true }, "the sniper's stay")
    H.eq(CheckOf(made, "autoDeepScan").enabled, nil, "the scans are no part's")
    sniper.checked = false
    sniper.scripts.OnClick(sniper)
    H.same({ CheckOf(made, "snipeConfirmClick").enabled, DropdownOf(made, "windowSniper").enabled,
        CheckOf(made, "snipeThrGlobalPctOn").enabled, InputOf(FM, "snipeThrGlobalPct")[1].enabled },
        { false, false, false, false }, "the sniper off greys its own, its price thresholds too")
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
    local saved = { settings = { tableMinCraftPct = 50, tableMinFlipAmountOn = true, snipeThrPicksDynamic = false,
        snipeThrFlipGlobal = false, snipeThrGlobalPct = 2.5, snipeOfferSound = true, snipePurchaseChannel = "Music",
        snipeOfferSoundKit = "RAID_WARNING", snipePurchaseGap = 9, tableCircPct = 40, tableMatRefHours = 3, tableInvestLogic = "either",
        windowMarket = "anything", tableNoOutliers = false, autoDeepScan = false, watchQuietMin = 5, watchSoundKit = "RAID_WARNING",
        watchLiveCheck = false, clickFindGear = false, sniperEnabled = false, tablePicksOverGold = true, tableInvestPct = 300 } }
    local FM, made, plans = Load(saved)
    FM.PicksPctMax = function(s) return s.tablePicksOverGold == true and 999 or 100 end
    Defaults(made, false)
    local s = FM.GetSettings()
    for key in pairs(FM.SettingsPageKeys()) do
        if key == "sniperEnabled" then
            H.eq(s[key], false, "the sniper stays off (FRV-601)")
        elseif type(FM.DEFAULTS[key]) == "table" then
            H.same(s[key], FM.DEFAULTS[key], key .. " back to its default")
        else
            H.eq(s[key], FM.DEFAULTS[key], key .. " back to its default")
        end
    end
    H.same({ FM.PartEnabled("sniper"), s.tableInvestPct }, { false, 100 }, "the sniper still off, the Picks % back within 100")
    H.eq(Shown(FM, MARKET), "10 0 0 0 25 2 2 8", "shown")
    H.eq(plans(), 0, "nothing planned (FRV-673)")
    s.tableCircPct = 70
    FM.SettingsPage().OnDefault()
    H.eq(s.tableCircPct, 25, "Settings' Restore All Defaults does the same")
    H.eq(FM.SettingsPage().OnRefresh ~= nil, true, "and Settings can refresh the page")
end)

-- FRV-161, FRV-1283: "Begin tutorial" next to "Open help"; "Start over" and "Continue tutorial" for one not finished
H.test("settings page: the About tab's tutorial buttons begin, start over and continue, their labels follow", function()
    local FM, made = Load({ settings = {} }, false, true)
    local SP = FM.SettingsParts
    local start, go = SP.tourButton, SP.tourGo
    local function Now() return { start.text, go:IsShown(), go:IsShown() and go.enabled or false, SP.tourNote.text } end
    H.eq(ButtonOf(made, "Begin tutorial"), start, "the button")
    H.same(Now(), { "Begin tutorial", false, false, "" }, "never begun")
    start.scripts.OnClick(start)
    H.same({ FM.Tour().state, FM.Tour().step, Now() }, { "active", "go-to-ah", { "Start over", true, true, "" } }, "begun")
    FM.RefreshSettingsPanel()
    H.same(Now(), { "Start over", true, true, "" }, "a refresh keeps them")
    FM.Tour().step = "first-scan"
    FM.TourCommand("stop")
    H.same(Now(), { "Start over", true, true, "" }, "closed")
    go.scripts.OnClick(go)
    H.same({ FM.Tour().state, FM.Tour().step, Now() },
        { "active", "first-scan", { "Start over", true, true, "Open the Auction House to go on." } }, "continued, what is missing")
    start.scripts.OnClick(start)
    H.same({ FM.Tour().step, Now() }, { "go-to-ah", { "Start over", true, true, "" } }, "Start over")
    FM.Tour().step = "done"
    FM.TourNext(FM.Tour(), {})
    FM.RefreshSettingsPanel()
    H.same(Now(), { "Begin tutorial", false, false, "" }, "finished")
    -- the page's tooltips count as ours: they close while the tour covers a window (FRV-1169, tourcover_test.lua)
    local ours = false
    for _, frame in ipairs(made.frames) do ours = ours or FM.LayerOurs(frame) end
    H.eq(ours, true, "the page is known as a part of ours")
end)

-- FRV-879: the saved file is read only for a tab that is seen
H.test("settings page: the saved data's size is measured once About is seen, on no other tab and not while the page is closed", function()
    local FM = Load()
    local asked, open, answer = 0, false, nil
    FM.SavedSizeTexts = function() return "5 of the 10 values" end
    FM.SavedRoomText = function() return "Room" end
    FM.SavedBytesText = function(size) return "about " .. size end
    FM.SavedBytes = function(onDone) asked, answer = asked + 1, onDone end
    local page = FM.SettingsPage()
    page.IsVisible = function() return open end
    FM.SettingsShowTab(10)
    FM.RefreshSettingsPanel()
    H.eq(asked, 0, "About, the page closed")
    FM.SettingsShowTab(1)
    open = true
    FM.RefreshSettingsPanel()
    H.eq(asked, 0, "another tab")
    FM.SettingsShowTab(10)
    H.eq(asked, 1, "About opened")
    answer("36 MB")
    H.eq(FM.SettingsParts.sizeText:GetText(), "5 of the 10 values\nSize: about 36 MB.\nRoom.", "and its line")
end)

-- FRV-881: a row per realm and faction saved, its delete button asks first (what goes: otherrealms_test.lua)
H.test("settings page: About lists each realm with its size and a delete button that asks first", function()
    local list = { { key = "A-Horde", label = "A-Horde", here = true, holds = true }, { key = "B-Horde", label = "B-Horde", holds = true },
        { key = "C-Horde", label = "C-Horde", holds = false } }
    local deleted, answer = {}, true
    local FM = Load(nil, false, false, function(FM)
        FM.SavedRealms = function() return list end
        FM.SavedRealmText = function(realm, size) return realm.key .. " " .. tostring(size) end
        FM.DeleteRealmData = function(key) deleted[#deleted + 1] = key; return answer end
        FM.SavedSizeTexts = function() return "5 of the 10 values" end
        FM.SavedRoomText = function() return "Room" end
        FM.SavedBytesText = function(size) return "about " .. size end
        FM.SavedBytes = function(onDone) onDone("36 MB") end
    end)
    FM.SettingsPage().IsVisible = function() return true end
    FM.SettingsShowTab(10)
    local _, rows = FM.RealmQuestion()
    H.eq(#rows, 4, "a row each and one for a neutral Auction House read later")
    local function Shown()
        local out = {}
        for i, row in ipairs(rows) do
            out[i] = (row.label.text or "") .. "|" .. (row.info.text or "") .. "|" .. (not row.realm and "-" or row.button.enabled and "on" or "off")
        end
        return out
    end
    H.same(Shown(), { "A-Horde|A-Horde 36 MB|on", "B-Horde|B-Horde 36 MB|on", "C-Horde|C-Horde 36 MB|off", "||-" }, "the rows")
    -- two more realms than rows were made for: the last row says so
    list[4], list[5] = { key = "D", label = "D", holds = true }, { key = "E", label = "E", holds = true }
    FM.RefreshSettingsPanel()
    H.eq(Shown()[4], "2 more, listed after the next /reload||-", "the last row")
    list[4], list[5] = nil, nil
    -- the question: Cancel keeps, Delete takes the one asked about
    rows[2].button.scripts.OnClick(rows[2].button)
    local ask = FM.RealmQuestion()
    H.eq(ask:IsShown(), true, "asked")
    H.eq(ask.text.text:find("B-Horde", 1, true) ~= nil and ask.text.text:find("your own logs", 1, true) ~= nil
        and ask.text.text:find("There is no undo", 1, true) ~= nil, true, "which one, what goes and that it stays gone: " .. ask.text.text)
    H.same(deleted, {}, "nothing yet")
    ask.cancel.scripts.OnClick(ask.cancel)
    H.same({ ask:IsShown(), #deleted }, { false, 0 }, "cancelled")
    rows[2].button.scripts.OnClick(rows[2].button)
    list[2].holds = false
    ask.delete.scripts.OnClick(ask.delete)
    H.same(deleted, { "B-Horde" }, "deleted")
    H.same({ ask:IsShown(), Shown()[2] }, { false, "B-Horde|B-Horde 36 MB|off" }, "its row follows")
end)

H.test("settings page: the About tab lists the version, the commands of /ffm help and where to report", function()
    local FM, made = Load(nil)
    H.eq(#FM.HELP_LINES, 30, "the commands of /ffm help")
    local box
    for _, b in ipairs(made.boxes) do
        if b.text == "https://github.com/matejkadlec/forever-addons/issues" then box = b end
    end
    H.eq(box ~= nil, true, "the issues link to copy")
end)

-- The Tabs tab (FRV-330): the checkbox of a tab, or of a group (group true)
local function TabCheckOf(made, id, group)
    for _, f in ipairs(made.checks) do
        if (group and f.groupId == id) or (not group and f.tabId == id) then return f end
    end
    return nil
end

-- A checkbox's tooltip, its lines joined
local function TipOf(env, checkbox)
    local lines = {}
    env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
        AddLine = function(_, text) lines[#lines + 1] = text end }
    checkbox.scripts.OnEnter(checkbox)
    return table.concat(lines, " | ")
end

-- A click on a checkbox as the client makes it: its state flips, then OnClick
local function Click(checkbox, on)
    checkbox:SetChecked(on)
    checkbox.scripts.OnClick(checkbox)
end

H.test("settings page: Tabs has a group per group of the marketplace's tabs, a checkbox for it and per tab, all on", function()
    local FM, made, _, env = Load(nil, true)
    local ids = {}
    for _, f in ipairs(made.checks) do
        if f.groupId then ids[#ids + 1] = "[" .. f.groupId .. "]" elseif f.tabId then ids[#ids + 1] = f.tabId end
    end
    H.eq(table.concat(ids, " "), "[market] picks latest flips [ah] buy sell auctions [character] learn farm upgrades [overview] perf database",
        "the groups in their order, each with its tabs")
    for _, f in ipairs(made.checks) do
        if f.groupId or f.tabId then
            H.same({ f.checked, f.enabled }, { true, true }, (f.groupId or f.tabId) .. ": checked and clickable by default")
        end
    end
    H.eq(TipOf(env, TabCheckOf(made, "sell")):find("A tab of the Auction House window.", 1, true) ~= nil, true,
        "Selling's tooltip: where it is")
    H.eq(TipOf(env, TabCheckOf(made, "auctions")):find("A tab of the Auction House window.", 1, true) ~= nil, true,
        "Auctions' too")
    H.eq(TipOf(env, TabCheckOf(made, "ah", true)):find("They are tabs of the Auction House window.", 1, true) ~= nil, true,
        "and their group's")
    H.eq(TipOf(env, TabCheckOf(made, "learn")):find("Auction House window", 1, true), nil, "no other tab's")
    H.eq(TipOf(env, TabCheckOf(made, "market", true)), "All Market tabs | Shows or hides every tab of the Market group: Picks, Craft, Flip.",
        "a group's tooltip names its tabs")
end)

H.test("settings page: Tabs, a click hides or shows a tab at once, a group's checkbox all of its tabs", function()
    local FM, made = Load(nil, true)
    local refreshed = 0
    FM.RefreshTable = function() refreshed = refreshed + 1 end
    Click(TabCheckOf(made, "flips"), false)
    H.same({ FM.TableTabChecked("flips"), FM.GetSettings().tableTabs.flips, refreshed }, { false, false, 1 },
        "Flip off, saved, the marketplace follows")
    H.same({ TabCheckOf(made, "flips").checked, TabCheckOf(made, "market", true).checked }, { false, false },
        "its checkbox and its group's unchecked")
    Click(TabCheckOf(made, "market", true), true)
    H.same({ FM.TableTabChecked("flips"), TabCheckOf(made, "flips").checked, FM.GetSettings().tableTabs.flips },
        { true, true, nil }, "the group's checkbox turns it on again")
    Click(TabCheckOf(made, "character", true), false)
    for _, id in ipairs({ "learn", "farm", "upgrades" }) do
        H.same({ FM.TableTabChecked(id), TabCheckOf(made, id).checked }, { false, false }, id .. " off with its group")
    end
    H.eq(FM.TableTabChecked("picks"), true, "the other groups stay")
end)

H.test("settings page: Tabs, the last tab on outside the Auction House group and its group are greyed and say why", function()
    local FM, made, _, env = Load(nil, true)
    Click(TabCheckOf(made, "market", true), false)
    Click(TabCheckOf(made, "character", true), false)
    local overview = TabCheckOf(made, "overview", true)
    H.same({ overview.checked, overview.enabled }, { true, false }, "Overview holds the last tabs on: greyed")
    H.eq(TipOf(env, overview):find("the last ones on are in this group", 1, true) ~= nil, true, "its tooltip says why")
    Click(overview, false) -- a click anyway (the client sends none to a disabled checkbox)
    H.same({ FM.TableTabChecked("perf"), FM.TableTabChecked("database"), overview.checked }, { true, true, true }, "both stay on")
    Click(TabCheckOf(made, "perf"), false)
    local items = TabCheckOf(made, "database")
    H.same({ items.checked, items.enabled, overview.checked, overview.enabled }, { true, false, false, true },
        "Items, the last one on, greyed; its group unchecked and clickable (it turns Profit on)")
    H.eq(TipOf(env, items):find("this is the last one", 1, true) ~= nil, true, "Items' tooltip says why")
    Click(items, false)
    H.same({ FM.TableTabChecked("database"), items.checked }, { true, true }, "it stays on")
    H.same({ TabCheckOf(made, "sell").enabled, TabCheckOf(made, "ah", true).enabled }, { true, true },
        "the AH tabs stay clickable: they never count as the last one")
    Click(TabCheckOf(made, "ah", true), false)
    H.same({ FM.TableTabChecked("sell"), FM.TableTabChecked("auctions"), items.enabled }, { false, false, false },
        "the AH tabs off too: Items still stays")
    Click(TabCheckOf(made, "learn"), true)
    H.same({ items.enabled, TipOf(env, items):find("last one", 1, true) }, { true, nil }, "another tab on: Items may go, no note")
end)

H.test("settings page: Tabs, Defaults turns every tab on again with a table of its own", function()
    local FM, made = Load(nil, true)
    Click(TabCheckOf(made, "farm"), false)
    Click(TabCheckOf(made, "ah", true), false)
    Defaults(made, false)
    for _, id in ipairs({ "farm", "sell", "auctions" }) do
        H.same({ FM.TableTabChecked(id), TabCheckOf(made, id).checked }, { true, true }, id .. " on again")
    end
    Click(TabCheckOf(made, "farm"), false)
    H.same(FM.DEFAULTS.tableTabs, {}, "the default's own table is never changed")
end)

H.test("settings page: Tabs > Use Auctionator tabs: off by default, on it greys the Auction House group, whose choices stay (FRV-807)", function()
    local FM, made, _, env = Load(nil, true)
    local refreshed, installed = 0, true
    FM.RefreshTable = function() refreshed = refreshed + 1 end
    FM.AuctionatorInstalled = function() return installed end
    local box = CheckOf(made, "useAuctionatorTabs")
    H.same({ box.checked, FM.UseAuctionatorTabs(), FM.BuyTabOn() }, { false, false, true }, "off by default")
    H.eq(TipOf(env, TabCheckOf(made, "buy")):find("Auction House window", 1, true) ~= nil, true, "Buying's tooltip says where it is")
    Click(TabCheckOf(made, "auctions"), false)
    refreshed = 0
    Click(box, true)
    H.same({ FM.UseAuctionatorTabs(), FM.BuyTabOn(), refreshed > 0 }, { true, false, true }, "on: applied at once")
    for _, id in ipairs({ "buy", "sell", "auctions" }) do
        H.same({ TabCheckOf(made, id).enabled, TabCheckOf(made, id).checked }, { false, id ~= "auctions" }, id .. ": greyed, its choice shown")
        H.eq(TipOf(env, TabCheckOf(made, id)):find("Auctionator", 1, true) ~= nil, true, id .. ": its tooltip says why")
    end
    H.eq(TabCheckOf(made, "ah", true).enabled, false, "the group's checkbox too")
    H.eq(TabCheckOf(made, "picks").enabled, true, "no other group")
    Click(box, false)
    H.same({ TabCheckOf(made, "buy").enabled, FM.TableTabChecked("buy"), FM.TableTabChecked("auctions") }, { true, true, false }, "off again: as they were")
end)

H.test("settings page: Tabs > Use Auctionator tabs is greyed without Auctionator and counts as off (FRV-807)", function()
    local FM, made, _, env = Load({ settings = { useAuctionatorTabs = true } }, true, nil, function(FM)
        FM.AUCTIONATOR_MISSING = "Auctionator is not installed."
        FM.AuctionatorInstalled = function() return false end
    end)
    local box = CheckOf(made, "useAuctionatorTabs")
    H.same({ box.enabled, FM.UseAuctionatorTabs(), FM.BuyTabOn() }, { false, false, true }, "greyed, our tabs stay")
    H.eq(TipOf(env, box):find("Auctionator is not installed.", 1, true) ~= nil, true, "its tooltip says why")
    H.eq(TabCheckOf(made, "buy").enabled, true, "the group's tabs clickable")
end)

H.test("settings page: Open the Auction House on: its choices, a tab that is off greyed with why, all greyed with Auctionator's tabs (FRV-809)", function()
    local FM, made, _, env = Load(nil, true)
    FM.RefreshTable = function() end
    FM.AuctionatorInstalled = function() return true end
    local tip
    env.GameTooltip_SetTitle = function(_, text) tip = text end
    local dd = DropdownOf(made, "ahOpensOn")
    -- the choices: "Buying", "(Buying)" for a greyed one; the reasons of those
    local function Choices()
        local texts, why, pick = {}, {}, {}
        dd.generator(dd, { CreateRadio = function(_, text, IsSelected, SetSelected, value)
            local i = #texts + 1
            texts[i] = (IsSelected(value) and "*" or "") .. text
            pick[value] = SetSelected
            return { SetEnabled = function(_, on) if not on then texts[i] = "(" .. texts[i] .. ")" end end,
                SetTooltip = function(_, fn) fn({}) why[#why + 1] = tip end }
        end })
        return table.concat(texts, ", "), table.concat(why, ", "), pick
    end
    local text, why, pick = Choices()
    H.same({ text, why, FM.AHOpensOn() }, { "*Blizzard's Buy, Buying, Selling, Cancelling", "", nil }, "the default")
    pick.sell("sell")
    H.same({ FM.GetSettings().ahOpensOn, FM.AHOpensOn(), (Choices()) }, { "sell", "sell", "Blizzard's Buy, Buying, *Selling, Cancelling" }, "saved")
    Click(TabCheckOf(made, "sell"), false)
    text, why = Choices()
    H.same({ text, why, FM.AHOpensOn() }, { "Blizzard's Buy, Buying, (*Selling), Cancelling", "Off in Settings > Tabs", nil }, "its tab off")
    H.eq(TipOf(env, dd):find("Selling is off in Settings > Tabs", 1, true) ~= nil, true, "its tooltip says where the AH opens")
    Click(TabCheckOf(made, "sell"), true)
    H.same({ FM.AHOpensOn(), dd.enabled }, { "sell", true }, "on again")
    Click(CheckOf(made, "useAuctionatorTabs"), true)
    H.same({ dd.enabled, FM.AHOpensOn(), FM.GetSettings().ahOpensOn }, { false, nil, "sell" }, "Auctionator's tabs: greyed, the choice kept")
    H.same({ TipOf(env, dd):find("Auctionator has its own option", 1, true) ~= nil, dd.hoverDisabled }, { true, true },
        "its tooltip says why, and shows while it is greyed")
    Click(CheckOf(made, "useAuctionatorTabs"), false)
    Click(CheckOf(made, "market"), false)
    H.same({ dd.enabled, FM.AHOpensOn() }, { false, nil }, "the marketplace off")
end)

H.test("settings page: Right-click an item while the AH is open: Selling or Blizzard's Sell, greyed with why (FRV-1239)", function()
    local FM, made, _, env = Load(nil, true)
    FM.RefreshTable = function() end
    FM.AuctionatorInstalled = function() return true end
    local tip
    env.GameTooltip_SetTitle = function(_, text) tip = text end
    local dd = DropdownOf(made, "ahRightClick")
    local function Choices()
        local texts, why, pick = {}, nil, {}
        dd.generator(dd, { CreateRadio = function(_, text, IsSelected, SetSelected, value)
            local i = #texts + 1
            texts[i] = (IsSelected(value) and "*" or "") .. text
            pick[value] = SetSelected
            return { SetEnabled = function(_, on) if not on then texts[i] = "(" .. texts[i] .. ")" end end,
                SetTooltip = function(_, fn) fn({}) why = tip end }
        end })
        return table.concat(texts, ", "), why, pick
    end
    local text, why, pick = Choices()
    H.same({ text, why, FM.AHRightClickSells() }, { "*Puts it into Selling, Puts it into Blizzard's Sell", nil, true }, "the default")
    H.eq(TipOf(env, dd):find("1.5 times the vendor price", 1, true) ~= nil, true, "its tooltip warns of Blizzard's price")
    pick.blizzard("blizzard")
    H.same({ FM.GetSettings().ahRightClick, FM.AHRightClickSells(), (Choices()) },
        { "blizzard", false, "Puts it into Selling, *Puts it into Blizzard's Sell" }, "saved")
    pick.sell("sell")
    Click(TabCheckOf(made, "sell"), false)
    text, why = Choices()
    H.same({ text, why, FM.AHRightClickSells(), FM.GetSettings().ahRightClick },
        { "(*Puts it into Selling), Puts it into Blizzard's Sell", "Off in Settings > Tabs", false, "sell" }, "Selling off: greyed, the choice kept")
    H.eq(TipOf(env, dd):find("Selling is off in Settings > Tabs", 1, true) ~= nil, true, "its tooltip says where the item goes")
    Click(TabCheckOf(made, "sell"), true)
    H.same({ FM.AHRightClickSells(), dd.enabled }, { true, true }, "on again")
    Click(CheckOf(made, "useAuctionatorTabs"), true)
    H.same({ dd.enabled, FM.AHRightClickSells(), FM.GetSettings().ahRightClick }, { false, false, "sell" }, "Auctionator's tabs: greyed, the choice kept")
    H.same({ TipOf(env, dd):find("Auctionator's tabs are used", 1, true) ~= nil, dd.hoverDisabled }, { true, true }, "its tooltip says why")
    -- a saved value that is no choice
    FM = Load({ settings = { ahRightClick = "nonsense" } })
    H.eq(FM.GetSettings().ahRightClick, "sell", "Selling")
end)

H.test("settings page: Starting bid on the Selling tab is off by default; a broken choice of the page the AH opens on is the default", function()
    local FM, made, plans = Load({ settings = { ahOpensOn = "nonsense" } })
    H.same({ FM.GetSettings().ahOpensOn, FM.GetSettings().tableSellBid }, { "blizzard", false }, "the defaults")
    local box = CheckOf(made, "tableSellBid")
    H.eq(box.checked, false, "unchecked")
    Click(box, true)
    H.same({ FM.GetSettings().tableSellBid, plans() }, { true, 0 }, "saved, no plan")
end)

H.test("settings page: Tabs greys every checkbox while the marketplace is off", function()
    local FM, made = Load(nil, true)
    Click(CheckOf(made, "market"), false)
    H.same({ TabCheckOf(made, "picks").enabled, TabCheckOf(made, "market", true).enabled }, { false, false }, "greyed")
    Click(CheckOf(made, "market"), true)
    H.same({ TabCheckOf(made, "picks").enabled, TabCheckOf(made, "market", true).enabled }, { true, true }, "clickable again")
end)

-- Tooltips (FRV-546): the checkbox of a row tooltip section
local function SectionOf(made, tabId, id)
    for _, f in ipairs(made.checks) do
        if f.tipTab == tabId and f.tipSection == id then return f end
    end
    return nil
end

H.test("settings page: Tooltips has the master, its three options, a section checkbox per tab, the two moved options", function()
    local FM, made, _, env = Load(nil, true)
    local ids, off = {}, {}
    for _, f in ipairs(made.checks) do
        if f.tipTab then
            ids[#ids + 1] = f.tipTab .. "." .. f.tipSection
            if not f.checked then off[#off + 1] = f.tipTab .. "." .. f.tipSection end
            H.eq(f.enabled, true, f.tipTab .. "." .. f.tipSection .. ": clickable")
        end
    end
    H.eq(#ids, 41, "41 section checkboxes")
    H.eq(table.concat(ids, " ", 1, 4), "picks.steps picks.listing picks.wait picks.learn", "the tooltip's order")
    H.same(off, { "picks.market", "picks.room", "latest.market", "flips.backtest", "database.market" }, "unticked by default")
    H.same({ CheckOf(made, "rowTips").checked, CheckOf(made, "rowTipMaterialNotes").checked, CheckOf(made, "rowTipResultMore").checked,
        CheckOf(made, "rowTipHints").checked }, { true, true, false, true }, "the master and its options")
    H.same({ CheckOf(made, "rowTipMaterialNotes").point[4], CheckOf(made, "rowTipResultMore").point[4],
        CheckOf(made, "rowTipResultMore").point[5] }, { 30, 320, CheckOf(made, "rowTipMaterialNotes").point[5] },
        "Extended Materials indented under the master, Extended Result beside it in the second column")
    H.eq(TipOf(env, SectionOf(made, "picks", "room")):find("^Picks: Room on the AH | How large one listing is") ~= nil, true,
        "a section's tooltip: its tab, its name, what it holds")
    H.same({ CheckOf(made, "tooltip").Text:GetText(), CheckOf(made, "tableShiftTips").Text:GetText() },
        { "Show Forever Free Market's lines on item tooltips", "Tooltips only while Shift is held" }, "the moved options, their labels")
    local keys = FM.SettingsPageKeys()
    H.same({ keys.tooltip, keys.tableShiftTips, keys.rowTips, keys.rowTipSections },
        { "Tooltips > Other tooltips", "Tooltips > Other tooltips", "Tooltips > Row tooltips", "Tooltips" }, "their places")
end)

H.test("settings page: Tooltips, a section click saves at once, the master greys the rest and keeps them, Defaults", function()
    local FM, made = Load(nil, true)
    local refreshed = 0
    FM.RefreshTable = function() refreshed = refreshed + 1 end
    Click(SectionOf(made, "picks", "materials"), false)
    H.same({ FM.RowTipSectionOn("picks", "materials"), FM.GetSettings().rowTipSections, refreshed },
        { false, { picks = { materials = false } }, 1 }, "Materials off on Picks, saved, the windows follow")
    Click(SectionOf(made, "picks", "market"), true)
    Click(CheckOf(made, "rowTips"), false)
    for _, f in ipairs(made.checks) do
        if f.tipTab then H.eq(f.enabled, false, f.tipTab .. "." .. f.tipSection .. ": greyed with the master off") end
    end
    H.same({ CheckOf(made, "rowTipHints").enabled, CheckOf(made, "tooltip").enabled ~= false }, { false, true },
        "its options greyed, the item tooltip's option not")
    H.same({ SectionOf(made, "picks", "materials").checked, SectionOf(made, "picks", "market").checked }, { false, true },
        "the choices kept")
    Click(CheckOf(made, "rowTips"), true)
    H.same({ SectionOf(made, "picks", "materials").enabled, FM.RowTipSectionOn("picks", "market") }, { true, true },
        "on again: clickable, every choice as it was")
    Click(CheckOf(made, "rowTipResultMore"), true)
    Defaults(made, false)
    H.same({ FM.GetSettings().rowTipSections, SectionOf(made, "picks", "materials").checked, SectionOf(made, "picks", "market").checked,
        FM.GetSettings().rowTipResultMore }, { {}, true, false, false }, "Defaults: every section and option at its default")
    Click(SectionOf(made, "flips", "backtest"), true)
    H.same(FM.DEFAULTS.rowTipSections, {}, "the default's own table is never changed")
end)

-- FRV-553: Show full tooltip while holding Shift, not under the master, clickable while a switch shortens a row tooltip
H.test("settings page: Tooltips, the Shift checkbox is greyed with its tick kept while nothing is shortened", function()
    local FM, made = Load(nil, true)
    local shift = CheckOf(made, "rowTipShiftFull")
    H.same({ shift.checked, shift.enabled, shift.point[4] }, { true, true, CheckOf(made, "rowTips").point[4] },
        "the defaults: ticked, clickable, not indented under the master")
    H.eq(shift.Text:GetText(), "Show full tooltip while holding Shift", "its label")
    Click(CheckOf(made, "rowTipResultMore"), true)
    for _, t in ipairs(FM.ROW_TIP_TABS) do
        for _, sec in ipairs(t.sections or {}) do
            local c = SectionOf(made, t.id, sec.id)
            if not c.checked then Click(c, true) end
        end
    end
    H.same({ shift.enabled, shift.checked }, { false, true }, "nothing shortened: greyed, its tick kept")
    Click(SectionOf(made, "picks", "room"), false)
    H.eq(shift.enabled, true, "a section off: clickable at once")
    Click(SectionOf(made, "picks", "room"), true)
    Click(CheckOf(made, "rowTips"), false)
    H.eq(shift.enabled, true, "the master off counts as shortened: clickable")
    Click(shift, false)
    H.eq(FM.GetSettings().rowTipShiftFull, false, "saved")
end)

H.test("settings page: Tooltips greys its row tooltip checkboxes while the marketplace is off", function()
    local FM, made = Load(nil, true)
    Click(CheckOf(made, "market"), false)
    H.same({ CheckOf(made, "rowTips").enabled, SectionOf(made, "learn", "week").enabled }, { false, false }, "greyed")
    Click(CheckOf(made, "market"), true)
    H.same({ CheckOf(made, "rowTips").enabled, SectionOf(made, "learn", "week").enabled }, { true, true }, "clickable again")
end)

-- Tabs > Tab buttons (FRV-332): the radios of a dropdown, each { text, value, enabled, tip (a greyed one's reason),
-- IsSelected, SetSelected }
local function SizeRadios(env, dd)
    local list = {}
    dd.generator(dd, { CreateRadio = function(_, text, IsSelected, SetSelected, value)
        local radio = { text = text, value = value, enabled = true, IsSelected = IsSelected, SetSelected = SetSelected }
        function radio:SetEnabled(on) self.enabled = on and true or false end
        function radio:SetTooltip(fn) self.tipFn = fn end
        list[#list + 1] = radio
        return radio
    end })
    for _, radio in ipairs(list) do
        if radio.tipFn then
            env.GameTooltip_SetTitle = function(_, text) radio.tip = text end
            radio.tipFn({})
        end
    end
    return list
end

local function RadioOf(list, value)
    for _, radio in ipairs(list) do
        if radio.value == value then return radio end
    end
    return nil
end

H.test("settings page: Tabs > Tab buttons, Tab size and Font size, what does not fit greyed with its reason", function()
    local FM, made, _, env = Load(nil, true)
    local refreshed = 0
    FM.RefreshTable = function() refreshed = refreshed + 1 end
    local size, font = DropdownOf(made, "tableTabSize"), DropdownOf(made, "tableTabFont")
    H.eq(size ~= nil and font ~= nil, true, "both dropdowns")
    FM.TableTabStrip.Measure = function(text) return text == "Items" and 270 or 0 end -- too wide for Giant tabs
    local radios = SizeRadios(env, size)
    local texts = {}
    for i, radio in ipairs(radios) do texts[i] = radio.text end
    H.eq(table.concat(texts, " "), "Tiny Small Medium Large Giant", "five steps")
    H.same({ RadioOf(radios, "medium").IsSelected("medium"), RadioOf(radios, "large").IsSelected("large") }, { true, false },
        "Medium selected")
    local giant = RadioOf(radios, "giant")
    H.eq(giant.enabled, false, "Giant greyed with a long tab on")
    H.eq(giant.tip:find("Too wide for the window with the 8 tabs on above", 1, true) ~= nil, true, "its reason")
    H.eq(RadioOf(radios, "large").enabled, true, "Large clickable")
    for _, radio in ipairs(SizeRadios(env, font)) do H.eq(radio.enabled, true, radio.value .. ": every font on Medium tabs") end
    -- Giant font, then Small tabs: the font steps down to Large, Giant greyed
    RadioOf(SizeRadios(env, font), "giant").SetSelected("giant")
    H.same({ FM.TableTabFont(), refreshed }, { "giant", 1 }, "the font picked, the marketplace follows")
    RadioOf(SizeRadios(env, size), "small").SetSelected("small")
    H.same({ FM.TableTabSize(), FM.TableTabFont(), refreshed }, { "small", "large", 2 }, "Small tabs: the font Large")
    local fonts = SizeRadios(env, font)
    H.same({ RadioOf(fonts, "large").IsSelected("large"), RadioOf(fonts, "giant").enabled, RadioOf(fonts, "giant").tip },
        { true, false, "Too large for Small tabs" }, "the Font size dropdown shows it, Giant greyed with its reason")
    -- the long tab off: Giant tabs fit
    Click(TabCheckOf(made, "database"), false)
    H.eq(RadioOf(SizeRadios(env, size), "giant").enabled, true, "seven tabs on: Giant clickable")
    Defaults(made, false)
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "medium", "medium" }, "Defaults: Medium and Medium")
end)

-- FRV-506: Settings > Sniper > Max units
local function TextOf(made, text)
    for _, f in ipairs(made.texts) do
        if f.GetText and f:GetText() == text then return f end
    end
    return nil
end

H.test("settings page: Sniper > Max units: Require max units on, the Amount dialog, the third choice greyed (FRV-506)", function()
    local FM, made, _, env = Load(nil)
    local changed = 0
    FM.SnipeUnitsRuleChanged = function() changed = changed + 1 end
    local require = CheckOf(made, "snipeRequireUnits")
    H.same({ require ~= nil, require.checked, require.Text:GetText() }, { true, true, "Every sniped item needs max units" }, "on by default")
    local dd = DropdownOf(made, "snipeNoPlan")
    H.eq(dd ~= nil, true, "the dropdown")
    local radios = SizeRadios(env, dd)
    local texts = {}
    for i, radio in ipairs(radios) do texts[i] = radio.text end
    H.same(texts, { "Ask for its max units", "Add it and put the cursor in its max units box", "Add it without max units*" }, "three choices")
    H.eq(RadioOf(radios, "dialog").IsSelected("dialog"), true, "the dialog selected")
    local none = RadioOf(radios, "none")
    H.same({ none.enabled, none.tip }, { false, 'Turn off "Every sniped item needs max units" first.' }, "the third greyed, with why")
    H.same({ RadioOf(radios, "focus").enabled, RadioOf(radios, "dialog").enabled }, { true, true }, "the others clickable")
    local note = TextOf(made, "*Highly not recommended. A single item can waste your entire budget unintentionally. Only select if you know what you are doing.")
    H.eq(note ~= nil, true, "the footnote under it")
    -- off: the third choice can be picked
    Click(require, false)
    H.same({ FM.GetSettings().snipeRequireUnits, changed }, { false, 1 }, "saved, the sniper follows")
    radios = SizeRadios(env, dd)
    RadioOf(radios, "none").SetSelected("none")
    H.same({ RadioOf(radios, "none").enabled, FM.GetSettings().snipeNoPlan }, { true, "none" }, "picked")
    -- on again: it reads as the dialog
    Click(require, true)
    H.eq(changed, 2, "the sniper follows again")
    H.eq(RadioOf(SizeRadios(env, dd), "dialog").IsSelected("dialog"), true, "the dialog shown as the choice")
    -- the choice is kept through it (FRV-586), the dropdown's tooltip says so
    H.eq(FM.GetSettings().snipeNoPlan, "none", "the saved choice kept")
    local kept = 'Your choice "Add it without max units" is kept, but not used while "Every sniped item needs max units" is on.'
    H.eq(TipOf(env, dd):find(kept, 1, true) ~= nil, true, "its tooltip: " .. TipOf(env, dd))
    Click(require, false)
    H.eq(RadioOf(SizeRadios(env, dd), "none").IsSelected("none"), true, "the requirement off again: the choice is back")
    H.eq(TipOf(env, dd):find(kept, 1, true), nil, "no note while it is in use")
    Click(require, true)
    -- Defaults
    FM.GetSettings().snipeRequireUnits, FM.GetSettings().snipeNoPlan = false, "focus"
    Defaults(made, false)
    H.same({ FM.GetSettings().snipeRequireUnits, FM.GetSettings().snipeNoPlan, changed }, { true, "dialog", 5 },
        "Defaults: required, the dialog, the sniper follows")
    -- the sniper off greys them
    function note:SetAlpha(a) self.alpha = a end
    local sniper = CheckOf(made, "sniper")
    sniper.checked = false
    sniper.scripts.OnClick(sniper)
    H.same({ require.enabled, dd.enabled, note.alpha }, { false, false, 0.45 }, "greyed with the sniper, the footnote too")
end)

-- FRV-559: Marketplace > Rows
H.test("settings page: Min. Craft profit and Min. Flip profit, a % and an amount each, greyed as their boxes say", function()
    local FM, made, plans = Load(nil)
    local s = FM.GetSettings()
    for _, prefix in ipairs({ "tableMinCraft", "tableMinFlip" }) do
        local pctOn, amountOn = CheckOf(made, prefix .. "PctOn"), CheckOf(made, prefix .. "AmountOn")
        H.same({ pctOn.checked, amountOn.checked, pctOn.enabled, amountOn.enabled }, { true, false, true, true },
            prefix .. ": the % checked, the amount not, both boxes live")
        H.same({ InputOf(FM, prefix .. "Pct")[1].enabled, InputOf(FM, prefix .. "Amount")[1].enabled,
            DropdownOf(made, prefix .. "Logic").enabled }, { true, false, false }, prefix .. ": the amount and the dropdown greyed")
        local logic = Radios(DropdownOf(made, prefix .. "Logic"))
        H.same({ logic[1].text, logic[2].text, logic[3].text }, { "Min. higher value", "Min. lower value", "Min. sum of values" },
            prefix .. ": its choices")
        H.eq(logic[1].IsSelected(logic[1].value), true, prefix .. ": the higher by default")
        amountOn.checked = true
        amountOn.scripts.OnClick(amountOn)
        H.same({ InputOf(FM, prefix .. "Amount")[1].enabled, DropdownOf(made, prefix .. "Logic").enabled }, { true, true },
            prefix .. ": both checked, the dropdown live")
        logic[3].SetSelected(logic[3].value)
        H.eq(s[prefix .. "Logic"], "sum", prefix .. ": saved")
        pctOn.checked = false
        pctOn.scripts.OnClick(pctOn)
        H.same({ InputOf(FM, prefix .. "Pct")[1].enabled, InputOf(FM, prefix .. "Pct")[1]:GetText(),
            DropdownOf(made, prefix .. "Logic").enabled }, { false, "10", false }, prefix .. ": the % greyed, its value kept")
    end
    H.eq(plans(), 0, "no plan again")
    H.eq(CheckOf(made, "tableMinCraftPctOn").point[4], 10 + 20, "indented under its heading")
end)

-- FRV-558: Sniper > Price thresholds
H.test("settings page: Vendor items: its pair greyed with its switch, the values stay; the button counts the list (FRV-1319, FRV-1320)", function()
    local FM, made = Load(nil)
    local s = FM.GetSettings()
    local function Live()
        return { CheckOf(made, "snipeVendorPctOn").enabled, InputOf(FM, "snipeVendorPct")[1].enabled, CheckOf(made, "snipeVendorAmountOn").enabled,
            InputOf(FM, "snipeVendorAmount")[1].enabled, DropdownOf(made, "snipeVendorLogic").enabled, CheckOf(made, "snipeVendorOnly").enabled }
    end
    local function Click(key, on)
        local c = CheckOf(made, key)
        c.checked = on
        c.scripts.OnClick(c)
    end
    H.same({ s.snipeVendor, s.snipeVendorPctOn, s.snipeVendorAmountOn, s.snipeVendorAmount, s.snipeVendorOnly }, { true, false, true, 100, false },
        "on, 1s above the vendor, every item")
    H.same(Live(), { true, false, true, true, false, true }, "the amount alone")
    Click("snipeVendorPctOn", true)
    H.same(Live(), { true, true, true, true, true, true }, "both: the choice too")
    Click("snipeVendor", false)
    H.same(Live(), { false, false, false, false, false, false }, "switched off: all greyed")
    H.same({ s.snipeVendorPctOn, s.snipeVendorAmount }, { true, 100 }, "the values stay")
    Click("snipeVendor", true)
    Click("snipeVendorOnly", true)
    FM.ItemListAdd("vendor", "14341")
    FM.ItemListAdd("vendor", "2321")
    local Defaults = FM.SettingsPageKeys()
    H.eq(Defaults.snipeVendorList, nil, "Defaults leave the list alone")
end)

H.test("settings page: Price thresholds, six sections greyed by global and dynamic, a % with one decimal", function()
    local FM, made, plans = Load(nil)
    local s = FM.GetSettings()
    local function Live(id)
        local p = "snipeThr" .. id
        return { CheckOf(made, p .. "PctOn").enabled, InputOf(FM, p .. "Pct")[1].enabled,
            CheckOf(made, p .. "AmountOn").enabled, InputOf(FM, p .. "Amount")[1].enabled, DropdownOf(made, p .. "Logic").enabled }
    end
    H.same(Live("Global"), { true, true, true, false, false }, "Global: the % checked and live, the amount unchecked")
    H.eq(CheckOf(made, "snipeThrGlobalGlobal"), nil, "Global has no global switch")
    -- Picks: global off, dynamic on: the pair greyed, dynamic live
    H.same({ CheckOf(made, "snipeThrPicksGlobal").checked, CheckOf(made, "snipeThrPicksDynamic").checked,
        CheckOf(made, "snipeThrPicksDynamic").enabled }, { false, true, true }, "Picks: dynamic")
    H.same(Live("Picks"), { false, false, false, false, false }, "Picks: dynamic greys its % and amount rows and dropdown")
    local dynamic = CheckOf(made, "snipeThrPicksDynamic")
    dynamic.checked = false
    dynamic.scripts.OnClick(dynamic)
    H.same(Live("Picks"), { true, false, true, false, false }, "dynamic off: the boxes live, their inputs as checked")
    local global = CheckOf(made, "snipeThrPicksGlobal")
    global.checked = true
    global.scripts.OnClick(global)
    H.same({ CheckOf(made, "snipeThrPicksDynamic").enabled, CheckOf(made, "snipeThrPicksGlobal").enabled },
        { false, true }, "Picks on global: dynamic greyed too, the switch itself live")
    H.same(Live("Picks"), { false, false, false, false, false }, "and its pair")
    -- Craft, Learn, Flip, Items: on global by default, their own 1% kept
    for _, id in ipairs({ "Craft", "Learn", "Flip", "Items" }) do
        H.same({ CheckOf(made, "snipeThr" .. id .. "Global").checked, CheckOf(made, "snipeThr" .. id .. "PctOn").checked },
            { true, true }, id .. ": global, its own % checked")
        H.same(Live(id), { false, false, false, false, false }, id .. ": greyed")
    end
    local craft = CheckOf(made, "snipeThrCraftGlobal")
    craft.checked = false
    craft.scripts.OnClick(craft)
    H.same(Live("Craft"), { true, true, true, false, false }, "Craft on its own")
    H.eq(InputOf(FM, "snipeThrCraftPct")[1]:GetText(), "1", "its 1% shown")
    -- both checked: the dropdown, with the threshold's words
    local amount = CheckOf(made, "snipeThrCraftAmountOn")
    amount.checked = true
    amount.scripts.OnClick(amount)
    H.same(Live("Craft"), { true, true, true, true, true }, "both: everything live")
    local logic = Radios(DropdownOf(made, "snipeThrCraftLogic"))
    H.same({ logic[1].text, logic[2].text, logic[3].text }, { "Add higher value", "Add lower value", "Add sum of values" },
        "the choices")
    -- the % takes one decimal, 0.1 to 999
    local pct = InputOf(FM, "snipeThrCraftPct")[1]
    Type(pct, "1.55")
    H.same({ s.snipeThrCraftPct, pct:GetText() }, { 1.6, "1.6" }, "one decimal")
    Type(pct, "0")
    H.eq(s.snipeThrCraftPct, 0.1, "at least 0.1")
    H.eq(plans(), 0, "no plan again: the sniper reads them when you snipe")
end)

-- FRV-560: Sniper > Purchases
H.test("settings page: the offer and purchase sounds, off by default, their rows greyed until on, then Confirm", function()
    local FM, made, plans = Load(nil)
    local s = FM.GetSettings()
    local at = {}
    for i, f in ipairs(made.checks) do
        if f.settingKey or f.part then at[f.settingKey or f.part] = i end
    end
    H.eq(at.snipeOfferSound < at.snipePurchaseSound and at.snipePurchaseSound < at.snipeConfirmClick, true,
        "offer, purchase, then Confirm every purchase")
    for _, kind in ipairs({ "Offer", "Purchase" }) do
        local p = "snipe" .. kind
        local switch = CheckOf(made, p .. "Sound")
        H.same({ switch.Text:GetText(), switch.checked }, { "Enable " .. kind:lower() .. " sound", false }, kind .. ": off")
        H.same({ DropdownOf(made, p .. "Channel").enabled, InputOf(FM, p .. "Gap")[1].enabled }, { false, false },
            kind .. ": its channel and time greyed")
        local channels = Radios(DropdownOf(made, p .. "Channel"))
        local texts = {}
        for i, c in ipairs(channels) do texts[i] = c.text end
        H.same(texts, { "Sound Effects", "Music", "Ambience", "Dialog", "Master" }, kind .. ": the channels")
        H.eq(channels[1].IsSelected(channels[1].value), true, kind .. ": Sound Effects by default")
        switch.checked = true
        switch.scripts.OnClick(switch)
        H.same({ DropdownOf(made, p .. "Channel").enabled, InputOf(FM, p .. "Gap")[1].enabled }, { true, true },
            kind .. ": on, live")
        channels[5].SetSelected(channels[5].value)
        H.eq(s[p .. "Channel"], "Master", kind .. ": saved")
        local gap = InputOf(FM, p .. "Gap")[1]
        H.eq(gap:GetText(), "1", kind .. ": 1 s")
        Type(gap, "90")
        H.eq(s[p .. "Gap"], 60, kind .. ": at most 60")
        Type(gap, "0")
        H.eq(s[p .. "Gap"], 0, kind .. ": 0, no limit")
    end
    H.eq(plans(), 0, "no plan again")
end)

---------------------------------------------------------------- Defaults (FRV-601, ui/SettingsDefaults.lua)

local TAB_NAMES = { "General", "Marketplace", "Picks", "Learn", "Upgrades", "Sniper", "Watchlist", "Tabs", "Tooltips", "About" }

-- A value that is not the setting's default
local function Other(FM, key)
    local default = FM.DEFAULTS[key]
    if type(default) == "boolean" then return not default end
    if type(default) == "number" then return default + 7 end
    if type(default) == "table" then return { changed = true } end
    return "changed"
end

-- The [Undo] link of the chat's last line, nil without one
local function UndoLink(env)
    return tostring(env.printed[#env.printed]):match("|H(addon:ForeverFreeMarket:undo:[^|]+)|h%[Undo%]|h")
end

-- The page with a character logged in (with: the marketplace's files)
local function Character(saved, with)
    local FM, made, plans, env = Load(saved, with)
    env.UnitGUID = function() return "Player-1-00000001" end
    env.FireEvent("PLAYER_LOGIN")
    H.eq(FM.SettingsScope(), "all", "a character on All characters")
    return FM, made, plans, env
end

H.test("settings defaults: every key of the page belongs to exactly one tab, the Enable switches to none", function()
    local FM = Load(nil, true)
    local owner, all = {}, FM.SettingsResetKeys(nil, false)
    for _, tab in ipairs(TAB_NAMES) do
        for key in pairs(FM.SettingsResetKeys(tab, false)) do
            H.eq(owner[key], nil, key .. " on one tab only")
            owner[key] = tab
            H.eq(FM.SettingsPageKeys()[key]:find(tab, 1, true), 1, key .. " on its tab")
        end
    end
    for key in pairs(FM.SettingsPageKeys()) do
        local part = key == "marketEnabled" or key == "sniperEnabled"
        H.same({ owner[key] == nil, all[key] == nil }, { part, part }, key)
        H.eq(FM.DEFAULTS[key] ~= nil or FM.CHAR_NIL[key] == true, true, key .. " has a default")
    end
    H.eq(next(FM.SettingsResetKeys("About", false)), nil, "About has none")
end)

H.test("settings defaults: This tab resets its settings alone, All tabs all of them, never the Enable switches", function()
    for _, tab in ipairs({ "General", "Marketplace", "Picks", "Learn", "Upgrades", "Sniper", "Watchlist", "Tabs", "Tooltips", false }) do
        local FM, made = Load(nil, true)
        local s = FM.GetSettings()
        local window = FM.SettingsResetKeys("About", true)
        for key in pairs(FM.SettingsPageKeys()) do s[key] = Other(FM, key) end
        for key in pairs(window) do
            if key ~= "tableFilters" then s[key] = Other(FM, key) end
        end
        s.tableInvestPct = 60 -- (within what Allow a budget over your gold off leaves)
        if tab then
            for i, name in ipairs(TAB_NAMES) do if name == tab then FM.SettingsShowTab(i) end end
        end
        Defaults(made, tab and true or false)
        local mine = FM.SettingsResetKeys(tab or nil, false)
        for key in pairs(FM.SettingsPageKeys()) do
            local want = Other(FM, key)
            if mine[key] then want = FM.DEFAULTS[key] end
            H.same({ s[key] }, { want }, (tab or "all") .. ": " .. key)
        end
        for key in pairs(window) do
            if key ~= "tableFilters" and not FM.SettingsPageKeys()[key] then -- (Learn's and Upgrades' are on the page too)
                H.same({ s[key] }, { key == "tableInvestPct" and 60 or Other(FM, key) }, (tab or "all") .. ", the box not ticked: " .. key)
            end
        end
        H.same({ s.marketEnabled, s.sniperEnabled }, { false, false }, "the switches stay off")
    end
end)

-- What the windows hold, changed: the Picks row, every tab's filters, the sniper's budget
local PICKS_ROW = { tableInvestPicks = 6, tableInvestPct = 44, tableInvestPctOn = false, tableInvestManual = true,
    tableInvestAmount = 5000, tableProfitPct = 33, tableProfitPctOn = false, tableProfitAmount = 777, tableProfitManual = true,
    tablePicksFormula = "pph" }
local BUDGET = { snipeUniversalPct = 12, snipeAutoRefresh = false, snipeManual = true, snipeManualAmount = 900 }
local FILTERS = { tableProf = "Cooking", tableChar = "Alt", tableRarities = { picks = { [1] = false } }, tableListedCountOn = false,
    tableListedValueOn = true, tableListedShare8On = false, tableListedShare24On = true, tablePicksLockManual = false,
    levelUpTarget = 150, levelUpVendorOnly = true, levelUpMode = "fastest", levelUpProf = "AL", upgradeBIS = false, upgradeBCS = true,
    upgradeOnly = false, upgradeSets = false, upgradeSlots = { INVTYPE_HEAD = false },
    upgradeRarities = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true },
    perfChar = "*", perfOwn = false, buyLeftOnly = false }

local function ChangeWindows(FM)
    local s = FM.GetSettings()
    for _, group in ipairs({ PICKS_ROW, BUDGET, FILTERS }) do
        for key, value in pairs(group) do s[key] = FM.CopySetting(value) end
    end
    FM.FilterSet("picks").noDip, FM.FilterSet("farm").farmMinLevel = not FM.FILTER_DEFAULTS.noDip, 9
    FM.UpgradesSetLevelRange(3, 4)
    FM.DatabaseSetLevelRange(20, 30)
    FM.UpgradeSetScale("A scale")
end

-- page: a reset of every tab of the page, which has some of them too (Learn, Upgrades; FRV-1341)
local function WindowsAre(FM, default, what, page)
    local s, mine = FM.GetSettings(), page and FM.SettingsPageKeys() or {}
    for _, group in ipairs({ PICKS_ROW, BUDGET, FILTERS }) do
        for key, value in pairs(group) do
            if default or mine[key] then value = FM.DEFAULTS[key] end
            H.same({ s[key] }, { value }, what .. ": " .. key)
        end
    end
    local min, max = FM.UpgradesLevelRange()
    H.same({ FM.FilterSet("picks").noDip == FM.FILTER_DEFAULTS.noDip, FM.FilterSet("farm").farmMinLevel, min == 3 and max == 4,
        FM.UpgradeScaleChoice() }, { default, default and 0 or 9, not default, not default and "A scale" or nil }, what .. ": the filters")
    H.same({ FM.DatabaseLevelRange() }, default and { 1, 60 } or { 20, 30 }, what .. ": Items' Level")
end

-- FRV-1080: Defaults on the page gives what a new install has, whatever was saved
H.test("settings defaults: Defaults switches Auto-refresh on and ticks its five triggers", function()
    local FM, made = Load(nil, nil, nil, function(FM) FM.FeedInstalled = function() return true end end)
    local s = FM.GetSettings()
    s.tablePicksLock = true
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do s[trigger.key] = trigger.id == "buy" or trigger.id == "login" end
    FM.SettingsShowTab(1)
    Defaults(made, true)
    local ticked = {}
    for _, trigger in ipairs(FM.ShownAutoTriggers()) do if FM.AutoTrigger(trigger.why[1]) then ticked[#ticked + 1] = trigger.id end end
    H.same({ FM.AutoRefresh(), table.concat(ticked, " ") }, { true, "scan feed inputs recipes late" }, "as in a new install")
end)

H.test("settings defaults: the box resets the Picks row, every tab's filters and the sniper's budget too, Undo brings all back", function()
    local FM, made, _, env = Character(nil, true)
    local s = FM.GetSettings()
    -- every filter of the tabs is in the list above
    for key in pairs(FM.CHAR_FILTERS) do H.eq(FILTERS[key] ~= nil or key == "tableFilters", true, key .. " is looked at") end
    ChangeWindows(FM)
    s.tableCircPct, s.tablePicksLock, s.tableSort = 40, true, "kept"
    FM.SettingsShowTab(3)
    Defaults(made, true)
    WindowsAre(FM, false, "the box not ticked")
    H.eq(s.tableCircPct, 25, "the tab's own")
    s.tableCircPct, s.watchQuietMin = 40, 5
    Defaults(made, true, true)
    WindowsAre(FM, true, "the box ticked")
    H.same({ s.tableCircPct, s.watchQuietMin }, { 25, 5 }, "with this tab's settings, no other tab's")
    H.same({ s.tablePicksLock, s.tableSort }, { true, "kept" }, "Auto-refresh is General's (FRV-765), what is no setting stays")
    H.eq(next(FM.DEFAULTS.upgradeSlots), nil, "the defaults' own tables are not handed out")
    local link = UndoLink(env)
    H.eq(link ~= nil, true, "the chat line offers Undo: " .. env.printed[#env.printed])
    env.Click(link)
    WindowsAre(FM, false, "undone")
    H.same({ s.tableCircPct, s.watchQuietMin }, { 40, 5 }, "the tab's too")
    local before = #env.printed
    s.tableCircPct = 33
    env.Click(link)
    H.same({ s.tableCircPct, #env.printed, env.printed[#env.printed]:find("cannot be undone", 1, true) ~= nil }, { 33, before + 1, true },
        "once: a second click only says so")
end)

H.test("settings defaults: Undo puts a value back where it was, also after a switch of the scope", function()
    local FM, made, _, env = Character(nil)
    local s = FM.GetSettings()
    s.tableCircPct, s.autoDeepScan = 40, false -- the account's
    FM.SetSettingsScope("char")
    s.tableCircPct = 50                        -- this character's
    Defaults(made, false)
    H.same({ s.tableCircPct, FM.db.settings.tableCircPct, s.autoDeepScan }, { 25, 40, true }, "the character's own reset, the account's kept")
    local link = UndoLink(env)
    FM.SetSettingsScope("all")
    env.Click(link)
    H.same({ FM.db.settings.tableCircPct, FM.CharSettingsOf(FM.PlayerName()).tableCircPct, s.autoDeepScan }, { 40, 50, false },
        "back in the character's, the account's untouched")
    -- two resets, each with its own Undo
    s.tableCircPct = 60
    Defaults(made, false)
    local first = UndoLink(env)
    s.watchQuietMin = 5
    Defaults(made, false)
    H.eq(UndoLink(env) ~= first, true, "a link of its own")
    env.Click(first)
    H.same({ s.tableCircPct, s.watchQuietMin }, { 60, 60 }, "the first undone alone")
    env.Click("addon:ForeverFreeMarket:watchlist")
    env.Click("addon:Other:undo:1")
    H.same({ s.tableCircPct, s.watchQuietMin }, { 60, 60 }, "other links do nothing")
end)

H.test("settings defaults: the game's own Defaults resets every tab, nothing of the windows, asks nothing and offers Undo", function()
    local FM, made, _, env = Character(nil, true)
    local s = FM.GetSettings()
    ChangeWindows(FM)
    s.tableCircPct, s.autoDeepScan = 40, false
    FM.SetPartEnabled("sniper", false)
    FM.SettingsPage().OnDefault()
    H.eq(FM.SettingsQuestion(), nil, "no question")
    H.same({ s.tableCircPct, s.autoDeepScan, FM.PartEnabled("sniper") }, { 25, true, false }, "every tab, the sniper stays off")
    WindowsAre(FM, false, "the windows", true)
    env.Click(UndoLink(env))
    H.same({ s.tableCircPct, s.autoDeepScan, FM.PartEnabled("sniper") }, { 40, false, false }, "undone")
    FM.SettingsPage().OnDefault()
    FM.SettingsPage().OnDefault()
    H.same({ UndoLink(env), env.printed[#env.printed]:find("at the defaults already", 1, true) ~= nil }, { nil, true }, "nothing left to reset")
end)

H.test("settings defaults: the question counts what differs, says what is shared, Cancel changes nothing", function()
    local FM, made, _, env = Character(nil, true)
    local s = FM.GetSettings()
    FM.SettingsShowTab(3)
    local q = Defaults(made)
    H.same({ q:IsShown(), q.tabRadio.checked, q.allRadio.checked, q.windows.checked, q.reset.enabled, q.shared:GetText() },
        { true, true, false, false, false, "" }, "open on This tab, the box off, nothing to reset")
    H.eq(q.tabRadio.label:GetText(), "This tab (Picks): nothing differs from the defaults", "the count")
    q.cancel.scripts.OnClick()
    H.eq(q:IsShown(), false, "Cancel closes it")
    -- Items' Level alone is something to reset too (round 1 of PR 260)
    FM.DatabaseSetLevelRange(20, 30)
    H.same({ FM.SettingsResetCount("Picks", true) }, { 1, 0 }, "Items' Level counted, of the session")
    FM.DatabaseSetLevelRange()
    H.same({ FM.SettingsResetCount("Picks", true) }, { 0, 0 }, "back to 1 to 60: nothing")
    s.tableCircPct, s.tableFirstPct, s.autoDeepScan, s.tableTabs = 40, 9, false, { farm = false, sell = false }
    s.tableProf, s.snipeUniversalPct = "Cooking", 12
    Defaults(made)
    H.eq(q.tabRadio.label:GetText(), "This tab (Picks): 2 settings differ from the defaults", "this tab")
    H.eq(q.allRadio.label:GetText(), "All tabs: 5 settings differ from the defaults", "all: two tabs hidden are two")
    H.same({ q.shared:GetText(), q.reset.enabled }, { "2 of these are shared by all characters.", true }, "All characters shares them")
    local function Tick(on)
        q.windows:SetChecked(on)
        q.windows.scripts.OnClick(q.windows)
    end
    Tick(true)
    H.eq(q.shared:GetText(), "3 of these are shared by all characters.", "the sniper's budget is shared, the filters are not")
    q.allRadio.scripts.OnClick(q.allRadio)
    H.same({ q.tabRadio.checked, q.allRadio.checked, q.shared:GetText() }, { false, true, "6 of these are shared by all characters." }, "all")
    q.cancel.scripts.OnClick()
    H.same({ s.tableCircPct, s.tableFirstPct, s.autoDeepScan, s.tableProf }, { 40, 9, false, "Cooking" }, "Cancel: nothing changed")
    -- This character: its own plan settings are not shared
    FM.SetSettingsScope("char")
    Defaults(made)
    H.same({ q.tabRadio.checked, q.windows.checked, q.shared:GetText() }, { true, false, "" }, "asked anew; this tab's are the character's own")
    q.allRadio.scripts.OnClick(q.allRadio)
    H.eq(q.shared:GetText(), "1 of these is shared by all characters.", "the deep scans are the account's")
    q.reset.scripts.OnClick()
    H.same({ q:IsShown(), s.tableCircPct, s.autoDeepScan, s.tableProf }, { false, 25, true, "Cooking" }, "Reset: done and closed")
    H.eq(env.printed[#env.printed]:find("all tabs back to the defaults, 5 settings changed", 1, true) ~= nil, true, env.printed[#env.printed])
    -- About has no settings
    FM.SettingsShowTab(10)
    Defaults(made)
    H.same({ q.tabRadio.enabled, q.tabRadio.checked, q.allRadio.checked, q.tabRadio.label:GetText() },
        { false, false, true, "This tab (About): no settings" }, "About: all tabs")
end)

-- FRV-710: General > Keybinds. A button per action of core/Clicks.lua in the registry's order; a click on it listens, the
-- next click on it with the modifiers held is the new one; Esc, a click elsewhere and leaving the page keep the old one;
-- a right-click on one that does not listen leaves the action without a click; the line under the group says what was
-- refused or lost; Defaults clears what you changed
H.test("settings page: Keybinds: a button per action, the next click with its modifiers is the new one (FRV-710)", function()
    local FM, made, _, env = Load(nil)
    local held = {}
    env.IsAltKeyDown = function() return held.alt == true end
    env.IsControlKeyDown = function() return held.ctrl == true end
    env.IsShiftKeyDown = function() return held.shift == true end
    local buttons, ids = {}, {}
    for _, b in ipairs(made.buttons) do
        if b.bindId then buttons[#buttons + 1], ids[#ids + 1] = b, b.bindId end
    end
    local registry = {}
    for i, action in ipairs(FM.CLICK_ACTIONS) do registry[i] = action.id end
    H.same(ids, registry, "one button per action, in the registry's order")
    local function Of(id)
        for _, b in ipairs(buttons) do if b.bindId == id then return b end end
    end
    local function Click(id, button, keys)
        held = {}
        for key in (keys or ""):gmatch("%a+") do held[key] = true end
        local b = Of(id)
        b.scripts.OnClick(b, button or "LeftButton")
    end
    local function Message()
        for _, f in ipairs(made.texts) do
            if type(f.text) == "string" and (f.text:find("not bound now", 1, true) or f.text:find("cannot be used", 1, true)) then
                return (f.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
            end
        end
        return ""
    end
    H.same({ Of("row.sticky").text, Of("row.watch").text, Of("row.history").text }, { "Ctrl+Alt+LMB", "Not bound", "MMB" },
        "the clicks in use")
    -- listening: the next click on the button, whatever was held for the first one
    Click("row.watch", "LeftButton")
    H.same({ Of("row.watch").text, FM.SettingsBindListening() }, { "Click now...", "row.watch" }, "it listens")
    Click("row.watch", "Button4", "shift")
    H.same({ Of("row.watch").text, FM.SettingsBindListening() }, { "Shift+MB4", nil }, "bound")
    H.eq(FM.ClickBinding("row.watch"), "SHIFT-BUTTON4", "saved")
    H.eq(Message(), "", "nobody lost it")
    -- one at a time
    Click("row.watch")
    Click("row.history")
    H.same({ Of("row.watch").text, Of("row.history").text }, { "Shift+MB4", "Click now..." }, "another one listens instead")
    -- taken from another action of the same rows
    Click("row.history", "LeftButton", "ctrl alt")
    H.same({ Of("row.history").text, Of("row.sticky").text }, { "Ctrl+Alt+LMB", "Not bound" }, "the sticky click moved")
    H.eq(Message(), "Ctrl+Alt+LMB was Make tooltip sticky's, which is not bound now.", "and the line says so")
    Click("row.snipeRestart")
    H.eq(Message(), "", "cleared by the next change")
    Click("row.snipeRestart", "LeftButton", "shift")
    H.eq(Message(), "Shift+LMB was Add plan to sniper's and Snipe item's, which are not bound now.", "two lose it")
    -- refused, nothing changed
    Click("row.recipe")
    Click("row.recipe", "RightButton")
    H.same({ Of("row.recipe").text, Message() }, { "Ctrl+LMB", "RMB cannot be used: it opens the row menu." }, "a plain right-click")
    -- a right-click while nothing listens: no click at all
    Click("row.recipe", "RightButton")
    H.same({ Of("row.recipe").text, FM.ClickBinding("row.recipe"), Message() }, { "Not bound", "NONE", "" }, "not bound")
    -- the tooltip: what it does, how the button works, who shares the click
    local tip = {}
    env.GameTooltip = setmetatable({ AddLine = function(_, text) tip[#tip + 1] = text end }, { __index = function() return function() end end })
    FM.SetClickBinding("row.watch", "CTRL-BUTTON1")
    Of("row.watch").scripts.OnEnter(Of("row.watch"))
    H.eq(tip[1], "Open price watch", "the title")
    H.eq(tip[2]:find("On Picks this click adds the pick to the craft queue instead.", 1, true) ~= nil, true, "who goes first: " .. tip[2])
    H.eq(tip[2]:find("Right-click: not bound.", 1, true) ~= nil, true, "how it works")
    tip = {}
    Of("pick.queue").scripts.OnEnter(Of("pick.queue"))
    H.eq(tip[2]:find("Elsewhere this click opens the price watch.", 1, true) ~= nil, true, "and the other way: " .. tip[2])
    -- Defaults clears what was changed, its Undo brings it back
    H.eq(FM.SettingsResetCount("General", false), 7, "one per action changed")
    Defaults(made, true)
    for _, action in ipairs(FM.CLICK_ACTIONS) do H.eq(FM.ClickBinding(action.id), action.default, action.id) end
    H.eq(Of("row.recipe").text, "Ctrl+LMB", "the buttons follow")
    H.same(FM.DEFAULTS.clicks, {}, "the default's own table untouched")
end)

H.test("settings page: Keybinds: Esc, a click elsewhere and leaving the page keep the old click; greyed without the marketplace", function()
    local FM, made, _, env = Load(nil)
    env.IsAltKeyDown, env.IsControlKeyDown = function() return false end, function() return false end
    env.IsShiftKeyDown = function() return false end
    local button, keys
    for _, b in ipairs(made.buttons) do if b.bindId == "row.history" then button = b end end
    for _, f in ipairs(made.frames) do if f.scripts.OnKeyDown then keys = keys or f end end -- (the second: the action key's)
    local propagate = {}
    function keys:SetPropagateKeyboardInput(on) propagate[#propagate + 1] = on end
    local function Listen() button.scripts.OnClick(button, "LeftButton") end
    H.eq(keys:IsShown(), false, "no key is read while nothing listens")
    Listen()
    H.same({ keys:IsShown(), propagate }, { true, { true } }, "listening: the keys go on to the game")
    keys.scripts.OnKeyDown(keys, "W")
    H.eq(FM.SettingsBindListening(), "row.history", "another key changes nothing")
    keys.scripts.OnKeyDown(keys, "ESCAPE")
    H.same({ FM.SettingsBindListening(), propagate[2], keys:IsShown(), button.text }, { nil, false, false, "MMB" },
        "Esc: the old click, and the settings stay open")
    -- the mouse pressed elsewhere; on the button itself it is the click to come
    Listen()
    button.IsMouseOver = function() return true end
    keys.scripts.OnEvent(keys, "GLOBAL_MOUSE_DOWN", "MiddleButton")
    H.eq(FM.SettingsBindListening(), "row.history", "on the button")
    button.IsMouseOver = function() return false end
    keys.scripts.OnEvent(keys, "GLOBAL_MOUSE_DOWN", "LeftButton")
    H.eq(FM.SettingsBindListening(), nil, "elsewhere")
    -- the page or the tab left: the group's box is hidden
    Listen()
    for _, f in ipairs(made.frames) do if f.scripts.OnHide then f.scripts.OnHide(f) end end
    H.same({ FM.SettingsBindListening(), button.text }, { nil, "MMB" }, "the page left")
    -- in combat the keyboard stays the game's: no frame that could keep every key
    env.InCombatLockdown = function() return true end
    Listen()
    H.same({ FM.SettingsBindListening(), keys:IsShown() }, { "row.history", false }, "in combat: no Esc, the rest works")
    button.scripts.OnClick(button, "Button5")
    H.eq(FM.ClickText("row.history"), "MB5", "bound")
    env.InCombatLockdown = function() return false end
    -- the marketplace off greys them
    FM.SetPartEnabled("market", false)
    FM.RefreshSettingsPanel()
    H.eq(button.enabled, false, "greyed while the marketplace is off")
end)

-- FRV-711, FRV-712: the Inventory actions under Keybinds: their options under them, greyed without a click; the orange
-- note of what else a click does
H.test("settings page: Keybinds: the Inventory actions, their options and notes (FRV-711, FRV-712)", function()
    local FM, made, _, env = Load(nil)
    FM.ItemClickNotes = function(id) return FM.ClickBinding(id) == "SHIFT-BUTTON1" and { "link to chat", "more" } or {} end
    env.IsAltKeyDown, env.IsControlKeyDown = function() return false end, function() return false end
    env.IsShiftKeyDown = function() return true end
    local function Of(id)
        for _, b in ipairs(made.buttons) do if b.bindId == id then return b end end
    end
    local function Greyed()
        local list = {}
        for _, key in ipairs({ "clickFindGear", "clickSnipeMaterials", "clickSnipeCraftable" }) do
            if not CheckOf(made, key).enabled then list[#list + 1] = key end
        end
        return table.concat(list, " ")
    end
    H.same({ Of("item.find").text, Of("item.snipe").text, Of("item.history").text, Of("item.watch").text },
        { "Ctrl+LMB", "Not bound", "MMB", "Not bound" }, "the clicks in use")
    H.eq(Greyed(), "clickSnipeMaterials clickSnipeCraftable", "Add item to sniper is not bound: its options are grey")
    Of("item.snipe").scripts.OnClick(Of("item.snipe"), "LeftButton")
    Of("item.snipe").scripts.OnClick(Of("item.snipe"), "LeftButton")
    H.same({ Of("item.snipe").text, Greyed() }, { "Shift+LMB", "" }, "bound: they are live")
    local note
    for _, f in ipairs(made.texts) do if type(f.text) == "string" and f.text:find("Also: link to chat; more", 1, true) then note = f end end
    H.eq(note ~= nil, true, "the note beside it")
    local materials = CheckOf(made, "clickSnipeMaterials")
    materials.checked = false
    materials.scripts.OnClick(materials)
    H.eq(Greyed(), "clickSnipeCraftable", "the second option depends on the first")
    Of("item.find").scripts.OnClick(Of("item.find"), "RightButton")
    H.eq(Greyed(), "clickFindGear clickSnipeCraftable", "Open item without a click: its option is grey")
    FM.SetPartEnabled("market", false)
    FM.SetPartEnabled("sniper", false)
    FM.RefreshSettingsPanel()
    H.same({ Of("item.find").enabled, Of("item.snipe").enabled, Of("item.history").enabled ~= false, Of("item.watch").enabled },
        { false, false, true, false }, "both parts off: only the price history, which opens all the same")
end)

-- FRV-505: Marketplace > Marketplace and Auction House, "Action key at the AH": a click on its button, then a key with its modifiers; Esc, a click
-- elsewhere and a fight keep the old one, a right-click leaves none; in combat it does not listen
H.test("settings page: Action key at the AH takes the next key pressed (FRV-505)", function()
    local FM, made, plans, env = Load(nil)
    local held, applied = {}, 0
    env.IsAltKeyDown = function() return held.alt == true end
    env.IsControlKeyDown = function() return held.ctrl == true end
    env.IsShiftKeyDown = function() return held.shift == true end
    FM.AHKeyApply = function() applied = applied + 1 end
    local button, keys
    for _, b in ipairs(made.buttons) do if b.text == "SPACE" then button = b end end
    for _, f in ipairs(made.frames) do if f.scripts.OnKeyDown then keys = f end end
    local propagate
    function keys:SetPropagateKeyboardInput(on) propagate = on end
    local function Click(which) button.scripts.OnClick(button, which or "LeftButton") end
    local function Key(key) keys.scripts.OnKeyDown(keys, key) end
    H.same({ button.text, keys:IsShown() }, { "SPACE", false }, "the default; no key is read while it does not listen")
    Click()
    H.same({ button.text, keys:IsShown(), propagate }, { "Press a key...", true, true }, "it listens")
    held.ctrl = true
    Key("LCTRL")
    H.same({ button.text, propagate }, { "Press a key...", true }, "a modifier alone goes on to the game")
    Key("F")
    H.same({ button.text, FM.GetSettings().ahKey, propagate, keys:IsShown(), applied }, { "CTRL-F", "CTRL-F", false, false, 1 },
        "the key with its modifier, kept from the game, in use at once")
    held.ctrl = nil
    Click()
    Key("ESCAPE")
    H.same({ button.text, propagate, keys:IsShown() }, { "CTRL-F", false, false }, "Esc: the old one, the settings stay open")
    Click()
    button.IsMouseOver = function() return false end
    keys.scripts.OnEvent(keys, "GLOBAL_MOUSE_DOWN", "LeftButton")
    H.same({ button.text, keys:IsShown() }, { "CTRL-F", false }, "a click elsewhere")
    Click()
    keys.scripts.OnEvent(keys, "PLAYER_REGEN_DISABLED")
    H.same({ button.text, keys:IsShown() }, { "CTRL-F", false }, "a fight")
    env.InCombatLockdown = function() return true end
    Click()
    H.eq(keys:IsShown(), false, "in combat it does not listen")
    env.InCombatLockdown = function() return false end
    Click("RightButton")
    H.same({ button.text, FM.GetSettings().ahKey }, { "None", "NONE" }, "a right-click: no key")
    H.eq(FM.SettingsResetCount("Marketplace", false), 1, "one setting changed")
    FM.SettingsShowTab(2)
    Defaults(made, true)
    H.same({ button.text, FM.GetSettings().ahKey }, { "SPACE", "SPACE" }, "Defaults brings it back")
    H.eq(plans(), 0, "no plan")
end)
