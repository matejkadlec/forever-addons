-- ForeverFreeMarket's help page, ui/Help.lua (FRV-449, analysis FRV-307: docs/foreverfreemarket-introduction.md, section 3).
-- Rules:
--   * six sections in their order (First steps, Tabs, Clicks and keys, Sniper, Commands, Words), every line read
--     from the help source (core/Guide.lua): ui/Help.lua names no tab, click or command of its own
--   * First steps marks a step done from the saved data (recipes read, a snapshot, a plan with a pick), none on a
--     fresh install; the key of step 3 as it is bound now, else its command
--   * Tabs: the groups in the strip's order, one line per tab of FM.TableTabs with what it needs, a tab hidden in
--     Settings > Tabs said so, then the three lists of Items
--   * Clicks and keys: every click under its section, a key binding as it is bound now or "not bound"
--   * Commands: by level, the first ones first and the diagnosis last; no alias
--   * the ? in the title bar, the sniper's ?, /ffm help and the About tab's button open and close it
--   * FRV-459: the About tab's Open help lifts the page above the settings until it closes (under every window
--     priority); a click closes the page only while it shows above the settings (lifted, or under Above all windows
--     however it was opened, FRV-472), a page the settings cover comes up instead
--   * FRV-459: while sniping runs, every section starts with the help source's note that the wheel buys over the page
-- The window's layout has no test: that is in-game QA

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"

-- The marketplace's tab tables (ui/table/*.lua) with what their files read, and the page
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/ItemList.lua", "trade/sources/",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/SkillUpData.lua",
    "trade/SkillUp.lua", "trade/Watch.lua", "trade/Buy.lua", "ui/Layers.lua", "ui/Watch.lua", "ui/Database.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua",
    "trade/Variants.lua", "ui/buy/", "ui/sell/", "ui/Auctions.lua", "ui/AuctionsKept.lua", H.MARKET_TABLE, "ui/Help.lua" }

-- The page loaded, with no key bound and the saved data of a fresh install
local function Page()
    local FM, env = H.LoadAddon(ADDON, FILES)
    local keys = {}
    env.GetBindingKey = function(binding) return keys[binding] end
    env.GetBindingText = function(key) return key end
    local r = {}
    FM.R = function() return r end
    FM.RecipesMissing = function() return "window" end
    FM.trade = nil
    return FM, env, keys, r
end

-- A section's lines of one kind
local function Of(lines, kind)
    local list = {}
    for _, line in ipairs(lines) do
        if line.kind == kind then list[#list + 1] = line end
    end
    return list
end

local function Terms(lines)
    local list = {}
    for _, line in ipairs(Of(lines, "line")) do list[#list + 1] = line.term end
    return list
end

local function Texts(lines, kind)
    local list = {}
    for _, line in ipairs(Of(lines, kind)) do list[#list + 1] = line.text end
    return list
end

H.test("help: eight sections in their order, each with lines; an unknown one has none", function()
    local FM = Page()
    local ids = {}
    for _, section in ipairs(FM.HELP_SECTIONS) do
        ids[#ids + 1] = section.id
        H.eq(#FM.HelpLines(section.id) > 0, true, section.id .. " has lines")
    end
    H.same(ids, { "steps", "tabs", "clicks", "sniper", "commands", "words", "settings", "shared" }, "the sections")
    H.same(FM.HelpLines("nosuch"), {}, "an unknown section")
end)

H.test("help: First steps marks a step done from the saved data, none on a fresh install", function()
    local FM, _, keys, r = Page()
    local function Marks()
        local marks = {}
        for i, line in ipairs(FM.HelpLines("steps")) do marks[i] = line.mark == nil and "-" or tostring(line.mark) end
        return table.concat(marks, " ")
    end
    H.eq(#FM.HelpLines("steps"), 8, "eight steps (the tutorial's the last, FRV-161)")
    -- a fresh install: the four steps with a mark are not done yet, the others have none
    H.eq(Marks(), "false false - - false - - false", "a fresh install")
    -- recipes read, then a snapshot, then a plan with a pick (the plan shown now)
    FM.RecipesMissing = function() return nil end
    H.eq(Marks(), "true false - - false - - false", "recipes read")
    r.last = { t = 12345 }
    H.eq(Marks(), "true true - - false - - false", "a snapshot")
    FM.trade = { picks = { { key = "1", extra = true } } }
    H.eq(Marks(), "true true - - false - - false", "a pick outside the plan is no plan")
    FM.trade = { picks = { { key = "1", extra = true }, { key = "2" } } }
    H.eq(Marks(), "true true - - true - - false", "a plan with a pick")
    -- after a /reload: the plan log tells (its 10th field "x..." for a pick outside the plan)
    FM.trade = nil
    r.plans = { "t1,Me,123,craft,5,100,50,80,1,x,,ppg" }
    H.eq(Marks(), "true true - - false - - false", "the log holds only a pick outside the plan")
    r.plans[2] = "t1,Me,456,craft,5,100,50,80,2,,,ppg"
    H.eq(Marks(), "true true - - true - - false", "the log holds a pick of a plan")
    r.plans = { "t1,Me,789,flip,5,100,50,80,1,e,under,ppg" }
    H.eq(Marks(), "true true - - true - - false", "a pick whose amount you set is in the plan")
    -- the tutorial once it was finished, also while it runs again (FRV-1283)
    r.plans = nil
    FM.Tour = function() return { state = "done" } end
    H.eq(Marks(), "true true - - false - - true", "the tutorial finished")
    FM.Tour = function() return { state = "active", finished = true } end
    H.eq(Marks(), "true true - - false - - true", "and begun again")
    -- step 3: the key as it is bound now, else the command
    H.eq(FM.HelpLines("steps")[3].text, "Type /ffm: the marketplace. Items works at once.", "no key bound")
    keys.FOREVERMARKET_TABLE = "U"
    H.eq(FM.HelpLines("steps")[3].text, "Press U: the marketplace. Items works at once.", "U bound")
    H.eq(FM.HelpLines("steps")[3].term, "3.", "numbered")
    H.eq(FM.HelpLines("steps")[8].text, "The tutorial shows you around in about three minutes: the button below, or /ffm tutorial.",
        "the last step names the tutorial")
end)

H.test("help: Tabs lists the groups and every tab in the strip's order with what it needs, then the lists of Items", function()
    local FM = Page()
    local lines = FM.HelpLines("tabs")
    local labels = {}
    for _, tab in ipairs(FM.TableTabs) do
        labels[#labels + 1] = tab.label
        -- Farm's details under it (FRV-902)
        for _, more in ipairs(FM.GUIDE.tabs[tab.id].more or {}) do labels[#labels + 1] = tab.label .. ": " .. more.name end
        -- Learn's Level up under Learn (FRV-539)
        if tab.id == "learn" then labels[#labels + 1] = "Learn > Level up" end
    end
    labels[#labels + 1], labels[#labels + 2], labels[#labels + 3] = "Watchlist", "Favorites", "Ignored"
    H.same(Terms(lines), labels, "every tab in the strip's order, Learn's Level up under Learn, then the three lists")
    local heads = Of(lines, "head")
    H.same(Texts(lines, "head"), { "Market", "Auction House", "Character", "Overview", "The lists of Items" }, "the headings")
    H.same(heads[1].color, { 1, 0.82, 0 }, "a group in its color")
    -- each group's line under its heading, each tab under its group
    H.eq(lines[1].kind .. lines[2].kind, "headnote", "a group's heading, then its line")
    for _, line in ipairs(Of(lines, "line")) do
        if line.term == "Upgrades" then H.eq(line.text:find("Needs Pawn.", 1, true) ~= nil, true, "Upgrades needs Pawn") end
        if line.term == "Sell" then H.eq(line.text:find("Needs the Auction House open.", 1, true) ~= nil, true, "Sell") end
        H.eq(line.text:find("hidden in the settings", 1, true), nil, line.term .. ": shown")
    end
    -- a tab hidden in Settings > Tabs is listed, and says so
    FM.TableTabChecked = function(id) return id ~= "farm" end
    for _, line in ipairs(Of(FM.HelpLines("tabs"), "line")) do
        local hidden = line.text:find("(hidden in the settings)", 1, true) ~= nil
        H.eq(hidden, line.term == "Farm", line.term .. ": hidden only when it is")
    end
end)

H.test("help: Clicks and keys lists every click under its section, the keys as they are bound now", function()
    local FM, _, keys = Page()
    local lines = FM.HelpLines("clicks")
    H.eq(#Of(lines, "line"), #FM.GUIDE.clicks, "every click once")
    local names = {}
    for _, section in ipairs(FM.GUIDE.clickSections) do names[#names + 1] = section.name end
    H.same(Texts(lines, "head"), names, "the sections in their order")
    -- the two keys: "not bound" while no key is bound, the key once one is
    H.eq(Terms(lines)[1] .. " / " .. Terms(lines)[2], "not bound / not bound", "keys cleared")
    keys.FOREVERMARKET_TABLE, keys.FOREVERMARKET_SNIPE = "U", "SHIFT-Y"
    lines = FM.HelpLines("clicks")
    H.eq(Terms(lines)[1] .. " / " .. Terms(lines)[2], "U / SHIFT-Y", "the keys bound now")
    -- a row click names its tabs by their labels
    local found = false
    for _, line in ipairs(Of(lines, "line")) do
        if line.term == "Ctrl+LMB" and line.text:find("profession window on the recipe", 1, true) then
            found = true
            H.eq(line.text:find("On Craft, Flip, Learn, Level up, Items, Watchlist, Favorites and Ignored.", 1, true) ~= nil,
                true, "Ctrl+click's tabs")
        end
    end
    H.eq(found, true, "the recipe's click")
    -- a click you changed is the one in use, one without a click "not bound" (FRV-709)
    local function TermOf(text)
        for _, line in ipairs(Of(FM.HelpLines("clicks"), "line")) do
            if line.text:find(text, 1, true) then return line.term end
        end
    end
    H.same({ TermOf("Opens the item's price watch"), TermOf("Freezes the pick's plan") }, { "not bound", "Alt+LMB" }, "the defaults")
    FM.SetClickBinding("row.watch", "ALT-BUTTON3")
    FM.SetClickBinding("pick.freeze", "NONE")
    H.same({ TermOf("Opens the item's price watch"), TermOf("Freezes the pick's plan") }, { "Alt+MMB", "not bound" },
        "as bound now")
    -- the action key at the Auction House is its setting's (FRV-505)
    local key = "presses the main button of the tab"
    H.eq(TermOf(key), "SPACE", "the default")
    FM.SetAHKey("CTRL-F")
    H.eq(TermOf(key), "CTRL-F", "another one")
    FM.SetAHKey(nil)
    H.eq(TermOf(key), "not bound", "off")
end)

-- FRV-901: Auto-refresh's entry names the data feed only while the feed's AddOn is installed
H.test("help: no click names the data feed without its AddOn", function()
    local FM = Page()
    local installed = false
    FM.FeedInstalled = function() return installed end
    local function Feeds()
        local n = 0
        for _, line in ipairs(FM.HelpLines("clicks")) do if line.text:find("%f[%w]feed%f[%W]") then n = n + 1 end end
        return n
    end
    H.eq(Feeds(), 0, "without it")
    installed = true
    H.eq(Feeds(), 1, "with it: Auto-refresh")
end)

H.test("help: Sniper, Commands by level, Words with their sentences", function()
    local FM = Page()
    local sniper = FM.HelpLines("sniper")
    H.eq(#sniper, 7, "the sniper's seven lines (FRV-506: max units; FRV-560: sounds)")
    H.eq(sniper[1].text, FM.GUIDE.sniper[1], "the source's line")
    H.eq(sniper[5].term, "5.", "numbered")

    local commands = FM.HelpLines("commands")
    H.same(Texts(commands, "head"), { "To start with", "More", "What is stored and why" }, "the levels")
    local level, order, count = {}, { first = 1, more = 2, debug = 3 }, 0
    for _, entry in ipairs(FM.GUIDE.commands) do
        if not entry.alias then level["/ffm" .. (FM.GuideCommandLine(entry) ~= "" and (" " .. FM.GuideCommandLine(entry)) or "")] = entry.level end
    end
    local last = 0
    for _, line in ipairs(Of(commands, "line")) do
        count = count + 1
        local at = order[level[line.term]]
        H.eq(at ~= nil and at >= last, true, line.term .. ": ordered by level")
        last = at or last
    end
    H.eq(count, 30, "every command, no alias")
    H.eq(Terms(commands)[1], "/ffm", "the bare command first")

    local words = FM.HelpLines("words")
    H.eq(#words, #FM.GUIDE.words, "every word")
    for _, line in ipairs(words) do
        H.eq(line.text:find("[%.!?]$") ~= nil, true, line.term .. ": a sentence")
    end
    H.eq(words[1].term, "Latest snapshot", "the first word")
end)

H.test("help: the window opens and closes from the ?, the sniper's ?, /ffm help and the About tab", function()
    local FM, env = Page()
    H.eq(FM.HelpShown(), false, "closed at first")
    FM.HelpToggle()
    H.eq(FM.HelpShown(), true, "the ? opens it")
    H.eq(env.UISpecialFrames[#env.UISpecialFrames], "ForeverMarketHelp", "Esc closes it")
    -- drawn on show (the stubs run no OnShow): every section draws
    local f = env.ForeverMarketHelp
    for _, section in ipairs(FM.HELP_SECTIONS) do
        f.section = section.id
        f.scripts.OnShow(f)
        H.eq(f.section, section.id, section.id .. " drawn")
    end
    FM.HelpToggle()
    H.eq(FM.HelpShown(), false, "again closes it")
    FM.HelpOpen("words")
    H.eq(FM.HelpShown() and f.section, "words", "opened on a section")

    -- the ways in call it: the title bar's ?, the sniper's ?, /ffm help (with its list in the chat), the About tab
    local source = function(file) return assert(io.open(ADDON .. "/" .. file, "r")):read("*a") end
    H.eq(H.MarketTableSource():find('help:SetScript("OnClick", function() FM.HelpToggle() end)', 1, true) ~= nil, true,
        "the title bar's ?")
    H.eq(source("ui/sniper/Frame.lua"):find('FM.HelpToggle("sniper")', 1, true) ~= nil, true, "the sniper's ?")
    H.eq(source("ui/settings/Tabs.lua"):find('Button(g, "Open help", 130, function() if FM.HelpFromSettings then FM.HelpFromSettings() end end', 1, true) ~= nil,
        true, "the About tab")
    local S, senv = H.LoadAddon(ADDON, { "core/Core.lua", "core/SlashCommands.lua" })
    local toggled = 0
    S.HelpToggle = function() toggled = toggled + 1 end
    S.RegisterSlashCommands()
    local printed = #senv.printed
    senv.SlashCmdList.FOREVERFREEMARKET("help")
    H.eq(toggled, 1, "/ffm help opens it")
    H.eq(#senv.printed - printed, 31, "and prints its list")
end)

-- The page with the window layers (ui/Layers.lua) and the saved settings, Marketplace window priority as given
local function PageWithLayers(priority)
    local FM, env = H.LoadAddon(ADDON, FILES)
    env.ForeverMarketDB = { settings = { windowMarket = priority } }
    FM.InitializeSavedData()
    env.GetBindingKey = function() return nil end
    env.GetBindingText = function(key) return key end
    local r = {}
    FM.R = function() return r end
    FM.RecipesMissing = function() return "window" end
    FM.trade = nil
    return FM, env
end

H.test("help: Open help on the About tab lifts the page above the settings until it closes (FRV-459)", function()
    for _, priority in ipairs({ "standard", "vanilla", "anything" }) do
        local FM, env = PageWithLayers(priority)
        FM.HelpFromSettings()
        local f = env.ForeverMarketHelp
        H.eq(FM.HelpShown(), true, priority .. ": opened")
        H.eq(FM.LayerLifted(f), true, priority .. ": lifted")
        H.eq(f:GetFrameStrata(), "DIALOG", priority .. ": above the settings panel's HIGH layer")
        FM.HelpFromSettings()
        H.eq(FM.HelpShown(), false, priority .. ": a second click closes it")
        FM.LayerHidden(f) -- the client runs the window's hooked OnHide
        H.eq(FM.LayerLifted(f), false, priority .. ": closed: the lift ends")
        -- opened from the marketplace's ?: in its layer, which the settings cover under Standard and Above the game's windows
        FM.HelpToggle()
        H.eq(FM.LayerLifted(f), false, priority .. ": the ? does not lift it")
        H.eq(f:GetFrameStrata(), ({ standard = "MEDIUM", vanilla = "HIGH", anything = "DIALOG" })[priority],
            priority .. ": the Marketplace's layer")
        FM.HelpFromSettings()
        if priority == "anything" then
            -- its layer is above the settings already: one click closes it (FRV-472)
            H.eq(FM.HelpShown(), false, priority .. ": Open help closes a page shown above the settings at once")
            FM.LayerHidden(f)
            FM.HelpFromSettings()
            H.same({ FM.HelpShown(), FM.LayerLifted(f) }, { true, true }, priority .. ": and opens it again, lifted")
        else
            H.eq(FM.HelpShown(), true, priority .. ": Open help over a page the settings cover brings it up, not closes it")
            H.eq(FM.LayerLifted(f) and f:GetFrameStrata(), "DIALOG", priority .. ": lifted now")
        end
    end
end)

H.test("help: while sniping runs every section starts with the note that the wheel buys over the page (FRV-459)", function()
    local FM, env = Page()
    local active = false
    FM.SnipeIsActive = function() return active end
    for _, section in ipairs(FM.HELP_SECTIONS) do
        H.eq(FM.HelpLines(section.id)[1].text ~= FM.GUIDE.helpWheel, true, section.id .. ": no note while sniping is off")
    end
    active = true
    for _, section in ipairs(FM.HELP_SECTIONS) do
        local first = FM.HelpLines(section.id)[1]
        H.same({ first.kind, first.text }, { "note", FM.GUIDE.helpWheel }, section.id .. ": the note first")
    end
    H.eq(FM.GUIDE.helpWheel:find("Shift + mouse wheel", 1, true) ~= nil and FM.GUIDE.helpWheel:find("scroll bar", 1, true) ~= nil,
        true, "it names Shift + mouse wheel and the scroll bar")
    H.eq(#FM.HelpLines("sniper"), 8, "the note, then the sniper's seven lines")
    H.eq(#FM.HelpLines("nope"), 0, "an unknown section still has none")
    FM.HelpOpen("sniper")
    local f = env.ForeverMarketHelp
    f.scripts.OnShow(f)
    H.eq(f.wheelNote, true, "the window drawn with the note")
    active = false
    f.scripts.OnShow(f)
    H.eq(f.wheelNote, false, "and without it once sniping stopped")
end)

-- FRV-1283: the tutorial's buttons under First steps
H.test("help: First steps has the tutorial's buttons under its lines, no other section; a click closes the page", function()
    local files = { unpack(FILES) }
    files[#files + 1] = "ui/TourCover.lua"
    files[#files + 1] = "ui/Tour.lua"
    local FM, env = H.LoadAddon(ADDON, files)
    env.ForeverMarketDB = { settings = {} }
    FM.InitializeSavedData()
    env.GetBindingKey = function() return nil end
    FM.HelpOpen("steps")
    local f = env.ForeverMarketHelp
    local bottom
    function f.scroll:SetPoint(point, _, _, _, y) if point == "BOTTOMRIGHT" then bottom = y end end
    for _, section in ipairs(FM.HELP_SECTIONS) do
        f.section = section.id
        f.scripts.OnShow(f)
        H.same({ f.foot:IsShown(), bottom }, { section.id == "steps", section.id == "steps" and 44 or 12 }, section.id)
    end
    f.section = "steps"
    f.scripts.OnShow(f)
    local foot = f.foot
    local function Now() return { foot.start.text, foot.go:IsShown(), foot.note.text } end
    H.same(Now(), { "Begin tutorial", false, "" }, "never begun")
    foot.start.scripts.OnClick(foot.start)
    H.same({ FM.HelpShown(), FM.Tour().step }, { false, "go-to-ah" }, "Begin closes the page")
    -- closed at a step of the Auction House, the page open: both buttons at once, Continue says what is missing
    FM.HelpOpen("steps")
    FM.Tour().step = "first-scan"
    FM.TourCommand("stop")
    H.same(Now(), { "Start over", true, "" }, "begun and closed")
    foot.go.scripts.OnClick(foot.go)
    H.same({ FM.HelpShown(), Now() }, { true, { "Start over", true, "Open the Auction House to go on." } }, "the page stays")
    -- finished while the page is open: one button again, the last step done
    FM.Tour().step = "done"
    FM.TourNext(FM.Tour(), {})
    FM.RefreshTourButtons()
    H.same(Now()[1], "Begin tutorial", "finished")
    H.eq(f.fonts[8].text:find("done|r", 1, true) ~= nil, true, "its line says done")
end)

H.test("help: ui/Help.lua names no tab, click or command of its own", function()
    local FM = Page()
    local text = assert(io.open(ADDON .. "/ui/Help.lua", "r")):read("*a")
    -- its own ids: the sections and the levels of Commands
    local own = { steps = true, tabs = true, clicks = true, sniper = true, commands = true, words = true, settings = true, shared = true, first = true,
        more = true, debug = true, table = true, string = true, number = true, -- and Lua's type names
        market = true } -- the Marketplace window's layer (FM.LayerRegister)
    local names = {}
    for id in pairs(FM.GUIDE.tabs) do names[#names + 1] = id end
    for _, entry in ipairs(FM.GUIDE.clicks) do names[#names + 1] = entry.id end
    for _, entry in ipairs(FM.GUIDE.commands) do
        if entry.word ~= "" then names[#names + 1] = entry.word end
    end
    for _, name in ipairs(names) do
        if not own[name] then H.eq(text:find('"' .. name .. '"', 1, true), nil, name .. ": not in ui/Help.lua") end
    end
end)
