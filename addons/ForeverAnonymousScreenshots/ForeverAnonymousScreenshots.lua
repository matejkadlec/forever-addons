local addonName, FAS = ...

-- Main event handling: load the saved data, register the page and the slash command, bring the mode in step

-- The key binding (Bindings.xml) does what /fas does, with the same answer in the chat
BINDING_NAME_FOREVERANONYMOUSSCREENSHOTS_TOGGLE = "Toggle anonymous mode"
function ForeverAnonymousScreenshots_Toggle()
    SlashCmdList["FAS"]("")
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_LOGOUT")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= addonName then
            return
        end
        self:UnregisterEvent("ADDON_LOADED")

        FAS.InitializeSavedData()
        FAS.RegisterSlashCommands()
        FAS.RegisterSettingsPanel()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Blizzard's frames exist now
        FAS.Apply()
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- the name CVars cannot change in combat, finish a change that waits
        FAS.OnCombatEndedAnonymousMode()
    elseif event == "PLAYER_LOGOUT" then
        -- also at a /reload; what is written into the saved data here is still saved
        FAS.OnLogoutAnonymousMode()
    end
end)
