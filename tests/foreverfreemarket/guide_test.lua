-- ForeverFreeMarket's help source, core/Guide.lua (FRV-448, analysis FRV-307: docs/foreverfreemarket-introduction.md,
-- section 5). Rules:
--   * one table lists every tab and list of Items, every group of the tab strip, every key binding, every click,
--     modified click, mouse gesture and key, every /ffm word and the sniper's help lines; tables only, no client call
--   * a tab, a list of Items, a <Binding> of Bindings.xml or a /ffm word without its entry (or an entry without it)
--     fails here: each check below is shown failing once on a doctored copy
--   * /ffm runs from a handler per word, and /ffm help lists the same 25 lines as before, built from the entries
--   * Settings > Tabs, the default keys and the sniper's ? read the source
--   * (FRV-450) every hint line of a tooltip is built by FM.GuideHint, none is written by hand, and every line of the
--     AddOn's own Lua files that reads a modifier or a gesture carries a "-- guide: <ids>" marker (or "-- guide: none,
--     <why>"); every id a marker or a FM.GuideHint call names exists, and every click entry that is not the shared
--     file's is named by one. What the scan cannot see: a new meaning under a line already marked (a new branch of
--     OnRowClick) needs its entry by the rule; the marker's ids are what a reviewer reads

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"

-- The source alone, in an environment that has nothing of the client: a call to one would fail
local function GuideAlone()
    local FM = {}
    for _, file in ipairs({ "core/Guide.lua", "core/Clicks.lua" }) do -- the registry of the row clicks with it (FRV-709)
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, { ipairs = ipairs, type = type, tonumber = tonumber })
        chunk("ForeverFreeMarket", FM)
    end
    return FM
end

-- The marketplace's tab tables (ui/table/*.lua) with what their files read
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/ItemList.lua", "trade/sources/",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/SkillUpData.lua",
    "trade/SkillUp.lua", "trade/Watch.lua", "trade/Buy.lua", "ui/Watch.lua", "ui/Database.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua",
    "trade/Variants.lua", "ui/buy/", "ui/sell/", "ui/Auctions.lua", "ui/AuctionsKept.lua", "trade/Ranks.lua", "trade/Leveling.lua", "trade/LevelSpans.lua", "ui/LevelUp.lua", "ui/LevelTicks.lua", H.MARKET_TABLE }

local function Sorted(set)
    local list = {}
    for key in pairs(set) do list[#list + 1] = key end
    table.sort(list)
    return list
end

-- What is in one set and not in the other, both ways, as "<what> <id>: <why>" lines
local function BothWays(have, entries, what)
    local problems = {}
    for _, id in ipairs(Sorted(have)) do
        if entries[id] == nil then problems[#problems + 1] = what .. " " .. id .. ": no entry" end
    end
    for _, id in ipairs(Sorted(entries)) do
        if not have[id] then problems[#problems + 1] = what .. " " .. id .. ": an entry, but none in the AddOn" end
    end
    return problems
end

---------------------------------------------------------------- the checks

-- Tabs: the ids of FM.TableTabs and the lists of Items (TAB_BY_ID's listOf entries, not the Gear views of Favorites
-- and Ignored) against GUIDE.tabs; every group of the strip against GUIDE.groups; every entry has its sentence
local function TabProblems(tabs, tabById, strip, guide)
    local ids, groups = {}, {}
    for _, t in ipairs(tabs) do ids[t.id] = true end
    for id, t in pairs(tabById) do
        if t.listOf and not t.gearView then ids[id] = true end
    end
    for _, g in ipairs(strip.groups) do groups[g.id] = true end
    local problems = BothWays(ids, guide.tabs, "tab")
    for _, p in ipairs(BothWays(groups, guide.groups, "group")) do problems[#problems + 1] = p end
    for _, set in ipairs({ guide.tabs, guide.groups }) do
        for _, id in ipairs(Sorted(set)) do
            if type(set[id].text) ~= "string" or set[id].text == "" then problems[#problems + 1] = id .. ": no text" end
        end
    end
    return problems
end

-- Key bindings: the <Binding name="..."> entries of Bindings.xml (as text) against GUIDE.keys; each has its
-- BINDING_NAME_ global and a text; one with a default key the command that does the same
local function KeyProblems(xml, guide, env)
    local names = {}
    for name in xml:gmatch('<Binding%s+name="([%w_]+)"') do names[name] = true end
    local problems = BothWays(names, guide.keys, "binding")
    for _, name in ipairs(Sorted(guide.keys)) do
        local entry = guide.keys[name]
        if type(env["BINDING_NAME_" .. name]) ~= "string" then problems[#problems + 1] = name .. ": no BINDING_NAME_ global" end
        if entry.key ~= nil and (type(entry.key) ~= "string" or entry.key == "") then problems[#problems + 1] = name .. ": no default key" end
        if type(entry.text) ~= "string" then problems[#problems + 1] = name .. ": no text" end
        if entry.key and type(entry.command) ~= "string" then problems[#problems + 1] = name .. ": no command" end
    end
    return problems
end

local LEVELS = { first = true, more = true, debug = true }

-- Commands: the handler table's words against GUIDE.commands (aliases too), both ways; an alias names a command;
-- every command has its text and level; on and off right after the bare entry, help last (addons/AGENTS.md)
local function CommandProblems(handlers, commands)
    local words, main, lines = {}, {}, {}
    for _, entry in ipairs(commands) do
        if words[entry.word] then return { "word '" .. entry.word .. "': twice" } end
        words[entry.word] = entry
        if not entry.alias then
            main[entry.word] = true
            lines[#lines + 1] = entry.word
        end
    end
    local problems = BothWays(handlers, words, "word")
    for _, entry in ipairs(commands) do
        if entry.alias then
            if not main[entry.alias] then problems[#problems + 1] = "word '" .. entry.word .. "': an alias of no command" end
        elseif type(entry.text) ~= "string" or not LEVELS[entry.level] then
            problems[#problems + 1] = "word '" .. entry.word .. "': no text or level"
        end
    end
    if table.concat(lines, " ", 1, math.min(3, #lines)) ~= " on off" then
        problems[#problems + 1] = "on and off do not follow the bare entry"
    end
    if lines[#lines] ~= "help" then problems[#problems + 1] = "help is not last" end
    return problems
end

-- Clicks: every entry has an id (once), where, keys, text and a section of the help page; the tabs and the binding it
-- names exist; every tab and list with rows is named by a plain click of the rows
local function ClickProblems(guide, tabIds, list)
    local problems, seen, sections, plain, actions = {}, {}, {}, {}, {}
    for _, action in ipairs(list) do actions[action.id] = action end
    for _, s in ipairs(guide.clickSections) do sections[s.id] = true end
    for i, entry in ipairs(guide.clicks) do
        local id = entry.id
        if type(id) ~= "string" then
            problems[#problems + 1] = "click " .. i .. ": no id"
        else
            if seen[id] then problems[#problems + 1] = "click " .. id .. ": twice" end
            seen[id] = true
            -- an action's keys are its binding's (FRV-709): none written down, and the action exists
            if entry.action and entry.keys then problems[#problems + 1] = "click " .. id .. ": keys beside its action" end
            if entry.action and not actions[entry.action] then problems[#problems + 1] = "click " .. id .. ": an unknown action" end
            -- nor of a key binding without a default key (FRV-713)
            local bound = entry.binding and guide.keys[entry.binding]
            -- nor of the action key at the Auction House, a setting (FRV-505)
            if entry.setting and entry.keys then problems[#problems + 1] = "click " .. id .. ": keys beside its setting" end
            local live = entry.action or entry.setting or bound and not bound.key
            for _, field in ipairs({ "where", live and "where" or "keys", "text" }) do
                if type(entry[field]) ~= "string" or entry[field] == "" then
                    problems[#problems + 1] = "click " .. id .. ": no " .. field
                end
            end
            if not sections[entry.section] then problems[#problems + 1] = "click " .. id .. ": no section" end
            if entry.binding and not guide.keys[entry.binding] then
                problems[#problems + 1] = "click " .. id .. ": an unknown binding"
            end
            for _, tab in ipairs(entry.tabs or {}) do
                if not tabIds[tab] then problems[#problems + 1] = "click " .. id .. ": an unknown tab " .. tab end
                if entry.section == "rows" and entry.keys == "LMB" then plain[tab] = true end
            end
        end
    end
    -- every action of core/Clicks.lua has its entry, which names it
    for _, action in ipairs(list) do
        local found = false
        for _, entry in ipairs(guide.clicks) do found = found or (entry.id == action.guide and entry.action == action.id) end
        if not found then problems[#problems + 1] = "action " .. action.id .. ": no entry" end
        for _, tab in ipairs(action.tabs or {}) do
            if not tabIds[tab] then problems[#problems + 1] = "action " .. action.id .. ": an unknown tab " .. tab end
        end
    end
    for _, tab in ipairs(Sorted(tabIds)) do
        if tabIds[tab] == "rows" and not plain[tab] then problems[#problems + 1] = "tab " .. tab .. ": no plain click" end
    end
    return problems
end

-- The marketplace loaded: its tabs, the strip, and the tab ids ("rows" for a tab or list with rows, true for one
-- without: Profit's graph)
local function Tabs()
    local FM = H.LoadAddon(ADDON, TABLE_FILES)
    local T = FM.TableUI
    local ids = {}
    for _, t in ipairs(FM.TableTabs) do ids[t.id] = t.graph and true or "rows" end
    for id, t in pairs(T.TAB_BY_ID) do
        if t.listOf and not t.gearView then ids[id] = "rows" end
    end
    return FM, T, ids
end

local function Copy(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end

---------------------------------------------------------------- the source

H.test("guide: the source loads alone, with nothing of the client", function()
    local FM = GuideAlone()
    for _, part in ipairs({ "tabs", "lists", "groups", "keys", "clicks", "commands", "sniper", "steps", "words" }) do
        H.eq(type(FM.GUIDE[part]), "table", part)
    end
    H.eq(#FM.GUIDE.sniper, 7, "the sniper's seven lines (FRV-506: max units; FRV-558, FRV-560: price thresholds, sounds)")
    H.eq(FM.GuideKeys("row.sticky"), "Ctrl+Alt+LMB", "a click by its id")
    H.eq(FM.GuideKeys("row.watch"), nil, "an action without a click")
    H.eq(FM.GuideClick("no.such"), nil, "an unknown id")
    -- the help page's First steps and Words (FRV-449): eight steps (the tour's the last, FRV-161), each word once with
    -- its sentence
    H.eq(#FM.GUIDE.steps, 8, "eight steps")
    H.eq(FM.GUIDE.steps[8].text, "The tutorial shows you around in about three minutes: the button below, or /ffm tutorial.",
        "the last step names the tutorial")
    local seen = {}
    for i, entry in ipairs(FM.GUIDE.words) do
        H.eq(type(entry.id) == "string" and not seen[entry.id], true, "word " .. i .. ": an id, once")
        H.eq(type(entry.word) == "string" and type(entry.text) == "string" and entry.text ~= "", true, "word " .. i)
        seen[entry.id] = true
    end
    H.eq(FM.GuideWordTip("ppg"), "PPG: profit per 1g invested (materials, or what you buy to resell).", "a word's tooltip")
    H.eq(FM.GuideWordTip("perAuction", "More."), "Sold per auction: only stackable items can be sniped. More.", "with more after it")
end)

H.test("guide: every tab and list of Items has its entry, every group its line, and no entry is left over", function()
    local FM, T = Tabs()
    local strip = { groups = FM.TableTabGroups(true) } -- every group, the Auction House window's too (FRV-808)
    H.same(TabProblems(FM.TableTabs, T.TAB_BY_ID, strip, FM.GUIDE), {}, "the tabs")
    -- the Gear views of Favorites and Ignored are views of those lists, no lists of their own
    H.eq(FM.GUIDE.tabs.favsGear, nil, "no entry for a Gear view")
    -- GUIDE.lists, the help page's order of the lists, holds each list of Items once (FRV-449); GUIDE.tabLists each list
    -- of another tab under its tab (Learn's Level up, FRV-539)
    local lists, listed, others, otherListed = {}, {}, {}, {}
    for id, t in pairs(T.TAB_BY_ID) do
        if t.listOf == "database" and not t.gearView then lists[#lists + 1] = id end
        if t.listOf and t.listOf ~= "database" then others[#others + 1] = t.listOf .. ">" .. id end
    end
    for i, id in ipairs(FM.GUIDE.lists) do listed[i] = id end
    for tabId, ids in pairs(FM.GUIDE.tabLists) do
        for _, id in ipairs(ids) do otherListed[#otherListed + 1] = tabId .. ">" .. id end
    end
    table.sort(lists)
    table.sort(listed)
    table.sort(others)
    table.sort(otherListed)
    H.same(listed, lists, "the lists of Items in GUIDE.lists")
    H.same(otherListed, others, "the lists of the other tabs in GUIDE.tabLists")
    H.same(others, { "learn>levelup" }, "Learn's Level up")
    -- a tab added without its entry fails, and so do a list of Items and a group
    local tabs = Copy(FM.TableTabs)
    tabs[#tabs + 1] = { id = "invest", group = "market" }
    H.same(TabProblems(tabs, T.TAB_BY_ID, strip, FM.GUIDE), { "tab invest: no entry" }, "a new tab")
    local byId = Copy(T.TAB_BY_ID)
    byId.wishlist = { id = "wishlist", listOf = "database" }
    H.same(TabProblems(FM.TableTabs, byId, strip, FM.GUIDE), { "tab wishlist: no entry" }, "a new list of Items")
    strip = { groups = Copy(strip.groups) }
    strip.groups[#strip.groups + 1] = { id = "trade" }
    H.same(TabProblems(FM.TableTabs, T.TAB_BY_ID, strip, FM.GUIDE), { "group trade: no entry" }, "a new group")
    -- and an entry whose tab is gone
    local guide = { tabs = Copy(FM.GUIDE.tabs), groups = FM.GUIDE.groups }
    guide.tabs.vendor = { text = "The vendor tab until 1.88." }
    H.same(TabProblems(FM.TableTabs, T.TAB_BY_ID, { groups = FM.TableTabGroups(true) }, guide), { "tab vendor: an entry, but none in the AddOn" },
        "an entry without its tab")
end)

H.test("guide: every key binding of Bindings.xml has its entry, and the default key given is the entry's", function()
    local xml = assert(io.open(ADDON .. "/Bindings.xml", "r")):read("*a")
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "ForeverFreeMarket.lua" })
    H.same(KeyProblems(xml, FM.GUIDE, env), {}, "the bindings")
    local more = xml:gsub("</Bindings>", '<Binding name="FOREVERMARKET_SCAN" category="x">x();</Binding></Bindings>')
    H.same(KeyProblems(more, FM.GUIDE, env), { "binding FOREVERMARKET_SCAN: no entry" }, "a binding added without its entry")

    -- GiveDefaultKey binds the entries' keys: a source with other letters gives those (keyline_test.lua's client)
    local G, genv = H.LoadAddon(ADDON, { "core/Core.lua" })
    G.GUIDE.keys.FOREVERMARKET_TABLE.key, G.GUIDE.keys.FOREVERMARKET_SNIPE.key = "N", "M"
    local chunk = assert(loadfile(ADDON .. "/ForeverFreeMarket.lua"))
    setfenv(chunk, genv)
    chunk("ForeverFreeMarket", G)
    local keys, actions = {}, {}
    genv.GetBindingKey = function(action) return keys[action] end
    genv.GetBindingAction = function(key) return actions[key] or "" end
    genv.GetBindingName = function(action) return action end
    genv.GetBindingText = function(key) return key end
    genv.set = {}
    genv.SetBinding = function(key, action)
        genv.set[#genv.set + 1] = key .. "=" .. action
        keys[action], actions[key] = key, action
        return true
    end
    genv.SaveBindings = function() end
    genv.Enum = { BindingSet = { Account = 1, Character = 2 } }
    genv.GetCurrentBindingSet = function() return 1 end
    G.RegisterSlashCommands, G.RegisterSettingsPanel = function() end, function() end
    G.R = function() return {} end
    genv.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    genv.FireEvent("PLAYER_ENTERING_WORLD")
    genv.FlushTimers()
    H.same(genv.set, { "N=FOREVERMARKET_TABLE", "M=FOREVERMARKET_SNIPE" }, "the keys of the entries")
end)

H.test("guide: every /ffm word has its handler and its entry, on and off after the bare entry, help last", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua", "core/SlashCommands.lua" })
    H.same(CommandProblems(FM.SLASH_SUBCOMMANDS, FM.GUIDE.commands), {}, "the commands")
    H.eq(#FM.GUIDE.commands, 34, "34 words, table, config, include and tour among them (tour since FRV-161, tutorial since FRV-1283, debug since FRV-793, share since FRV-819, record since FRV-1042)")
    -- a word with a handler and no entry fails, and so does an entry without a handler
    local handlers = Copy(FM.SLASH_SUBCOMMANDS)
    handlers.frobnicate = { handler = function() end }
    H.same(CommandProblems(handlers, FM.GUIDE.commands), { "word frobnicate: no entry" }, "a word added without its entry")
    handlers = Copy(FM.SLASH_SUBCOMMANDS)
    handlers.held = nil
    H.same(CommandProblems(handlers, FM.GUIDE.commands), { "word held: an entry, but none in the AddOn" },
        "an entry without its handler")
    -- help moved up: the order fails
    local commands = {}
    for _, entry in ipairs(FM.GUIDE.commands) do
        if entry.word ~= "help" then commands[#commands + 1] = entry end
    end
    table.insert(commands, 2, { word = "help", text = "This list", level = "first" })
    H.same(CommandProblems(FM.SLASH_SUBCOMMANDS, commands), { "on and off do not follow the bare entry", "help is not last" },
        "help right after the bare entry")
end)

-- The help list before FRV-448 (FM.HELP_LINES, FRV-255), written out: the source keeps every line as it was, help's
-- with the help page since FRV-449, market's ("the marketplace" for "the market table") and wipe's (it deletes your own
-- logs too) since FRV-427, tour's since FRV-161, perf's since FRV-564, debug's since FRV-793, share's since FRV-819, record's since FRV-1042 (and off's names the shared channel)
local HELP_BEFORE = {
    { "", "Open or close the marketplace" },
    { "on", "Turn the marketplace and the sniper on" },
    { "off", "Turn the marketplace and the sniper off (the scans, logs and tooltips go on, the shared channel is left)" },
    { "market <on|off>", "Turn the marketplace on or off: its window and its plan" },
    { "sniper <on|off>", "Turn the sniper on or off: its window and its searches" },
    { "snipe", "Open or close the sniper window (sniping runs while it is open at the AH)" },
    { "upgrades", "Open the marketplace on Upgrades: gear on the AH that beats what you wear (needs Pawn)" },
    { "watch <item link or ID>", "Watch an item's price: its price watch (or right-click a row > Watch item price...)" },
    { "watchlist", "Open the marketplace on the Watchlist: your price watches" },
    { "status", "What is stored, last scans" },
    { "scan", "Deep scan now (AH open, once per 15 min)" },
    { "scanlog [n]", "The last deep scan attempts (10 without n): what the AH was busy with and what came back" },
    { "perf [on|off]", "What started the last computings of the marketplace, with Auto-refresh on or off and whether each made a new Picks plan; how long the last one and the last gear scoring took, step by step, and the last ones by kind and by what started them; on: a chat line after each one" },
    { "debug layout|market", "layout: lists every text that reaches past the edge of a window you have open; market: whether the Market Data AddOn's prices are used, of which Auction House, or why not" },
    { "share [probe]", "Shared market data: whether sharing is on and the channel joined, what was sent and received and how many players were heard; probe tests how many messages the game lets through" },
    { "record [note]", "Save your last minutes at the Auction House (your clicks, what was asked, what came back, what Buying, Selling and Cancelling said) for a report of a problem; then /reload and name the number it gives" },
    { "exclude / include <item links or IDs>", "Ignore items in the marketplace and its picks (or right-click a row > Ignore this item)" },
    { "excluded", "List ignored items" },
    { "chars", "Your characters on this realm and faction: gold, last seen, saved bags, bank and mailbox" },
    { "forget <name>", "Forget a deleted, renamed or moved character (its logs stay); also in the character dropdowns" },
    { "item <item link or ID>", "Market summary of one item (and your crafts of it) and its history window" },
    { "held", "What the Profit tab's \"Held from the AH\" is made of, now and in its last readings, and what it leaves out as your own use" },
    { "tooltip <on|off>", "Show Forever Free Market's lines on item tooltips" },
    { "autoscan <on|off>", "Deep scan when the AH opens" },
    { "rescan <on|off>", "Deep scan again every 15 min while the AH is open" },
    { "auctionator <on|off>", "Feed Auctionator from Forever Free Market" },
    { "options", "Open the settings panel" },
    { "tutorial [restart / stop]", "The tutorial: begins it, or continues one you did not finish (also in the settings and on the help page's First steps)" },
    { "wipe confirm", "Delete all data of this realm and faction: the market data, your own logs, the Profit history, your picks and the sniper's list" },
    { "help", "This list, and the help page" },
}

H.test("guide: /ffm help lists the same 30 lines as before, built from the entries; table and config still work", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/SlashCommands.lua" })
    H.same(FM.HELP_LINES, HELP_BEFORE, "the help list")
    local opened, settings = 0, 0
    FM.ToggleTable = function() opened = opened + 1 end
    FM.OpenSettings = function() settings = settings + 1 end
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
    slash("")
    slash("  TABLE ")
    slash("config")
    slash("options")
    H.same({ opened, settings }, { 2, 2 }, "the bare command and table, options and config")
    local printed = #env.printed
    slash("help")
    H.eq(env.printed[printed + 1]:find("Available commands", 1, true) ~= nil, true, "help: the list")
    H.eq(#env.printed - printed, 31, "the heading and its 30 lines")
    -- an unknown word: the error of addons/AGENTS.md since FRV-427 (the help until then)
    printed = #env.printed
    slash("nosuchword")
    H.eq(#env.printed - printed, 1, "an unknown word: one line")
    H.eq(env.printed[printed + 1]:find("Failed to find subcommand 'nosuchword'", 1, true) ~= nil, true, "the error")
end)

H.test("guide: every click has an id, where, keys, text and a section; a tab with rows has its plain click", function()
    local FM, _, ids = Tabs()
    H.same(ClickProblems(FM.GUIDE, ids, FM.CLICK_ACTIONS), {}, "the clicks")
    -- a tab with rows and no plain click, an entry without its text, an id twice
    local more = Copy(ids)
    more.invest = "rows"
    H.same(ClickProblems(FM.GUIDE, more, FM.CLICK_ACTIONS), { "tab invest: no plain click" }, "a new tab without its click")
    local guide = { clickSections = FM.GUIDE.clickSections, keys = FM.GUIDE.keys, clicks = Copy(FM.GUIDE.clicks) }
    guide.clicks[#guide.clicks + 1] = { id = "row.sticky", section = "rows", where = "A row", keys = "Alt+click" }
    H.same(ClickProblems(guide, ids, FM.CLICK_ACTIONS), { "click row.sticky: twice", "click row.sticky: no text" }, "an id twice, no text")
    -- an action without its entry, an entry of an action that is none, keys written down beside an action (FRV-709)
    local actions = Copy(FM.CLICK_ACTIONS)
    actions[#actions + 1] = { id = "row.dance", guide = "row.dance", group = "market", default = "NONE" }
    H.same(ClickProblems(FM.GUIDE, ids, actions), { "action row.dance: no entry" }, "an action added without its entry")
    guide.clicks = Copy(FM.GUIDE.clicks)
    guide.clicks[#guide.clicks + 1] = { id = "row.jump", section = "rows", where = "A row", action = "row.jump",
        keys = "Alt+click", text = "Jumps." }
    H.same(ClickProblems(guide, ids, FM.CLICK_ACTIONS), { "click row.jump: keys beside its action",
        "click row.jump: an unknown action" }, "an entry of no action")
end)

H.test("guide: Settings > Tabs, the sniper's ? and the default keys read the source", function()
    local source = function(file) return assert(io.open(ADDON .. "/" .. file, "r")):read("*a") end
    -- no copies of their own left: the settings' TAB_TIPS and the sniper's local HELP are gone
    for _, file in ipairs(H.FolderFiles(ADDON, "ui/settings/")) do
        H.eq(source(file):find("TAB_TIPS", 1, true), nil, "Settings > Tabs: no TAB_TIPS in " .. file)
    end
    H.eq(source("ui/settings/Tabs.lua"):find("FM.GUIDE.tabs[t.id].text", 1, true) ~= nil, true, "its tooltips from the source")
    for _, file in ipairs(H.FolderFiles(ADDON, "ui/sniper/")) do
        H.eq(source(file):find("local HELP", 1, true), nil, "the sniper: no local HELP in " .. file)
    end
    H.eq(source("ui/sniper/AddRow.lua"):find("ipairs(FM.GUIDE.sniper)", 1, true) ~= nil, true, "its ? from the source")
    H.eq(source("ForeverFreeMarket.lua"):find('key = "U"', 1, true), nil, "the default keys: no letter of their own")
end)

---------------------------------------------------------------- the scan (FRV-450)

-- What reads a modifier or a gesture: a line of the AddOn's own Lua files with one of these in its code carries a marker
local GESTURES = { "IsShiftKeyDown(", "IsControlKeyDown(", "IsAltKeyDown(", "IsModifiedClick(", "IsModifierKeyDown(",
    '"RightButton"', '"MiddleButton"', '"OnMouseWheel"', '"OnReceiveDrag"', '"OnDoubleClick"', '"OnKeyDown"',
    "SetOverrideBinding", "HandleModifiedItemClick", '"SetItemRef"', '"InsertLink"', "UISpecialFrames" }

-- How a hint line starts: no string literal outside core/Guide.lua starts so (FM.GuideHint builds them)
local HAND_HINTS = { "LMB:", "RMB:", "Click:", "Shift+LMB:", "Shift+RMB:", "Ctrl+LMB:", "Alt+LMB:", "Ctrl+Alt+LMB:",
    "Ctrl+Alt+Shift+LMB:", "MMB:", "Shift+click:", "Shift+right-click:", "Ctrl+click:", "Alt+click:", "Right-click:",
    "RMB for", "Right-click for" }

-- The Lua files the .toc lists, as { name, text }: not Libs/ (third-party code) and not the shared JimsForever*.lua files
-- (the same file in every AddOn; its entries are marked shared)
local function OwnFiles()
    local files = {}
    for line in io.lines(ADDON .. "/ForeverFreeMarket.toc") do
        local name = line:gsub("\r", ""):match("^([%w_\\/]+%.lua)$")
        if name then
            name = name:gsub("\\", "/")
            if not name:find("^Libs/") and not name:find("^JimsForever%a+%.lua$") then
                files[#files + 1] = { name = name, text = assert(io.open(ADDON .. "/" .. name, "r")):read("*a") }
            end
        end
    end
    return files
end

-- A line's code, its comment (from "--" outside a string) and its string literals' contents
local function Split(line)
    local literals, quote, start = {}, nil, nil
    local i = 1
    while i <= #line do
        local ch = line:sub(i, i)
        if quote then
            if ch == "\\" then
                i = i + 1
            elseif ch == quote then
                literals[#literals + 1] = line:sub(start, i - 1)
                quote = nil
            end
        elseif ch == '"' or ch == "'" then
            quote, start = ch, i + 1
        elseif line:sub(i, i + 1) == "--" then
            return line:sub(1, i - 1), line:sub(i), literals
        end
        i = i + 1
    end
    return line, "", literals
end

-- The problems of the lines of files: a gesture line without a marker, a "none" marker without its why, a marker or a
-- FM.GuideHint call that names no entry, a hint written by hand. Returns them and the ids named
local function LineProblems(files, guide)
    local known, named, problems = {}, {}, {}
    for _, entry in ipairs(guide.clicks) do known[entry.id] = true end
    for _, file in ipairs(files) do
        local n = 0
        for line in (file.text .. "\n"):gmatch("([^\n]*)\n") do
            n = n + 1
            local at = file.name .. ":" .. n
            local code, comment, literals = Split(line)
            local marker = comment:match("guide:%s*(.-)%s*$")
            if marker and marker:find("^none") then
                if not marker:find("^none,%s*%S") then problems[#problems + 1] = at .. ": a none marker without its why" end
            elseif marker then
                for id in marker:gmatch("[^,]+") do
                    id = id:match("^%s*(.-)%s*$")
                    if known[id] then named[id] = true else problems[#problems + 1] = at .. ": the marker names no entry " .. id end
                end
            end
            for _, pattern in ipairs(GESTURES) do
                if not marker and code:find(pattern, 1, true) then
                    problems[#problems + 1] = at .. ": " .. pattern .. " without a guide marker"
                    break
                end
            end
            for id in code:gmatch('FM%.GuideHint%("([^"]*)"') do
                if known[id] then named[id] = true else problems[#problems + 1] = at .. ": FM.GuideHint names no entry " .. id end
            end
            if file.name ~= "core/Guide.lua" then
                for _, literal in ipairs(literals) do
                    for _, opening in ipairs(HAND_HINTS) do
                        if literal:sub(1, #opening) == opening then
                            problems[#problems + 1] = at .. ": a hint line written by hand (" .. opening .. ")"
                        end
                    end
                end
            end
        end
    end
    return problems, named
end

-- Every click entry that is not the shared file's is named by a marker or a FM.GuideHint call
local function OrphanProblems(guide, named)
    local problems = {}
    for _, entry in ipairs(guide.clicks) do
        if not entry.shared and not named[entry.id] then problems[#problems + 1] = "click " .. entry.id .. ": nothing names it" end
    end
    return problems
end

H.test("guide: every hint line comes from FM.GuideHint and reads as before", function()
    local FM = GuideAlone()
    H.eq(FM.GuideHint("row.sticky"), "Ctrl+Alt+LMB: make this tooltip sticky", "an entry's hint")
    H.eq(FM.GuideHint("row.watch"), nil, "an action that is not bound: no hint")
    H.eq(FM.GuideHint("row.menu"), "RMB for more options", "a hint that starts with for: no colon")
    H.eq(FM.GuideHint("row.shiftFull"), "Hold Shift to show details", "one that starts with to: none either (FRV-948)")
    H.eq(FM.GuideHint("row.menu", "menu"), "RMB: menu", "the caller's text")
    H.eq(FM.GuideHint("row.snipeRestart", "snipe with Bought now from 0"), "Shift+RMB: snipe with Bought now from 0",
        "an entry without a hint of its own")
    H.eq(FM.GuideHint("auctions.cancel"), "Ban icon: cancel it at the AH", "the ban icon")
    H.eq(pcall(FM.GuideHint, "row.nosuch"), false, "an unknown id is an error")
end)

H.test("guide: every modifier and gesture line has its marker, every id exists, every entry is named", function()
    local FM = GuideAlone()
    local files = OwnFiles()
    H.eq(#files > 30, true, "the .toc's own Lua files")
    local problems, named = LineProblems(files, FM.GUIDE)
    H.same(problems, {}, "the lines")
    H.same(OrphanProblems(FM.GUIDE, named), {}, "the entries")
    -- each failure once, on a doctored file next to the real ones
    local function With(text)
        local more = {}
        for i, file in ipairs(files) do more[i] = file end
        more[#more + 1] = { name = "ui/Doctored.lua", text = text }
        return (LineProblems(more, FM.GUIDE))
    end
    H.same(With("    if IsAltKeyDown() then Pin() end"), { "ui/Doctored.lua:1: IsAltKeyDown( without a guide marker" },
        "a modifier without a marker")
    H.same(With('    b:SetScript("OnDoubleClick", Open)'), { 'ui/Doctored.lua:1: "OnDoubleClick" without a guide marker' },
        "a gesture without a marker")
    H.same(With("    if IsAltKeyDown() then Pin() end -- guide: row.pin"), { "ui/Doctored.lua:1: the marker names no entry row.pin" },
        "a marker with an unknown id")
    H.same(With("    o:SetScript(\"OnMouseWheel\", Nothing) -- guide: none"), { "ui/Doctored.lua:1: a none marker without its why" },
        "none without its why")
    H.same(With('    tip:AddLine(FM.GuideHint("row.pin"))'), { "ui/Doctored.lua:1: FM.GuideHint names no entry row.pin" },
        "a FM.GuideHint call with an unknown id")
    H.same(With('    tip:AddLine("Alt+click: make this tooltip sticky", r, g, b, true)'),
        { "ui/Doctored.lua:1: a hint line written by hand (Alt+click:)" }, "a hint written by hand")
    H.same(With('    tip:AddLine("RMB for more options") -- a comment: "LMB: no"'),
        { "ui/Doctored.lua:1: a hint line written by hand (RMB for)" }, "in the code, not in the comment")
    -- an entry nothing names
    local guide = { clicks = {} }
    for i, entry in ipairs(FM.GUIDE.clicks) do guide.clicks[i] = entry end
    guide.clicks[#guide.clicks + 1] = { id = "row.doubleClick", section = "rows", where = "A row", keys = "Double-click",
        text = "Opens it." }
    H.same(OrphanProblems(guide, named), { "click row.doubleClick: nothing names it" }, "an entry nothing names")
end)
