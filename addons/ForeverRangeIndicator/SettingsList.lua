local addonName, ns = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-579): its
-- default, what is valid and its label on the settings page. "All characters" and each character's own set hold exactly
-- these

ns.ADDON_PREFIX = "FRI"
ns.ADDON_FULL_NAME = "Forever Range Indicator"

-- Selectable marker shapes in display order: value (as saved), name, the texture in Media\
ns.SHAPES = {
    { value = "circle", name = "Circle", file = "Circle" },
    { value = "ring", name = "Ring", file = "Ring" },
    { value = "square", name = "Square", file = "Square" },
    { value = "diamond", name = "Diamond", file = "Diamond" },
    { value = "triangle", name = "Triangle", file = "Triangle" }
}

-- Where the marker sits on the nameplate's health bar, in display order: value (as saved), name, the marker's point and
-- the health bar's point it is put on
ns.POSITIONS = {
    { value = "topLeft", name = "Top left", point = "BOTTOMLEFT", anchorPoint = "TOPLEFT" },
    { value = "top", name = "Top", point = "BOTTOM", anchorPoint = "TOP" },
    { value = "topRight", name = "Top right", point = "BOTTOMRIGHT", anchorPoint = "TOPRIGHT" },
    { value = "left", name = "Left", point = "RIGHT", anchorPoint = "LEFT" },
    { value = "right", name = "Right", point = "LEFT", anchorPoint = "RIGHT" }
}

-- How solid a state's color is, in percent; the color picker sets it with the color
local function Opacity(state, label)
    return { path = "opacity." .. state, kind = "number", default = 100, min = 0, max = 100, step = 1, unit = "%",
        label = label .. ", opacity", group = "Colors" }
end

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = "Enable Forever Range Indicator", isSwitch = true },

    { path = "shape", kind = "choice", default = "circle", choices = ns.SHAPES, label = "Shape", group = "Marker" },
    { path = "outline", kind = "boolean", default = true, label = "Dark outline", group = "Marker" },

    { path = "size", kind = "number", default = 12, min = 6, max = 32, step = 1, unit = " px", label = "Size",
        group = "Size and position" },
    { path = "position", kind = "choice", default = "topLeft", choices = ns.POSITIONS, label = "Marker position",
        group = "Size and position" },
    { path = "offsetX", kind = "number", default = 0, min = -30, max = 30, step = 1, unit = " px", label = "Offset X",
        group = "Size and position" },
    { path = "offsetY", kind = "number", default = 1, min = -30, max = 30, step = 1, unit = " px", label = "Offset Y",
        group = "Size and position" },

    -- one per range state
    { path = "colors.inRange", kind = "color", default = { r = 0.2, g = 0.55, b = 1 }, label = "In range", group = "Colors" },
    { path = "colors.nearEdge", kind = "color", default = { r = 1, g = 0.82, b = 0 }, label = "Near the edge of the range",
        group = "Colors" },
    { path = "colors.tooClose", kind = "color", default = { r = 1, g = 0.15, b = 0.1 }, label = "Too close", group = "Colors" },
    { path = "colors.tooFar", kind = "color", default = { r = 0.55, g = 0.55, b = 0.55 }, label = "Too far", group = "Colors" },
    Opacity("inRange", "In range"),
    Opacity("nearEdge", "Near the edge of the range"),
    Opacity("tooClose", "Too close"),
    Opacity("tooFar", "Too far")
}

ns.settings = JimsForeverAddOns:NewSettings({
    addon = addonName,
    name = "Range Indicator",
    title = ns.ADDON_FULL_NAME,
    prefix = ns.ADDON_PREFIX,
    description = "A marker at your target shows whether you can shoot it",
    list = LIST,
    hasTransfer = true,
    -- another set or many new values at once
    OnChange = function()
        ns.RefreshActivation()
        ns.ApplySettings()
    end,
    OnRefresh = function()
        if ns.RefreshSettingsPanel then
            ns.RefreshSettingsPanel()
        end
    end
})
