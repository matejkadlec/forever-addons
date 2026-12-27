local _, FMT = ...

-- Cache frequently used functions
local print = print
local tonumber = tonumber
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim

local CMD = FMT.SLASH_COMMAND
local ORANGE = FMT.COLOR.ORANGE
local YELLOW = FMT.COLOR.YELLOW

-- Print one help line in the shared format
local function PrintHelpLine(subcommand, description)
    local command = subcommand ~= "" and (CMD .. " " .. subcommand) or CMD
    print(string_format("  %s%s %s- %s|r", ORANGE, command, YELLOW, description))
end

-- Print help text listing available slash commands
local function PrintHelp()
    FMT.Print("Available commands:")
    PrintHelpLine("", "Show this help")
    PrintHelpLine("on", "Enable the AddOn")
    PrintHelpLine("off", "Everything back to Blizzard's defaults")
    PrintHelpLine("zone <8-24|hide|default>", "Minimap zone text font size, hide it, or Blizzard default")
    PrintHelpLine("arrow map <0.3-2|default>", "World map player arrow scale")
    PrintHelpLine("arrow minimap <1-3|default>", "Bigger minimap player arrow (it cannot be made smaller)")
    PrintHelpLine("options", "Open the settings")
    PrintHelpLine("debug", "Show the state of the player arrows")
    PrintHelpLine("help", "Show this help")
end

-- Remind the user that changed settings wait until the AddOn is enabled again
local function NotifyIfDisabled()
    if not FMT.IsAddonEnabled() then
        FMT.Print(string_format("%s is disabled, the change applies after %s on.", FMT.ADDON_FULL_NAME, CMD))
    end
end

-- Print a wrong value error for a subcommand
local function PrintInvalidValue(subcommand, value, expected)
    FMT.PrintError(string_format("execute command. Invalid value '%s' for '%s' (expected %s)", value, subcommand, expected))
end

local function EnableAddon()
    FMT.SetAddonEnabled(true)
end

local function DisableAddon()
    FMT.SetAddonEnabled(false)
end

-- /fmt zone <8-24|hide|default>
local function HandleZone(args)
    local value = string_lower(args[1])
    local size = tonumber(value)
    if size then
        FMT.SetOption("zoneSize", size)
        FMT.SetOption("zoneMode", "size")
        FMT.Print("Zone text font size set to", FMT.GetSettings().zoneSize)
    elseif value == "hide" then
        FMT.SetOption("zoneMode", "hide")
        FMT.Print("Zone text hidden.")
    elseif value == "default" then
        FMT.SetOption("zoneMode", "default")
        FMT.Print("Zone text reset to Blizzard default.")
    else
        PrintInvalidValue("zone", args[1], "8-24, hide or default")
        return false
    end
end

-- An arrow's scale for messages, "default" while its switch is off
local function FormatArrowScale(isOn, scale)
    return isOn and tostring(scale) or "default"
end

-- /fmt debug
local function PrintArrowStatus()
    local db = FMT.GetSettings()
    FMT.Print(string_format("World map arrow: %s, minimap arrow: %s",
        FormatArrowScale(db.mapArrow, db.arrowScale), FormatArrowScale(db.minimapArrow, db.minimapArrowScale)))
end

-- /fmt arrow <map|minimap> <value|default>
local function HandleArrow(args)
    local target = string_lower(args[1])
    local value = args[2] and string_lower(args[2])
    local db = FMT.GetSettings()

    if target ~= "map" and target ~= "minimap" then
        PrintInvalidValue("arrow", args[1], "map or minimap")
        return false
    end
    if not value then
        FMT.PrintError(string_format("execute command. Wrong number of arguments for 'arrow %s' (expected 1)", target))
        return false
    end

    local number = tonumber(value)
    if target == "map" then
        if value == "default" then
            FMT.SetOption("mapArrow", false)
        elseif number then
            FMT.SetOption("arrowScale", number)
            FMT.SetOption("mapArrow", true)
        else
            PrintInvalidValue("arrow map", args[2], "0.3-2 or default")
            return false
        end
        FMT.Print("World map player arrow scale set to", FormatArrowScale(db.mapArrow, db.arrowScale))
    else
        if value == "default" then
            FMT.SetOption("minimapArrow", false)
        elseif number then
            if number < FMT.settings:GetEntry("minimapArrowScale").min then
                PrintInvalidValue("arrow minimap", args[2], "1-3 or default, it can only be made bigger")
                return false
            end
            FMT.SetOption("minimapArrowScale", number)
            FMT.SetOption("minimapArrow", true)
        else
            PrintInvalidValue("arrow minimap", args[2], "1-3 or default")
            return false
        end
        FMT.Print("Minimap player arrow scale set to", FormatArrowScale(db.minimapArrow, db.minimapArrowScale))
    end
end

local function OpenOptions()
    FMT.OpenSettings()
end

-- Run a setting handler and remind about the disabled state afterwards
local function WithDisabledNotice(handler)
    return function(args)
        if handler(args) ~= false then
            NotifyIfDisabled()
        end
    end
end

-- Subcommands with their handler and accepted argument count
local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["options"] = { handler = OpenOptions, args = 0 },
    ["debug"] = { handler = PrintArrowStatus, args = 0 },
    ["help"] = { handler = PrintHelp, args = 0 },
    ["zone"] = { handler = WithDisabledNotice(HandleZone), args = 1 },
    ["arrow"] = { handler = WithDisabledNotice(HandleArrow), minArgs = 1, maxArgs = 2 }
}

-- Split the raw argument text into words
local function SplitArgs(rawArgs)
    local args = {}
    for word in rawArgs:gmatch("%S+") do
        args[#args + 1] = word
    end
    return args
end

-- Register slash command parser following Blizzard pattern
function FMT.RegisterSlashCommands()
    SLASH_FMT1 = CMD
    SlashCmdList["FMT"] = function(msg)
        local rawMsg = strtrim(msg or "")
        local normalizedMsg = string_lower(rawMsg)

        if normalizedMsg == "" then
            PrintHelp()
            return
        end

        local subcommand = strsplit(" ", normalizedMsg, 2)
        local command = SUBCOMMANDS[subcommand]
        local _, rawArgs = strsplit(" ", rawMsg, 2)
        local args = SplitArgs(strtrim(rawArgs or ""))

        if not command then
            FMT.PrintError(string_format(
                "find subcommand '%s'. Use %s help to see available commands", subcommand, CMD))
            return
        end

        local minArgs = command.minArgs or command.args
        local maxArgs = command.maxArgs or command.args
        if #args < minArgs or #args > maxArgs then
            local expected = (minArgs == maxArgs) and tostring(minArgs) or string_format("%d-%d", minArgs, maxArgs)
            FMT.PrintError(string_format(
                "execute command. Wrong number of arguments for '%s' (expected %s)", subcommand, expected))
            return
        end

        command.handler(args)
    end
end
