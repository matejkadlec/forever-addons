local _, FEC = ...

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

FEC.COLOR = COLOR
FEC.ADDON_PREFIX = "FEC"
FEC.ADDON_FULL_NAME = "Forever Enhanced Chat"
FEC.SLASH_COMMAND = "/fec"

-- Format general messages with prefix and optional value
function FEC.FormatMessage(msg, value)
    if type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, FEC.ADDON_PREFIX)
    if value ~= nil then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, tostring(value))
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
function FEC.FormatErrorMessage(msg)
    if type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %sFailed to %s|r", COLOR.ORANGE, FEC.ADDON_PREFIX, COLOR.RED, msg)
end

-- Print a regular addon message
function FEC.Print(msg, value)
    print(FEC.FormatMessage(msg, value))
end

-- Print an addon error message
function FEC.PrintError(msg)
    print(FEC.FormatErrorMessage(msg))
end

-- Take the saved table over: the settings are checked by the shared settings code (SettingsList.lua)
function FEC.InitializeSavedData()
    if type(ForeverEnhancedChatSettings) ~= "table" then
        ForeverEnhancedChatSettings = {}
    end
    local db = ForeverEnhancedChatSettings
    FEC.settings:Load(db)
    -- where the chat copy window was left, one place for all characters
    local place = db.chatCopyWindow
    if type(place) ~= "table" or type(place.point) ~= "string" or type(place.relPoint) ~= "string"
        or type(place.x) ~= "number" or type(place.y) ~= "number" then
        db.chatCopyWindow = nil
    end
end

-- The settings this character uses: its own set, else those of All characters
function FEC.GetSettings()
    return FEC.settings:Used()
end

-- The saved table itself: what is one for all characters (the copy window's place)
function FEC.GetSaved()
    return FEC.settings.saved
end

-- Read the current persisted enabled state safely
function FEC.IsAddonEnabled()
    return FEC.GetSettings().enabled
end

--------------------------------------------------------------------------------
-- Tweak registry: each tweak module registers one Apply function
--------------------------------------------------------------------------------

FEC.tweakOrder = {}
FEC.tweaks = {}

-- Register a tweak by name with its apply function
function FEC.RegisterTweak(name, applyFunc)
    if not FEC.tweaks[name] then
        FEC.tweakOrder[#FEC.tweakOrder + 1] = name
    end
    FEC.tweaks[name] = applyFunc
end

-- Apply one tweak, errors are reported but never break other tweaks
function FEC.ApplyTweak(name)
    local applyFunc = FEC.tweaks[name]
    if not applyFunc then
        return
    end
    local ok, err = pcall(applyFunc)
    if not ok then
        FEC.PrintError(string_format("apply %s tweak (%s)", name, tostring(err)))
    end
end

-- Apply every registered tweak
function FEC.ApplyAll()
    for i = 1, #FEC.tweakOrder do
        FEC.ApplyTweak(FEC.tweakOrder[i])
    end
end

--------------------------------------------------------------------------------
-- Setting changes shared by slash commands and the settings panel
--------------------------------------------------------------------------------

-- Change a declared setting: of the set in use, or of the one the settings page shows (key)
function FEC.SetOption(path, value, key)
    local settings = FEC.settings
    if settings:Change(key or settings:GetUsedKey(), path, value) then
        local entry = settings:GetEntry(path)
        if entry.isSwitch then
            FEC.ApplyAll()
            FEC.Print(string_format("%s %s.", FEC.ADDON_FULL_NAME, FEC.IsAddonEnabled() and "enabled" or "disabled"))
        else
            FEC.ApplyTweak(entry.tweak)
        end
    end
    settings:Refresh()
end

-- /fec on and off: enable or disable all tweaks without reloading the UI
function FEC.SetAddonEnabled(enabled)
    if FEC.IsAddonEnabled() == enabled then
        FEC.Print(string_format("%s is already %s.", FEC.ADDON_FULL_NAME, enabled and "enabled" or "disabled"))
        return
    end
    FEC.SetOption("enabled", enabled)
end
