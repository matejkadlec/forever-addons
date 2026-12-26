local addonName, FTW = ...

-- Main event handling: load saved settings, register UI + slash commands, apply tweaks

-- The key bindings (Bindings.xml) do what /ftw anon and /ftw copy do, with the same answer in the chat
BINDING_NAME_FOREVERTWEAKS_ANONYMOUS = "Toggle anonymous mode"
function ForeverTweaks_ToggleAnonymousMode()
    SlashCmdList["FTW"]("anon")
end
BINDING_NAME_FOREVERTWEAKS_CHATCOPY = "Copy text from the chat"
function ForeverTweaks_CopyChat()
    SlashCmdList["FTW"]("copy")
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_LOGOUT")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= addonName then
            return
        end
        self:UnregisterEvent("ADDON_LOADED")

        FTW.InitializeSavedData()
        FTW.RegisterSlashCommands()
        FTW.RegisterSettingsPanel()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Blizzard frames (minimap, chat, map pins) exist now, apply everything
        FTW.isInWorld = true
        FTW.ApplyAll()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- last moment before combat lockdown to remove the Up/Down chat bindings
        FTW.OnCombatStartingChatHistory()
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- override bindings and the anonymous mode's CVars cannot change in combat, finish deferred changes
        FTW.OnCombatEndedChatHistory()
        FTW.OnCombatEndedAnonymousMode()
        FTW.OnCombatEndedChatCopy()
    elseif event == "PLAYER_LOGOUT" then
        -- also at a /reload; what is written into the saved data here is still saved
        FTW.OnLogoutAnonymousMode()
    end
end)
