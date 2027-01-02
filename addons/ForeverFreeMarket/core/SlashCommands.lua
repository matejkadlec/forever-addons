local _, FM = ...

local print = print
local pairs = pairs
local ipairs = ipairs
local type = type
local string_format = string.format
local string_lower = string.lower

local CMD = FM.SLASH_COMMAND
local ORANGE = FM.COLOR.ORANGE
local YELLOW = FM.COLOR.YELLOW

local function PrintHelpLine(subcommand, description)
    local command = subcommand ~= "" and (CMD .. " " .. subcommand) or CMD
    print(string_format("  %s%s %s- %s|r", ORANGE, command, YELLOW, description))
end

-- The help of /ffm, one { subcommand, description } per line: /ffm help prints it, the settings page's About tab lists it
-- (FRV-255). Built from the help source (core/Guide.lua, FRV-448): one line per command, none for an alias
FM.HELP_LINES = {}
for _, entry in ipairs(FM.GUIDE.commands) do
    if not entry.alias then FM.HELP_LINES[#FM.HELP_LINES + 1] = { FM.GuideCommandLine(entry), entry.text } end
end

local function PrintHelp()
    FM.Print("Available commands:")
    for _, line in ipairs(FM.HELP_LINES) do PrintHelpLine(line[1], line[2]) end
end

-- The two parts on or off (FRV-253): /ffm on and /ffm off switch both, /ffm market and /ffm sniper one, without a reload
local PART_NAMES = { market = "Marketplace", sniper = "Sniper" }
local function SwitchPart(part, arg)
    if arg == "" then
        FM.PrintError("Failed to execute command. Wrong number of arguments for '" .. part .. "' (expected 1)")
        return
    end
    if arg ~= "on" and arg ~= "off" then
        FM.PrintError(string_format("Failed to execute command. Invalid value '%s' for '%s' (expected on or off)", arg, part))
        return
    end
    FM.SetPartEnabled(part, arg == "on")
    FM.Print(PART_NAMES[part] .. ":", arg)
end

-- idle: what the line adds to "on" while the setting does nothing (false or nil: it does)
local function Toggle(settingKey, arg, label, idle)
    local settings = FM.GetSettings()
    if arg == "on" then
        settings[settingKey] = true
    elseif arg == "off" then
        settings[settingKey] = false
    end
    FM.ViewChanged()
    FM.Print(label .. ":", settings[settingKey] and "on" .. (idle or "") or "off")
end

local function Status()
    local r = FM.R()
    local items, deep = 0, 0
    for _ in pairs(r.items) do items = items + 1 end
    for _ in pairs(r.depth) do deep = deep + 1 end -- the items you posted or searched (R.depth, FRV-144)
    local now = FM.Now()
    local deep24, browse24 = 0, 0
    for _, scan in ipairs(r.scans) do
        local kind = scan:sub(1, 1)
        local at = FM.Unstamp(scan:match("^%a(%w+)"))
        if at and now - at <= 86400 then
            if kind == "r" then deep24 = deep24 + 1 else browse24 = browse24 + 1 end
        end
    end
    if FM.loadFailed and FM.SayLoadFailed then FM.SayLoadFailed() end
    FM.Print("Realm:", FM.RealmLabel())
    -- which Auction House was opened last and what the client said of it (FRV-896)
    if FM.HouseStatus() then FM.Print("Auction House:", FM.HouseStatus()) end
    local neutral = FM.NeutralBucket()
    if neutral then
        local last = type(neutral.last) == "table" and neutral.last.t
        FM.Print("Neutral Auction House:", "last deep scan " .. (last and (FM.FormatAge(now - last) .. " ago") or "never"))
    end
    -- how near the saved file is to the game's limit (FRV-1174, core/SavedLimit.lua)
    if FM.SavedSizeTexts then
        local text, most, help = FM.SavedSizeTexts()
        FM.Print("Saved data:", text)
        if help and most then FM.Print(most .. ".") end
        if help then FM.Print(help .. ". " .. FM.SavedRoomText() .. ".") end
        if FM.SavedDroppedText() then FM.Print("Dropped to make room:", FM.SavedDroppedText()) end
    end
    FM.Print("Items tracked:", FM.FormatCount(items) .. " (" .. FM.FormatCount(deep) .. " with full depth)")
    -- Auctionator's scans only where there are any (FRV-427: a player may not have Auctionator)
    FM.Print("Scans in the last 24h:", deep24 .. " deep" .. (browse24 > 0 and (", " .. browse24 .. " Auctionator") or ""))
    local own = FM.OwnLast(r)
    FM.Print("Last deep scan:", own and own.t and (FM.FormatAge(now - own.t) .. " ago") or "never")
    if FM.PackStatus then FM.Print("Market Data:", FM.PackStatus()) end -- (FRV-817, scan/MarketData.lua)
    -- the gear variants of the latest snapshot (FRV-200): its listings of others and the gear items they belong to
    local gearText = "none yet"
    if FM.GearSnapshot() then
        local variants, gearItems = 0, 0
        for key in pairs(r.last.fp) do
            local listings = FM.IsGear and FM.IsGear(key) and FM.GearListings(key)
            if listings then
                gearItems = gearItems + 1
                variants = variants + #listings
            end
        end
        gearText = FM.FormatCount(variants) .. " of " .. FM.FormatCount(gearItems) .. " items"
    end
    FM.Print("Gear variants in the latest snapshot:", gearText)
    FM.Print("Your posts / sales logged:", #r.posts .. " / " .. #r.invoices)
    -- the Legacy perks ForeverFreeMarket counts, as read from the Legacy window's trees (FRV-410, trade/Legacy.lua)
    if FM.LegacyStatusText then FM.Print("Legacy perks:", FM.LegacyStatusText()) end
    -- what the reads at the mail take-out calls saw (scan/Ledger.lua, FRV-108)
    local takes = FM.MailTakesText and FM.MailTakesText()
    if takes then FM.Print("AH mail:", takes) end
    -- the last click on an item outside the marketplace and what became of it (ui/ItemClicks.lua, FRV-711)
    if FM.ItemClickStatus then FM.Print("Last item click:", FM.ItemClickStatus()) end
    -- the AddOn's memory and the saved file's size by part (FRV-879, core/SavedSize.lua): last, the size comes when it is measured
    if FM.PrintSavedBytes then FM.PrintSavedBytes() end
end

local function ItemSummary(rest)
    local keys = FM.KeysFromText(rest)
    if #keys == 0 then
        FM.PrintError("Give an item link or item ID.")
        return
    end
    for _, key in ipairs(keys) do
        local f = FM.LatestRecord(key)
        if not f then
            FM.Print(FM.GetName(key) .. ":", "no data yet")
        else
            local minPrice = FM.Dec(f[2])
            local perDay = FM.SoldPerDay(key)
            FM.Print(FM.GetName(key) .. ":", string_format("%s, %s listed%s",
                minPrice and FM.FormatMoney(minPrice) or "none",
                FM.FormatCount(FM.Dec(f[3]) or 0),
                perDay and (", " .. FM.FormatCount(perDay) .. " circulating/24h") or ""))
        end
        -- this character's crafts of it (trade/Crafts.lua): how many, the newest and its materials' basis
        local crafted = FM.CraftReport and FM.CraftReport(key)
        if crafted then FM.Print(FM.GetName(key) .. ":", crafted) end
        -- what you hold of it as the picks count it, and how the bank part was counted (FRV-98, trade/sources/Owned.lua)
        if FM.Owned and FM.BankCountSource then
            local all, _, _, bags = FM.Owned(key)
            local how, at = FM.BankCountSource()
            local source = ({ open = "the bank is open", client = "the closed bank as the client counts it",
                session = "the bank as you last saw it this session", none = "the client's count, the bank not seen yet" })[how]
                or ("the bank as you last saw it " .. (at and FM.ReadingAge and FM.ReadingAge(at) or "before"))
            FM.Print(FM.GetName(key) .. ":", string_format("you hold %s (bags %s, bank %s: %s)", FM.FormatCount(all or 0),
                FM.FormatCount(bags or 0), FM.FormatCount((all or 0) - (bags or 0)), source))
        end
    end
    -- and its history window (FRV-52, ui/PriceGraph.lua): the first item given
    if FM.ShowPriceGraph then FM.ShowPriceGraph(keys[1]) end
end

-- /ffm chars: name in class color, gold as last recorded, last seen, the saved readings and their age
local function ListCharacters()
    local list = FM.Characters()
    if #list == 0 then
        FM.Print("No characters known on this realm and faction yet.")
        return
    end
    FM.Print("Your characters on " .. FM.RealmLabel() .. ":")
    for _, c in ipairs(list) do
        local gold = c.gold and FM.FormatMoney(c.gold) or "?"
        local seen = c.current and "logged in" or ("seen " .. FM.ReadingAge(c.seen))
        -- a read of its bags at login or logout that found nothing and was not saved (FRV-73)
        local empty = c.bagsEmpty and string_format(" (bags read empty at %s %s, not saved)", c.bagsEmpty.when,
            FM.ReadingAge(c.bagsEmpty.t)) or ""
        -- the game's own list of your characters lacks it (FRV-631): deleted, renamed or moved, or the list is not there
        if not c.current and FM.ListedCharacter(c.name) == false then empty = empty .. " (not in the game's list of your characters)" end
        print(string_format("  %s%s  %s%s, %s; bags %s, bank %s, mailbox %s%s|r", FM.CharacterLabel(c), YELLOW, gold,
            YELLOW, seen, FM.ReadingAge(c.readings.bags), FM.ReadingAge(c.readings.bank), FM.ReadingAge(c.readings.mailbox),
            empty))
    end
end

-- /ffm forget <name>: a character that was deleted, renamed or moved away no longer counts anywhere
local function Forget(rest)
    local name = rest and rest:match("^%s*(.-)%s*$") or ""
    if name == "" then
        FM.PrintError("Failed to execute command. Wrong number of arguments for 'forget' (expected 1)")
        return
    end
    local key = FM.FindCharacter(name)
    if not key then
        FM.PrintError(string_format("Failed to execute command. Invalid value '%s' for 'forget' (expected a character %s chars lists)", name, CMD))
        return
    end
    local ok, why = FM.ForgetAndSay(key, key)
    if not ok then FM.PrintError(string_format("Failed to forget %s: %s.", key, why)) end
end

-- What /ffm wipe confirm deletes besides the market data, and what it keeps (FRV-427): its help line says it short
local WIPE_TEXT = "This deletes all data of this realm and faction: the market data (also of the neutral Auction House) and your own logs (posts, sales, purchases, crafts, gold), the Profit history, the cost of what you hold, your characters' saved bags, bank and mailbox, your set and frozen picks and the sniper's list. Your characters, settings, price watches, Legacy perks, reputation standings and recipe cooldowns stay."

-- /ffm wipe confirm: deletes the market data of this realm and faction, and your logs there
local function Wipe(arg)
    if arg == "confirm" then
        -- which characters are this realm's (charInfo, no market data) stays: with GetRealmName() empty the realm
        -- is found by them (FM.RealmName, FRV-92), so the key and the feed import stay the same. Their own
        -- settings, scopes and filters (FRV-228, FRV-254, FRV-674) are no market data either and stay, and so
        -- do your price watches (FRV-145): the next check gives them prices again, your characters' Legacy perk
        -- history (FRV-410), their reactions to vendors (FRV-409), their standings with the route factions (FRV-509) and
        -- when their recipe cooldowns end (FRV-520)
        local old = FM.R()
        local key = FM.realmKey
        local neutral = FM.NeutralKey() -- what was read at a neutral Auction House (FRV-896)
        if neutral then FM.db.realms[neutral] = nil end
        FM.db.realms[key] = { charInfo = old and old.charInfo or {}, settings = old and old.settings or nil,
            settingsScope = old and old.settingsScope or nil, charFilters = old and old.charFilters or nil,
            watchlist = old and old.watchlist or nil,
            legacy = old and old.legacy or nil, vendorRep = old and old.vendorRep or nil,
            standings = old and old.standings or nil, cooldowns = old and old.cooldowns or nil }
        FM.realm = nil
        FM.R()
        FM.ResetSignatures()
        FM.dataVersion = FM.dataVersion + 1
        FM.Print("All data of " .. FM.RealmLabel(key) .. " deleted.")
        if FM.ForgetSavedBytes then FM.ForgetSavedBytes() end -- its size too (FRV-879)
        if FM.CheckSaved then FM.CheckSaved() end -- how full the saved file is now (FRV-1174)
    else
        FM.PrintError(WIPE_TEXT .. " Type " .. CMD .. " wipe confirm to do it.")
    end
end

-- /ffm exclude and /ffm include: items ignored in the marketplace and its picks, or back in them
local function Exclude(command, rest)
    local keys = FM.KeysFromText(rest)
    if #keys == 0 then
        FM.PrintError("Give item links (shift click) or item IDs. Or right-click its row in the marketplace.")
        return
    end
    for _, key in ipairs(keys) do FM.SetExcluded(key, command == "exclude") end
    FM.Print(command == "exclude" and "Ignored in the marketplace:" or "Back in the marketplace:", #keys .. " item(s)")
    if FM.PicksHeldSync then FM.PicksHeldSync() end -- they leave the plan shown, the next one counts without (or with) them
    if FM.RefreshTable then FM.RefreshTable() end
end

-- /ffm perf: what the last computing took (FRV-564, core/Timing.lua); on and off: a chat line after each one
local function Perf(arg)
    if arg ~= "" and arg ~= "on" and arg ~= "off" then
        FM.PrintError("Failed to execute command. Invalid argument '" .. arg .. "' for 'perf' (expected on, off or nothing)")
        return
    end
    if arg ~= "" then
        FM.GetSettings().timingChat = arg == "on"
        if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end -- its checkbox on an open settings page (FRV-637)
        FM.Print("Chat line after each computing:", arg)
        return
    end
    FM.Print("What the marketplace's own work took:")
    for _, line in ipairs(FM.TimingLines()) do print("  " .. ORANGE .. line .. "|r") end
end

-- /ffm debug layout: texts that reach past their window's edge (FRV-793, core/FitText.lua); /ffm debug market: whether the
-- Market Data is used, or why not (FRV-817, scan/MarketData.lua)
local function Debug(arg)
    if (arg or "") == "" then
        FM.PrintError("Failed to execute command. Wrong number of arguments for 'debug' (expected 1: layout or market)")
        return
    end
    if arg == "market" then
        FM.Print("Market Data:", FM.PackStatus())
        return
    end
    if arg ~= "layout" then
        FM.PrintError("Failed to execute command. Invalid argument '" .. arg .. "' for 'debug' (expected layout or market)")
        return
    end
    FM.PrintLayout()
end

-- One handler per word /ffm takes (the SUBCOMMANDS rule of addons/AGENTS.md, FRV-448; until then an if / elseif chain).
-- Every word has its entry in the help source (FM.GUIDE.commands, core/Guide.lua), which builds the help list; each
-- handler checks its own arguments, as /ffm did before the rule. handler(command, arg, rest): the word, the rest of
-- the line lowercased and as typed
local function ToggleTable() FM.ToggleTable() end
local function OpenSettings() FM.OpenSettings() end
local function SwitchBoth(command)
    FM.SetPartEnabled("market", command == "on")
    FM.SetPartEnabled("sniper", command == "on")
    FM.Print("Marketplace and sniper:", command)
end

-- /ffm tutorial and /ffm tour
local function Tutorial(_, arg)
    if FM.TourCommand then FM.TourCommand(arg) end
end

local SUBCOMMANDS = {
    [""] = { handler = ToggleTable },
    table = { handler = ToggleTable },
    on = { handler = SwitchBoth },
    off = { handler = SwitchBoth },
    market = { handler = SwitchPart },
    sniper = { handler = SwitchPart },
    snipe = { handler = function() FM.ToggleSnipe() end },
    -- the marketplace on its Upgrades tab (FRV-203): gear on the AH that beats what you wear
    upgrades = { handler = function() FM.OpenTable("upgrades") end },
    -- the price watch of one item (FRV-145, ui/Watch.lua); until 1.80 /ffm watch kept an item's full depth (FRV-144)
    watch = { handler = function(_, _, rest)
        local keys = FM.KeysFromText(rest)
        if #keys ~= 1 then
            FM.PrintError("Failed to execute command. Wrong number of arguments for 'watch' (expected 1: an item link or ID)")
            return
        end
        if FM.WatchOpen then FM.WatchOpen(keys[1]) end
    end },
    -- the marketplace on Items with its Watchlist (FRV-146; a tab of its own until 1.88, FRV-328)
    watchlist = { handler = function() FM.OpenTable("watch") end },
    status = { handler = function() Status() end },
    scan = { handler = function() FM.StartDeepScan(true) end },
    scanlog = { handler = function(_, arg) FM.PrintScanLog(tonumber(arg)) end },
    perf = { handler = function(_, arg) Perf(arg) end },
    debug = { handler = function(_, arg) Debug(arg) end },
    -- the shared channel's state, and the test of what the game lets through (FRV-819, share/Share.lua)
    share = { handler = function(_, arg) FM.ShareCommand(arg) end },
    -- the last minutes at the AH into the saved data (FRV-1042, core/Record.lua)
    record = { handler = function(_, _, rest) FM.RecordCommand(rest) end },
    exclude = { handler = function(command, _, rest) Exclude(command, rest) end },
    include = { handler = function(command, _, rest) Exclude(command, rest) end },
    excluded = { handler = function()
        local excluded = FM.GetSettings().excluded or {}
        FM.Print("Ignored in the marketplace:")
        for key in pairs(excluded) do print("  " .. ORANGE .. FM.GetName(key) .. "|r") end
    end },
    chars = { handler = function() ListCharacters() end },
    forget = { handler = function(_, _, rest) Forget(rest) end },
    item = { handler = function(_, _, rest) ItemSummary(rest) end },
    held = { handler = function() FM.PrintHeld() end },
    tooltip = { handler = function(_, arg) Toggle("tooltip", arg, "Forever Free Market's lines on item tooltips") end },
    autoscan = { handler = function(_, arg) Toggle("autoDeepScan", arg, "Deep scan when the AH opens") end },
    -- its scan repeats only while the first switch is on too (scan/DeepScan.lua): off, the line says so (FRV-586)
    rescan = { handler = function(_, arg)
        local settings = FM.GetSettings()
        Toggle("rescanWhileOpen", arg, "Deep scan every 15 min while the AH is open", settings.autoDeepScan == false
            and ", but \"Deep scan when the AH opens\" is off, so nothing is scanned")
    end },
    -- the setting is saved also without Auctionator (it applies once Auctionator is there), and the line says why
    -- nothing is fed until then (FRV-432)
    auctionator = { handler = function(_, arg)
        Toggle("feedAuctionator", arg, "Feed Auctionator from Forever Free Market")
        if FM.AuctionatorInstalled and not FM.AuctionatorInstalled() then
            FM.Print(FM.AUCTIONATOR_MISSING, "Nothing is fed until it is.")
        end
    end },
    options = { handler = OpenSettings },
    config = { handler = OpenSettings },
    -- the guided tour (FRV-161, ui/Tour.lua): begin or continue, restart, stop, and the debug forms reset, check and
    -- show <step>; "tour" was its word until 1.291
    tutorial = { handler = Tutorial },
    tour = { handler = Tutorial },
    wipe = { handler = function(_, arg) Wipe(arg) end },
    -- the list in the chat as always, and the help page opened or closed (FRV-449, ui/Help.lua)
    help = { handler = function()
        PrintHelp()
        if FM.HelpToggle then FM.HelpToggle() end
    end },
}
FM.SLASH_SUBCOMMANDS = SUBCOMMANDS -- for the tests: every word has its entry in FM.GUIDE.commands

-- A word /ffm does not know: the error of addons/AGENTS.md, Slash Command Rules (FRV-427; until 1.122 the help)
local function HandleSlash(msg)
    msg = msg or ""
    local command, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
    command = string_lower(command or "")
    local subcommand = SUBCOMMANDS[command]
    if subcommand then
        subcommand.handler(command, string_lower(rest or ""), rest)
    else
        FM.PrintError("Failed to find subcommand '" .. command .. "'. Use " .. CMD .. " help to see available commands")
    end
end

function FM.RegisterSlashCommands()
    SLASH_FOREVERFREEMARKET1 = CMD
    SLASH_FOREVERFREEMARKET2 = "/foreverfreemarket"
    SlashCmdList["FOREVERFREEMARKET"] = HandleSlash
end
