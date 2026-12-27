local addonName, FMT = ...

-- Main event handling: load saved settings, register UI + slash commands, apply tweaks

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= addonName then
            return
        end
        self:UnregisterEvent("ADDON_LOADED")

        FMT.InitializeSavedData()
        FMT.RegisterSlashCommands()
        FMT.RegisterSettingsPanel()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Blizzard's frames (minimap, map pins) exist now, apply everything
        FMT.isInWorld = true
        FMT.ApplyAll()
    end
end)
