local _, ns = ...

-- The Unsealed Wrath helper's texts and their settings without game calls (tests/foreverspelltimers/ runs it outside
-- the client): what a step of the cycle reads like, which of the three kinds of text it is, and how each kind looks.

local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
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

-- The font of the bars
ns.DEFAULT_FONT = "Fonts\\ARIALN.TTF"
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
-- "Switch seals at": how many stacks to collect before the other seal
ns.SWITCH_STACKS = {
    { value = 1, name = "1 stack" },
    { value = 2, name = "2 stacks" },
    { value = 3, name = "3 stacks" }
}
-- factor: how long an effect takes next to Medium
ns.TEXT_SPEEDS = {
    { value = "veryFast", name = "Very fast", factor = 0.5 },
    { value = "fast", name = "Fast", factor = 0.75 },
    { value = "medium", name = "Medium", factor = 1 },
    { value = "slow", name = "Slow", factor = 1.5 },
    { value = "verySlow", name = "Very slow", factor = 2.25 }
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

-- The number of "Switch seals at" checked, nil if it is none of its choices
function ns.CleanSwitchAt(value)
    return CleanChoice(value, ns.SWITCH_STACKS)
end

-- The default look of every kind of text: white, calm and a little bigger than the text on a bar
local function DefaultText()
    return {
        font = ns.DEFAULT_FONT, size = 15, color = CHECKS.color(ns.TEXT_COLORS[1]),
        effect = "none", repeatMode = "loop", repeatCount = 3, speed = "medium"
    }
end

-- The helper's default settings, its on / off (unsealedWrath) apart: switchAt ("Switch seals at"),
-- preCast ("Show cast text out of combat"), keepStacks ("Keep showing stacks out of combat"), showIcon ("Enable seal icon"), withBar ("Move with the seal bar"),
-- meter ("Seal meter") and the look of each kind of text; x and y, its own place as an offset from the screen center, are only there once it
-- stood apart from the bar
function ns.DefaultSealHelper()
    local helper = { switchAt = 3, preCast = false, keepStacks = true, showIcon = true, withBar = true, meter = true }
    for _, kind in ipairs(ns.TEXT_KINDS) do
        helper[kind.key] = DefaultText()
    end
    return helper
end

-- Check the helper's saved settings in place, broken or missing ones get their defaults; returns the table
function ns.CleanSealHelper(saved)
    if type(saved) ~= "table" then
        saved = {}
    end
    saved.switchAt = ns.CleanSwitchAt(saved.switchAt)
    for key, default in pairs(ns.DefaultSealHelper()) do
        if type(saved[key]) ~= type(default) then
            saved[key] = default
        elseif type(default) == "table" then
            for option, value in pairs(default) do
                local checked = CHECKS[option](saved[key][option])
                if checked == nil then
                    checked = value
                end
                saved[key][option] = checked
            end
        end
    end
    saved.x, saved.y = ns.NormalizePosition(saved.x), ns.NormalizePosition(saved.y)
    if not (saved.x and saved.y) then
        saved.x, saved.y = nil, nil
    end
    return saved
end

-- The size of the seal's icon: it follows the bars' height and is never smaller than the text next to it
function ns.SealIconSize(barHeight, textSize)
    return math_max(22, math_min(48, math_floor(barHeight * 1.75 + 0.5)), textSize)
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

-- How long stacks still last, as the end of a text about them: " (12 seconds left)"; "" without a time (nil)
function ns.DescribeTimeLeft(seconds)
    if not seconds then
        return ""
    end
    return string_format(seconds == 1 and " (%d second left)" or " (%d seconds left)", seconds)
end

-- The text of a step (ns.NextSealStep), its kind and the end that tells the stacks' time left ("" without one: it
-- changes every second, the text does not); sealName: the seal's name in the client's language
function ns.DescribeSealStep(step, sealName, inFight)
    if step.action == "start" or step.action == "switch" then
        return (inFight and "Cast " or "Pre-cast ") .. sealName, "cast", ""
    end
    local timeLeft = ns.DescribeTimeLeft(step.secondsLeft)
    if step.action == "release" then
        return string_format("Hit to release %d", step.stacks), "last", timeLeft
    end
    return string_format("Keep hitting %d/%d", step.stacks, step.target), step.swings == 1 and "last" or "swing", timeLeft
end
