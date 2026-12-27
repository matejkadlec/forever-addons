local _, FAS = ...

-- Cache frequently used functions
local print = print
local type = type
local pcall = pcall
local string_format = string.format

-- Define color codes
local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

FAS.COLOR = COLOR
FAS.ADDON_PREFIX = "FAS"
FAS.ADDON_FULL_NAME = "Forever Anonymous Screenshots"
FAS.SLASH_COMMAND = "/fas"

-- Format general messages with prefix and optional value
function FAS.FormatMessage(msg, value)
    if type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, FAS.ADDON_PREFIX)
    if value ~= nil then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, tostring(value))
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
function FAS.FormatErrorMessage(msg)
    if type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %sFailed to %s|r", COLOR.ORANGE, FAS.ADDON_PREFIX, COLOR.RED, msg)
end

-- Print a regular addon message
function FAS.Print(msg, value)
    print(FAS.FormatMessage(msg, value))
end

-- Print an addon error message
function FAS.PrintError(msg)
    print(FAS.FormatErrorMessage(msg))
end

--------------------------------------------------------------------------------
-- Saved data: one for all characters, since the mode changes the account's own name settings
--------------------------------------------------------------------------------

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

-- Take the saved table over, checked in place
function FAS.InitializeSavedData()
    if type(ForeverAnonymousScreenshotsSettings) ~= "table" then
        ForeverAnonymousScreenshotsSettings = {}
    end
    local db = ForeverAnonymousScreenshotsSettings
    if type(db.anonMode) ~= "boolean" then
        db.anonMode = false
    end
    -- whether the mode hides the chat windows too
    if type(db.anonHideChat) ~= "boolean" then
        db.anonHideChat = true
    end
    -- the name CVars the anonymous mode changed, with their values from before
    db.anonCVars = CleanCVarStore(db.anonCVars)
    -- the normal values of all of them, noted at each logout with the mode off (FRV-1129); checked: the characters
    -- looked at since names a lost session left hidden were put back
    db.anonNormal = CleanCVarStore(db.anonNormal)
    if db.anonNormal and type(db.anonNormal.checked) ~= "table" then
        db.anonNormal.checked = nil
    end
    FAS.saved = db
end

-- The saved table
function FAS.GetSaved()
    return FAS.saved
end

--------------------------------------------------------------------------------
-- Changes shared by the slash command, the key and the settings page
--------------------------------------------------------------------------------

-- Bring everything in step with the mode; an error is reported and stops nothing else
function FAS.Apply()
    local ok, err = pcall(FAS.ApplyAnonymousMode)
    if not ok then
        FAS.PrintError(string_format("apply the anonymous mode (%s)", tostring(err)))
    end
    FAS.TellChatChanged()
end

local function RefreshPage()
    if FAS.RefreshSettingsPanel then
        FAS.RefreshSettingsPanel()
    end
end

-- Turn the anonymous mode on or off, for all characters
function FAS.SetAnonymousMode(enabled)
    local db = FAS.GetSaved()
    enabled = enabled and true or false
    if db.anonMode == enabled then
        FAS.Print(string_format("Anonymous mode is already %s.", enabled and "on" or "off"))
        return
    end

    if enabled then
        -- the values right before the mode are the newest normal ones
        FAS.NoteNormalNames()
    end
    db.anonMode = enabled
    FAS.Apply()
    if enabled then
        FAS.Print(db.anonHideChat and "Anonymous mode on: player and pet names, the chat and player tooltips are hidden."
            or "Anonymous mode on: player and pet names and player tooltips are hidden, the chat windows stay.")
    else
        local restored, stillHidden = FAS.GetNameRestore()
        local isPending = FAS.IsAnonymousModePending()
        if stillHidden and not isPending then
            FAS.Print(string_format("Anonymous mode off. Your names are still hidden. %s reset shows them.",
                FAS.SLASH_COMMAND))
        else
            FAS.Print(string_format("Anonymous mode off: %s are back%s.",
                db.anonHideChat and "names, chat and tooltips" or "names and tooltips",
                restored > 0 and not isPending and ", your name settings are restored" or ""))
        end
    end
    if FAS.IsAnonymousModePending() then
        FAS.Print("The name settings change when combat ends.")
    end
    RefreshPage()
end

-- /fas reset: the mode off and the name settings back in any state, also when nothing says what they were
function FAS.ResetAnonymousMode()
    FAS.GetSaved().anonMode = false
    FAS.RequestNameReset()
    FAS.Apply()
    local restored, _, hasFailed = FAS.GetNameRestore()
    if FAS.IsAnonymousModePending() then
        FAS.Print("Anonymous mode off. The name settings change when combat ends.")
    elseif restored > 0 then
        FAS.Print("Anonymous mode off, your name settings are back.")
    elseif not hasFailed then
        FAS.Print("Anonymous mode off, your name settings needed no change.")
        FAS.PrintNameOffer()
    end
    RefreshPage()
end

-- Whether the anonymous mode hides the chat windows too, for all characters
function FAS.SetAnonymousHideChat(hide)
    FAS.GetSaved().anonHideChat = hide and true or false
    FAS.Apply()
    RefreshPage()
end
