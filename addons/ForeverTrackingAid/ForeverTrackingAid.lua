local addonName, ns = ...

-- Cache frequently used functions
local print = print
local select = select
local type = type
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitClass = UnitClass
local UnitCreatureType = UnitCreatureType
local UnitExists = UnitExists
local UnitReaction = UnitReaction

-- Define color codes
local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

local ADDON_PREFIX = ns.ADDON_PREFIX
local ADDON_FULL_NAME = ns.ADDON_FULL_NAME
local SLASH_COMMAND = "/fta"
local settings = ns.settings

-- Format general messages with prefix and optional value
local function FormatMessage(prefix, msg, value)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, prefix)
    if value then
        return string_format("%s %s%s %s%s|r",
            formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, value)
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
local function FormatErrorMessage(prefix, msg)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %sFailed to %s|r",
        COLOR.ORANGE, prefix, COLOR.RED, msg)
end
ns.FormatErrorMessage = FormatErrorMessage

-- True if the client hides this value from addons (WoW: Forever secret values)
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- Create main frame
local FTA = CreateFrame("Frame")

-- Initialize tracking variables
local playerClass = nil
local lastCastTime = 0
local lastKnownTracking = nil
local trackingActive = false
local hiddenTypeNoticeShown = false
-- The retry that counts; a higher number makes a waiting one void
local retryID = 0

-- Return the localized name of a tracking spell (English fallback)
local function GetTrackingSpellName(kind)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(kind.spellID)
    return name or kind.spell
end

-- Match one minimap tracking entry against our tracking spells
local function GetTrackingSpellID(info)
    if not info then
        return nil
    end
    for _, kind in ipairs(ns.KINDS) do
        if info.spellID == kind.spellID then
            return kind.spellID
        end
    end
    for _, kind in ipairs(ns.KINDS) do
        if info.name == GetTrackingSpellName(kind) then
            return kind.spellID
        end
    end
    return nil
end

-- Find the minimap tracking index of a tracking spell (nil if not learned)
local function FindTrackingIndex(spellID)
    for index = 1, C_Minimap.GetNumTrackingTypes() do
        if GetTrackingSpellID(C_Minimap.GetTrackingInfo(index)) == spellID then
            return index
        end
    end
    return nil
end

-- Values GetActiveTracking returns when no creature tracking of ours is active
local NO_TRACKING = 0
local OTHER_TRACKING = -1 -- another tracking spell, e.g. Find Herbs

-- Function to get current active tracking: our tracking spell ID, OTHER_TRACKING or NO_TRACKING, and whether another
-- tracking spell is active
local function GetActiveTracking()
    local active, hasOther = nil, false
    for index = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(index)
        if info and info.active then
            local spellID = GetTrackingSpellID(info)
            if spellID then
                active = active or spellID
            elseif info.type == "spell" then
                -- always-on town filters are active too, only spells count as other tracking
                hasOther = true
            end
        end
    end
    return active or (hasOther and OTHER_TRACKING) or NO_TRACKING, hasOther
end

-- The kind of the current target (ns.KINDS), nil when it has no tracking spell or the client hides it
local function GetTargetKind()
    local creatureType, creatureTypeID = UnitCreatureType("target")
    -- Forever can hide the identity (creature type) of NPC targets from addons while
    -- addon restrictions are active (out of combat it is readable, verified in game)
    if IsSecret(creatureType) or IsSecret(creatureTypeID) then
        if not hiddenTypeNoticeShown then
            hiddenTypeNoticeShown = true
            print(FormatMessage(ADDON_PREFIX, "WoW: Forever hides this target's creature type from AddOns while AddOn restrictions are active (e.g. in combat), tracking was not switched. This notice is shown once per session."))
        end
        return nil
    end
    return ns.GetKind(creatureType, creatureTypeID)
end

-- Switch tracking to match a neutral or hostile target; during the wait after a switch try again when it is over.
-- isRetry: that second try, which does not name the wait again
local function CheckTarget(isRetry)
    if not UnitExists("target") then
        return
    end

    local reaction = UnitReaction("player", "target")
    if IsSecret(reaction) or not ns.IsSwitchReaction(reaction) then
        return
    end

    local kind = GetTargetKind()
    if not kind then
        return
    end
    local used = settings:Used()
    local trackingIndex = FindTrackingIndex(kind.spellID)
    local active, hasOther = GetActiveTracking()
    local action, seconds = ns.Decide(used, kind, { active = active, hasOther = hasOther,
        isKnown = trackingIndex ~= nil, age = GetTime() - lastCastTime })

    if action == "wait" then
        if used.chatLines and not isRetry then
            print(FormatMessage(ADDON_PREFIX, "You need to wait", string_format("%.1f seconds", seconds)))
        end
        local id = retryID
        C_Timer.After(seconds, function()
            -- void once the target changed or the AddOn went off
            if id == retryID then
                CheckTarget(true)
            end
        end)
    elseif action == "switch" then
        C_Minimap.SetTracking(trackingIndex, true)
        lastCastTime = GetTime()
        lastKnownTracking = kind.spellID
        if used.chatLines then
            -- the creature type's name from the spell's (e.g. "Track Humanoids" -> "Humanoids")
            local creatureTypeName = GetTrackingSpellName(kind):gsub("^Track ", "")
            print(FormatMessage(ADDON_PREFIX, "Switched to track", creatureTypeName))
        end
    end
end

-- Start tracking events for Hunter characters
local function ActivateTracking()
    if trackingActive then
        return
    end

    lastKnownTracking = GetActiveTracking()
    FTA:RegisterEvent("MINIMAP_UPDATE_TRACKING")
    FTA:RegisterEvent("PLAYER_TARGET_CHANGED")
    trackingActive = true
end

-- Stop tracking events and clear transient state
local function DeactivateTracking()
    FTA:UnregisterEvent("MINIMAP_UPDATE_TRACKING")
    FTA:UnregisterEvent("PLAYER_TARGET_CHANGED")
    retryID = retryID + 1
    lastCastTime = 0
    lastKnownTracking = nil
    trackingActive = false
end

-- Apply activation state based on class and the settings in use
function ns.RefreshActivation()
    if playerClass == "HUNTER" and settings:Used().enabled then
        ActivateTracking()
    else
        DeactivateTracking()
    end
end

-- Register the initialization events; runtime events are enabled only while active
FTA:RegisterEvent("ADDON_LOADED")
FTA:RegisterEvent("PLAYER_LOGIN")

-- Main event handler
FTA:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            if type(ForeverTrackingAidSettings) ~= "table" then
                ForeverTrackingAidSettings = {}
            end
            settings:Load(ForeverTrackingAidSettings)
            ns.RegisterSettingsPanel()
            self:UnregisterEvent("ADDON_LOADED")
        end
        return
    end

    if event == "PLAYER_LOGIN" then
        playerClass = select(2, UnitClass("player"))
        ns.RefreshActivation()
        return
    end

    if not trackingActive then
        return
    end

    if event == "MINIMAP_UPDATE_TRACKING" then
        -- Update lastCastTime when tracking changes manually
        local currentTracking = GetActiveTracking()
        if currentTracking ~= lastKnownTracking then
            lastCastTime = GetTime()
            lastKnownTracking = currentTracking
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        retryID = retryID + 1
        CheckTarget(false)
    end
end)

--------------------------------------------------------------------------------
-- Setting changes shared by slash commands and the settings panel
--------------------------------------------------------------------------------

-- Change a declared setting: of the set in use, or of the one the settings page shows (key). The rest of them is read at
-- the next target
function ns.SetOption(path, value, key)
    if settings:Change(key or settings:GetUsedKey(), path, value) and settings:GetEntry(path).isSwitch then
        ns.RefreshActivation()
        print(FormatMessage(ADDON_PREFIX, string_format("%s %s.", ADDON_FULL_NAME, value and "enabled" or "disabled")))
    end
    settings:Refresh()
end

-- /fta on and off: enable or disable tracking switching without reloading the UI
local function SetAddonEnabled(enabled)
    if settings:Used().enabled == enabled then
        print(FormatMessage(ADDON_PREFIX, string_format("%s is already %s.", ADDON_FULL_NAME, enabled and "enabled" or "disabled")))
        return
    end
    ns.SetOption("enabled", enabled)
end

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Print help text listing available slash commands
local function PrintHelp()
    print(FormatMessage(ADDON_PREFIX, "Available commands:"))
    print("  |cFFFF8000/fta |cFFFFFF00- Show this help|r")
    print("  |cFFFF8000/fta on |cFFFFFF00- Enable Hunter tracking switching|r")
    print("  |cFFFF8000/fta off |cFFFFFF00- Disable Hunter tracking switching|r")
    print("  |cFFFF8000/fta options |cFFFFFF00- Open the settings|r")
    print("  |cFFFF8000/fta help |cFFFFFF00- Show this help|r")
end

local function EnableAddon()
    SetAddonEnabled(true)
end

local function DisableAddon()
    SetAddonEnabled(false)
end

local function OpenOptions()
    ns.OpenSettings()
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["options"] = { handler = OpenOptions, args = 0 },
    ["help"] = { handler = PrintHelp, args = 0 }
}

-- Register slash command parser following Blizzard pattern
SLASH_FTA1 = SLASH_COMMAND
SlashCmdList["FTA"] = function(msg)
    local rawMsg = strtrim(msg or "")
    local normalizedMsg = string_lower(rawMsg)

    if normalizedMsg == "" then
        PrintHelp()
        return
    end

    local subcommand = strsplit(" ", normalizedMsg, 2)
    local command = SUBCOMMANDS[subcommand]
    local _, rawArgs = strsplit(" ", rawMsg, 2)
    rawArgs = strtrim(rawArgs or "")

    if not command then
        print(FormatErrorMessage(ADDON_PREFIX, string_format(
            "find subcommand '%s'. Use %s help to see available commands", subcommand, SLASH_COMMAND)))
        return
    end

    if command.args == 0 and rawArgs ~= "" then
        print(FormatErrorMessage(ADDON_PREFIX, string_format(
            "execute command. Wrong number of arguments for '%s' (expected %d)", subcommand, command.args)))
        return
    end

    command.handler(rawArgs)
end
