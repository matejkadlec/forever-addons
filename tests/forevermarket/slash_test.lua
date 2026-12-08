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
H.test("slash: /fm unwatch is an unknown command, /fm watch and /fm watchlist touch no full depth", function()
    local FM, env, slash = Load()
    FM.R().depth["2589"] = "p"
    local opened, tab = {}, nil
    FM.WatchOpen = function(key) opened[#opened + 1] = key end
    FM.OpenTable = function(id) tab = id end
    local printed = #env.printed
    slash("  UNWATCH   2589  ")
    H.eq(env.printed[printed + 1]:find("Failed to find subcommand 'unwatch'", 1, true) ~= nil, true,
        "unwatch: the error of any unknown command")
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

-- FRV-85, FRV-87: the commands of the removed features are gone, they get the error of any unknown command (FRV-427;
-- the help until 1.122)
H.test("slash: save, popup and alerts are gone and are unknown commands", function()
    for _, command in ipairs({ "save", "popup off", "alerts off" }) do
        local FM, env, slash = Load()
        slash(command)
        local word = command:match("^%S+")
        H.eq(env.printed[1]:find("Failed to find subcommand '" .. word .. "'", 1, true) ~= nil, true, command .. ": the error")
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
    local FM, env, slash = Load()
    FM.Item("2589").d = "r1,64"
    slash("wipe")
    H.eq(FM.R().items["2589"].d, "r1,64", "kept without confirm")
    -- FRV-427: the line before confirm names your own logs too, and what stays
    local warning = env.printed[#env.printed]
    for _, part in ipairs({ "your own logs (posts, sales, purchases, crafts, gold)", "the Profit history",
        "the cost of what you hold", "your set and frozen picks", "the sniper's list", "price watches", "/fm wipe confirm" }) do
        H.eq(warning:find(part, 1, true) ~= nil, true, "the warning names " .. part)
    end
    slash("wipe confirm")
    H.eq(FM.R().items["2589"], nil, "deleted with confirm")
end)

-- addons/AGENTS.md, Slash Command Rules (FRV-427): an unknown word is an error that names it and points to the help
H.test("slash: an unknown command is an error that names it", function()
    local _, env, slash = Load()
    slash("Frobnicate now")
    H.eq(#env.printed, 1, "one line, no help list")
    H.eq(env.printed[1]:find("Failed to find subcommand 'frobnicate'. Use /fm help to see available commands", 1, true) ~= nil,
        true, "the error: " .. env.printed[1])
end)

-- FRV-432: /fm auctionator still saves the setting without Auctionator and says why nothing is fed
H.test("slash: /fm auctionator without Auctionator says it is not installed", function()
    local FM, env, slash = Load()
    FM.AuctionatorInstalled = function() return env.Auctionator ~= nil end -- scan/Auctionator.lua's, not loaded here
    FM.AUCTIONATOR_MISSING = "Auctionator is not installed."
    slash("auctionator off")
    H.eq(FM.GetSettings().feedAuctionator, false, "saved")
    H.eq(env.printed[#env.printed]:find("Auctionator is not installed.", 1, true) ~= nil, true, "and why nothing is fed")
    env.Auctionator = {}
    local printed = #env.printed
    slash("auctionator on")
    H.eq(#env.printed, printed + 1, "with Auctionator: the setting's line alone")
    H.eq(FM.GetSettings().feedAuctionator, true, "saved")
end)

-- FRV-427: /fm status names Auctionator's scans only when there are any
H.test("slash: /fm status leaves out Auctionator's scans at 0", function()
    local FM, env, slash = Load()
    env.clock = FM.EPOCH + 86400 * 30 -- the stubs' clock starts at 0, before the scan log's epoch
    slash("status")
    local text = table.concat(env.printed, "\n")
    H.eq(text:find("Auctionator", 1, true), nil, "no Auctionator part without its scans")
    FM.R().scans[#FM.R().scans + 1] = "b" .. FM.Stamp(FM.Now() - 60) .. ",aucb"
    slash("status")
    text = table.concat(env.printed, "\n")
    H.eq(text:find("0 deep, 1 Auctionator", 1, true) ~= nil, true, "with one: " .. text)
end)
