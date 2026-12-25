local addonName, FTW = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-580): its
-- default, what is valid, its label on the settings page and the tweak that follows a change of it. "All characters" and
-- each character's own set hold exactly these. The anonymous mode (anonMode, anonHideChat, anonCVars) is not declared:
-- it changes the game's own name CVars, which belong to the account, so it is one for all characters.

local string_format = string.format

local function FormatScale(value)
    return string_format("%.2fx", value)
end

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = "Enable Forever Tweaks", isSwitch = true },

    { path = "zoneMode", kind = "choice", default = "size", label = "Shown as", group = "Minimap zone text", tweak = "ZoneText",
        choices = {
            { value = "size", name = "Custom font size" },
            { value = "hide", name = "Hide zone text" },
            { value = "default", name = "Blizzard default" }
        } },
    { path = "zoneSize", kind = "number", default = 14, min = 8, max = 24, step = 1, unit = " px", label = "Font size",
        group = "Minimap zone text", tweak = "ZoneText" },

    { path = "chatMode", kind = "choice", default = "auto", label = "Text size", group = "Chat input", tweak = "ChatInput",
        choices = {
            { value = "auto", name = "Match chat window font size" },
            { value = "size", name = "Custom font size" },
            { value = "default", name = "Blizzard default" }
        } },
    { path = "chatSize", kind = "number", default = 14, min = 8, max = 24, step = 1, unit = " px", label = "Font size",
        group = "Chat input", tweak = "ChatInput" },

    { path = "chatHistoryArrows", kind = "boolean", default = true, group = "Chat history", tweak = "ChatHistory",
        label = "Browse sent messages with Up / Down, without Alt (not in combat)" },

    -- the first one switches all of it: the click, /ftw copy and the key
    { path = "chatCopy", kind = "boolean", default = true, group = "Chat copy", tweak = "ChatCopy",
        label = "Copy text from the chat" },
    { path = "chatCopyClick", kind = "boolean", default = true, group = "Chat copy", tweak = "ChatCopy",
        label = "Click on a channel's name copies its line" },

    -- a scale is kept while its switch is off
    { path = "mapArrow", kind = "boolean", default = true, label = "Custom world map arrow size", group = "Player arrows",
        tweak = "MapArrow" },
    { path = "arrowScale", kind = "number", default = 0.9, min = 0.3, max = 2, step = 0.05, Format = FormatScale,
        label = "World map", group = "Player arrows", tweak = "MapArrow" },
    { path = "minimapArrow", kind = "boolean", default = false, label = "Bigger minimap arrow (drawn over the default one)",
        group = "Player arrows", tweak = "MinimapArrow" },
    { path = "minimapArrowScale", kind = "number", default = 1.5, min = 1, max = 3, step = 0.1, Format = FormatScale,
        label = "Minimap", group = "Player arrows", tweak = "MinimapArrow" }
}

FTW.settings = JimsForeverAddOns:NewSettings({
    addon = addonName,
    name = "Tweaks",
    title = FTW.ADDON_FULL_NAME,
    prefix = FTW.ADDON_PREFIX,
    description = "Minimap zone text, chat input, history and copying, player arrows, anonymous mode",
    list = LIST,
    hasTransfer = true,
    -- another set or many new values at once: at login this can come before the world is entered, which applies all of it
    OnChange = function()
        if FTW.isInWorld then
            FTW.ApplyAll()
        end
    end,
    OnRefresh = function()
        if FTW.RefreshSettingsPanel then
            FTW.RefreshSettingsPanel()
        end
    end
})
