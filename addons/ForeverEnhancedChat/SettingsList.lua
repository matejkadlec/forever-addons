local addonName, FEC = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua): its
-- default, what is valid, its label on the settings page and the tweak that follows a change of it. "All characters" and
-- each character's own set hold exactly these.

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = "Enable Forever Enhanced Chat", isSwitch = true },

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

    -- the first one switches all of it: the click, /fec copy and the key
    { path = "chatCopy", kind = "boolean", default = true, group = "Chat copy", tweak = "ChatCopy",
        label = "Copy text from the chat" },
    { path = "chatCopyClick", kind = "boolean", default = true, group = "Chat copy", tweak = "ChatCopy",
        label = "Click on a line copies it" }
}

FEC.settings = JimsForeverAddOns:NewSettings({
    addon = addonName,
    name = "Enhanced Chat",
    title = FEC.ADDON_FULL_NAME,
    prefix = FEC.ADDON_PREFIX,
    description = "Chat input size, sent messages on Up and Down, text copied from the chat",
    list = LIST,
    hasTransfer = true,
    -- another set or many new values at once: at login this can come before the world is entered, which applies all of it
    OnChange = function()
        if FEC.isInWorld then
            FEC.ApplyAll()
        end
    end,
    OnRefresh = function()
        if FEC.RefreshSettingsPanel then
            FEC.RefreshSettingsPanel()
        end
    end
})
