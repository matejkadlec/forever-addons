local addonName, ns = ...

-- ForeverPvPGearing: picks the next PvP reward to aim for and says how to get it (designed in FRV-663). This file is
-- the groundwork (FRV-675): the messages, the saved settings and data, /fpg, the key binding, and /fpg debug, which
-- prints what the game tells about rank, Rank Points, Honor and marks. It only reads: it never buys, queues or uses an
-- item. Core.lua holds the pure logic, Plan.lua the plan's, Picks.lua that of the picks Honor does not buy and
-- Advice.lua that of what the plan means for the player, Data/ the rewards, prices, vendors, ranks, stat weights,
-- enchants and picks; Vendor.lua reads the prices at the vendors, Character.lua what the character has,
-- Battlegrounds.lua the games, and Planner.lua makes the plan from all of it; Window.lua shows it and Alerts.lua speaks
-- up; Tooltip.lua tells on a PvP item's tooltip where it is sold and its place in the plan; Stats.lua and StatsTab.lua
-- are the window's Battlegrounds tab, Tracker.lua the small frame on the screen; EnchantAdvice.lua, Recipes.lua and
-- EnchantsTab.lua are the enchants with their materials, cost and makers; Weekly.lua and TurnIns.lua are the weekly Field
-- of Honor quests and the marks to hand in; Characters.lua and CharactersTab.lua are the window's Characters tab.
-- Names.lua keeps the items' names, the one place every text gets them from.

local L = ns.L
local COLOR = ns.COLOR

local print = print
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local time = time
local type = type
local tonumber = tonumber
local tostring = tostring
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local CreateFrame = CreateFrame

local ADDON_PREFIX = "FPG"
local ADDON_DISPLAY_NAME = "Forever PvP Gearing"
local SLASH_COMMAND = "/fpg"

--------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------

-- Format general messages with prefix and optional value: what the line is about yellow, the rest white. What is still to
-- do or missing is light blue inside the value (ns.ToDo), and only the prefix is orange (FRV-1116)
local function FormatMessage(prefix, msg, value)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, prefix)
    if value then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.WHITE, value)
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
local function FormatErrorMessage(prefix, msg)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %s%s %s|r", COLOR.ORANGE, prefix, COLOR.ERROR, L.FAILED_TO, msg)
end

-- Print a message with the AddOn prefix
function ns.Print(msg, value)
    print(FormatMessage(ADDON_PREFIX, msg, value))
end

-- Print a line of a list, without the prefix: what stands before its first colon yellow, the rest white. A line that
-- names an item or a color before a colon is all white
function ns.PrintLine(text, indent)
    local label, rest = text:match("^([^:|]+:)(.*)$")
    print(string_format("%s%s%s%s|r", indent or "  ", label and COLOR.YELLOW .. label or "", COLOR.WHITE, rest or text))
end

-- Print an error message with the AddOn prefix
function ns.PrintError(msg)
    print(FormatErrorMessage(ADDON_PREFIX, msg))
end

-- True if the client hides this value from addons (WoW: Forever secret values)
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end
ns.IsSecret = IsSecret

-- The first value a function of the client gives, nil when the function is missing or fails or hides the value
function ns.Ask(fn, ...)
    if not fn then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if not ok or IsSecret(value) then
        return nil
    end
    return value
end

-- A number that is not hidden, else nil
function ns.Number(value)
    if IsSecret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

-- The server's time, epoch seconds
function ns.Now()
    return ns.Number(ns.Ask(GetServerTime)) or time()
end

-- "secret" for a hidden value, else the value as text (debug lines)
local function ShowValue(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

-- A text that is not secret and not empty, else nil
local function Text(value)
    if IsSecret(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

-- Read the AddOn version from the .toc file
local function GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end
ns.GetVersion = GetVersion

--------------------------------------------------------------------------------
-- Saved settings and data
--------------------------------------------------------------------------------

local store

-- The settings this character uses: its own set, else All characters' (JimsForeverSettings.lua; the defaults before
-- ADDON_LOADED, so early calls never fail)
function ns.GetDB()
    return ns.settings and ns.settings:Used() or ns.DEFAULTS
end

-- The settings of another character by its name (own: the one that is played): its own set, else All characters'
function ns.GetDBOf(name, own)
    if own or not ns.settings then
        return ns.GetDB()
    end
    return ns.settings:GetSet(name) or ns.settings:GetSet("*")
end

-- The saved data (ForeverPvPGearingDB), nil before ADDON_LOADED
function ns.GetStore()
    return store
end

-- The character's first name and surname as Blizzard joins them (Camelot's NameUtil), nil while it cannot be read
local function PlayerName()
    local read = UnitNameUnmodified or UnitName
    local name, surname = read("player")
    if IsSecret(surname) then
        return nil
    end
    name, surname = Text(name), Text(surname)
    if not name or name == UNKNOWNOBJECT then
        return nil
    end
    if not surname then
        return name
    end
    local separators = Constants and Constants.CharacterNameSeparatorConsts
    return name .. (separators and separators.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
end

-- The names this character had before, as the shared settings code knows them by its GUID; not one another character has now
local function FormerNames(name)
    local known = JimsForeverAddOns and JimsForeverAddOns.characters or {}
    local info, names = known[name], {}
    for old in pairs(info and type(info.former) == "table" and info.former or {}) do
        if not known[old] then
            names[#names + 1] = old
        end
    end
    return names
end

-- The key whose table was tied to this character's GUID
local claimed

-- This character's saved table, nil while the game does not tell who it is
function ns.GetCharacter()
    if not store then
        return nil
    end
    local guid, name = Text(UnitGUID and UnitGUID("player")), PlayerName()
    local key = ns.CharacterKey(guid, name)
    if key and key ~= claimed then
        claimed = key
        return ns.ClaimCharacter(store, key, guid, FormerNames(name))
    end
    return ns.CharacterTable(store, key)
end

-- Change a setting (SettingsList.lua): of the set in use, or of the one the settings page shows (set)
function ns.SetOption(key, value, set)
    local settings = ns.settings
    if not settings then
        return
    end
    if settings:Change(set or settings:GetUsedKey(), key, value) then
        settings:GetEntry(key).Apply()
    end
    settings:Refresh()
end

-- /fpg on and off (no reload needed)
function ns.SetAddonEnabled(enabled)
    if ns.GetDB().enabled == enabled then
        ns.Print(string_format(enabled and L.ALREADY_ENABLED or L.ALREADY_DISABLED, ADDON_DISPLAY_NAME))
        return
    end
    ns.SetOption("enabled", enabled)
end

function ns.PrintEnabled()
    ns.Print(string_format(ns.GetDB().enabled and L.ENABLED or L.DISABLED, ADDON_DISPLAY_NAME))
end

-- Whether the AddOn was on and recorded battlegrounds when this was last looked at
local wasEnabled, wasRecording

-- The readings begin anew when the AddOn was switched, a running game ends unrecorded when the recording was
function ns.ApplySwitches()
    local db = ns.GetDB()
    if wasEnabled ~= nil and wasEnabled ~= db.enabled then
        ns.RestartReadings()
    elseif wasRecording ~= nil and wasRecording ~= db.recordGames then
        ns.StopGame()
    end
    wasEnabled, wasRecording = db.enabled, db.recordGames
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            ForeverPvPGearingSettings = ns.LoadSettings(ForeverPvPGearingSettings)
            ForeverPvPGearingDB = ns.CleanDB(ForeverPvPGearingDB)
            store = ForeverPvPGearingDB
        end
    elseif event == "PLAYER_LOGIN" then
        -- the character's table exists from its first login on; looked for anew, the former names are known only now
        claimed = nil
        ns.GetCharacter()
        -- not at ADDON_LOADED: the game may name the character later, and with it which settings count
        ns.ApplySwitches()
        ns.BuildSettingsPanel()
    end
end)

--------------------------------------------------------------------------------
-- /fpg debug
--------------------------------------------------------------------------------

-- The rank and the Rank Points into it, as the PvP page of the Character window reads them (PVPRankFrame.lua)
local function RankText()
    local api = C_MajorFactions
    if not (api and api.GetMajorFactionProgressionInfo) then
        return "rank: missing"
    end
    local info = api.GetMajorFactionProgressionInfo(ns.RANK_FACTION)
    if IsSecret(info) then
        return "rank: secret"
    elseif type(info) ~= "table" then
        return "rank: the game does not tell it now"
    end
    return string_format("rank: %s, Rank Points %s of %s, this week's cap reaches rank %s", ShowValue(info.renownLevel),
        ShowValue(info.renownReputationEarned), ShowValue(info.renownLevelThreshold),
        ShowValue(info.currentWeekProgressiveMaxLevel))
end

local function HonorText()
    local api = C_CurrencyInfo
    if not (api and api.GetCurrencyInfo) then
        return "Honor: missing"
    end
    local info = api.GetCurrencyInfo(ns.CURRENCIES.honor)
    if IsSecret(info) then
        return "Honor: secret"
    elseif type(info) ~= "table" then
        return "Honor: the game does not tell it now"
    end
    return string_format("Honor: %s of %s", ShowValue(info.quantity), ShowValue(info.maxQuantity))
end

-- The marks in the bags, and with those in the bank
local function MarksText()
    local api = C_Item
    if not (api and api.GetItemCount) then
        return "marks: missing"
    end
    local parts = {}
    for _, mark in ipairs(ns.MARKS) do
        parts[#parts + 1] = string_format("%s %s (with the bank %s)", L.BATTLEGROUNDS[mark.battleground],
            ShowValue(api.GetItemCount(mark.item)), ShowValue(api.GetItemCount(mark.item, true)))
    end
    return "marks: " .. table_concat(parts, ", ")
end

-- The AddOn restrictions in force now, in the order of the client's list
local function RestrictionsText()
    local api = C_RestrictedActions
    local types = Enum and Enum.AddOnRestrictionType
    if not (api and api.IsAddOnRestrictionActive and types) then
        return "AddOn restrictions: missing"
    end
    local names = {}
    for name in pairs(types) do
        names[#names + 1] = name
    end
    table_sort(names, function(a, b) return types[a] < types[b] end)
    local active = {}
    for _, name in ipairs(names) do
        local on = api.IsAddOnRestrictionActive(types[name])
        if IsSecret(on) then
            active[#active + 1] = name .. " (secret)"
        elseif on then
            active[#active + 1] = name
        end
    end
    return "AddOn restrictions: " .. (#active > 0 and table_concat(active, ", ") or "none")
end

-- Print what the client answers now (for the in-game test)
local function PrintDebug()
    ns.Print(string_format(L.DEBUG_HEADER, ADDON_DISPLAY_NAME, GetVersion()), ns.GetDB().enabled and L.ON or L.OFF)
    local lines = { RankText(), HonorText(), MarksText(), RestrictionsText() }
    for _, line in ipairs(ns.CharacterDebugLines()) do
        lines[#lines + 1] = line
    end
    for _, read in ipairs({ ns.GamesDebugLines, ns.CallToArmsDebugLines, ns.TurnInDebugLines, ns.PlanDebugLines }) do
        for _, line in ipairs(read()) do
            lines[#lines + 1] = line
        end
    end
    lines[#lines + 1] = ns.PricesDebugText()
    lines[#lines + 1] = "reward data: build " .. ns.DATA_BUILD
    for _, line in ipairs(lines) do
        ns.PrintLine(line)
    end
end

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Turn one alert (or what goes with it) on or off by its name; without a name they are listed
local function SwitchAlert(name)
    for _, alert in ipairs(ns.ALERTS) do
        if alert.name == name then
            ns.SetOption(alert.key, not ns.GetDB()[alert.key])
            ns.Print(L.ALERT_NAMES[name] .. ":", ns.GetDB()[alert.key] and L.ON or L.OFF)
            return
        end
    end
    if name ~= "" then
        ns.PrintError(string_format(L.ERROR_ALERT, name))
        return
    end
    ns.Print(L.ALERTS_HEADER)
    for _, alert in ipairs(ns.ALERTS) do
        print(string_format("  %s%s %s- %s: %s|r", COLOR.YELLOW, alert.name, COLOR.WHITE, L.ALERT_NAMES[alert.name],
            ns.GetDB()[alert.key] and L.ON or L.OFF))
    end
end

-- Turn one of those options on or off
local function SwitchOption(key)
    ns.SetOption(key, not ns.GetDB()[key])
    ns.Print(L.OPTION_NAMES[key] .. ":", ns.GetDB()[key] and L.ON or L.OFF)
end

-- /fpg tracker: show or hide it, or one of its options, "lock", "combat", "scale <number>" and "opacity <number>"
local TRACKER_SWITCHES = { [""] = "showTracker", lock = "lockTracker", combat = "hideTrackerInCombat" }
local TRACKER_NUMBERS = { scale = "trackerScale", opacity = "trackerOpacity" }
local function SwitchTracker(text)
    if TRACKER_SWITCHES[text] then
        SwitchOption(TRACKER_SWITCHES[text])
        return
    end
    local word, number = text:match("^(%S+)%s*(%S*)$")
    local key = TRACKER_NUMBERS[word or ""]
    if not key then
        ns.PrintError(string_format(L.ERROR_TRACKER, text))
        return
    end
    local limit = ns.LIMITS[key]
    -- "120%" is as good as "120"
    number = tonumber((number:gsub("%%$", "")))
    if not number or not (number >= limit.min and number <= limit.max) then
        ns.PrintError(string_format(L.ERROR_TRACKER_NUMBER, word, limit.min, limit.max))
        return
    end
    ns.SetOption(key, number)
    ns.Print(L.OPTION_NAMES[key] .. ":", ns.GetDB()[key] .. "%")
end

-- /fpg enchants: one of its options, "advice" and "mine", else the best enchants of a slot
local ENCHANT_SWITCHES = { advice = "enchantAdvice", mine = "onlyMyEnchants" }
local function Enchants(text)
    if ENCHANT_SWITCHES[text] then
        SwitchOption(ENCHANT_SWITCHES[text])
    else
        ns.PrintEnchants(text)
    end
end

-- Print the help text
local function PrintHelp()
    ns.Print(L.HELP_HEADER)
    for _, line in ipairs({
        { "", L.HELP_BARE },
        { " on", L.HELP_ON },
        { " off", L.HELP_OFF },
        { " plan", L.HELP_PLAN },
        { " pin <item>", L.HELP_PIN },
        { " unpin", L.HELP_UNPIN },
        { " skip <item>", L.HELP_SKIP },
        { " weights <name>", L.HELP_WEIGHTS },
        { " trinket", L.HELP_TRINKET },
        { " picks", L.HELP_PICKS },
        { " enchants <slot>", L.HELP_ENCHANTS },
        { " enchants advice", L.HELP_ENCHANTS_ADVICE },
        { " enchants mine", L.HELP_ENCHANTS_MINE },
        { " way", L.HELP_WAY },
        { " alerts <name>", L.HELP_ALERTS },
        { " tracker", L.HELP_TRACKER },
        { " tracker lock", L.HELP_TRACKER_LOCK },
        { " tracker combat", L.HELP_TRACKER_COMBAT },
        { " tracker scale <number>", string_format(L.HELP_TRACKER_SCALE, ns.LIMITS.trackerScale.min,
            ns.LIMITS.trackerScale.max) },
        { " tracker opacity <number>", string_format(L.HELP_TRACKER_OPACITY, ns.LIMITS.trackerOpacity.min,
            ns.LIMITS.trackerOpacity.max) },
        { " tooltip", L.HELP_TOOLTIP },
        { " queue", L.HELP_QUEUE },
        { " games", L.HELP_GAMES },
        { " rates", L.HELP_RATES },
        { " prices", L.HELP_PRICES },
        { " options", L.HELP_OPTIONS },
        { " debug", L.HELP_DEBUG },
        { " help", L.HELP_HELP }
    }) do
        print(string_format("  %s%s%s %s- %s|r", COLOR.YELLOW, SLASH_COMMAND, line[1], COLOR.WHITE, line[2]))
    end
end

local SUBCOMMANDS = {
    [""] = { handler = function() ns.ToggleWindow() end, args = 0 },
    ["on"] = { handler = function() ns.SetAddonEnabled(true) end, args = 0 },
    ["off"] = { handler = function() ns.SetAddonEnabled(false) end, args = 0 },
    ["plan"] = { handler = function() ns.PrintPlan() end, args = 0 },
    ["pin"] = { handler = function(text) ns.PinReward(text) end, args = "text" },
    ["unpin"] = { handler = function() ns.UnpinReward() end, args = 0 },
    ["skip"] = { handler = function(text) ns.SkipReward(text) end, args = "any" },
    ["weights"] = { handler = function(text) ns.ChooseWeights(text) end, args = "any" },
    ["trinket"] = { handler = function() ns.ToggleTrinketFirst() end, args = 0 },
    ["picks"] = { handler = function() ns.ToggleIncludePicks() end, args = 0 },
    ["enchants"] = { handler = Enchants, args = "any" },
    ["way"] = { handler = function() ns.ShowAimWay() end, args = 0 },
    ["alerts"] = { handler = SwitchAlert, args = "any" },
    ["tracker"] = { handler = SwitchTracker, args = "any" },
    ["tooltip"] = { handler = function() SwitchOption("planTooltip") end, args = 0 },
    ["queue"] = { handler = function() SwitchOption("queueTime") end, args = 0 },
    ["games"] = { handler = function() ns.PrintGames() end, args = 0 },
    ["rates"] = { handler = function() ns.PrintRates() end, args = 0 },
    ["prices"] = { handler = function() ns.PrintPrices() end, args = 0 },
    ["options"] = { handler = function() ns.OpenSettings() end, args = 0 },
    ["debug"] = { handler = PrintDebug, args = 0 },
    ["help"] = { handler = PrintHelp, args = 0 }
}

-- The key binding (Bindings.xml)
BINDING_NAME_FOREVERPVPGEARING_TOGGLE = L.BINDING_TOGGLE
function ForeverPvPGearing_ToggleWindow()
    if store then
        ns.ToggleWindow()
    end
end

SLASH_FPG1 = SLASH_COMMAND
SlashCmdList["FPG"] = function(msg)
    if not store then
        return
    end
    local command, args, word = ns.ParseCommand(msg, SUBCOMMANDS)
    if command then
        command.handler(args)
    elseif args == "unknown" then
        ns.PrintError(string_format(L.ERROR_UNKNOWN_COMMAND, word, SLASH_COMMAND))
    else
        local takes = SUBCOMMANDS[word].args
        ns.PrintError(string_format(L.ERROR_ARGUMENT_COUNT, word, takes == "text" and L.ARGUMENT_TEXT or tostring(takes)))
    end
end
