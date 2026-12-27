local addonName, FEC = ...

-- Main event handling: load saved settings, register UI + slash commands, apply tweaks

-- The key binding (Bindings.xml) does what /fec copy does, with the same answer in the chat
BINDING_NAME_FOREVERENHANCEDCHAT_COPY = "Copy text from the chat"
function ForeverEnhancedChat_CopyChat()
    SlashCmdList["FEC"]("copy")
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= addonName then
            return
        end
        self:UnregisterEvent("ADDON_LOADED")

        FEC.InitializeSavedData()
        FEC.RegisterSlashCommands()
        FEC.RegisterSettingsPanel()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Blizzard's chat frames exist now, apply everything
        FEC.isInWorld = true
        FEC.ApplyAll()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- last moment before combat lockdown to remove the Up/Down chat bindings
        FEC.OnCombatStartingChatHistory()
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- override bindings cannot change in combat, finish deferred changes
        FEC.OnCombatEndedChatHistory()
        FEC.OnCombatEndedChatCopy()
    end
end)
