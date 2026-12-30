local addonName, ns = ...

-- ForeverEnhancedMailbox: more ways to collect mail from the default inbox. A small arrow on Open All
-- (MailButton.lua) opens a menu with "Collect gold" (the money of every mail), "Collect items" (every item, while
-- the free bag slots stay above "Keep free bag slots", and at that limit what tops up a stack you carry), "Collect
-- gold and items" (both, mail by mail; FRV-351), all only from the mail types switched on (AH sold, won, expired,
-- cancelled, outbid, other mail; "kinds" in the code), and "Collect selected" (everything of the mails ticked on their
-- inbox rows, Selection.lua; FRV-352). Every run leaves COD mail and mail from a GM alone, never deletes or returns a
-- mail, and (but a selected one) waits for the next inbox list when the server holds more. Only an empty letter from the
-- game is ever deleted, and only with the setting for it on (Letters.lua, FRV-1259). Items and gold are also
-- collected without a click once per visit to the mailbox (FRV-661, FRV-603). Around it: inbox rows colored by the
-- days the mail has left (RowColors.lua, FRV-657) and a recipient list on Send Mail (Recipients.lua, FRV-658).
-- This file holds the messages, the changes of settings and the events. Inbox.lua holds the inbox as the collection
-- reads it, Collect.lua the collection itself (one take per step from OnUpdate, like Blizzard's Open All) and its
-- automatic start, Commands.lua the slash commands (FRV-1076). Core.lua and the Core files after it hold the pure logic
-- they use, SettingsList.lua what each setting is.

local L = ns.L
local COLOR = ns.COLOR
local S = ns.shared

local print = print
local type = type
local tostring = tostring
local string_format = string.format
local string_upper = string.upper
local CreateFrame = CreateFrame

local ADDON_PREFIX = "FEM"
local ADDON_DISPLAY_NAME = "Forever Enhanced Mailbox"
local SLASH_COMMAND = "/fem"

ns.ADDON_PREFIX = ADDON_PREFIX
ns.ADDON_DISPLAY_NAME = ADDON_DISPLAY_NAME
ns.SLASH_COMMAND = SLASH_COMMAND

--------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------

-- Format general messages with prefix and optional value
local function FormatMessage(prefix, msg, value)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, prefix)
    if value then
        return string_format("%s %s%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, value)
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
local function FormatErrorMessage(prefix, msg)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %s%s %s|r", COLOR.ORANGE, prefix, COLOR.RED, L.FAILED_TO, msg)
end

ns.FormatMessage = FormatMessage
ns.FormatErrorMessage = FormatErrorMessage

-- Print a message with the AddOn prefix
function ns.Print(msg, value)
    print(FormatMessage(ADDON_PREFIX, msg, value))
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

-- "secret" for a hidden value, else the value as text (debug lines)
local function ShowValue(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

-- A number that is not secret, else nil
local function Num(value)
    if IsSecret(value) or type(value) ~= "number" or value ~= value then
        return nil
    end
    return value
end

-- A string that is not secret, else nil
local function Str(value)
    if IsSecret(value) or type(value) ~= "string" then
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
-- Saved settings
--------------------------------------------------------------------------------

-- What each setting is stands in SettingsList.lua; ns.settings (JimsForeverSettings.lua) holds the sets once the saved
-- table is loaded

-- The settings the playing character uses: its own set or the one of all characters (which one can change in the
-- middle of a session, so nothing keeps the table)
function ns.GetDB()
    return ns.settings:Used()
end

-- True while the AddOn is on (and its settings are loaded)
function ns.IsEnabled()
    return ns.settings ~= nil and ns.GetDB().enabled
end

-- The arrow and the selection's checkboxes follow the run (the checkboxes hide while one goes)
local function RefreshButton()
    if ns.RefreshButton then
        ns.RefreshButton()
    end
    if ns.RefreshSelection then
        ns.RefreshSelection()
    end
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

-- Apply the settings in use to every part (the arrow and the selection's boxes, the row colors, the recipient arrow);
-- a running collection stops when the AddOn is off now, else it keeps the settings it started with
function ns.ApplySettings()
    if not ns.IsEnabled() then
        ns.Stop("off")
    end
    RefreshButton()
    if ns.RefreshRowColors then
        ns.RefreshRowColors()
    end
    if ns.RefreshRecipients then
        ns.RefreshRecipients()
    end
end

-- The set in use changed as a whole: another one, Defaults, Undo, an import
function ns.OnSetReplaced()
    ns.ApplySettings()
end

-- Change one setting (SettingsList.lua) of a set: the one the page shows, or, without key, the one in use. A value that
-- is not valid changes nothing; a set that is not in use is only saved
function ns.SetOption(path, value, key)
    local settings = ns.settings
    if settings:Change(key or settings:GetUsedKey(), path, value) then
        ns.ApplySettings()
        if path == "enabled" then
            ns.Print(string_format(ns.IsEnabled() and L.ENABLED or L.DISABLED, ADDON_DISPLAY_NAME))
        end
    end
    settings:Refresh()
end

-- Turn the AddOn on or off without a reload (off: no arrow, no hint, a running collection stops)
function ns.SetAddonEnabled(enabled)
    if ns.IsEnabled() == enabled then
        ns.Print(string_format(enabled and L.ALREADY_ENABLED or L.ALREADY_DISABLED, ADDON_DISPLAY_NAME))
        return
    end
    ns.SetOption("enabled", enabled)
end

-- Set "Keep free bag slots" (/fem keep: a whole number from 0 to 20); false for any other value
function ns.SetKeep(value)
    local keep = ns.CleanKeep(value)
    if not keep then
        return false
    end
    ns.SetOption("keepFree", keep)
    return true
end

-- The name of a mail type as the player reads it ("AH sold", ..., "Other mail")
function ns.KindLabel(kind)
    return L["TYPE_" .. string_upper(tostring(kind))] or tostring(kind)
end

-- A mail type switched on in the settings in use
function ns.IsKindOn(kind)
    return ns.GetDB().kinds[kind] ~= false
end

-- Switch a mail type on or off (Core.lua: ns.KINDS)
function ns.SetKind(kind, on)
    ns.SetOption("kinds." .. kind, on and true or false)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local engine = CreateFrame("Frame")
ns.engine = engine

local function HookMailFrame()
    if ns.HookMailFrame then
        ns.HookMailFrame()
    end
end

engine:RegisterEvent("ADDON_LOADED")
engine:RegisterEvent("PLAYER_LOGIN")
engine:RegisterEvent("MAIL_SHOW")
engine:RegisterEvent("MAIL_CLOSED")
engine:RegisterEvent("MAIL_SUCCESS")
engine:RegisterEvent("MAIL_FAILED")
engine:RegisterEvent("MAIL_INBOX_UPDATE")
engine:RegisterEvent("PLAYER_LEAVING_WORLD")
engine:RegisterEvent("ADDON_ACTION_BLOCKED")
engine:RegisterEvent("ADDON_ACTION_FORBIDDEN")

engine:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loaded = ...
        if loaded == addonName then
            ForeverEnhancedMailboxSettings = ns.LoadSettings(ForeverEnhancedMailboxSettings)
            if ns.InitRecipients then
                ns.InitRecipients()
            end
        elseif loaded == "Blizzard_MailFrame" and ns.settings then
            HookMailFrame()
        end
        return
    end
    if not ns.settings then
        return
    end
    if event == "PLAYER_LOGIN" then
        -- the mail frame loads with the game, before or after this AddOn
        HookMailFrame()
        if ns.BuildSettingsPanel then
            ns.BuildSettingsPanel()
        end
    elseif event == "MAIL_SHOW" then
        HookMailFrame()
        S.ArmAuto()
        -- (a new visit: nothing of the one before counts)
        S.letters = nil
        ns.ArmLetters()
    elseif event == "MAIL_SUCCESS" then
        if S.run and S.run.last and ns.IsAnswerTo(S.run.last, Num((...))) then
            S.run.signals.success = true
        end
    elseif event == "MAIL_FAILED" then
        if S.run and S.run.last and ns.IsAnswerTo(S.run.last, Num((...))) then
            S.run.signals.failed = true
        end
    elseif event == "MAIL_INBOX_UPDATE" then
        -- a waiting run looks at the inbox at its next frame (a new list may have come)
        if S.run and S.run.waiting then
            S.run.waiting.updated = true
        end
        S.AutoUpdated()
        ns.LettersUpdated()
    elseif event == "MAIL_CLOSED" then
        S.auto = nil
        ns.Stop("closed")
        -- the selection lasts while the mailbox is open
        if ns.ClearSelection then
            ns.ClearSelection()
        end
    elseif event == "PLAYER_LEAVING_WORLD" then
        S.auto = nil
        ns.Stop("world")
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        -- the game refused a call of this AddOn: stop with a clean line instead of trying again
        local blocked = ...
        if (S.run or ns.IsClearing()) and not IsSecret(blocked) and blocked == addonName then
            ns.Stop("blocked")
        end
    end
end)

-- Handed on to the files after this one
S.ShowValue, S.Num, S.Str, S.RefreshButton = ShowValue, Num, Str, RefreshButton
