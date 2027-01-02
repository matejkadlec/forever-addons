-- ForeverFreeMarket core/SlashCommands.lua: parsing of /ffm and its effect on the stored data and settings

local H = require("harness")

local FILES = { "core/Core.lua", "core/Tour.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "core/SlashCommands.lua", "ui/TourCover.lua", "ui/Tour.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
    return FM, env, slash
end

H.test("slash: /ffm and /foreverfreemarket are registered", function()
    local _, env = Load()
    H.eq(env.SLASH_FOREVERFREEMARKET1, "/ffm", "first command")
    H.eq(env.SLASH_FOREVERFREEMARKET2, "/foreverfreemarket", "second command")
end)

-- FRV-645: /fm is another AddOn's. Until 1.228 a hook on the chat's import took it back from any AddOn that claimed it
H.test("slash: /fm stays with the AddOn that registers it, the chat's import is not hooked", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/SlashCommands.lua" })
    local import, other = function() end, function() end
    env.hash_SlashCmdList = { ["/FM"] = other }
    env.ChatFrameUtil = { ImportAllListsToHash = import }
    FM.RegisterSlashCommands()
    env.ChatFrameUtil.ImportAllListsToHash()
    H.eq(env.ChatFrameUtil.ImportAllListsToHash, import, "no hook on the import")
    H.eq(env.hash_SlashCmdList["/FM"], other, "/fm still reaches the other AddOn")
    for name, value in pairs(env) do
        if type(name) == "string" and name:find("^SLASH_") then
            H.eq(value == "/fm" or value == "/forevermarket", false, name .. " is not a command of the old name")
        end
    end
end)

-- FRV-144: /ffm watch, /ffm unwatch and /ffm watchlist no longer keep or list full depth; FRV-145 and FRV-146 gave
-- /ffm watch <item> (the price watch's dialog) and /ffm watchlist (the Watchlist tab)
H.test("slash: /ffm unwatch is an unknown command, /ffm watch and /ffm watchlist touch no full depth", function()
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

H.test("slash: /ffm watch needs exactly one item", function()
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
    H.eq(text:find("/ffm watch <item link or ID>", 1, true) ~= nil, true, "watch <item>")
    H.eq(text:find("/ffm watchlist", 1, true) ~= nil, true, "watchlist")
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

-- FRV-586: the repeated scan runs only with the first switch on too
H.test("slash: /ffm rescan on says it does nothing while Deep scan when the AH opens is off", function()
    local FM, env, slash = Load()
    local NOTE = ', but "Deep scan when the AH opens" is off, so nothing is scanned'
    slash("rescan on")
    H.eq(env.printed[#env.printed]:find(NOTE, 1, true), nil, "the first switch on: just on")
    slash("autoscan off")
    slash("rescan on")
    H.eq(env.printed[#env.printed]:find("on" .. NOTE, 1, true) ~= nil, true, "the first switch off: " .. env.printed[#env.printed])
    H.eq(FM.GetSettings().rescanWhileOpen, true, "saved all the same")
    slash("rescan off")
    H.eq(env.printed[#env.printed]:find(NOTE, 1, true), nil, "off needs no note")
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
    for _, command in ipairs({ "/ffm save", "/ffm popup", "/ffm alerts" }) do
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
        "the cost of what you hold", "your set and frozen picks", "the sniper's list", "price watches", "/ffm wipe confirm" }) do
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
    H.eq(env.printed[1]:find("Failed to find subcommand 'frobnicate'. Use /ffm help to see available commands", 1, true) ~= nil,
        true, "the error: " .. env.printed[1])
end)

-- FRV-432: /ffm auctionator still saves the setting without Auctionator and says why nothing is fed
H.test("slash: /ffm auctionator without Auctionator says it is not installed", function()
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

-- FRV-427: /ffm status names Auctionator's scans only when there are any
H.test("slash: /ffm status leaves out Auctionator's scans at 0", function()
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

-- FRV-161: /ffm tutorial begins or continues the guided tour, /ffm tutorial stop ends it, /ffm tutorial reset makes the account
-- a new install for the tour at the next /reload; FRV-160: /ffm tutorial show <step> and /ffm tutorial check
H.test("slash: /ffm tutorial starts the tour, stop ends it with its line, reset makes a new install of the next load", function()
    local FM, env, slash = Load()
    H.eq(FM.Tour().state, "new", "a new install")
    slash("tutorial")
    H.same({ FM.Tour().state, FM.Tour().step }, { "active", "go-to-ah" }, "begun, past the welcome")
    FM.Tour().step = "done"
    slash("  TOUR  ")
    H.eq(FM.Tour().step, "done", "again, by its old word: it goes on")
    slash("tutorial stop")
    H.same({ FM.Tour().state, FM.Tour().how }, { "closed", "command" }, "stop")
    H.eq(env.printed[#env.printed]:find("Tutorial closed. /ffm tutorial continues it.", 1, true) ~= nil, true, "its line")
    slash("tutorial stop")
    H.eq(env.printed[#env.printed]:find("The tutorial is not running", 1, true) ~= nil, true, "stop again: not running")
    slash("tutorial reset")
    H.same({ env.ForeverMarketDB.tour, env.ForeverMarketDB.tourReset }, { nil, true }, "reset: no record, the mark")
    H.eq(env.printed[#env.printed]:find("after a /reload this account is a new install for the tutorial", 1, true) ~= nil,
        true, "reset says so")
    FM.InitializeSavedData()
    H.same({ FM.Tour().state, env.ForeverMarketDB.tourReset }, { "new", nil }, "the next load: a new install")
    -- after a reset without a reload /ffm tutorial still starts it
    slash("tutorial reset")
    slash("tutorial")
    H.eq(FM.Tour().state, "active", "a fresh record started")
end)

H.test("slash: /ffm tutorial show <step>, check, and an unknown word", function()
    local FM, env, slash = Load()
    slash("tutorial show nosuch")
    local ids = {}
    for _, step in ipairs(FM.TOUR_STEPS) do ids[#ids + 1] = step.id end
    H.eq(ids[2], "go-to-ah", "(the chapters' steps between the welcome and the done step)")
    H.eq(env.printed[#env.printed]:find("Invalid value 'nosuch' for 'tutorial show' (expected one of: "
        .. table.concat(ids, ", ") .. ")", 1, true) ~= nil, true, "an unknown step lists the ids")
    slash("tutorial show done")
    H.same({ FM.TourBubble.Shown(), env.ForeverMarketTour.title.text }, { true, "That's the tutorial" }, "the step's bubble")
    H.eq(FM.Tour().state, "new", "the tour itself unchanged")
    local close = env.ForeverMarketTour.close
    close.scripts.OnClick(close)
    H.eq(FM.TourBubble.Shown(), false, "its close button just closes it")
    local printed = #env.printed
    slash("tutorial check")
    H.eq(#env.printed - printed, 1 + #FM.TOUR_STEPS, "a heading and one line per step")
    local wheel
    for i = printed + 1, #env.printed do
        if env.printed[i]:find("sniper-wheel", 1, true) then wheel = env.printed[i] end
    end
    H.eq(wheel and wheel:find("snipe.light: not registered, else snipe.banner: not registered, beside snipe.window: "
        .. "not registered", 1, true) ~= nil, true, "a step's fallback and window too")
    H.eq(env.printed[#env.printed]:find("table.help: not registered", 1, true) ~= nil, true, "the ?'s anchor")
    slash("tutorial bogus")
    H.eq(env.printed[#env.printed]:find("Invalid value 'bogus' for 'tutorial'", 1, true) ~= nil, true, "an unknown word")
end)

-- Review round 1 of the tour's pull request: a /ffm tutorial show bubble still up when the tour starts or stops must not
-- keep the driver from showing the tour's bubbles
H.test("slash: /ffm tutorial while a /ffm tutorial show bubble is up starts the tour and its bubbles show", function()
    local FM, env, slash = Load()
    slash("tutorial show done")
    H.eq(FM.TourBubble.Shown(), true, "the debug bubble")
    slash("tutorial")
    H.eq(FM.TourBubble.Shown(), false, "starting the tour takes it away")
    FM.TourTick()
    env.clock = env.clock + 0.3
    FM.TourTick()
    H.same({ FM.TourBubble.Shown(), FM.TourBubble.Current().step }, { true, "go-to-ah" }, "the tour's first bubble")
    slash("tutorial show done")
    slash("tutorial stop")
    slash("tutorial")
    FM.TourTick()
    env.clock = env.clock + 0.3
    FM.TourTick()
    H.same({ FM.TourBubble.Shown(), FM.TourBubble.Current().step }, { true, "go-to-ah" }, "after stop and start too")
end)

-- FRV-1283: one not finished goes on, restart starts over; /ffm tour is the same command
H.test("slash: /ffm tutorial and /ffm tour continue an unfinished tour, restart starts over", function()
    for _, word in ipairs({ "tutorial", "tour" }) do
        local FM, env, slash = Load()
        FM.TOUR_STEPS = {
            { id = "w", chapter = "start", advance = "next", title = "W", text = "W." },
            { id = "s", chapter = "ah", advance = "next", title = "S", text = "S." },
            { id = "t", chapter = "ah", needs = { "ah" }, advance = "next", title = "T", text = "T." },
        }
        local function Last(text) return env.printed[#env.printed]:find(text, 1, true) ~= nil end
        slash(word)
        H.same({ FM.Tour().state, FM.Tour().step }, { "active", "s" }, word .. ": begun")
        FM.TourTick()
        env.clock = env.clock + 0.3
        FM.TourTick()
        slash(word)
        H.same({ FM.TourBubble.Shown(), Last("Tutorial: it is on your screen. Its X closes it") }, { true, true }, word .. ": on screen")
        FM.Tour().step = "t"
        slash(word .. " stop")
        H.eq(Last("Tutorial closed. /ffm tutorial continues it."), true, word .. " stop")
        for _ = 1, 2 do
            slash(word)
            H.same({ FM.Tour().state, FM.Tour().step, Last("Tutorial: open the Auction House to go on. /ffm tutorial restart starts over") },
                { "active", "t", true }, word .. ": goes on, also typed twice")
        end
        slash(word .. " restart")
        H.same({ FM.Tour().step, FM.Tour().seen }, { "s", { w = true } }, word .. " restart: from the beginning")
    end
    local _, env, slash = Load()
    slash("help")
    local text = table.concat(env.printed, "\n")
    H.same({ text:find("/ffm tutorial", 1, true) ~= nil, text:find("/ffm tour", 1, true) }, { true, nil }, "the list names one")
end)
