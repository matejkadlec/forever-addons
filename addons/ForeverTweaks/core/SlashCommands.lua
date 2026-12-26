local _, FTW = ...

-- Cache frequently used functions
local print = print
local tonumber = tonumber
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim

local CMD = FTW.SLASH_COMMAND
local ORANGE = FTW.COLOR.ORANGE
local YELLOW = FTW.COLOR.YELLOW

-- Print one help line in the shared format
local function PrintHelpLine(subcommand, description)
    local command = subcommand ~= "" and (CMD .. " " .. subcommand) or CMD
    print(string_format("  %s%s %s- %s|r", ORANGE, command, YELLOW, description))
end

-- Print help text listing available slash commands
local function PrintHelp()
    FTW.Print("Available commands:")
    PrintHelpLine("", "Show this help")
    PrintHelpLine("on", "Enable all tweaks")
    PrintHelpLine("off", "Disable all tweaks (Blizzard defaults)")
    PrintHelpLine("zone <8-24|hide|default>", "Minimap zone text font size, hide it, or Blizzard default")
    PrintHelpLine("chat <8-24|auto|default>", "Chat input font size, match the chat window, or Blizzard default")
    PrintHelpLine("history <on|off>", "Browse sent messages with Up / Down, without Alt (not in combat)")
    PrintHelpLine("copy", "Open a window with every line of the chat window as text to copy")
    PrintHelpLine("copy <on|off>", "Copying from the chat, also by a click on a line")
    PrintHelpLine("arrow map <0.3-2|default>", "World map player arrow scale")
    PrintHelpLine("arrow minimap <1-3|default>", "Bigger minimap player arrow (it cannot be made smaller)")
    PrintHelpLine("anon [on|off]", "Anonymous mode for screenshots: hide player, pet and guild names, player tooltips and the chat")
    PrintHelpLine("anon reset", "Anonymous mode off and your name settings back, when names stay hidden")
    PrintHelpLine("options", "Open the settings")
    PrintHelpLine("debug", "Show the state of the chat history, chat copy, the player arrows and the anonymous mode")
    PrintHelpLine("help", "Show this help")
end

-- Remind the user that changed settings wait until the AddOn is enabled again
local function NotifyIfDisabled()
    if not FTW.IsAddonEnabled() then
        FTW.Print(string_format("%s is disabled, the change applies after %s on.", FTW.ADDON_FULL_NAME, CMD))
    end
end

-- Print a wrong value error for a subcommand
local function PrintInvalidValue(subcommand, value, expected)
    FTW.PrintError(string_format("execute command. Invalid value '%s' for '%s' (expected %s)", value, subcommand, expected))
end

local function EnableAddon()
    FTW.SetAddonEnabled(true)
end

local function DisableAddon()
    FTW.SetAddonEnabled(false)
end

-- /ftw zone <8-24|hide|default>
local function HandleZone(args)
    local value = string_lower(args[1])
    local size = tonumber(value)
    if size then
        FTW.SetOption("zoneSize", size)
        FTW.SetOption("zoneMode", "size")
        FTW.Print("Zone text font size set to", FTW.GetSettings().zoneSize)
    elseif value == "hide" then
        FTW.SetOption("zoneMode", "hide")
        FTW.Print("Zone text hidden.")
    elseif value == "default" then
        FTW.SetOption("zoneMode", "default")
        FTW.Print("Zone text reset to Blizzard default.")
    else
        PrintInvalidValue("zone", args[1], "8-24, hide or default")
        return false
    end
end

-- /ftw chat <8-24|auto|default>
local function HandleChat(args)
    local value = string_lower(args[1])
    local size = tonumber(value)
    if size then
        FTW.SetOption("chatSize", size)
        FTW.SetOption("chatMode", "size")
        FTW.Print("Chat input font size set to", FTW.GetSettings().chatSize)
    elseif value == "auto" then
        FTW.SetOption("chatMode", "auto")
        FTW.Print("Chat input font size now matches the chat window.")
    elseif value == "default" then
        FTW.SetOption("chatMode", "default")
        FTW.Print("Chat input font reset to Blizzard default.")
    else
        PrintInvalidValue("chat", args[1], "8-24, auto or default")
        return false
    end
end

-- The read-outs of /ftw debug; each also has its older command (/ftw history status, arrow status, anon status)
local function PrintHistoryStatus()
    local lines, bindingsActive, inCombat = FTW.GetChatHistoryStatus()
    FTW.Print(string_format("Chat history: %s, lines: %d, bindings active: %s, in combat: %s",
        FTW.GetSettings().chatHistoryArrows and "on" or "off", lines, tostring(bindingsActive), tostring(inCombat)))
end

-- /ftw history <on|off>
local function HandleHistory(args)
    local value = string_lower(args[1])
    if value == "on" or value == "off" then
        FTW.SetOption("chatHistoryArrows", value == "on")
        FTW.Print("Chat history on Up/Down:", value)
    elseif value == "status" then
        PrintHistoryStatus()
        return false
    else
        PrintInvalidValue("history", args[1], "on or off")
        return false
    end
end

local function PrintCopyStatus()
    local settings = FTW.GetSettings()
    local isReady, seen, clicked, lastLook = FTW.GetChatCopyStatus()
    FTW.Print(string_format("Chat copy: %s, click on a line: %s, ready: %s, lines under the mouse: %d, clicked: %d, last look: %s",
        settings.chatCopy and "on" or "off", settings.chatCopyClick and "on" or "off", tostring(isReady), seen, clicked, lastLook))
end

-- /ftw copy opens the window, /ftw copy <on|off> switches all copying from the chat
local function HandleCopy(args)
    local value = args[1] and string_lower(args[1])
    if value == nil then
        FTW.OpenChatCopy()
        return false
    elseif value == "on" or value == "off" then
        FTW.SetOption("chatCopy", value == "on")
        FTW.Print("Chat copy:", value)
    else
        PrintInvalidValue("copy", args[1], "on or off")
        return false
    end
end

-- An arrow's scale for messages, "default" while its switch is off
local function FormatArrowScale(isOn, scale)
    return isOn and tostring(scale) or "default"
end

local function PrintArrowStatus()
    local db = FTW.GetSettings()
    FTW.Print(string_format("World map arrow: %s, minimap arrow: %s",
        FormatArrowScale(db.mapArrow, db.arrowScale), FormatArrowScale(db.minimapArrow, db.minimapArrowScale)))
end

-- /ftw arrow <map|minimap> <value|default>
local function HandleArrow(args)
    local target = string_lower(args[1])
    local value = args[2] and string_lower(args[2])
    local db = FTW.GetSettings()

    if target == "status" then
        if value then
            FTW.PrintError("execute command. Wrong number of arguments for 'arrow status' (expected 0)")
            return false
        end
        PrintArrowStatus()
        return false
    end

    -- shorthand kept from v1.5: "/ftw arrow 0.7" and "/ftw arrow default" mean the world map arrow
    if (tonumber(target) or target == "default") and not value then
        target, value = "map", target
        args = { "map", args[1] }
    end

    if target ~= "map" and target ~= "minimap" then
        PrintInvalidValue("arrow", args[1], "map or minimap")
        return false
    end
    if not value then
        FTW.PrintError(string_format("execute command. Wrong number of arguments for 'arrow %s' (expected 1)", target))
        return false
    end

    local number = tonumber(value)
    if target == "map" then
        if value == "default" then
            FTW.SetOption("mapArrow", false)
        elseif number then
            FTW.SetOption("arrowScale", number)
            FTW.SetOption("mapArrow", true)
        else
            PrintInvalidValue("arrow map", args[2], "0.3-2 or default")
            return false
        end
        FTW.Print("World map player arrow scale set to", FormatArrowScale(db.mapArrow, db.arrowScale))
    else
        if value == "default" then
            FTW.SetOption("minimapArrow", false)
        elseif number then
            if number < FTW.settings:GetEntry("minimapArrowScale").min then
                PrintInvalidValue("arrow minimap", args[2], "1-3 or default, it can only be made bigger")
                return false
            end
            FTW.SetOption("minimapArrowScale", number)
            FTW.SetOption("minimapArrow", true)
        else
            PrintInvalidValue("arrow minimap", args[2], "1-3 or default")
            return false
        end
        FTW.Print("Minimap player arrow scale set to", FormatArrowScale(db.minimapArrow, db.minimapArrowScale))
    end
end

local function PrintAnonStatus()
    local active, saved, pending = FTW.GetAnonymousModeStatus()
    FTW.Print(string_format("Anonymous mode: %s, active: %s, saved name settings: %d, waiting for the end of combat: %s",
        FTW.GetSaved().anonMode and "on" or "off", tostring(active), saved, tostring(pending)))
end

-- /ftw anon toggles, /ftw anon <on|off>, /ftw anon reset
local function HandleAnon(args)
    local value = args[1] and string_lower(args[1])
    if value == nil then
        FTW.SetAnonymousMode(not FTW.GetSaved().anonMode)
    elseif value == "on" or value == "off" then
        FTW.SetAnonymousMode(value == "on")
    elseif value == "reset" then
        -- counts at once, also while the AddOn is disabled
        FTW.ResetAnonymousMode()
        return false
    elseif value == "status" then
        PrintAnonStatus()
        return false
    else
        PrintInvalidValue("anon", args[1], "on, off or reset")
        return false
    end
end

-- /ftw debug
local function PrintDebug()
    PrintHistoryStatus()
    PrintCopyStatus()
    PrintArrowStatus()
    PrintAnonStatus()
end

-- /ftw options
local function OpenOptions()
    FTW.OpenSettings()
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
    ["zone"] = { handler = WithDisabledNotice(HandleZone), args = 1 },
    ["chat"] = { handler = WithDisabledNotice(HandleChat), args = 1 },
    ["history"] = { handler = WithDisabledNotice(HandleHistory), args = 1 },
    ["copy"] = { handler = WithDisabledNotice(HandleCopy), minArgs = 0, maxArgs = 1 },
    ["arrow"] = { handler = WithDisabledNotice(HandleArrow), minArgs = 1, maxArgs = 2 },
    ["anon"] = { handler = WithDisabledNotice(HandleAnon), minArgs = 0, maxArgs = 1 }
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
function FTW.RegisterSlashCommands()
    SLASH_FTW1 = CMD
    SlashCmdList["FTW"] = function(msg)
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
            FTW.PrintError(string_format(
                "find subcommand '%s'. Use %s help to see available commands", subcommand, CMD))
            return
        end

        local minArgs = command.minArgs or command.args
        local maxArgs = command.maxArgs or command.args
        if #args < minArgs or #args > maxArgs then
            local expected = (minArgs == maxArgs) and tostring(minArgs) or string_format("%d-%d", minArgs, maxArgs)
            FTW.PrintError(string_format(
                "execute command. Wrong number of arguments for '%s' (expected %s)", subcommand, expected))
            return
        end

        command.handler(args)
    end
end
