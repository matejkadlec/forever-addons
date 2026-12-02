-- ForeverMarket core/SlashCommands.lua: parsing of /fm and its effect on the stored data and settings

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "core/SlashCommands.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERMARKET
    return FM, env, slash
end

H.test("slash: /fm and /forevermarket are registered", function()
    local _, env = Load()
    H.eq(env.SLASH_FOREVERMARKET1, "/fm", "first command")
    H.eq(env.SLASH_FOREVERMARKET2, "/forevermarket", "second command")
end)

-- FRV-144: /fm watch, /fm unwatch and /fm watchlist no longer keep or list full depth; FRV-145 and FRV-146 gave
-- /fm watch <item> (the price watch's dialog) and /fm watchlist (the Watchlist tab)
H.test("slash: /fm unwatch shows the help, /fm watch and /fm watchlist touch no full depth", function()
    local FM, env, slash = Load()
    FM.R().depth["2589"] = "p"
    local opened, tab = {}, nil
    FM.WatchOpen = function(key) opened[#opened + 1] = key end
    FM.OpenTable = function(id) tab = id end
    local printed = #env.printed
    slash("  UNWATCH   2589  ")
    H.eq(env.printed[printed + 1]:find("Available commands", 1, true) ~= nil, true, "unwatch: the help, as any unknown command")
    slash("watch 2589")
    H.same(opened, { "2589" }, "watch <ID>: the price watch's dialog of the item")
    slash("watch |cffffffff|Hitem:4306:0:0|h[Silk Cloth]|h|r")
    H.same(opened, { "2589", "4306" }, "watch <link>")
    slash("watchlist")
    H.eq(tab, "watch", "watchlist: the marketplace on its Watchlist tab")
    H.same(FM.R().depth, { ["2589"] = "p" }, "full depth unchanged")
    H.eq(FM.R().watch, nil, "no R.watch")
end)

H.test("slash: /fm watch needs exactly one item", function()
    local FM, env, slash = Load()
    local opened = 0
    FM.WatchOpen = function() opened = opened + 1 end
    slash("watch")
    H.eq(env.printed[#env.printed]:find("Wrong number of arguments for 'watch'", 1, true) ~= nil, true, "none: an error")
    slash("watch 2589 2592")
    H.eq(env.printed[#env.printed]:find("Wrong number of arguments for 'watch'", 1, true) ~= nil, true, "two: an error")
    H.eq(opened, 0, "no dialog")
end)

H.test("slash: the help names the price watch's commands, not the old ones", function()
    local _, env, slash = Load()
    slash("help")
    local text = table.concat(env.printed, "\n")
    H.eq(text:find("/fm watch <item link or ID>", 1, true) ~= nil, true, "watch <item>")
    H.eq(text:find("/fm watchlist", 1, true) ~= nil, true, "watchlist")
    H.eq(text:find("unwatch", 1, true), nil, "no unwatch")
    H.eq(text:find("full market depth", 1, true), nil, "no depth keeping")
end)

H.test("slash: on / off switches set exactly their setting", function()
    local FM, _, slash = Load()
    local settings = FM.GetSettings()
    slash("tooltip off")
    H.eq(settings.tooltip, false, "tooltip off")
    slash("TOOLTIP ON")
    H.eq(settings.tooltip, true, "argument is case blind")
    slash("tooltip maybe")
    H.eq(settings.tooltip, true, "an unknown argument leaves the setting")
    slash("autoscan off")
    slash("rescan off")
    slash("auctionator off")
    H.eq(settings.autoDeepScan, false, "autoscan")
    H.eq(settings.rescanWhileOpen, false, "rescan")
    H.eq(settings.feedAuctionator, false, "auctionator")
    H.eq(settings.chatSummary, true, "other settings untouched")
end)

-- FRV-85, FRV-87: the commands of the removed features are gone, they show the help like any unknown command
H.test("slash: save, popup and alerts are gone and show the help", function()
    for _, command in ipairs({ "save", "popup off", "alerts off" }) do
        local FM, env, slash = Load()
        slash(command)
        H.eq(env.printed[1]:find("Available commands:", 1, true) ~= nil, true, command .. ": help header")
        H.eq(FM.GetSettings().chatSummary, true, command .. ": settings untouched")
    end
end)

H.test("slash: the help lists no removed command", function()
    local _, env, slash = Load()
    slash("help")
    local text = table.concat(env.printed, "\n")
    for _, command in ipairs({ "/fm save", "/fm popup", "/fm alerts" }) do
        H.eq(text:find(command, 1, true), nil, command .. " not in the help")
    end
end)

H.test("slash: wipe deletes the realm's data only with confirm", function()
    local FM, _, slash = Load()
    FM.Item("2589").d = "r1,64"
    slash("wipe")
    H.eq(FM.R().items["2589"].d, "r1,64", "kept without confirm")
    slash("wipe confirm")
    H.eq(FM.R().items["2589"], nil, "deleted with confirm")
end)

H.test("slash: an unknown command shows the help", function()
    local _, env, slash = Load()
    slash("frobnicate")
    H.eq(env.printed[1]:find("Available commands:", 1, true) ~= nil, true, "help header")
    H.eq(#env.printed > 10, true, "help lines")
end)
