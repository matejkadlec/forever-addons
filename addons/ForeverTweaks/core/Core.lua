local addonName, FTW = ...

-- Cache frequently used functions
local print = print
local type = type
local tonumber = tonumber
local string_format = string.format

-- Define color codes
local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

FTW.COLOR = COLOR
FTW.ADDON_PREFIX = "FTW"
FTW.ADDON_FULL_NAME = "Forever Tweaks"
FTW.SLASH_COMMAND = "/ftw"

-- The version of the saved data (ForeverTweaksDB.savedFormat). 1 (FRV-580): an arrow's switch and its scale are two values
local SAVED_FORMAT = 1

-- Format general messages with prefix and optional value
function FTW.FormatMessage(msg, value)
    if type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, FTW.ADDON_PREFIX)
    if value ~= nil then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, tostring(value))
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
function FTW.FormatErrorMessage(msg)
    if type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %sFailed to %s|r", COLOR.ORANGE, FTW.ADDON_PREFIX, COLOR.RED, msg)
end

-- Print a regular addon message
function FTW.Print(msg, value)
    print(FTW.FormatMessage(msg, value))
end

-- Print an addon error message
function FTW.PrintError(msg)
    print(FTW.FormatErrorMessage(msg))
end

-- Keep only the CVar name -> value string pairs of a saved CVars table (nil when it is no table)
local function CleanSavedCVars(saved)
    if type(saved) ~= "table" then
        return nil
    end
    for name, value in pairs(saved) do
        if type(name) ~= "string" or type(value) ~= "string" then
            saved[name] = nil
        end
    end
    return saved
end

-- A store of name CVars, { account = { [cvar] = value }, chars = { [player GUID] = { [cvar] = value } } }, checked in
-- place (nil when it is no table)
local function CleanCVarStore(store)
    if type(store) ~= "table" then
        return nil
    end
    store.account = CleanSavedCVars(store.account)
    if type(store.chars) == "table" then
        for key, saved in pairs(store.chars) do
            store.chars[key] = type(key) == "string" and CleanSavedCVars(saved) or nil
        end
    else
        store.chars = nil
    end
    return store
end

-- Before format 1 an arrow that was switched off had no scale: nil for the minimap's, nil with arrowDefault for the world
-- map's (nil alone was its default)
local function MigrateArrows(db)
    if (tonumber(db.savedFormat) or 0) >= SAVED_FORMAT then
        return
    end
    db.savedFormat = SAVED_FORMAT
    db.mapArrow = tonumber(db.arrowScale) ~= nil or not db.arrowDefault
    db.arrowDefault = nil
    -- older versions allowed a minimap scale below 1, which the overlay cannot do
    local scale = tonumber(db.minimapArrowScale)
    db.minimapArrow = scale ~= nil and scale >= 1
    if not db.minimapArrow then
        db.minimapArrowScale = nil
    end
end

-- Take the saved table over: the settings are checked by the shared settings code (core/SettingsList.lua), the anonymous
-- mode, one for all characters, here
function FTW.InitializeSavedData()
    if type(ForeverTweaksDB) ~= "table" then
        ForeverTweaksDB = {}
    end
    local db = ForeverTweaksDB
    MigrateArrows(db)
    FTW.settings:Load(db)

    if type(db.anonMode) ~= "boolean" then
        db.anonMode = false
    end
    -- whether the mode hides the chat windows too
    if type(db.anonHideChat) ~= "boolean" then
        db.anonHideChat = true
    end
    -- where the chat copy window was left, one place for all characters
    local place = db.chatCopyWindow
    if type(place) ~= "table" or type(place.point) ~= "string" or type(place.relPoint) ~= "string"
        or type(place.x) ~= "number" or type(place.y) ~= "number" then
        db.chatCopyWindow = nil
    end
    -- the name CVars the anonymous mode changed, with their values from before
    db.anonCVars = CleanCVarStore(db.anonCVars)
    -- the normal values of all of them, noted at each logout with the mode off (FRV-1129); checked: the characters
    -- looked at since names a lost session left hidden were put back
    db.anonNormal = CleanCVarStore(db.anonNormal)
    if db.anonNormal and type(db.anonNormal.checked) ~= "table" then
        db.anonNormal.checked = nil
    end
end

-- The settings this character uses: its own set, else those of All characters
function FTW.GetSettings()
    return FTW.settings:Used()
end

-- The saved table itself: what is one for all characters (the anonymous mode)
function FTW.GetSaved()
    return FTW.settings.saved
end

-- Read the current persisted enabled state safely
function FTW.IsAddonEnabled()
    return FTW.GetSettings().enabled
end

--------------------------------------------------------------------------------
-- Tweak registry: each tweak module registers one Apply function
--------------------------------------------------------------------------------

FTW.tweakOrder = {}
FTW.tweaks = {}

-- Register a tweak by name with its apply function
function FTW.RegisterTweak(name, applyFunc)
    if not FTW.tweaks[name] then
        FTW.tweakOrder[#FTW.tweakOrder + 1] = name
    end
    FTW.tweaks[name] = applyFunc
end

-- Apply one tweak, errors are reported but never break other tweaks
function FTW.ApplyTweak(name)
    local applyFunc = FTW.tweaks[name]
    if not applyFunc then
        return
    end
    local ok, err = pcall(applyFunc)
    if not ok then
        FTW.PrintError(string_format("apply %s tweak (%s)", name, tostring(err)))
    end
end

-- Apply every registered tweak
function FTW.ApplyAll()
    for i = 1, #FTW.tweakOrder do
        FTW.ApplyTweak(FTW.tweakOrder[i])
    end
end

--------------------------------------------------------------------------------
-- Setting changes shared by slash commands and the settings panel
--------------------------------------------------------------------------------

-- Change a declared setting: of the set in use, or of the one the settings page shows (key)
function FTW.SetOption(path, value, key)
    local settings = FTW.settings
    if settings:Change(key or settings:GetUsedKey(), path, value) then
        local entry = settings:GetEntry(path)
        if entry.isSwitch then
            FTW.ApplyAll()
            FTW.Print(string_format("%s %s.", FTW.ADDON_FULL_NAME, FTW.IsAddonEnabled() and "enabled" or "disabled"))
        else
            FTW.ApplyTweak(entry.tweak)
        end
    end
    settings:Refresh()
end

-- /ftw on and off: enable or disable all tweaks without reloading the UI
function FTW.SetAddonEnabled(enabled)
    if FTW.IsAddonEnabled() == enabled then
        FTW.Print(string_format("%s is already %s.", FTW.ADDON_FULL_NAME, enabled and "enabled" or "disabled"))
        return
    end
    FTW.SetOption("enabled", enabled)
end

-- Turn the anonymous mode for screenshots on or off, for all characters
function FTW.SetAnonymousMode(enabled)
    local db = FTW.GetSaved()
    enabled = enabled and true or false
    if db.anonMode == enabled then
        FTW.Print(string_format("Anonymous mode is already %s.", enabled and "on" or "off"))
        return
    end

    if enabled then
        -- the values right before the mode are the newest normal ones
        FTW.NoteNormalNames()
    end
    db.anonMode = enabled
    FTW.ApplyTweak("AnonymousMode")
    FTW.ApplyTweak("ChatCopy")
    if not FTW.IsAddonEnabled() then
        FTW.Print("Anonymous mode set to", enabled and "on" or "off")
    elseif enabled then
        FTW.Print(db.anonHideChat and "Anonymous mode on: player and pet names, the chat and player tooltips are hidden."
            or "Anonymous mode on: player and pet names and player tooltips are hidden, the chat windows stay.")
    else
        local restored, stillHidden = FTW.GetNameRestore()
        local isPending = FTW.IsAnonymousModePending()
        if stillHidden and not isPending then
            FTW.Print(string_format("Anonymous mode off. Your names are still hidden. %s anon reset shows them.",
                FTW.SLASH_COMMAND))
        else
            FTW.Print(string_format("Anonymous mode off: %s are back%s.",
                db.anonHideChat and "names, chat and tooltips" or "names and tooltips",
                restored > 0 and not isPending and ", your name settings are restored" or ""))
        end
    end
    if FTW.IsAnonymousModePending() then
        FTW.Print("The name settings change when combat ends.")
    end
    FTW.settings:Refresh()
end

-- /ftw anon reset: the mode off and the name settings back in any state, also when nothing says what they were
function FTW.ResetAnonymousMode()
    FTW.GetSaved().anonMode = false
    FTW.RequestNameReset()
    FTW.ApplyTweak("AnonymousMode")
    FTW.ApplyTweak("ChatCopy")
    local restored, _, hasFailed = FTW.GetNameRestore()
    if FTW.IsAnonymousModePending() then
        FTW.Print("Anonymous mode off. The name settings change when combat ends.")
    elseif restored > 0 then
        FTW.Print("Anonymous mode off, your name settings are back.")
    elseif not hasFailed then
        FTW.Print("Anonymous mode off, your name settings needed no change.")
        FTW.PrintNameOffer()
    end
    FTW.settings:Refresh()
end

-- Whether the anonymous mode hides the chat windows too, for all characters
function FTW.SetAnonymousHideChat(hide)
    FTW.GetSaved().anonHideChat = hide and true or false
    FTW.ApplyTweak("AnonymousMode")
    FTW.ApplyTweak("ChatCopy")
    FTW.settings:Refresh()
end
