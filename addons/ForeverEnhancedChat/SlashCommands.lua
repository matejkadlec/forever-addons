local _, FEC = ...

-- Cache frequently used functions
local print = print
local tonumber = tonumber
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim

local CMD = FEC.SLASH_COMMAND
local ORANGE = FEC.COLOR.ORANGE
local YELLOW = FEC.COLOR.YELLOW

-- Print one help line in the shared format
local function PrintHelpLine(subcommand, description)
    local command = subcommand ~= "" and (CMD .. " " .. subcommand) or CMD
    print(string_format("  %s%s %s- %s|r", ORANGE, command, YELLOW, description))
end

-- Print help text listing available slash commands
local function PrintHelp()
    FEC.Print("Available commands:")
    PrintHelpLine("", "Show this help")
    PrintHelpLine("on", "Enable the AddOn")
    PrintHelpLine("off", "Everything back to Blizzard's defaults")
    PrintHelpLine("size <8-24|auto|default>", "Chat input font size, match the chat window, or Blizzard default")
    PrintHelpLine("history <on|off>", "Browse sent messages with Up / Down, without Alt (not in combat)")
    PrintHelpLine("copy", "Open a window with every line of the chat window as text to copy")
    PrintHelpLine("copy <on|off>", "Copying from the chat, also by a click on a line")
    PrintHelpLine("options", "Open the settings")
    PrintHelpLine("debug", "Show the state of the chat history and the chat copy")
    PrintHelpLine("help", "Show this help")
end

-- Remind the user that changed settings wait until the AddOn is enabled again
local function NotifyIfDisabled()
    if not FEC.IsAddonEnabled() then
        FEC.Print(string_format("%s is disabled, the change applies after %s on.", FEC.ADDON_FULL_NAME, CMD))
    end
end

-- Print a wrong value error for a subcommand
local function PrintInvalidValue(subcommand, value, expected)
    FEC.PrintError(string_format("execute command. Invalid value '%s' for '%s' (expected %s)", value, subcommand, expected))
end

local function EnableAddon()
    FEC.SetAddonEnabled(true)
end

local function DisableAddon()
    FEC.SetAddonEnabled(false)
end

-- /fec size <8-24|auto|default>
local function HandleSize(args)
    local value = string_lower(args[1])
    local size = tonumber(value)
    if size then
        FEC.SetOption("chatSize", size)
        FEC.SetOption("chatMode", "size")
        FEC.Print("Chat input font size set to", FEC.GetSettings().chatSize)
    elseif value == "auto" then
        FEC.SetOption("chatMode", "auto")
        FEC.Print("Chat input font size now matches the chat window.")
    elseif value == "default" then
        FEC.SetOption("chatMode", "default")
        FEC.Print("Chat input font reset to Blizzard default.")
    else
        PrintInvalidValue("size", args[1], "8-24, auto or default")
        return false
    end
end

-- A line of /fec debug
local function PrintHistoryStatus()
    local lines, bindingsActive, inCombat = FEC.GetChatHistoryStatus()
    FEC.Print(string_format("Chat history: %s, lines: %d, bindings active: %s, in combat: %s",
        FEC.GetSettings().chatHistoryArrows and "on" or "off", lines, tostring(bindingsActive), tostring(inCombat)))
end

-- /fec history <on|off>
local function HandleHistory(args)
    local value = string_lower(args[1])
    if value == "on" or value == "off" then
        FEC.SetOption("chatHistoryArrows", value == "on")
        FEC.Print("Chat history on Up/Down:", value)
    else
        PrintInvalidValue("history", args[1], "on or off")
        return false
    end
end

local function PrintCopyStatus()
    local settings = FEC.GetSettings()
    local isReady, seen, clicked, lastLook = FEC.GetChatCopyStatus()
    FEC.Print(string_format("Chat copy: %s, click on a line: %s, ready: %s, lines under the mouse: %d, clicked: %d, last look: %s",
        settings.chatCopy and "on" or "off", settings.chatCopyClick and "on" or "off", tostring(isReady), seen, clicked, lastLook))
end

-- /fec copy opens the window, /fec copy <on|off> switches all copying from the chat
local function HandleCopy(args)
    local value = args[1] and string_lower(args[1])
    if value == nil then
        FEC.OpenChatCopy()
        return false
    elseif value == "on" or value == "off" then
        FEC.SetOption("chatCopy", value == "on")
        FEC.Print("Chat copy:", value)
    else
        PrintInvalidValue("copy", args[1], "on or off")
        return false
    end
end

-- /fec debug
local function PrintDebug()
    PrintHistoryStatus()
    PrintCopyStatus()
end

local function OpenOptions()
    FEC.OpenSettings()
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
    ["debug"] = { handler = PrintDebug, args = 0 },
    ["help"] = { handler = PrintHelp, args = 0 },
    ["size"] = { handler = WithDisabledNotice(HandleSize), args = 1 },
    ["history"] = { handler = WithDisabledNotice(HandleHistory), args = 1 },
    ["copy"] = { handler = WithDisabledNotice(HandleCopy), minArgs = 0, maxArgs = 1 }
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
function FEC.RegisterSlashCommands()
    SLASH_FEC1 = CMD
    SlashCmdList["FEC"] = function(msg)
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
            FEC.PrintError(string_format(
                "find subcommand '%s'. Use %s help to see available commands", subcommand, CMD))
            return
        end

        local minArgs = command.minArgs or command.args
        local maxArgs = command.maxArgs or command.args
        if #args < minArgs or #args > maxArgs then
            local expected = (minArgs == maxArgs) and tostring(minArgs) or string_format("%d-%d", minArgs, maxArgs)
            FEC.PrintError(string_format(
                "execute command. Wrong number of arguments for '%s' (expected %s)", subcommand, expected))
            return
        end

        command.handler(args)
    end
end
