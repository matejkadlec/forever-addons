local _, FAS = ...

-- Cache frequently used functions
local print = print
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim

local CMD = FAS.SLASH_COMMAND
local ORANGE = FAS.COLOR.ORANGE
local YELLOW = FAS.COLOR.YELLOW

-- Print one help line in the shared format
local function PrintHelpLine(subcommand, description)
    local command = subcommand ~= "" and (CMD .. " " .. subcommand) or CMD
    print(string_format("  %s%s %s- %s|r", ORANGE, command, YELLOW, description))
end

-- Print help text listing available slash commands
local function PrintHelp()
    FAS.Print("Available commands:")
    PrintHelpLine("", "Anonymous mode on or off: hides player, pet and guild names, player tooltips and the chat")
    PrintHelpLine("on", "Anonymous mode on")
    PrintHelpLine("off", "Anonymous mode off, everything is back as it was")
    PrintHelpLine("reset", "Anonymous mode off and your name settings back, when names stay hidden")
    PrintHelpLine("options", "Open the settings")
    PrintHelpLine("debug", "Show the state of the anonymous mode")
    PrintHelpLine("help", "Show this help")
end

-- /fas, also the key binding
local function Toggle()
    FAS.SetAnonymousMode(not FAS.GetSaved().anonMode)
end

-- /fas debug
local function PrintDebug()
    local active, saved, pending = FAS.GetAnonymousModeStatus()
    FAS.Print(string_format("Anonymous mode: %s, chat windows hidden: %s, saved name settings: %d, waiting for the end of combat: %s",
        active and "on" or "off", tostring(FAS.IsChatHidden()), saved, tostring(pending)))
end

-- The subcommands, none takes an argument
local SUBCOMMANDS = {
    [""] = Toggle,
    ["on"] = function() FAS.SetAnonymousMode(true) end,
    ["off"] = function() FAS.SetAnonymousMode(false) end,
    ["reset"] = function() FAS.ResetAnonymousMode() end,
    ["options"] = function() FAS.OpenSettings() end,
    ["debug"] = PrintDebug,
    ["help"] = PrintHelp
}

-- Register slash command parser following Blizzard pattern
function FAS.RegisterSlashCommands()
    SLASH_FAS1 = CMD
    SlashCmdList["FAS"] = function(msg)
        local subcommand, rest = strsplit(" ", string_lower(strtrim(msg or "")), 2)
        local handler = SUBCOMMANDS[subcommand]
        if not handler then
            FAS.PrintError(string_format(
                "find subcommand '%s'. Use %s help to see available commands", subcommand, CMD))
        elseif rest and strtrim(rest) ~= "" then
            FAS.PrintError(string_format(
                "execute command. Wrong number of arguments for '%s' (expected 0)", subcommand))
        else
            handler()
        end
    end
end
