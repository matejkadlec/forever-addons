local _, FMT = ...

-- Cache frequently used functions
local print = print
local type = type
local string_format = string.format

-- Define color codes
local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

FMT.COLOR = COLOR
FMT.ADDON_PREFIX = "FMT"
FMT.ADDON_FULL_NAME = "Forever Map Tweaks"
FMT.SLASH_COMMAND = "/fmt"

-- Format general messages with prefix and optional value
function FMT.FormatMessage(msg, value)
    if type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, FMT.ADDON_PREFIX)
    if value ~= nil then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, tostring(value))
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
function FMT.FormatErrorMessage(msg)
    if type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %sFailed to %s|r", COLOR.ORANGE, FMT.ADDON_PREFIX, COLOR.RED, msg)
end

-- Print a regular addon message
function FMT.Print(msg, value)
    print(FMT.FormatMessage(msg, value))
end

-- Print an addon error message
function FMT.PrintError(msg)
    print(FMT.FormatErrorMessage(msg))
end

-- Take the saved table over: the settings are checked by the shared settings code (SettingsList.lua)
function FMT.InitializeSavedData()
    if type(ForeverMapTweaksSettings) ~= "table" then
        ForeverMapTweaksSettings = {}
    end
    FMT.settings:Load(ForeverMapTweaksSettings)
end

-- The settings this character uses: its own set, else those of All characters
function FMT.GetSettings()
    return FMT.settings:Used()
end

-- Read the current persisted enabled state safely
function FMT.IsAddonEnabled()
    return FMT.GetSettings().enabled
end

--------------------------------------------------------------------------------
-- Tweak registry: each tweak module registers one Apply function
--------------------------------------------------------------------------------

FMT.tweakOrder = {}
FMT.tweaks = {}

-- Register a tweak by name with its apply function
function FMT.RegisterTweak(name, applyFunc)
    if not FMT.tweaks[name] then
        FMT.tweakOrder[#FMT.tweakOrder + 1] = name
    end
    FMT.tweaks[name] = applyFunc
end

-- Apply one tweak, errors are reported but never break other tweaks
function FMT.ApplyTweak(name)
    local applyFunc = FMT.tweaks[name]
    if not applyFunc then
        return
    end
    local ok, err = pcall(applyFunc)
    if not ok then
        FMT.PrintError(string_format("apply %s tweak (%s)", name, tostring(err)))
    end
end

-- Apply every registered tweak
function FMT.ApplyAll()
    for i = 1, #FMT.tweakOrder do
        FMT.ApplyTweak(FMT.tweakOrder[i])
    end
end

--------------------------------------------------------------------------------
-- Setting changes shared by slash commands and the settings panel
--------------------------------------------------------------------------------

-- Change a declared setting: of the set in use, or of the one the settings page shows (key)
function FMT.SetOption(path, value, key)
    local settings = FMT.settings
    if settings:Change(key or settings:GetUsedKey(), path, value) then
        local entry = settings:GetEntry(path)
        if entry.isSwitch then
            FMT.ApplyAll()
            FMT.Print(string_format("%s %s.", FMT.ADDON_FULL_NAME, FMT.IsAddonEnabled() and "enabled" or "disabled"))
        else
            FMT.ApplyTweak(entry.tweak)
        end
    end
    settings:Refresh()
end

-- /fmt on and off: enable or disable all tweaks without reloading the UI
function FMT.SetAddonEnabled(enabled)
    if FMT.IsAddonEnabled() == enabled then
        FMT.Print(string_format("%s is already %s.", FMT.ADDON_FULL_NAME, enabled and "enabled" or "disabled"))
        return
    end
    FMT.SetOption("enabled", enabled)
end
