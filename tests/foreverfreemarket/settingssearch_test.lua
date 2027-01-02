-- ForeverFreeMarket ui/settings/Index.lua and Search.lua: the search of the settings page (FRV-1354).
-- Rules:
--   * every control of the ten tabs (checkbox, dropdown, box, slider, button) belongs to an entry of the index, which the rows'
--     builders fill; each entry is found by its own label and stands in its tab where its control does
--   * every filter of the marketplace's tabs, in their row or their Filters window, is an entry "In the marketplace" with the
--     text of its tooltip; a setting of this page is not listed there again
--   * every word typed has to be found, in any order and case; labels first, then groups and tabs, a dropdown's choices, the
--     tooltips, by the worst of the words; the sentence of a choice or a tooltip that holds the word is shown
--   * nothing is searched under two letters; the results take the tab's place with no tab selected, an empty box or Esc brings
--     the tab back; a click opens the tab, scrolls to the row and lights it for 2 seconds, the text stays
--   * a click on a marketplace choice opens its tab, with its Filters window where the choice is there
--   * what is greyed on its tab is greyed in the results
-- How it looks is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")

local ADDON = "addons/ForeverFreeMarket"
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "scan/Search.lua", "scan/SearchQueue.lua", "scan/ItemList.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Upgrades.lua",
    "trade/Variants.lua", "trade/Buy.lua", "trade/FarmPlayers.lua", "scan/Auctionator.lua", "ui/Layers.lua", "trade/Leveling.lua", "trade/LevelSpans.lua", "ui/LevelUp.lua",
    "ui/LevelTicks.lua", "ui/SettingsDefaults.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", "ui/Chart.lua", "ui/Performance.lua",
    "ui/Listings.lua", "ui/buy/", H.MARKET_TABLE, "ui/Database.lua", "ui/Filters.lua", "core/SlashCommands.lua" }

-- The page registered in a client whose timers wait for world.Later()
local function Load()
    local FM, env = H.LoadAddon(ADDON, FILES, function(world)
        UI.Install(world)
        world.EventRegistry = { RegisterCallback = function() end }
    end)
    env.ForeverMarketDB = nil
    FM.InitializeSavedData()
    env.MinimalSliderWithSteppersMixin = { Event = { OnValueChanged = "OnValueChanged" } }
    env.Settings = {
        RegisterCanvasLayoutCategory = function() return {} end,
        RegisterAddOnCategory = function() end,
        RegisterCanvasLayoutSubcategory = function() return {} end,
    }
    local world = { frames = {}, timers = {} }
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, parent, template)
        local f = create(kind, name, parent, template)
        if template == "UICheckButtonTemplate" and not f.Text then f.Text = f:CreateFontString() end
        if template == "MinimalSliderWithSteppersTemplate" then f.Slider = create("Slider", nil, f) end
        if kind == "ScrollFrame" then
            function f:SetVerticalScroll(y) self.scrolled = y end
            function f:GetHeight() return 500 end
        end
        function f:GetHeight() return self.height or kind == "ScrollFrame" and 500 or 0 end
        world.frames[#world.frames + 1] = f
        return f
    end
    env.C_Timer = { After = function(seconds, fn) world.timers[#world.timers + 1] = { seconds, fn } end,
        NewTimer = function() return { Cancel = function() end } end }
    env.PanelTemplates_SetTab = function(_, id) world.selected = id end
    for _, file in ipairs(H.FolderFiles(ADDON, "ui/settings/")) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    FM.trade = {}
    FM.RequestPass = function() end
    FM.RegisterSettingsPanel()
    world.box = env.ForeverMarketSettingsSearch
    for _, f in ipairs(world.frames) do
        if f.template == "SearchBoxTemplate" then world.box = f end
    end
    function world.Type(text) UI.Type(world.box, text) end
    function world.Later()
        local timers = world.timers
        world.timers = {}
        for _, t in ipairs(timers) do t[2]() end
    end
    return FM, world, env
end

local function Labels(results)
    local list = {}
    for i, r in ipairs(results or {}) do list[i] = r.head or r.none or r.entry.label end
    return list
end

-- The results of a text: the page's entries and the marketplace's
local function Find(FM, text)
    local SP = FM.SettingsParts
    return SP.Search(SP.SearchWords(text))
end

local function Has(list, label, path)
    for _, r in ipairs(list) do
        if r.entry and r.entry.label == label and (not path or r.entry.path == path) then return r end
    end
    return nil
end

H.test("settings search: every control of the page belongs to an entry, which stands where the control does", function()
    local FM, world = Load()
    local owner, tabs = {}, {}
    for _, e in ipairs(FM.SettingsIndex()) do
        tabs[e.tab.name] = (tabs[e.tab.name] or 0) + 1
        for _, control in ipairs(e.controls) do owner[control] = e end
    end
    for _, name in ipairs(FM.SettingsParts.TAB_NAMES) do H.eq((tabs[name] or 0) > 0, true, "entries of " .. name) end
    local contents = {}
    for _, tab in ipairs(FM.SettingsParts.tabs) do contents[tab.content] = tab.name end
    local seen = 0
    for _, f in ipairs(world.frames) do
        local kind = f.kind
        if kind == "CheckButton" or kind == "DropdownButton" or kind == "EditBox" or kind == "Button"
            or f.template == "MinimalSliderWithSteppersTemplate" then
            local top = f
            while top and not contents[top] do top = top:GetParent() end
            if top then
                seen = seen + 1
                local e = owner[f]
                H.eq(e ~= nil, true, contents[top] .. ": a " .. kind .. " without an entry: " .. tostring(f.text or f.Text and f.Text.text))
                H.eq(e.tab.name, contents[top], "its tab: " .. e.label)
                -- what is anchored to its group's box: inside the entry's row
                local a = f.anchor
                if a and a[2] == e.box and type(a[5]) == "number" then
                    H.eq(a[5] <= e.y and a[5] >= e.y - e.high, true, "the row of " .. e.path .. " > " .. e.label)
                end
            end
        end
    end
    H.eq(seen > 200, true, "the controls looked at: " .. seen)
end)

H.test("settings search: every setting is found by its own label, and by its tab, group and label together", function()
    local FM = Load()
    for _, e in ipairs(FM.SettingsIndex()) do
        for _, text in ipairs({ e.label, e.tab.name .. " " .. e.label:upper() }) do
            local found = false
            for _, r in ipairs((Find(FM, text))) do found = found or r.entry == e end
            H.eq(found, true, text)
        end
    end
end)

H.test("settings search: the sniper's sounds, the undercut scan, every profit", function()
    local FM = Load()
    local page = Find(FM, "sniper sound")
    for _, label in ipairs({ "Enable offer sound", "Enable purchase sound", "Sound channel", "Time between sounds for the same item" }) do
        H.eq(Has(page, label) ~= nil, true, label)
    end
    H.same(Labels((Find(FM, "SOUND  sniper"))), Labels(page), "any order and case")
    H.eq(Find(FM, "undercut")[1].entry.label, "Undercut scan when the AH opens", "a label comes first")
    local market
    page, market = Find(FM, "profit")
    H.eq(Has(page, "Min. Craft profit: % of what one item costs") ~= nil, true, "Craft's minimum")
    H.eq(Has(page, "Min. Flip profit: amount per item") ~= nil, true, "Flip's minimum")
    H.eq(Has(market, "Profit: % of a unit's cost", "Picks: the budget row") ~= nil, true, "the Picks row's")
    H.eq(Has(market, "Profitable", "Craft: the tab's row") ~= nil, true, "Craft's Profitable")
end)

H.test("settings search: labels, then groups and tabs, then choices, then tooltips; the sentence that holds the word", function()
    local FM = Load()
    local places, last = {}, 0
    for _, r in ipairs((Find(FM, "profit"))) do
        local e = r.entry
        local place = e.find[1]:find("profit", 1, true) and 1 or e.find[2]:find("profit", 1, true) and 2
            or e.find[3]:find("profit", 1, true) and 3 or 4
        H.eq(place >= last, true, "the order: " .. e.label)
        H.eq(r.line ~= nil, place >= 3, "a line only where it says why: " .. e.label)
        last, places[place] = place, true
    end
    H.eq(places[1] and places[2] and places[4], true, "three of the places at least")
    local r = Has(Find(FM, "map ping"), "Enable offer sound")
    H.eq(r.line, "A sound when the sniper finds a new offer of an item at your price (default off; a map ping).", "the sentence")
    local choice = Has(Find(FM, "smaller budget"), "Invest")
    H.eq(choice.line:sub(1, 8), "Choice: ", "a dropdown's choice")
    H.eq(Find(FM, "sniper xyzzy")[1], nil, "every word has to be found")
    H.eq(FM.SettingsParts.Highlight("Sniper > Sounds", { "sound", "snip" }), "|cFFFFFF00Snip|rer > |cFFFFFF00Sound|rs", "the parts found in yellow")
end)

H.test("settings search: every filter of the marketplace's tabs is an entry with its tooltip's text, no setting twice", function()
    local FM = Load()
    local have = {}
    for _, e in ipairs(FM.SettingsMarketIndex()) do
        local tip = e.tip
        if type(tip) == "function" then tip = tip() end
        H.eq(type(tip) == "string" and tip ~= "", true, "a tooltip: " .. e.path .. " > " .. e.label)
        H.eq(type(e.label), "string", "a label")
        have[e.market .. (e.filters and " window " or " row ") .. e.label] = true
    end
    for tab, keys in pairs(FM.FILTER_ROW) do
        for _, key in ipairs(keys) do H.eq(have[tab .. " row " .. FM.FILTER_OPTIONS[key].label], true, tab .. " " .. key) end
    end
    for _, tab in ipairs({ "picks", "latest", "flips", "learn", "levelup", "farm" }) do
        for _, opt in ipairs(FM.FILTER_ORDER) do
            if not opt.note and FM.FilterRowPresent(tab, opt.key) then
                local own = opt.setting and FM.SettingsPageKeys()[opt.setting] ~= nil
                H.eq(have[tab .. " window " .. (opt.title or opt.label)] == true, not own, tab .. " " .. opt.key)
            end
        end
    end
end)

H.test("settings search: two letters start it, no tab is selected, an empty box and Esc bring the tab back", function()
    local FM, world = Load()
    local SP = FM.SettingsParts
    local searches, Search = 0, SP.Search
    SP.Search = function(...)
        searches = searches + 1
        return Search(...)
    end
    FM.SettingsShowTab(3)
    world.Type("s")
    world.Type(" s ")
    world.Type("")
    H.eq(searches, 0, "nothing searched")
    H.eq(FM.SettingsResults(), nil, "no list")
    world.Type("sound")
    H.eq(searches, 1, "searched")
    H.eq(world.selected, 0, "no tab selected")
    for _, tab in ipairs(SP.tabs) do H.eq(tab.scroll:IsShown(), false, "hidden: " .. tab.name) end
    world.Type("sound ")
    H.eq(searches, 1, "the same words: the same results")
    world.Type("zzzz")
    H.same(Labels(FM.SettingsResults()), { "No setting found for \"zzzz\"" }, "nothing found")
    world.Type("")
    H.eq(FM.SettingsResults(), nil, "the list is gone")
    H.eq(FM.SettingsTab(), "Picks", "the tab of before")
    H.eq(SP.tabs[3].scroll:IsShown(), true, "shown again")
    H.eq(world.selected, 3, "and selected")
    world.Type("sound")
    world.box:SetFocus()
    world.box.scripts.OnEscapePressed(world.box)
    H.eq(world.box:GetText(), "", "Esc empties the box")
    H.eq(world.box:HasFocus(), false, "and leaves it, so the next Esc is the game's")
    H.eq(FM.SettingsResults(), nil, "the tab is back")
    world.Type("sound")
    UI.Fire(SP.tabs[6].button, "OnClick")
    H.eq(FM.SettingsResults(), nil, "a click on a tab opens it")
    H.eq(FM.SettingsTab(), "Sniper", "that one")
end)

H.test("settings search: a click opens the tab at the row and lights it for 2 seconds, the text stays for the next one", function()
    local FM, world = Load()
    local SP = FM.SettingsParts
    world.Type("vendor items sniper")
    local r = Has(FM.SettingsResults(), "Only snipe selected vendor items")
    local row = SP.page:CreateFontString()
    FM.SettingsResultFill(row, r)
    UI.Fire(row, "OnClick")
    local e = r.entry
    H.eq(FM.SettingsTab(), "Sniper", "its tab")
    H.eq(FM.SettingsResults(), nil, "the list makes room")
    local top = e.tab.scroll.scrolled
    H.eq(top > 0 and -e.top >= top and -e.top + e.high <= top + 500, true, "in view")
    local light
    for _, f in ipairs(world.frames) do if f.art then light = f end end
    H.eq(light:IsShown(), true, "lit")
    H.eq(light.height, e.high, "as high as the row")
    H.eq(world.timers[#world.timers][1], 2, "for 2 seconds")
    world.Later()
    H.eq(light:IsShown(), false, "then no more")
    H.eq(world.box:GetText(), "vendor items sniper", "the text stays")
    UI.Fire(world.box, "OnMouseDown")
    H.eq(Has(FM.SettingsResults(), e.label) ~= nil, true, "a click on the box brings the results back")
end)

H.test("settings search: a marketplace choice opens its tab, with the Filters window where it is there", function()
    local FM, world = Load()
    local opened = {}
    FM.OpenTableAt = function(tab, filters) opened[#opened + 1] = tab .. (filters and " filters" or "") end
    world.Type("profit")
    local results = FM.SettingsResults()
    local head
    for i, r in ipairs(results) do if r.head then head = i end end
    H.eq(results[head].head, "In the marketplace", "under their heading")
    for i, r in ipairs(results) do if r.entry then H.eq(r.entry.market ~= nil, i > head, "the page's first: " .. r.entry.label) end end
    FM.SettingsResultOpen(Has(results, "Profit: amount per pick").entry)
    local _, market = Find(FM, "exclude vendor flips")
    FM.SettingsResultOpen(Has(market, "Exclude vendor flips", "Picks: Filters").entry)
    FM.SettingsResultOpen(Has(market, "Exclude vendor flips", "Flip: the tab's row").entry)
    H.same(opened, { "picks", "picks filters", "flips" }, "what opened")
end)

H.test("settings search: a choice in the Filters window opens the window with the tab", function()
    local FM = Load()
    FM.FiltersDialogSync = function() end -- (the dialog itself: ui/Filters.lua's tests)
    FM.OpenTableAt("latest", true)
    H.eq(FM.TableShown(), true, "the marketplace is open")
    H.eq(FM.TableUI.CurrentTab().id, "latest", "on Craft")
    H.eq(FM.FiltersWanted(), true, "with its filters")
end)

H.test("settings search: a choice of Learn's recipes or of Items opens that list, whatever list was shown last", function()
    local FM = Load()
    FM.FiltersDialogSync = function() end
    FM.GetSettings().tableLearnList = "levelup"
    FM.OpenTableAt("learn", true)
    H.eq(FM.TableUI.CurrentTab().id, "learn", "Recipes, not Level up")
    H.eq(FM.FiltersWanted(), true, "with its filters")
    FM.GetSettings().tableItemsList = "watch"
    FM.OpenTable = function() end -- (its rows: ui/Database.lua's tests)
    FM.TableShown = function() return false end
    H.eq(FM.TableItemsList(), "watch", "the Watchlist shown last")
    FM.OpenTableAt("database")
    H.eq(FM.TableItemsList(), "all", "every item, not the Watchlist")
end)

H.test("settings search: the marketplace opens above the options, and is back in its layer when they close", function()
    local FM, world, env = Load()
    FM.FiltersDialogSync = function() end
    FM.OpenTableAt("latest")
    local window = env.ForeverMarketTable
    H.eq(FM.LayerLifted(window), true, "lifted")
    for _, fn in ipairs(FM.SettingsPage().hooks.OnHide) do fn(FM.SettingsPage()) end
    H.eq(FM.LayerLifted(window), false, "no more")
    H.eq(FM.TableShown(), true, "and still open")
    H.eq(world.box:GetText(), "", "the box is empty")
end)

H.test("settings search: what is greyed on its tab is greyed in the results, and follows a change", function()
    local FM, world = Load()
    local SP = FM.SettingsParts
    local row = SP.page:CreateFontString()
    local fonts = {}
    function row.CreateFontString()
        local fs = SP.page:CreateFontString()
        function fs:SetFontObject(font) self.font = font end
        fonts[#fonts + 1] = fs
        return fs
    end
    local function Font(label)
        FM.SettingsResultFill(row, Has(FM.SettingsResults(), label))
        return fonts[1].font
    end
    world.Type("sound")
    H.eq(Font("Enable offer sound"), "GameFontHighlight", "on")
    H.eq(Font("Sound channel"), "GameFontDisable", "greyed while the sound is off")
    FM.GetSettings().snipeOfferSound = true
    FM.RefreshSettingsPanel()
    H.eq(Font("Sound channel"), "GameFontHighlight", "no more")
    world.Type("profit")
    H.eq(Font("Profit: amount per pick"), "GameFontHighlight", "the marketplace on")
    FM.SetPartEnabled("market", false)
    FM.RefreshSettingsPanel()
    H.eq(Font("Profit: amount per pick"), "GameFontDisable", "the marketplace off")
end)

H.test("settings search: leaving the page empties the box; its tab is there the next time", function()
    local FM, world = Load()
    FM.SettingsShowTab(2)
    world.Type("sound")
    for _, fn in ipairs(FM.SettingsPage().hooks.OnHide) do fn(FM.SettingsPage()) end
    H.eq(world.box:GetText(), "", "empty")
    H.eq(FM.SettingsResults(), nil, "no results")
    H.eq(FM.SettingsTab(), "Marketplace", "the tab of before")
end)
