local _, ns = ...

-- The Unsealed Wrath helper's texts and their settings without game calls (tests/foreverspelltimers/ runs it outside
-- the client): what a step of the cycle reads like, which of the three kinds of text it is, and how each kind looks.

local ipairs = ipairs
local math_floor = math.floor
local pairs = pairs
local string_format = string.format
local tonumber = tonumber
local type = type

-- The kinds of text, each with its own look, in the settings' order
ns.TEXT_KINDS = {
    { key = "cast", name = "Cast / Pre-cast text" },
    { key = "swing", name = "Swing text" },
    { key = "last", name = "Last swing text" }
}

-- The font of the bars; a text is 3 times as big as the one on a bar of the default height
ns.DEFAULT_FONT = "Fonts\\ARIALN.TTF"
local DEFAULT_SIZE = 39
ns.TEXT_SIZE = { min = 8, max = 80 }
-- How often an effect plays with "Custom"
ns.REPEAT_COUNT = { min = 1, max = 99 }

-- The colors to pick from; the color picker gives every other one
ns.TEXT_COLORS = {
    { name = "White", r = 1, g = 1, b = 1 },
    { name = "Yellow", r = 1, g = 0.9, b = 0.1 },
    { name = "Orange", r = 1, g = 0.5, b = 0 },
    { name = "Red", r = 1, g = 0.2, b = 0.2 },
    { name = "Pink", r = 1, g = 0.45, b = 0.75 },
    { name = "Purple", r = 0.7, g = 0.4, b = 1 },
    { name = "Blue", r = 0.3, g = 0.6, b = 1 },
    { name = "Cyan", r = 0.2, g = 1, b = 1 },
    { name = "Green", r = 0.2, g = 1, b = 0.2 }
}
local WHITE, YELLOW, GREEN = ns.TEXT_COLORS[1], ns.TEXT_COLORS[2], ns.TEXT_COLORS[9]

-- The choices of the dropdowns: value and name (what an effect does is in TextEffects.lua)
ns.TEXT_EFFECTS = {
    { value = "none", name = "None" },
    { value = "pulse", name = "Pulse" },
    { value = "fade", name = "Fade" },
    { value = "blink", name = "Blink" },
    { value = "glow", name = "Glow" },
    { value = "bounce", name = "Bounce" },
    { value = "shake", name = "Shake" },
    { value = "zoom", name = "Zoom in" }
}
ns.TEXT_REPEATS = {
    { value = "loop", name = "Loop" },
    { value = "once", name = "Once" },
    { value = "custom", name = "Custom" }
}
-- factor: how long an effect takes next to Medium
ns.TEXT_SPEEDS = {
    { value = "veryFast", name = "Very fast", factor = 0.5 },
    { value = "fast", name = "Fast", factor = 0.75 },
    { value = "medium", name = "Medium", factor = 1 },
    { value = "slow", name = "Slow", factor = 1.5 },
    { value = "verySlow", name = "Very slow", factor = 2.25 }
}

-- What differs between the kinds by default
local KIND_DEFAULTS = {
    cast = { color = GREEN, effect = "pulse" },
    swing = { color = WHITE, effect = "none" },
    last = { color = YELLOW, effect = "none" }
}

--------------------------------------------------------------------------------
-- The settings
--------------------------------------------------------------------------------

-- A whole number inside a range, nil if it is not a number
local function CleanNumber(value, limit)
    value = tonumber(value)
    if not value or value ~= value then
        return nil
    end
    value = math_floor(value + 0.5)
    return value < limit.min and limit.min or value > limit.max and limit.max or value
end

-- A value of a dropdown, nil if it is none of its choices
local function CleanChoice(value, choices)
    for _, choice in ipairs(choices) do
        if choice.value == value then
            return value
        end
    end
    return nil
end

-- Per setting of a text: its value checked and copied, nil if it is not valid
local CHECKS = {
    font = function(value) return type(value) == "string" and value ~= "" and value or nil end,
    size = function(value) return CleanNumber(value, ns.TEXT_SIZE) end,
    color = function(value) return ns.IsValidColor(value) and { r = value.r, g = value.g, b = value.b } or nil end,
    effect = function(value) return CleanChoice(value, ns.TEXT_EFFECTS) end,
    repeatMode = function(value) return CleanChoice(value, ns.TEXT_REPEATS) end,
    -- 1 to 99: a typed 0 becomes 1
    repeatCount = function(value) return CleanNumber(value, ns.REPEAT_COUNT) end,
    speed = function(value) return CleanChoice(value, ns.TEXT_SPEEDS) end
}

-- A setting of a text checked: key as in CHECKS; nil if the value is not valid
function ns.CleanTextOption(key, value)
    return CHECKS[key] and CHECKS[key](value)
end

-- The default look of one kind of text
local function DefaultText(kind)
    local own = KIND_DEFAULTS[kind]
    return {
        font = ns.DEFAULT_FONT, size = DEFAULT_SIZE, color = CHECKS.color(own.color),
        effect = own.effect, repeatMode = "loop", repeatCount = 3, speed = "medium"
    }
end

-- The helper's default settings, its on / off (unsealedWrath) apart: preCast ("Show cast text out of combat") and
-- the look of each kind of text
function ns.DefaultSealHelper()
    local helper = { preCast = false }
    for _, kind in ipairs(ns.TEXT_KINDS) do
        helper[kind.key] = DefaultText(kind.key)
    end
    return helper
end

-- Check the helper's saved settings in place, broken or missing ones get their defaults; returns the table
function ns.CleanSealHelper(saved)
    if type(saved) ~= "table" then
        saved = {}
    end
    for key, default in pairs(ns.DefaultSealHelper()) do
        if key == "preCast" then
            if type(saved.preCast) ~= "boolean" then
                saved.preCast = default
            end
        elseif type(saved[key]) ~= "table" then
            saved[key] = default
        else
            for option, value in pairs(default) do
                local checked = CHECKS[option](saved[key][option])
                if checked == nil then
                    checked = value
                end
                saved[key][option] = checked
            end
        end
    end
    return saved
end

-- How often an effect plays: a number, nil for on and on
function ns.EffectPlays(style)
    if style.repeatMode == "once" then
        return 1
    elseif style.repeatMode == "custom" then
        return style.repeatCount
    end
    return nil
end

-- How long an effect takes next to Medium
function ns.EffectSpeed(style)
    for _, speed in ipairs(ns.TEXT_SPEEDS) do
        if speed.value == style.speed then
            return speed.factor
        end
    end
    return 1
end

--------------------------------------------------------------------------------
-- The texts
--------------------------------------------------------------------------------

-- The text of a step (ns.NextSealStep) and its kind; sealName: the seal's name in the client's language
function ns.DescribeSealStep(step, sealName, inFight)
    if step.action == "start" or step.action == "switch" then
        return (inFight and "Cast " or "Pre-cast ") .. sealName, "cast"
    end
    -- "more" once there are stacks to add to; the swing that releases them stands for itself
    local more = step.action == "stack" and step.stacks > 0 and " more" or ""
    return string_format("Swing %d%s %s", step.swings, more, step.swings == 1 and "time" or "times"),
        step.swings == 1 and "last" or "swing"
end
