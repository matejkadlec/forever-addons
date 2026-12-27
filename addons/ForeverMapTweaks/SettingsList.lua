local addonName, FMT = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua): its
-- default, what is valid, its label on the settings page and the tweak that follows a change of it. "All characters" and
-- each character's own set hold exactly these.

local string_format = string.format

local function FormatScale(value)
    return string_format("%.2fx", value)
end

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = "Enable Forever Map Tweaks", isSwitch = true },

    { path = "zoneMode", kind = "choice", default = "size", label = "Shown as", group = "Minimap zone text", tweak = "ZoneText",
        choices = {
            { value = "size", name = "Custom font size" },
            { value = "hide", name = "Hide zone text" },
            { value = "default", name = "Blizzard default" }
        } },
    { path = "zoneSize", kind = "number", default = 14, min = 8, max = 24, step = 1, unit = " px", label = "Font size",
        group = "Minimap zone text", tweak = "ZoneText" },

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

FMT.settings = JimsForeverAddOns:NewSettings({
    addon = addonName,
    name = "Map Tweaks",
    title = FMT.ADDON_FULL_NAME,
    prefix = FMT.ADDON_PREFIX,
    description = "The zone's name above the minimap and your arrow on both maps",
    list = LIST,
    hasTransfer = true,
    -- another set or many new values at once: at login this can come before the world is entered, which applies all of it
    OnChange = function()
        if FMT.isInWorld then
            FMT.ApplyAll()
        end
    end,
    OnRefresh = function()
        if FMT.RefreshSettingsPanel then
            FMT.RefreshSettingsPanel()
        end
    end
})
